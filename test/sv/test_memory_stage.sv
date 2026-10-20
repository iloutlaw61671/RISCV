// =============================================================
// test_memory_stage
//
// Compares our memory_stage (DUT) against the golden reference
// (REF), cycle by cycle.
//
// Both get the SAME inputs. Each one is connected to its OWN
// fake memory (memory_test_slave below) that behaves the same
// way, so the bus signals of DUT and REF can be compared too.
//
// Every check compares:
//   - all registered outputs (to Writeback)
//   - forwarding to Decode
//   - forwards / backwards status and jump address
//   - the Wishbone request (cyc, stb, and while a request is
//     active: we, adr, sel, dat_mosi)
//
// All mismatching fields of one check are printed, then the
// test stops.
// =============================================================


// =============================================================
// Fake memory (Wishbone slave)
//
//   latency = 0 : answers in the same cycle (like the real RAM)
//   latency = N : answers after N wait cycles
//   error   = 1 : answers with err instead of ack
//
// Read data is a fixed pattern of the word address, with the
// top bit of every byte set, so sign extension is visible.
// =============================================================

module memory_test_slave (
    input logic clk,
    input logic rst,

    input int   latency,
    input logic error,

    wishbone_interface.slave bus
);

    int wait_count;

    logic respond;

    always_ff @(posedge clk) begin
        if (rst || !(bus.cyc && bus.stb) || bus.ack || bus.err)
            wait_count <= 0;
        else
            wait_count <= wait_count + 1;
    end

    always_comb begin
        respond = bus.cyc && bus.stb && (wait_count >= latency);

        bus.ack = respond && !error;
        bus.err = respond &&  error;

        bus.dat_miso = (respond && !bus.we) ? (32'hF1E2_83A4 ^ {bus.adr[15:0], bus.adr[15:0]})
                                            : 32'h0;
    end

endmodule


module test_memory_stage;

    import clk_params::*;

    logic clk;
    logic rst;

    localparam int MAX_STALL_CYCLES = 10;


    // =========================================================
    // Clock generation
    // =========================================================

    initial begin
        clk = 1;

        forever begin
            #(int'(SIM_CYCLES_PER_SYS_CLK / 2));
            clk = ~clk;
        end
    end


    // =========================================================
    // Shared inputs
    // =========================================================

    logic [31:0]   source_data_in;
    logic [31:0]   rd_data_in;
    instruction::t instruction_in;
    logic [31:0]   program_counter_in;
    logic [31:0]   next_program_counter_in;

    pipeline_status::forwards_t  status_forwards_in;
    pipeline_status::backwards_t status_backwards_in;
    logic [31:0]                 jump_address_backwards_in;

    // Fake memory behaviour (same for DUT and REF)
    int   slave_latency;
    logic slave_error;


    // =========================================================
    // DUT outputs
    // =========================================================

    logic [31:0]   dut_source_data_reg_out;
    logic [31:0]   dut_rd_data_reg_out;
    instruction::t dut_instruction_reg_out;
    logic [31:0]   dut_program_counter_reg_out;
    logic [31:0]   dut_next_program_counter_reg_out;
    forwarding::t  dut_forwarding_out;
    pipeline_status::forwards_t  dut_status_forwards_out;
    pipeline_status::backwards_t dut_status_backwards_out;
    logic [31:0]   dut_jump_address_backwards_out;

    wishbone_interface dut_bus();


    // =========================================================
    // Golden outputs
    // =========================================================

    logic [31:0]   ref_source_data_reg_out;
    logic [31:0]   ref_rd_data_reg_out;
    instruction::t ref_instruction_reg_out;
    logic [31:0]   ref_program_counter_reg_out;
    logic [31:0]   ref_next_program_counter_reg_out;
    forwarding::t  ref_forwarding_out;
    pipeline_status::forwards_t  ref_status_forwards_out;
    pipeline_status::backwards_t ref_status_backwards_out;
    logic [31:0]   ref_jump_address_backwards_out;

    wishbone_interface ref_bus();


    // =========================================================
    // DUT and its fake memory
    // =========================================================

    memory_stage dut (
        .clk(clk),
        .rst(rst),

        .wb(dut_bus.master),

        .source_data_in(source_data_in),
        .rd_data_in(rd_data_in),
        .instruction_in(instruction_in),
        .program_counter_in(program_counter_in),
        .next_program_counter_in(next_program_counter_in),

        .source_data_reg_out(dut_source_data_reg_out),
        .rd_data_reg_out(dut_rd_data_reg_out),
        .instruction_reg_out(dut_instruction_reg_out),
        .program_counter_reg_out(dut_program_counter_reg_out),
        .next_program_counter_reg_out(dut_next_program_counter_reg_out),
        .forwarding_out(dut_forwarding_out),

        .status_forwards_in(status_forwards_in),
        .status_forwards_out(dut_status_forwards_out),
        .status_backwards_in(status_backwards_in),
        .status_backwards_out(dut_status_backwards_out),
        .jump_address_backwards_in(jump_address_backwards_in),
        .jump_address_backwards_out(dut_jump_address_backwards_out)
    );

    memory_test_slave dut_memory (
        .clk(clk),
        .rst(rst),
        .latency(slave_latency),
        .error(slave_error),
        .bus(dut_bus.slave)
    );


    // =========================================================
    // Golden reference and its fake memory
    // =========================================================

    ref_memory_stage golden (
        .clk(clk),
        .rst(rst),

        .wb(ref_bus.master),

        .source_data_in(source_data_in),
        .rd_data_in(rd_data_in),
        .instruction_in(instruction_in),
        .program_counter_in(program_counter_in),
        .next_program_counter_in(next_program_counter_in),

        .source_data_reg_out(ref_source_data_reg_out),
        .rd_data_reg_out(ref_rd_data_reg_out),
        .instruction_reg_out(ref_instruction_reg_out),
        .program_counter_reg_out(ref_program_counter_reg_out),
        .next_program_counter_reg_out(ref_next_program_counter_reg_out),
        .forwarding_out(ref_forwarding_out),

        .status_forwards_in(status_forwards_in),
        .status_forwards_out(ref_status_forwards_out),
        .status_backwards_in(status_backwards_in),
        .status_backwards_out(ref_status_backwards_out),
        .jump_address_backwards_in(jump_address_backwards_in),
        .jump_address_backwards_out(ref_jump_address_backwards_out)
    );

    memory_test_slave ref_memory (
        .clk(clk),
        .rst(rst),
        .latency(slave_latency),
        .error(slave_error),
        .bus(ref_bus.slave)
    );


    // =========================================================
    // Output comparison
    //
    // DEBUG: prints DUT and REF side by side for every check.
    // =========================================================

    int mismatches;

    task automatic compare(input string field, input logic [127:0] dut_value, input logic [127:0] ref_value);
        if (dut_value !== ref_value) begin
            $display("    MISMATCH %-12s DUT=%0h REF=%0h", field, dut_value, ref_value);
            mismatches++;
        end
    endtask

    task automatic check_outputs(input string test_name);

        mismatches = 0;

        $display("[%0t] %s", $time, test_name);
        $display("  DUT: fwd_st=%-16s bwd_st=%-5s | out rd=%h src=%h op=%-6s rd_addr=%0d pc=%h npc=%h | fwd x%0d v=%b %h | bus cyc=%b we=%b adr=%h sel=%b mosi=%h",
            dut_status_forwards_out.name(), dut_status_backwards_out.name(),
            dut_rd_data_reg_out, dut_source_data_reg_out, dut_instruction_reg_out.op.name(),
            dut_instruction_reg_out.rd_address, dut_program_counter_reg_out, dut_next_program_counter_reg_out,
            dut_forwarding_out.address, dut_forwarding_out.data_valid, dut_forwarding_out.data,
            dut_bus.cyc, dut_bus.we, dut_bus.adr, dut_bus.sel, dut_bus.dat_mosi);
        $display("  REF: fwd_st=%-16s bwd_st=%-5s | out rd=%h src=%h op=%-6s rd_addr=%0d pc=%h npc=%h | fwd x%0d v=%b %h | bus cyc=%b we=%b adr=%h sel=%b mosi=%h",
            ref_status_forwards_out.name(), ref_status_backwards_out.name(),
            ref_rd_data_reg_out, ref_source_data_reg_out, ref_instruction_reg_out.op.name(),
            ref_instruction_reg_out.rd_address, ref_program_counter_reg_out, ref_next_program_counter_reg_out,
            ref_forwarding_out.address, ref_forwarding_out.data_valid, ref_forwarding_out.data,
            ref_bus.cyc, ref_bus.we, ref_bus.adr, ref_bus.sel, ref_bus.dat_mosi);

        // Registered outputs
        compare("rd_data",     dut_rd_data_reg_out,              ref_rd_data_reg_out);
        compare("source_data", dut_source_data_reg_out,          ref_source_data_reg_out);
        compare("instruction", dut_instruction_reg_out,          ref_instruction_reg_out);
        compare("pc",          dut_program_counter_reg_out,      ref_program_counter_reg_out);
        compare("next_pc",     dut_next_program_counter_reg_out, ref_next_program_counter_reg_out);
        compare("fwd_status",  dut_status_forwards_out,          ref_status_forwards_out);

        // Combinational outputs
        compare("forwarding",  dut_forwarding_out,               ref_forwarding_out);
        compare("bwd_status",  dut_status_backwards_out,         ref_status_backwards_out);
        compare("jump_addr",   dut_jump_address_backwards_out,   ref_jump_address_backwards_out);

        // Wishbone request
        compare("wb.cyc",      dut_bus.cyc, ref_bus.cyc);
        compare("wb.stb",      dut_bus.stb, ref_bus.stb);

        if (ref_bus.cyc && ref_bus.stb) begin
            compare("wb.we",       dut_bus.we,       ref_bus.we);
            compare("wb.adr",      dut_bus.adr,      ref_bus.adr);
            compare("wb.sel",      dut_bus.sel,      ref_bus.sel);
            compare("wb.dat_mosi", dut_bus.dat_mosi, ref_bus.dat_mosi);
        end

        if (mismatches != 0) begin
            $display("FAILED: %s", test_name);
            $fatal(1, "%0d mismatch(es)", mismatches);
        end

    endtask


    // =========================================================
    // Run one instruction through the stage
    //
    // The inputs must already be set. The instruction is held
    // at the input for as long as the REF stage stalls
    // (like Execute would do), and checked in every cycle.
    //
    // first_backwards: what Writeback answers in the FIRST
    // cycle (READY, STALL or JUMP). Afterwards it is READY.
    // =========================================================

    task automatic run(
        input string                       test_name,
        input pipeline_status::backwards_t first_backwards = pipeline_status::READY
    );

        logic stalled;

        status_backwards_in = first_backwards;

        for (int cycle = 0; cycle < MAX_STALL_CYCLES; cycle++) begin

            @(negedge clk);
            check_outputs($sformatf("%s (cycle %0d)", test_name, cycle));

            stalled = (ref_status_backwards_out == pipeline_status::STALL);

            @(posedge clk);
            #1;

            status_backwards_in = pipeline_status::READY;

            if (!stalled)
                break;
        end

        check_outputs($sformatf("%s (after clock)", test_name));

    endtask


    // =========================================================
    // Input helper: present one instruction to the stage
    // =========================================================

    task automatic set_instruction(
        input op::t        operation,
        input logic [4:0]  rd,
        input logic [31:0] rd_data,       // address for loads/stores
        input logic [31:0] source_data    // store value
    );
        instruction_in             = instruction::NOP;
        instruction_in.op          = operation;
        instruction_in.rd_address  = rd;
        instruction_in.rs1_address = 5'd1;
        instruction_in.rs2_address = 5'd2;

        rd_data_in     = rd_data;
        source_data_in = source_data;

        program_counter_in      = program_counter_in + 4;
        next_program_counter_in = program_counter_in + 4;

        status_forwards_in = pipeline_status::VALID;
    endtask


    // =========================================================
    // Waveform
    // =========================================================

    initial begin
        $dumpfile("test_memory_stage.fst");
        $dumpvars(0, test_memory_stage);
    end


    // =========================================================
    // Tests
    // =========================================================

    localparam logic [31:0] BASE = 32'h0004_0100;   // a RAM byte address

    op::t random_ops [] = '{
        op::ADD, op::LB, op::LH, op::LW, op::LBU, op::LHU,
        op::SB, op::SH, op::SW, op::CSRRW
    };

    initial begin

        // -----------------------------------------------------
        // Initial values
        // -----------------------------------------------------

        rst = 1'b1;

        instruction_in            = instruction::NOP;
        rd_data_in                = 32'b0;
        source_data_in            = 32'b0;
        program_counter_in        = 32'h0004_0000;
        next_program_counter_in   = 32'h0004_0004;
        status_forwards_in        = pipeline_status::BUBBLE;
        status_backwards_in       = pipeline_status::READY;
        jump_address_backwards_in = 32'h0006_0000;

        slave_latency = 0;
        slave_error   = 1'b0;


        // =====================================================
        // TEST 0: RESET
        // =====================================================

        repeat (2) @(posedge clk);
        #1;
        check_outputs("Reset");
        rst = 1'b0;


        // =====================================================
        // TEST 1: ADD passes through
        //
        //     ADD x5, ...   ALU result 0x1234 from Execute
        //
        // No bus access. Result forwarded as valid.
        // =====================================================

        set_instruction(op::ADD, 5'd5, 32'h0000_1234, 32'h0);
        run("ADD pass-through");


        // =====================================================
        // TEST 2: LW, aligned, memory answers immediately
        //
        //     LW x6, 0(x1)    address = BASE
        //
        // One bus read of word BASE>>2, sel = 1111.
        // =====================================================

        set_instruction(op::LW, 5'd6, BASE, 32'h0);
        run("LW aligned");


        // =====================================================
        // TEST 3: LB / LBU at every byte offset
        //
        //     LB  x7, k(x1)   k = 0..3  -> sign extended byte
        //     LBU x7, k(x1)             -> zero extended byte
        // =====================================================

        for (int k = 0; k < 4; k++) begin
            set_instruction(op::LB, 5'd7, BASE + k, 32'h0);
            run($sformatf("LB offset %0d", k));

            set_instruction(op::LBU, 5'd7, BASE + k, 32'h0);
            run($sformatf("LBU offset %0d", k));
        end


        // =====================================================
        // TEST 4: LH / LHU at the two aligned offsets
        //
        //     LH  x8, k(x1)   k = 0, 2  -> sign extended half
        //     LHU x8, k(x1)             -> zero extended half
        // =====================================================

        for (int k = 0; k < 4; k += 2) begin
            set_instruction(op::LH, 5'd8, BASE + k, 32'h0);
            run($sformatf("LH offset %0d", k));

            set_instruction(op::LHU, 5'd8, BASE + k, 32'h0);
            run($sformatf("LHU offset %0d", k));
        end


        // =====================================================
        // TEST 5: stores
        //
        //     SW x2, 0(x1)
        //     SH x2, k(x1)   k = 0, 2
        //     SB x2, k(x1)   k = 0..3
        //
        // Store value 0xCAFEBABE. Checks we, sel and the byte
        // lanes of dat_mosi.
        // =====================================================

        set_instruction(op::SW, 5'd0, BASE, 32'hCAFE_BABE);
        run("SW aligned");

        for (int k = 0; k < 4; k += 2) begin
            set_instruction(op::SH, 5'd0, BASE + k, 32'hCAFE_BABE);
            run($sformatf("SH offset %0d", k));
        end

        for (int k = 0; k < 4; k++) begin
            set_instruction(op::SB, 5'd0, BASE + k, 32'hCAFE_BABE);
            run($sformatf("SB offset %0d", k));
        end


        // =====================================================
        // TEST 6: misaligned accesses
        //
        //     LW at offset 1, 2, 3   -> LOAD_MISALIGNED
        //     LH at offset 1, 3      -> LOAD_MISALIGNED
        //     SW at offset 2         -> STORE_MISALIGNED
        //     SH at offset 1         -> STORE_MISALIGNED
        // =====================================================

        for (int k = 1; k < 4; k++) begin
            set_instruction(op::LW, 5'd9, BASE + k, 32'h0);
            run($sformatf("LW misaligned offset %0d", k));
        end

        set_instruction(op::LH, 5'd9, BASE + 1, 32'h0);
        run("LH misaligned offset 1");

        set_instruction(op::LH, 5'd9, BASE + 3, 32'h0);
        run("LH misaligned offset 3");

        set_instruction(op::SW, 5'd0, BASE + 2, 32'h1111_2222);
        run("SW misaligned offset 2");

        set_instruction(op::SH, 5'd0, BASE + 1, 32'h1111_2222);
        run("SH misaligned offset 1");


        // =====================================================
        // TEST 7: slow memory (2 wait cycles)
        //
        // The stage must STALL until ack arrives.
        // =====================================================

        slave_latency = 2;

        set_instruction(op::LW, 5'd10, BASE + 8, 32'h0);
        run("LW slow memory");

        set_instruction(op::SW, 5'd0, BASE + 8, 32'h3333_4444);
        run("SW slow memory");

        slave_latency = 0;


        // =====================================================
        // TEST 8: bus error
        //
        // Memory answers err instead of ack.
        //     LW -> LOAD_FAULT,  SB -> STORE_FAULT
        // =====================================================

        slave_error = 1'b1;

        set_instruction(op::LW, 5'd11, BASE, 32'h0);
        run("LW bus error");

        set_instruction(op::SB, 5'd0, BASE + 1, 32'h55);
        run("SB bus error");

        slave_error = 1'b0;


        // =====================================================
        // TEST 9: CSR instruction passes through
        //
        //     CSRRW x12, mscratch, x1
        //
        // The CSR is read in Writeback, so the value is not
        // known yet here.
        // =====================================================

        set_instruction(op::CSRRW, 5'd12, 32'h0, 32'h0000_00AA);
        run("CSRRW pass-through");


        // =====================================================
        // TEST 10: incoming BUBBLE with a real rd
        //
        // A BUBBLE carrying "LW x13" must not access the bus
        // and must be invisible to Decode (forward x0).
        // =====================================================

        set_instruction(op::LW, 5'd13, BASE, 32'h0);
        status_forwards_in = pipeline_status::BUBBLE;
        run("Incoming BUBBLE (LW x13)");


        // =====================================================
        // TEST 11: incoming exception passes through
        //
        // An instruction that already failed earlier
        // (ILLEGAL_INSTRUCTION) must not access the bus.
        // =====================================================

        set_instruction(op::SW, 5'd0, BASE, 32'h0);
        status_forwards_in = pipeline_status::ILLEGAL_INSTRUCTION;
        run("Incoming ILLEGAL_INSTRUCTION");


        // =====================================================
        // TEST 12: Writeback stalls while a LW waits here
        //
        // First cycle: Writeback says STALL. Then READY.
        // =====================================================

        set_instruction(op::LW, 5'd14, BASE + 4, 32'h0);
        run("LW with downstream STALL", pipeline_status::STALL);


        // =====================================================
        // TEST 12b: Writeback stalls, incoming entry is BUBBLE
        //
        // Bubble collapsing: nothing to keep, so Execute must
        // NOT be stalled (backwards status READY).
        // =====================================================

        set_instruction(op::ADD, 5'd15, 32'h0, 32'h0);
        status_forwards_in = pipeline_status::BUBBLE;
        run("BUBBLE with downstream STALL", pipeline_status::STALL);


        // =====================================================
        // TEST 12c: Writeback stalls, incoming entry is an
        //           earlier exception
        //
        // An exception must never be dropped, so Execute MUST
        // be stalled (backwards status STALL).
        // =====================================================

        set_instruction(op::ADD, 5'd15, 32'h0, 32'h0);
        status_forwards_in = pipeline_status::ILLEGAL_INSTRUCTION;
        run("Exception with downstream STALL", pipeline_status::STALL);


        // =====================================================
        // TEST 13: Writeback jumps while a SW is here
        //
        // The SW is on the wrong path. It must not write
        // memory, and the jump must pass to Execute.
        // =====================================================

        set_instruction(op::SW, 5'd0, BASE + 4, 32'h7777_8888);
        run("SW with downstream JUMP", pipeline_status::JUMP);


        // =====================================================
        // TEST 14: random instructions
        //
        // Random mix of ADD, loads, stores and CSRRW with
        // random addresses (also misaligned), store values,
        // memory latency, bus errors, incoming status
        // (VALID / BUBBLE / earlier exception) and Writeback
        // answers (READY / STALL / JUMP).
        // =====================================================

        for (int i = 0; i < 300; i++) begin

            pipeline_status::backwards_t first_backwards;

            set_instruction(
                random_ops[$urandom_range(random_ops.size() - 1)],
                5'($urandom_range(31)),
                BASE + 32'($urandom_range(63)),
                $urandom()
            );

            case ($urandom_range(19))
                0, 1:    status_forwards_in = pipeline_status::BUBBLE;
                2:       status_forwards_in = pipeline_status::ILLEGAL_INSTRUCTION;
                default: status_forwards_in = pipeline_status::VALID;
            endcase

            slave_latency = $urandom_range(2);
            slave_error   = ($urandom_range(9) == 0);

            case ($urandom_range(9))
                0:       first_backwards = pipeline_status::STALL;
                1:       first_backwards = pipeline_status::JUMP;
                default: first_backwards = pipeline_status::READY;
            endcase

            run($sformatf("Random %0d", i), first_backwards);
        end


        $display("");
        $display("======================================");
        $display("ALL MEMORY STAGE COMPARISONS PASSED");
        $display("======================================");

        $finish();

    end

endmodule
