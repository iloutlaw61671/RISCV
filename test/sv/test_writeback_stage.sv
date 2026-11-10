// =============================================================
// test_writeback_stage
//
// Compares our writeback_stage (DUT) against the golden
// reference (REF), cycle by cycle. Both get the SAME inputs.
//
// The Writeback Stage has only three outputs:
//   - forwarding_out             (what is written to rd)
//   - status_backwards_out       (READY or JUMP)
//   - jump_address_backwards_out (where to jump)
//
// The CSRs are inside the stage and can't be seen directly.
// So the tests read them back with a CSR instruction: the
// read value comes out on forwarding_out.data.
//
// What is compared:
//   - forwarding address and valid bit: always
//   - forwarding data: only when it is valid
//   - backwards status: always
//   - jump address: only when the REF jumps
// =============================================================

module test_writeback_stage;

    import clk_params::*;

    logic clk;
    logic rst;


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

    logic external_interrupt_in;
    logic timer_interrupt_in;

    pipeline_status::forwards_t status_forwards_in;


    // =========================================================
    // DUT and REF outputs
    // =========================================================

    forwarding::t                dut_forwarding_out;
    pipeline_status::backwards_t dut_status_backwards_out;
    logic [31:0]                 dut_jump_address_backwards_out;

    forwarding::t                ref_forwarding_out;
    pipeline_status::backwards_t ref_status_backwards_out;
    logic [31:0]                 ref_jump_address_backwards_out;


    // =========================================================
    // DUT
    // =========================================================

    writeback_stage dut (
        .clk(clk),
        .rst(rst),

        .source_data_in(source_data_in),
        .rd_data_in(rd_data_in),
        .instruction_in(instruction_in),
        .program_counter_in(program_counter_in),
        .next_program_counter_in(next_program_counter_in),

        .external_interrupt_in(external_interrupt_in),
        .timer_interrupt_in(timer_interrupt_in),

        .forwarding_out(dut_forwarding_out),

        .status_forwards_in(status_forwards_in),
        .status_backwards_out(dut_status_backwards_out),
        .jump_address_backwards_out(dut_jump_address_backwards_out)
    );


    // =========================================================
    // Golden reference
    // =========================================================

    ref_writeback_stage golden (
        .clk(clk),
        .rst(rst),

        .source_data_in(source_data_in),
        .rd_data_in(rd_data_in),
        .instruction_in(instruction_in),
        .program_counter_in(program_counter_in),
        .next_program_counter_in(next_program_counter_in),

        .external_interrupt_in(external_interrupt_in),
        .timer_interrupt_in(timer_interrupt_in),

        .forwarding_out(ref_forwarding_out),

        .status_forwards_in(status_forwards_in),
        .status_backwards_out(ref_status_backwards_out),
        .jump_address_backwards_out(ref_jump_address_backwards_out)
    );


    // =========================================================
    // Output comparison
    //
    // Prints DUT and REF side by side. On a mismatch, all
    // wrong fields are printed and the test stops.
    // =========================================================

    int mismatches;

    task automatic compare(input string field, input logic [63:0] dut_value, input logic [63:0] ref_value);
        if (dut_value !== ref_value) begin
            $display("    MISMATCH %-12s DUT=%0h REF=%0h", field, dut_value, ref_value);
            mismatches++;
        end
    endtask

    task automatic check_outputs(input string test_name);

        mismatches = 0;

        $display("[%0t] %s", $time, test_name);
        $display("  IN : op=%-7s st=%-19s pc=%h npc=%h csr=%h src=%h rd_data=%h ext=%b tim=%b",
            instruction_in.op.name(), status_forwards_in.name(),
            program_counter_in, next_program_counter_in, instruction_in.csr,
            source_data_in, rd_data_in, external_interrupt_in, timer_interrupt_in);
        $display("  DUT: bwd=%-5s jump=%h | fwd x%0d v=%b %h",
            dut_status_backwards_out.name(), dut_jump_address_backwards_out,
            dut_forwarding_out.address, dut_forwarding_out.data_valid, dut_forwarding_out.data);
        $display("  REF: bwd=%-5s jump=%h | fwd x%0d v=%b %h",
            ref_status_backwards_out.name(), ref_jump_address_backwards_out,
            ref_forwarding_out.address, ref_forwarding_out.data_valid, ref_forwarding_out.data);

        compare("fwd.address", dut_forwarding_out.address,    ref_forwarding_out.address);
        compare("fwd.valid",   dut_forwarding_out.data_valid, ref_forwarding_out.data_valid);

        if (ref_forwarding_out.data_valid)
            compare("fwd.data", dut_forwarding_out.data, ref_forwarding_out.data);

        compare("bwd_status", dut_status_backwards_out, ref_status_backwards_out);

        if (ref_status_backwards_out == pipeline_status::JUMP)
            compare("jump_addr", dut_jump_address_backwards_out, ref_jump_address_backwards_out);

        if (mismatches != 0) begin
            $display("FAILED: %s", test_name);
            $fatal(1, "%0d mismatch(es)", mismatches);
        end

    endtask


    // =========================================================
    // Run one cycle
    //
    // The inputs must already be set. Check the outputs in the
    // middle of the cycle, then let the clock edge happen
    // (this is when the CSRs change).
    // =========================================================

    task automatic step(input string test_name);
        @(negedge clk);
        check_outputs(test_name);
        @(posedge clk);
        #1;
    endtask


    // =========================================================
    // Input helpers
    // =========================================================

    // Present one instruction. The PC moves on by 4 each time.
    task automatic set_instruction(
        input op::t        operation,
        input logic [4:0]  rd,
        input logic [4:0]  rs1,
        input logic [11:0] csr_address,
        input logic [31:0] immediate,
        input logic [31:0] rd_data,       // result from Execute/Memory
        input logic [31:0] source_data    // rs1 value or immediate (CSR)
    );
        instruction_in             = instruction::NOP;
        instruction_in.op          = operation;
        instruction_in.rd_address  = rd;
        instruction_in.rs1_address = rs1;
        instruction_in.csr         = csr::t'(csr_address);
        instruction_in.immediate   = immediate;

        rd_data_in     = rd_data;
        source_data_in = source_data;

        program_counter_in      = program_counter_in + 4;
        next_program_counter_in = program_counter_in + 4;

        status_forwards_in = pipeline_status::VALID;
    endtask

    // A simple instruction that does nothing special: ADDI x0
    task automatic set_nop();
        set_instruction(op::ADDI, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
    endtask

    // CSRRW x0, csr, x5   ->  csr = value
    task automatic csr_write(input logic [11:0] csr_address, input logic [31:0] value);
        set_instruction(op::CSRRW, 5'd0, 5'd5, csr_address, 32'h0, 32'h0, value);
        step($sformatf("csr_write %h = %h", csr_address, value));
    endtask

    // CSRRS x10, csr, x0  ->  x10 = csr  (just read)
    task automatic csr_read(input logic [11:0] csr_address);
        set_instruction(op::CSRRS, 5'd10, 5'd0, csr_address, 32'h0, 32'h0, 32'h0);
        step($sformatf("csr_read %h", csr_address));
    endtask

    // Read back the three trap CSRs: MCAUSE, MEPC, MSTATUS
    task automatic check_trap_csrs();
        csr_read(csr::MCAUSE);
        csr_read(csr::MEPC);
        csr_read(csr::MSTATUS);
    endtask


    // =========================================================
    // Waveform
    // =========================================================

    initial begin
        $dumpfile("test_writeback_stage.fst");
        $dumpvars(0, test_writeback_stage);
    end


    // =========================================================
    // Tests
    // =========================================================

    localparam logic [31:0] HANDLER = 32'h0004_0800;   // trap handler address

    // MSTATUS bits
    localparam logic [31:0] MSTATUS_MIE  = 32'h0000_0008;   // bit 3
    localparam logic [31:0] MSTATUS_MPIE = 32'h0000_0080;   // bit 7

    // MIE bits
    localparam logic [31:0] MIE_MTIE = 32'h0000_0080;       // bit 7
    localparam logic [31:0] MIE_MEIE = 32'h0000_0800;       // bit 11

    // All CSRs the stage implements, plus a few that must read 0
    logic [11:0] all_csrs [] = '{
        csr::MSTATUS, csr::MIE, csr::MIP, csr::MTVEC, csr::MEPC,
        csr::MCAUSE, csr::MSCRATCH, csr::MCYCLE, csr::MCYCLEH,
        csr::MINSTRET, csr::MINSTRETH,
        csr::MISA, csr::MHARTID, csr::MTVAL
    };

    // All error states an instruction can arrive with
    pipeline_status::forwards_t exceptions [] = '{
        pipeline_status::FETCH_MISALIGNED,
        pipeline_status::FETCH_FAULT,
        pipeline_status::ILLEGAL_INSTRUCTION,
        pipeline_status::LOAD_MISALIGNED,
        pipeline_status::LOAD_FAULT,
        pipeline_status::STORE_MISALIGNED,
        pipeline_status::STORE_FAULT,
        pipeline_status::ECALL,
        pipeline_status::EBREAK
    };

    op::t csr_ops [] = '{
        op::CSRRW, op::CSRRS, op::CSRRC,
        op::CSRRWI, op::CSRRSI, op::CSRRCI
    };

    // Used by the random test
    op::t        random_op;
    logic [4:0]  random_rs1;
    logic [31:0] random_src;

    initial begin

        // -----------------------------------------------------
        // Initial values
        // -----------------------------------------------------

        rst = 1'b1;

        instruction_in          = instruction::NOP;
        rd_data_in              = 32'b0;
        source_data_in          = 32'b0;
        program_counter_in      = 32'h0004_0000;
        next_program_counter_in = 32'h0004_0004;
        status_forwards_in      = pipeline_status::BUBBLE;
        external_interrupt_in   = 1'b0;
        timer_interrupt_in      = 1'b0;


        // =====================================================
        // TEST 0: RESET
        //
        // After reset all CSRs must read their reset value.
        // =====================================================

        repeat (2) @(posedge clk);
        #1;
        check_outputs("Reset");
        rst = 1'b0;

        for (int i = 0; i < all_csrs.size(); i++)
            csr_read(all_csrs[i]);


        // =====================================================
        // TEST 1: normal instruction writes rd
        //
        // In:  op = ADD, rd = x5, status = VALID
        //      rd_data_in = 0x1234 (the sum Execute computed)
        //
        // Out: forwarding = x5, data 0x1234, valid 1
        //      -> register file writes 0x1234 into x5
        //      no jump
        // =====================================================

        set_instruction(op::ADD, 5'd5, 5'd1, 12'h0, 32'h0, 32'h0000_1234, 32'h0);
        step("ADD x5 = 0x1234");


        // =====================================================
        // TEST 2: BUBBLE must not write rd
        //
        // In:  op = ADD, rd = x6, rd_data_in = 0x5678,
        //      status = BUBBLE
        //      (leftover fields of an instruction that was
        //       thrown away, e.g. after a jump)
        //
        // Out: forwarding = x0, valid 0
        //      -> nothing is written, x6 keeps its old value
        // =====================================================

        set_instruction(op::ADD, 5'd6, 5'd1, 12'h0, 32'h0, 32'h0000_5678, 32'h0);
        status_forwards_in = pipeline_status::BUBBLE;
        step("BUBBLE (ADD x6)");


        // =====================================================
        // TEST 3: FENCE.I
        //
        //     fence.i
        //
        // Must jump to the next instruction (next_pc), so the
        // pipeline is flushed and everything after it is
        // fetched again.
        // =====================================================

        set_instruction(op::FENCE_I, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
        step("FENCE.I jumps to next_pc");

        // Same, but with a next_pc that is NOT pc + 4
        // (makes sure next_pc is really used)
        set_instruction(op::FENCE_I, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
        next_program_counter_in = 32'h0004_0400;
        step("FENCE.I with unusual next_pc");

        // A FENCE.I that is only a BUBBLE must NOT jump
        set_instruction(op::FENCE_I, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
        status_forwards_in = pipeline_status::BUBBLE;
        step("FENCE.I as BUBBLE: no jump");

        // Plain FENCE is a NOP: no jump
        set_instruction(op::FENCE, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
        step("FENCE is a NOP");


        // =====================================================
        // TEST 4: write and read back every CSR
        //
        //     csrrw x0, csr, x5      x5 = 0xFFFFFFFF
        //     csrrs x10, csr, x0     read back
        //     csrrw x0, csr, x5      x5 = 0
        //     csrrs x10, csr, x0     read back
        //
        // Shows which bits really exist in each CSR. Read-only
        // CSRs (MIP, MISA, ...) must stay unchanged.
        // =====================================================

        for (int i = 0; i < all_csrs.size(); i++) begin
            csr_write(all_csrs[i], 32'hFFFF_FFFF);
            csr_read(all_csrs[i]);
            csr_write(all_csrs[i], 32'h0000_0000);
            csr_read(all_csrs[i]);
        end


        // =====================================================
        // TEST 5: CSRRW returns the OLD value
        //
        //     csrrw x0,  mscratch, x5   mscratch = 0x11111111
        //     csrrw x11, mscratch, x5   x11 = 0x11111111,
        //                               mscratch = 0x22222222
        //     csrrs x10, mscratch, x0   read: 0x22222222
        // =====================================================

        csr_write(csr::MSCRATCH, 32'h1111_1111);

        set_instruction(op::CSRRW, 5'd11, 5'd5, csr::MSCRATCH, 32'h0, 32'h0, 32'h2222_2222);
        step("CSRRW x11 = old mscratch");

        csr_read(csr::MSCRATCH);


        // =====================================================
        // TEST 6: switch bits ON and OFF in a CSR
        //
        // CSRRS ("set")   = switch ON  the bits that are 1 in rs1
        // CSRRC ("clear") = switch OFF the bits that are 1 in rs1
        // CSRRSI / CSRRCI = the same, with a small number (0..31)
        //                   instead of a register
        // All other bits of the CSR stay as they are.
        //
        // mscratch is used because it keeps all 32 bits.
        // Hex reminder: F = 1111 (4 bits on), 0 = 0000 (all off),
        //               3 = 0011, 2 = 0010
        //
        //   Start:  mscratch = 0x0000FF00
        //
        //   1. csrrs  with 0x000000F0 -> 0x0000FFF0
        //      the "0" next to FF is switched on, becomes F
        //
        //   2. csrrc  with 0x00000F00 -> 0x0000F0F0
        //      the second F is switched off, becomes 0
        //
        //   3. csrrsi with 3 (= 0011) -> 0x0000F0F3
        //      the last digit 0 gets bits 0 and 1 on, becomes 3
        //
        //   4. csrrci with 1 (= 0001) -> 0x0000F0F2
        //      bit 0 is switched off again, 3 becomes 2
        //
        // After every step mscratch is read back to check it.
        // =====================================================

        csr_write(csr::MSCRATCH, 32'h0000_FF00);

        set_instruction(op::CSRRS, 5'd11, 5'd5, csr::MSCRATCH, 32'h0, 32'h0, 32'h0000_00F0);
        step("CSRRS set bits 0xF0");
        csr_read(csr::MSCRATCH);

        set_instruction(op::CSRRC, 5'd11, 5'd5, csr::MSCRATCH, 32'h0, 32'h0, 32'h0000_0F00);
        step("CSRRC clear bits 0xF00");
        csr_read(csr::MSCRATCH);

        set_instruction(op::CSRRSI, 5'd11, 5'd3, csr::MSCRATCH, 32'd3, 32'h0, 32'd3);
        step("CSRRSI set bits 3");
        csr_read(csr::MSCRATCH);

        set_instruction(op::CSRRCI, 5'd11, 5'd1, csr::MSCRATCH, 32'd1, 32'h0, 32'd1);
        step("CSRRCI clear bit 1");
        csr_read(csr::MSCRATCH);


        // =====================================================
        // TEST 7: CSRRS / CSRRC with x0 or 0 only READ
        //
        //     csrrs  x11, mscratch, x0   no write
        //     csrrc  x11, mscratch, x0   no write
        //     csrrsi x11, mscratch, 0    no write
        //     csrrci x11, mscratch, 0    no write
        //
        // source_data is set to junk on purpose: it must be
        // ignored because rs1 is x0 / the immediate is 0.
        // =====================================================

        csr_write(csr::MSCRATCH, 32'hABCD_0123);

        set_instruction(op::CSRRS, 5'd11, 5'd0, csr::MSCRATCH, 32'h0, 32'h0, 32'hFFFF_FFFF);
        step("CSRRS with x0: only read");
        set_instruction(op::CSRRC, 5'd11, 5'd0, csr::MSCRATCH, 32'h0, 32'h0, 32'hFFFF_FFFF);
        step("CSRRC with x0: only read");
        set_instruction(op::CSRRSI, 5'd11, 5'd0, csr::MSCRATCH, 32'h0, 32'h0, 32'h0);
        step("CSRRSI with 0: only read");
        set_instruction(op::CSRRCI, 5'd11, 5'd0, csr::MSCRATCH, 32'h0, 32'h0, 32'h0);
        step("CSRRCI with 0: only read");

        csr_read(csr::MSCRATCH);


        // =====================================================
        // TEST 8: a CSR instruction that is not VALID
        //
        // A BUBBLE or an exception carrying "csrrw mscratch"
        // must not change mscratch.
        // =====================================================

        csr_write(csr::MSCRATCH, 32'h5555_5555);

        set_instruction(op::CSRRW, 5'd11, 5'd5, csr::MSCRATCH, 32'h0, 32'h0, 32'h9999_9999);
        status_forwards_in = pipeline_status::BUBBLE;
        step("CSRRW as BUBBLE: no write");
        csr_read(csr::MSCRATCH);


        // =====================================================
        // TEST 9: counters
        //
        // mcycle counts every clock, minstret counts every
        // VALID instruction. A few bubbles in between make the
        // two counters differ.
        // =====================================================

        csr_read(csr::MCYCLE);
        csr_read(csr::MINSTRET);

        repeat (3) begin
            set_nop();
            status_forwards_in = pipeline_status::BUBBLE;
            step("BUBBLE (counter test)");
        end

        csr_read(csr::MCYCLE);
        csr_read(csr::MINSTRET);
        csr_read(csr::MCYCLEH);
        csr_read(csr::MINSTRETH);


        // =====================================================
        // TEST 10: every exception traps
        //
        //     mtvec = HANDLER
        //     <instruction with an error state>
        //
        // Must jump to MTVEC. Then read back:
        //   MCAUSE  = the exception number
        //   MEPC    = PC of the failing instruction
        //   MSTATUS = MIE off, MPIE = old MIE
        //
        // Done once with interrupts on (MIE = 1), so MPIE must
        // become 1 and MIE 0.
        // =====================================================

        csr_write(csr::MTVEC, HANDLER);

        for (int i = 0; i < exceptions.size(); i++) begin
            csr_write(csr::MSTATUS, MSTATUS_MIE);

            set_instruction(op::ADD, 5'd7, 5'd1, 12'h0, 32'h0, 32'h0, 32'h0);
            status_forwards_in = exceptions[i];
            step($sformatf("Exception %s traps", exceptions[i].name()));

            check_trap_csrs();
        end


        // =====================================================
        // TEST 11: MRET
        //
        //     mepc    = 0x00040444
        //     mstatus = MPIE on, MIE off   (as inside a handler)
        //     mret
        //
        // Must jump to MEPC. After it: MIE = 1 (restored from
        // MPIE), MPIE = 1.
        // =====================================================

        csr_write(csr::MEPC,    32'h0004_0444);
        csr_write(csr::MSTATUS, MSTATUS_MPIE);

        set_instruction(op::MRET, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
        step("MRET jumps to MEPC");
        csr_read(csr::MSTATUS);

        // Same with MPIE off: after MRET, MIE must be 0
        csr_write(csr::MSTATUS, 32'h0);

        set_instruction(op::MRET, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
        step("MRET with MPIE = 0");
        csr_read(csr::MSTATUS);

        // An MRET that is only a BUBBLE must NOT jump
        set_instruction(op::MRET, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
        status_forwards_in = pipeline_status::BUBBLE;
        step("MRET as BUBBLE: no jump");


        // =====================================================
        // TEST 12: MIP shows the interrupt pins
        //
        // MIP copies the pins at every clock edge, so a pin
        // change shows up in MIP one cycle later.
        // Software can't write MIP.
        // =====================================================

        csr_write(csr::MSTATUS, 32'h0);    // interrupts off, so no trap

        timer_interrupt_in = 1'b1;
        csr_read(csr::MIP);
        external_interrupt_in = 1'b1;
        csr_read(csr::MIP);
        timer_interrupt_in = 1'b0;
        csr_read(csr::MIP);
        external_interrupt_in = 1'b0;
        csr_read(csr::MIP);


        // =====================================================
        // TEST 13: interrupt is blocked unless ALL three are on
        //
        //   pending (pin)  AND  enabled (MIE reg)  AND
        //   global switch (mstatus.MIE)
        //
        // Try every combination where one of them is off:
        // no trap. Then all on: trap.
        // =====================================================

        external_interrupt_in = 1'b1;

        // Enabled, but global switch off
        csr_write(csr::MIE,     MIE_MEIE);
        csr_write(csr::MSTATUS, 32'h0);
        set_nop();
        step("External pending, MIE off: no trap");

        // Global switch on, but not enabled
        csr_write(csr::MIE,     32'h0);
        csr_write(csr::MSTATUS, MSTATUS_MIE);
        set_nop();
        step("External pending, MEIE off: no trap");

        // All on: this instruction traps
        csr_write(csr::MIE, MIE_MEIE);          // turning MEIE on traps right here
        check_trap_csrs();

        external_interrupt_in = 1'b0;


        // =====================================================
        // TEST 14: external interrupt traps
        //
        //     interrupts on, MEIE on, pin goes high
        //     add x8, ...
        //
        // Must jump to MTVEC:
        //   MCAUSE = 0x8000000B (external interrupt)
        //   MEPC   = next_pc (the ADD finished)
        //   rd of the ADD is still written
        // =====================================================

        csr_write(csr::MIE,     MIE_MEIE);
        csr_write(csr::MSTATUS, MSTATUS_MIE);

        external_interrupt_in = 1'b1;
        set_instruction(op::ADD, 5'd8, 5'd1, 12'h0, 32'h0, 32'h0000_0808, 32'h0);
        step("External interrupt traps on ADD");
        external_interrupt_in = 1'b0;

        check_trap_csrs();


        // =====================================================
        // TEST 15: timer interrupt traps
        //
        // Same as above with the timer:
        //   MCAUSE = 0x80000007 (timer interrupt)
        // =====================================================

        csr_write(csr::MIE,     MIE_MTIE);
        csr_write(csr::MSTATUS, MSTATUS_MIE);

        timer_interrupt_in = 1'b1;
        set_instruction(op::ADD, 5'd8, 5'd1, 12'h0, 32'h0, 32'h0000_0707, 32'h0);
        step("Timer interrupt traps on ADD");
        timer_interrupt_in = 1'b0;

        check_trap_csrs();


        // =====================================================
        // TEST 16: both interrupts at once
        //
        // External wins over timer (RISC-V priority order).
        // =====================================================

        csr_write(csr::MIE,     MIE_MEIE | MIE_MTIE);
        csr_write(csr::MSTATUS, MSTATUS_MIE);

        external_interrupt_in = 1'b1;
        timer_interrupt_in    = 1'b1;
        set_nop();
        step("Both interrupts: external wins");
        external_interrupt_in = 1'b0;
        timer_interrupt_in    = 1'b0;

        check_trap_csrs();


        // =====================================================
        // TEST 17: exception and interrupt at once
        //
        // The exception wins. MEPC = PC of the failing
        // instruction, not next_pc.
        // =====================================================

        csr_write(csr::MIE,     MIE_MEIE);
        csr_write(csr::MSTATUS, MSTATUS_MIE);

        external_interrupt_in = 1'b1;
        set_nop();
        status_forwards_in = pipeline_status::ILLEGAL_INSTRUCTION;
        step("Exception + interrupt: exception wins");
        external_interrupt_in = 1'b0;

        check_trap_csrs();


        // =====================================================
        // TEST 18: interrupt pending, but only a BUBBLE
        //
        // An interrupt can only trap when an instruction
        // completes. A BUBBLE must not trap.
        // =====================================================

        csr_write(csr::MIE,     MIE_MEIE);
        csr_write(csr::MSTATUS, MSTATUS_MIE);

        external_interrupt_in = 1'b1;
        set_nop();
        status_forwards_in = pipeline_status::BUBBLE;
        step("Interrupt pending on BUBBLE: no trap");

        // Now a real instruction arrives: trap
        set_nop();
        step("Interrupt pending on next instruction: trap");
        external_interrupt_in = 1'b0;

        check_trap_csrs();


        // =====================================================
        // TEST 19: interrupt right on the MRET
        //
        //     (inside a handler: MIE off, MPIE on)
        //     mepc = 0x00040444
        //     interrupt pin is high
        //     mret
        //
        // MRET turns MIE back on, so the interrupt traps in the
        // SAME cycle. Must jump to MTVEC (not MEPC), and the
        // new MEPC must stay 0x00040444 (where MRET was going).
        // =====================================================

        csr_write(csr::MIE,     MIE_MEIE);
        csr_write(csr::MEPC,    32'h0004_0444);
        csr_write(csr::MSTATUS, MSTATUS_MPIE);

        external_interrupt_in = 1'b1;
        set_instruction(op::MRET, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
        step("Interrupt on MRET: traps in same cycle");
        external_interrupt_in = 1'b0;

        check_trap_csrs();


        // =====================================================
        // TEST 20: interrupt on a CSR write that enables it
        //
        //     interrupt pin high, MEIE on, MIE off
        //     csrrs x0, mstatus, x5    x5 = MIE bit
        //
        // The new value must be used: traps in the same cycle.
        // =====================================================

        csr_write(csr::MIE,     MIE_MEIE);
        csr_write(csr::MSTATUS, 32'h0);

        external_interrupt_in = 1'b1;
        set_instruction(op::CSRRS, 5'd0, 5'd5, csr::MSTATUS, 32'h0, 32'h0, MSTATUS_MIE);
        step("CSRRS turns MIE on: traps in same cycle");
        external_interrupt_in = 1'b0;

        check_trap_csrs();


        // =====================================================
        // TEST 21: CSR write to MTVEC, then trap
        //
        // A new MTVEC must be used by the next trap.
        // =====================================================

        csr_write(csr::MTVEC, 32'h0004_0C00);

        set_nop();
        status_forwards_in = pipeline_status::ECALL;
        step("ECALL uses new MTVEC");

        csr_write(csr::MTVEC, HANDLER);


        // =====================================================
        // TEST 22: random instructions
        //
        // Random CSR instructions, ADD, MRET and FENCE.I with
        // random CSRs, values, status (VALID / BUBBLE /
        // exception) and interrupt pins. Every few steps a CSR
        // is read back, so wrong internal state shows up.
        // =====================================================

        for (int i = 0; i < 500; i++) begin

            case ($urandom_range(9))
                0, 1, 2, 3: begin
                    // rs1 is often x0, to hit the "only read" rule.
                    // For the I versions, rs1 field = the immediate.
                    random_op  = csr_ops[$urandom_range(csr_ops.size() - 1)];
                    random_rs1 = 5'($urandom_range(3));
                    random_src = (random_op inside {op::CSRRWI, op::CSRRSI, op::CSRRCI})
                                 ? 32'(random_rs1) : $urandom();
                    set_instruction(random_op, 5'($urandom_range(31)), random_rs1,
                                    all_csrs[$urandom_range(all_csrs.size() - 1)],
                                    32'(random_rs1), 32'h0, random_src);
                end
                4:       set_instruction(op::MRET,    5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
                5:       set_instruction(op::FENCE_I, 5'd0, 5'd0, 12'h0, 32'h0, 32'h0, 32'h0);
                default: set_instruction(op::ADD, 5'($urandom_range(31)), 5'd1, 12'h0, 32'h0,
                                         $urandom(), 32'h0);
            endcase

            case ($urandom_range(19))
                0, 1:    status_forwards_in = pipeline_status::BUBBLE;
                2:       status_forwards_in = exceptions[$urandom_range(exceptions.size() - 1)];
                default: status_forwards_in = pipeline_status::VALID;
            endcase

            external_interrupt_in = ($urandom_range(7) == 0);
            timer_interrupt_in    = ($urandom_range(7) == 0);

            step($sformatf("Random %0d", i));

            if ($urandom_range(3) == 0) begin
                external_interrupt_in = 1'b0;
                timer_interrupt_in    = 1'b0;
                csr_read(all_csrs[$urandom_range(all_csrs.size() - 1)]);
            end
        end

        external_interrupt_in = 1'b0;
        timer_interrupt_in    = 1'b0;

        for (int i = 0; i < all_csrs.size(); i++)
            csr_read(all_csrs[i]);


        $display("");
        $display("======================================");
        $display("ALL WRITEBACK STAGE COMPARISONS PASSED");
        $display("======================================");

        $finish();

    end

endmodule
