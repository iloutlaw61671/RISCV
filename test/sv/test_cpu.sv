// =============================================================
// test_cpu
//
// Full-pipeline test for the LOAD-USE SELF-DEPENDENCY DEADLOCK.
//
// -------------------------------------------------------------
// The program
// -------------------------------------------------------------
//
//   PC        Encoding    Instruction            Expected
//   0x40000   10002183    lw   x3, 0x100(x0)     x3 = 41
//   0x40004   00118213    addi x4, x3, 1         x4 = 42   (case A)
//   0x40008   10002083    lw   x1, 0x100(x0)     x1 = 41
//   0x4000C   00108093    addi x1, x1, 1         x1 = 42   (case B)
//   0x40010   00008113    addi x2, x1, 0         x2 = 42
//   ...       00000013    nop
//
// The fake data memory returns 41 for every load.
//
// Case A (control): load-use where the consumer writes a
//   DIFFERENT register (rd = x4) than it reads (rs1 = x3).
//
// Case B (trigger): load-use where the consumer reads AND
//   writes the SAME register (rd = rs1 = x1).
//
// -------------------------------------------------------------
// The deadlock (what case B provokes)
// -------------------------------------------------------------
//
// Ingredients:
//
//   1. A load's result is unknown in Execute, so Execute
//      forwards  {address = rd, data_valid = 0}.
//
//   2. Decode matches forwarding entries by ADDRESS ONLY.
//      Execute has the highest priority, so if
//      exe.address == rs1 then  rs1_valid = exe.data_valid.
//
//   3. When Decode stalls, it sends a BUBBLE to Execute, but the
//      bubble still carries the stalled instruction itself
//      (instruction_reg_out <= decoded_instruction), including
//      its rd_address.
//
//   4. Execute forwards {address = rd, data_valid = 0} for any
//      entry that is not VALID, i.e. also for that bubble.
//
// Cycle by cycle for  lw x1 / addi x1, x1, 1 :
//
//   cycle n   : Execute = lw x1        -> forwards {x1, valid=0}
//               Decode  = addi x1,x1,1 -> needs x1 -> STALL,
//               sends BUBBLE(addi x1) to Execute.
//
//   cycle n+1 : Execute = BUBBLE(addi x1) -> forwards {x1, valid=0}
//               Memory  = lw x1           -> has the loaded value
//               Decode  = addi x1,x1,1 (held by the stall)
//               rs1 = x1 matches EXECUTE first (highest priority)
//               -> valid=0 -> STALL again, sends BUBBLE(addi x1).
//
//   cycle n+2 : identical to n+1. The bubble in Execute is a copy
//               of the instruction waiting in Decode, so it always
//               "shadows" the real producer further down the
//               pipeline. Decode waits on itself forever.
//
// Case A does NOT deadlock: the bubble carries rd = x4, which does
// not match rs1 = x3, so Decode falls through to the Memory /
// Writeback entry of the load and proceeds.
//
// Root cause: a BUBBLE in a later stage still advertises a pending
// write (address = rd, valid = 0) even though it will never write.
//
// -------------------------------------------------------------
// How this test detects it
// -------------------------------------------------------------
//
//   - Prints one trace line per cycle (Decode instruction, stall,
//     and all three forwarding entries).
//   - Watchdog: if Decode requests STALL for STALL_LIMIT
//     consecutive cycles, the test reports DEADLOCK and stops.
//   - Otherwise it checks the final register values that were
//     written through the Writeback forwarding port.
// =============================================================

module test_cpu;

    // Consecutive Decode STALL cycles that count as a deadlock.
    // A real load-use stall lasts only a few cycles.
    localparam int STALL_LIMIT = 20;

    // Cycles after reset before results are checked.
    localparam int RUN_CYCLES = 60;

    localparam logic [31:0] LOAD_VALUE = 32'd41;


    // -----------------------------------------------------
    // Clock, reset and interrupts
    // -----------------------------------------------------

    logic clk;
    logic rst;

    logic external_interrupt_in;
    logic timer_interrupt_in;


    // -----------------------------------------------------
    // Wishbone buses
    // -----------------------------------------------------

    wishbone_interface fetch_bus();
    wishbone_interface mem_bus();


    // -----------------------------------------------------
    // CPU under test
    // -----------------------------------------------------

    cpu dut (
        .clk                  (clk),
        .rst                  (rst),

        .memory_fetch_port    (fetch_bus.master),
        .memory_mem_port      (mem_bus.master),

        .external_interrupt_in(external_interrupt_in),
        .timer_interrupt_in   (timer_interrupt_in)
    );


    // -----------------------------------------------------
    // Clock generation
    // -----------------------------------------------------

    initial begin
        clk = 1'b0;

        forever begin
            #5 clk = ~clk;
        end
    end


    // -----------------------------------------------------
    // Fake instruction memory
    //
    // Wishbone address is a WORD address (PC >> 2), so the
    // reset PC 0x40000 is word 0x10000.
    // -----------------------------------------------------

    always_comb begin

        fetch_bus.ack      = 1'b0;
        fetch_bus.err      = 1'b0;
        fetch_bus.dat_miso = 32'h00000013; // nop

        if (fetch_bus.cyc && fetch_bus.stb) begin

            fetch_bus.ack = 1'b1;

            case (fetch_bus.adr)
                32'h00010000: fetch_bus.dat_miso = 32'h10002183; // lw   x3, 0x100(x0)
                32'h00010001: fetch_bus.dat_miso = 32'h00118213; // addi x4, x3, 1
                32'h00010002: fetch_bus.dat_miso = 32'h10002083; // lw   x1, 0x100(x0)
                32'h00010003: fetch_bus.dat_miso = 32'h00108093; // addi x1, x1, 1
                32'h00010004: fetch_bus.dat_miso = 32'h00008113; // addi x2, x1, 0
                default:      fetch_bus.dat_miso = 32'h00000013; // nop
            endcase

        end

    end


    // -----------------------------------------------------
    // Fake data memory
    //
    // Acknowledges every access immediately and returns
    // LOAD_VALUE for every read. Writes are ignored.
    // -----------------------------------------------------

    always_comb begin

        mem_bus.ack      = 1'b0;
        mem_bus.err      = 1'b0;
        mem_bus.dat_miso = LOAD_VALUE;

        if (mem_bus.cyc && mem_bus.stb) begin
            mem_bus.ack = 1'b1;
        end

    end


    // -----------------------------------------------------
    // Shadow register file
    //
    // Records every register write seen on the Writeback
    // forwarding port (same condition as the register file
    // write enable in decode_stage.sv).
    // -----------------------------------------------------

    logic [31:0] shadow_regs [32];

    initial begin
        for (int i = 0; i < 32; i++) begin
            shadow_regs[i] = 32'hxxxxxxxx;
        end
    end

    always @(posedge clk) begin
        if (!rst &&
            dut.WB_FORWARDING.data_valid &&
            dut.WB_FORWARDING.address != 5'd0) begin
            shadow_regs[dut.WB_FORWARDING.address] <= dut.WB_FORWARDING.data;
        end
    end


    // -----------------------------------------------------
    // Probes on the wires between stages (cpu.sv level)
    //
    // Only inter-stage wires are used, so the trace works no
    // matter whether our own or the reference Decode/Execute
    // is plugged into cpu.sv.
    //
    // decode_instruction : the instruction sitting in Decode,
    //                      decoded here only for printing
    // decode_stall       : Decode asks Fetch to STALL
    // -----------------------------------------------------

    instruction::t decode_instruction;

    instruction_decoder trace_decoder (
        .instruction_in  (dut.INSTRUCTION_FETCH_TO_DECODE),
        .instruction_out (decode_instruction)
    );

    logic decode_stall;

    assign decode_stall =
        (dut.STATUS_BACKWARDS_DECODE_TO_FETCH == pipeline_status::STALL);


    // -----------------------------------------------------
    // DEBUG: per-cycle pipeline trace
    //
    // dec      : instruction currently in Decode
    // stall    : Decode asks Fetch to STALL
    // exe/mem/wb fwd : {address, valid, data} of each stage
    // -----------------------------------------------------

    int cycle = 0;

    always @(posedge clk) begin
        if (!rst) begin
            cycle <= cycle + 1;

            $display(
                "cyc %3d | fetch pc=%h | dec %-6s rd=x%0d rs1=x%0d stall=%b | exe fwd x%0d v=%b %h | mem fwd x%0d v=%b %h | wb fwd x%0d v=%b %h",
                cycle,
                dut.PC_FETCH_TO_DECODE,
                decode_instruction.op.name(),
                decode_instruction.rd_address,
                decode_instruction.rs1_address,
                decode_stall,
                dut.EXE_FORWARDING.address, dut.EXE_FORWARDING.data_valid, dut.EXE_FORWARDING.data,
                dut.MEM_FORWARDING.address, dut.MEM_FORWARDING.data_valid, dut.MEM_FORWARDING.data,
                dut.WB_FORWARDING.address,  dut.WB_FORWARDING.data_valid,  dut.WB_FORWARDING.data
            );
        end
    end


    // -----------------------------------------------------
    // Deadlock watchdog
    //
    // Counts consecutive cycles in which Decode asks Fetch
    // to STALL.
    // -----------------------------------------------------

    int stall_cycles = 0;

    always @(posedge clk) begin
        if (rst || !decode_stall) begin
            stall_cycles <= 0;
        end
        else begin
            stall_cycles <= stall_cycles + 1;

            if (stall_cycles + 1 == STALL_LIMIT) begin
                $display("");
                $display("==============================================");
                $display("DEADLOCK: Decode stalled %0d cycles in a row", STALL_LIMIT);
                $display("  Decode waits on   : %s rd=x%0d rs1=x%0d rs2=x%0d",
                    decode_instruction.op.name(),
                    decode_instruction.rd_address,
                    decode_instruction.rs1_address,
                    decode_instruction.rs2_address);
                $display("  Execute holds     : %s rd=x%0d status=%s",
                    dut.INSTRUCTION_DECODE_TO_EXECUTE.op.name(),
                    dut.INSTRUCTION_DECODE_TO_EXECUTE.rd_address,
                    dut.STATUS_FORWARDS_DECODE_TO_EXECUTE.name());
                $display("  Execute forwards  : x%0d valid=%b",
                    dut.EXE_FORWARDING.address, dut.EXE_FORWARDING.data_valid);
                $display("  -> the BUBBLE in Execute is a copy of the stalled");
                $display("     instruction and advertises a pending write to");
                $display("     its own source register (see header comment).");
                $display("==============================================");
                $fatal(1, "CPU deadlock detected");
            end
        end
    end


    // -----------------------------------------------------
    // Reset, run, and check results
    // -----------------------------------------------------

    task automatic check_reg(
        input int          index,
        input logic [31:0] expected,
        input string       description
    );
        assert (shadow_regs[index] === expected)
            $display("PASSED: x%0d = %0d (%s)", index, expected, description);
        else
            $fatal(1, "FAILED: x%0d = %h, expected %0d (%s)",
                index, shadow_regs[index], expected, description);
    endtask

    initial begin

        rst = 1'b1;

        external_interrupt_in = 1'b0;
        timer_interrupt_in    = 1'b0;

        // Hold reset for a few clock cycles
        repeat (3) @(posedge clk);
        rst = 1'b0;

        repeat (RUN_CYCLES) @(posedge clk);

        $display("");
        check_reg(3, LOAD_VALUE,     "lw   x3          (case A load)");
        check_reg(4, LOAD_VALUE + 1, "addi x4, x3, 1   (case A, rd != rs1)");
        check_reg(1, LOAD_VALUE + 1, "addi x1, x1, 1   (case B, rd == rs1)");
        check_reg(2, LOAD_VALUE + 1, "addi x2, x1, 0   (pipeline continues)");

        $display("");
        $display("======================================");
        $display("CPU LOAD-USE TEST PASSED");
        $display("======================================");

        $finish;

    end

endmodule
