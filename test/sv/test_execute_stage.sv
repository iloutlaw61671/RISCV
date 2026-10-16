module test_execute_stage;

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

    logic [31:0] rs1_data_in;
    logic [31:0] rs2_data_in;

    instruction::t instruction_in;

    logic [31:0] program_counter_in;

    pipeline_status::forwards_t status_forwards_in;
    pipeline_status::backwards_t status_backwards_in;

    logic [31:0] jump_address_backwards_in;


    // =========================================================
    // DUT outputs
    // =========================================================

    logic [31:0] dut_source_data_reg_out;
    logic [31:0] dut_rd_data_reg_out;
    instruction::t dut_instruction_reg_out;
    logic [31:0] dut_program_counter_reg_out;
    logic [31:0] dut_next_program_counter_reg_out;
    forwarding::t dut_forwarding_out;
    pipeline_status::forwards_t dut_status_forwards_out;
    pipeline_status::backwards_t dut_status_backwards_out;
    logic [31:0] dut_jump_address_backwards_out;


    // =========================================================
    // Golden outputs
    // =========================================================

    logic [31:0] ref_source_data_reg_out;
    logic [31:0] ref_rd_data_reg_out;
    instruction::t ref_instruction_reg_out;
    logic [31:0] ref_program_counter_reg_out;
    logic [31:0] ref_next_program_counter_reg_out;
    forwarding::t ref_forwarding_out;
    pipeline_status::forwards_t ref_status_forwards_out;
    pipeline_status::backwards_t ref_status_backwards_out;
    logic [31:0] ref_jump_address_backwards_out;


    // =========================================================
    // DUT
    // =========================================================

    execute_stage dut (
        .clk(clk),
        .rst(rst),

        .rs1_data_in(rs1_data_in),
        .rs2_data_in(rs2_data_in),
        .instruction_in(instruction_in),
        .program_counter_in(program_counter_in),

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


    // =========================================================
    // Golden reference
    // =========================================================

    ref_execute_stage golden (
        .clk(clk),
        .rst(rst),

        .rs1_data_in(rs1_data_in),
        .rs2_data_in(rs2_data_in),
        .instruction_in(instruction_in),
        .program_counter_in(program_counter_in),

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


    // =========================================================
    // Reset helper
    // =========================================================

    task automatic perform_rst();

        @(negedge clk);
        #1;

        rst = 1'b1;

        rs1_data_in = 32'b0;
        rs2_data_in = 32'b0;

        instruction_in.op          = op::ADDI;
        instruction_in.rd_address  = 5'd0;
        instruction_in.rs1_address = 5'd0;
        instruction_in.rs2_address = 5'd0;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd0;

        program_counter_in = 32'h0004_0000;

        status_forwards_in = pipeline_status::BUBBLE;
        status_backwards_in = pipeline_status::READY;

        jump_address_backwards_in = 32'b0;


        @(posedge clk);
        #1;

        @(posedge clk);
        #1;

       

    endtask


    // =========================================================
    // Output comparison
    // =========================================================

    task automatic check_outputs(
        input string test_name
    );

        #1;

        // DEBUG: dump all DUT and REF outputs side by side
        $display("[%0t] %s", $time, test_name);
        $display("  DUT: fwd_status=%0d bwd_status=%0d jump_addr=%h next_pc=%h fwd.valid=%b",
            dut_status_forwards_out, dut_status_backwards_out,
            dut_jump_address_backwards_out, dut_next_program_counter_reg_out,
            dut_forwarding_out.data_valid);
        $display("  REF: fwd_status=%0d bwd_status=%0d jump_addr=%h next_pc=%h fwd.valid=%b",
            ref_status_forwards_out, ref_status_backwards_out,
            ref_jump_address_backwards_out, ref_next_program_counter_reg_out,
            ref_forwarding_out.data_valid);
        $display("  DUT: src=%h rd=%h pc=%h op=%0d rd_addr=%0d imm=%h fwd.data=%h fwd.addr=%0d",
            dut_source_data_reg_out, dut_rd_data_reg_out, dut_program_counter_reg_out,
            dut_instruction_reg_out.op, dut_instruction_reg_out.rd_address,
            dut_instruction_reg_out.immediate, dut_forwarding_out.data,
            dut_forwarding_out.address);
        $display("  REF: src=%h rd=%h pc=%h op=%0d rd_addr=%0d imm=%h fwd.data=%h fwd.addr=%0d",
            ref_source_data_reg_out, ref_rd_data_reg_out, ref_program_counter_reg_out,
            ref_instruction_reg_out.op, ref_instruction_reg_out.rd_address,
            ref_instruction_reg_out.immediate, ref_forwarding_out.data,
            ref_forwarding_out.address);

        assert (
            dut_source_data_reg_out === ref_source_data_reg_out
        )
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "source_data mismatch: DUT=%h REF=%h",
                dut_source_data_reg_out,
                ref_source_data_reg_out
            );
        end


        assert (
            dut_rd_data_reg_out === ref_rd_data_reg_out
        )
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "rd_data mismatch: DUT=%h REF=%h",
                dut_rd_data_reg_out,
                ref_rd_data_reg_out
            );
        end


        assert (
            dut_instruction_reg_out === ref_instruction_reg_out
        )
        else begin
            $display("FAILED: %s", test_name);

            $display(
                "DUT: op=%0d rd=%0d rs1=%0d rs2=%0d csr=%h imm=%h",
                dut_instruction_reg_out.op,
                dut_instruction_reg_out.rd_address,
                dut_instruction_reg_out.rs1_address,
                dut_instruction_reg_out.rs2_address,
                dut_instruction_reg_out.csr,
                dut_instruction_reg_out.immediate
            );

            $display(
                "REF: op=%0d rd=%0d rs1=%0d rs2=%0d csr=%h imm=%h",
                ref_instruction_reg_out.op,
                ref_instruction_reg_out.rd_address,
                ref_instruction_reg_out.rs1_address,
                ref_instruction_reg_out.rs2_address,
                ref_instruction_reg_out.csr,
                ref_instruction_reg_out.immediate
            );

            $fatal(1, "instruction mismatch");
        end


        assert (
            dut_program_counter_reg_out === ref_program_counter_reg_out
        )
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "PC mismatch: DUT=%h REF=%h",
                dut_program_counter_reg_out,
                ref_program_counter_reg_out
            );
        end


        assert (
            dut_next_program_counter_reg_out ===
            ref_next_program_counter_reg_out
        )
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "next PC mismatch: DUT=%h REF=%h",
                dut_next_program_counter_reg_out,
                ref_next_program_counter_reg_out
            );
        end


        assert (
            dut_forwarding_out === ref_forwarding_out
        )
        else begin
            $display("FAILED: %s", test_name);

            $display(
                "DUT forwarding: valid=%b data=%h address=%0d",
                dut_forwarding_out.data_valid,
                dut_forwarding_out.data,
                dut_forwarding_out.address
            );

            $display(
                "REF forwarding: valid=%b data=%h address=%0d",
                ref_forwarding_out.data_valid,
                ref_forwarding_out.data,
                ref_forwarding_out.address
            );

            $fatal(1, "forwarding mismatch");
        end


        assert (
            dut_status_forwards_out === ref_status_forwards_out
        )
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "forwards status mismatch: DUT=%0d REF=%0d",
                dut_status_forwards_out,
                ref_status_forwards_out
            );
        end


        assert (
            dut_status_backwards_out === ref_status_backwards_out
        )
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "backwards status mismatch: DUT=%0d REF=%0d",
                dut_status_backwards_out,
                ref_status_backwards_out
            );
        end


        assert (
            dut_jump_address_backwards_out ===
            ref_jump_address_backwards_out
        )
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "jump address mismatch: DUT=%h REF=%h",
                dut_jump_address_backwards_out,
                ref_jump_address_backwards_out
            );
        end


        $display("PASSED: %s", test_name);

    endtask


    // =========================================================
    // Main test sequence
    // =========================================================

    initial begin

        $dumpfile("test_execute_stage.fst");
        $dumpvars;


        // -----------------------------------------------------
        // Initial values
        // -----------------------------------------------------

        rst = 1'b0;

        rs1_data_in = 32'b0;
        rs2_data_in = 32'b0;

        instruction_in.op          = op::ADDI;
        instruction_in.rd_address  = 5'd0;
        instruction_in.rs1_address = 5'd0;
        instruction_in.rs2_address = 5'd0;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd0;

        program_counter_in = 32'h0004_0000;

        status_forwards_in = pipeline_status::BUBBLE;
        status_backwards_in = pipeline_status::READY;

        jump_address_backwards_in = 32'b0;


        // =====================================================
        // TEST 0: RESET
        // =====================================================

        perform_rst();

        check_outputs(
            "Reset"
        );
         rst = 1'b0;


        // =====================================================
        // TEST 1: ADD
        //
        // Instruction:
        //
        //     ADD x3, x1, x2
        //
        // Decoded instruction presented to Execute:
        //
        //     op          = ADD
        //     rd_address  = 3
        //     rs1_address = 1
        //     rs2_address = 2
        //     immediate   = 0
        //
        // Operand values already obtained by Decode:
        //
        //     rs1_data_in = 10
        //     rs2_data_in = 20
        //
        // Execute should calculate:
        //
        //     10 + 20 = 30
        //
        // Forwarding should immediately advertise:
        //
        //     address    = x3
        //     data       = 30
        //     data_valid = 1
        //
        // At the next rising edge, the result is stored in
        // Execute's registered outputs.
        // =====================================================

        instruction_in.op          = op::ADD;
        instruction_in.rd_address  = 5'd3;
        instruction_in.rs1_address = 5'd1;
        instruction_in.rs2_address = 5'd2;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd0;

        rs1_data_in = 32'd10;
        rs2_data_in = 32'd20;

        program_counter_in = 32'h0004_0000;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;

        jump_address_backwards_in = 32'b0;


        // Forwarding and backwards control are combinational,
        // so compare them before a clock edge.

        #1;

        check_outputs(
            "ADD before clock"
        );


        // Execute captures ADD and the result here.

        @(posedge clk);

        check_outputs(
            "ADD after clock"
        );


        // =====================================================
        // TEST 2: ADDI
        //
        // Instruction:
        //
        //     ADDI x4, x3, 7
        //
        // Decoded instruction:
        //
        //     op          = ADDI
        //     rd_address  = 4
        //     rs1_address = 3
        //     rs2_address = 0
        //     immediate   = 7
        //
        // Operand:
        //
        //     rs1_data_in = 30
        //
        // Execute:
        //
        //     30 + 7 = 37
        //
        // Forward result:
        //
        //     destination = x4
        //     data = 37
        //     valid = 1
        // =====================================================

        instruction_in.op          = op::ADDI;
        instruction_in.rd_address  = 5'd4;
        instruction_in.rs1_address = 5'd3;
        instruction_in.rs2_address = 5'd0;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd7;

        rs1_data_in = 32'd30;
        rs2_data_in = 32'd0;

        program_counter_in = 32'h0004_0004;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        #1;

        check_outputs(
            "ADDI before clock"
        );


        @(posedge clk);

        check_outputs(
            "ADDI after clock"
        );


        // =====================================================
        // TEST 3: LW
        //
        // Instruction:
        //
        //     LW x5, 8(x1)
        //
        // Decoded instruction:
        //
        //     op          = LW
        //     rd_address  = 5
        //     rs1_address = 1
        //     immediate   = 8
        //
        // Operand:
        //
        //     x1 value = 0x1000
        //
        // Execute calculates:
        //
        //     memory address
        //         = rs1_data_in + immediate
        //         = 0x1000 + 8
        //         = 0x1008
        //
        // rd_data carries 0x1008.
        //
        // But this is NOT the final value of x5.
        //
        // Memory has not loaded the data yet.
        //
        // Therefore:
        //
        //     forwarding.address = 5
        //     forwarding.data_valid = 0
        // =====================================================

        instruction_in.op          = op::LW;
        instruction_in.rd_address  = 5'd5;
        instruction_in.rs1_address = 5'd1;
        instruction_in.rs2_address = 5'd0;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd8;

        rs1_data_in = 32'h0000_1000;
        rs2_data_in = 32'b0;

        program_counter_in = 32'h0004_0008;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        #1;

        check_outputs(
            "LW before clock"
        );


        @(posedge clk);

        check_outputs(
            "LW after clock"
        );


        // =====================================================
        // TEST 4: SW
        //
        // Instruction:
        //
        //     SW x2, 12(x1)
        //
        // Decoded instruction:
        //
        //     op          = SW
        //     rs1_address = 1
        //     rs2_address = 2
        //     immediate   = 12
        //
        // Operand values:
        //
        //     x1 = 0x2000
        //     x2 = 0x12345678
        //
        // Execute calculates:
        //
        //     memory address
        //         = 0x2000 + 12
        //         = 0x200C
        //
        // Therefore:
        //
        //     rd_data = 0x200C
        //
        // And the value Memory should store is:
        //
        //     source_data = 0x12345678
        // =====================================================

        instruction_in.op          = op::SW;
        instruction_in.rd_address  = 5'd0;
        instruction_in.rs1_address = 5'd1;
        instruction_in.rs2_address = 5'd2;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd12;

        rs1_data_in = 32'h0000_2000;
        rs2_data_in = 32'h1234_5678;

        program_counter_in = 32'h0004_000C;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        @(posedge clk);

        check_outputs(
            "SW"
        );


        // =====================================================
        // TEST 5: SRL
        //
        // Instruction:
        //
        //     SRL x6, x1, x2
        //
        // Input values:
        //
        //     x1 = 0x80000000
        //     x2 = 4
        //
        // The lower five bits of rs2 specify the shift amount:
        //
        //     rs2_data_in[4:0] = 4
        //
        // Execute performs:
        //
        //     0x80000000 >> 4
        //
        // Result:
        //
        //     0x08000000
        // =====================================================

        instruction_in.op          = op::SRL;
        instruction_in.rd_address  = 5'd6;
        instruction_in.rs1_address = 5'd1;
        instruction_in.rs2_address = 5'd2;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd0;

        rs1_data_in = 32'h8000_0000;
        rs2_data_in = 32'd4;

        program_counter_in = 32'h0004_0010;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        @(posedge clk);

        check_outputs(
            "SRL"
        );


        // =====================================================
        // TEST 6: BEQ NOT TAKEN
        //
        // Instruction:
        //
        //     BEQ x1, x2, +16
        //
        // Values:
        //
        //     x1 = 5
        //     x2 = 7
        //
        // Since:
        //
        //     5 != 7
        //
        // branch is NOT taken.
        //
        // Therefore:
        //
        //     next_pc = PC + 4
        //
        // Current PC:
        //
        //     0x40014
        //
        // Expected next PC:
        //
        //     0x40018
        //
        // No Execute-generated JUMP should appear.
        // =====================================================

        instruction_in.op          = op::BEQ;
        instruction_in.rd_address  = 5'd0;
        instruction_in.rs1_address = 5'd1;
        instruction_in.rs2_address = 5'd2;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd16;

        rs1_data_in = 32'd5;
        rs2_data_in = 32'd7;

        program_counter_in = 32'h0004_0014;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        // Branch decision affects backwards signals
        // combinationally.

        #1;

        check_outputs(
            "BEQ not taken before clock"
        );


        @(posedge clk);

        check_outputs(
            "BEQ not taken after clock"
        );


        // =====================================================
        // TEST 7: BEQ TAKEN
        //
        // Instruction:
        //
        //     BEQ x1, x2, +16
        //
        // Values:
        //
        //     x1 = 5
        //     x2 = 5
        //
        // Condition is true.
        //
        // Current PC:
        //
        //     0x40018
        //
        // Jump target:
        //
        //     0x40018 + 16
        //     = 0x40028
        //
        // Before the clock Execute should already generate:
        //
        //     status_backwards_out = JUMP
        //
        //     jump_address_backwards_out = 0x40028
        //
        // At the clock:
        //
        //     next_program_counter_reg_out = 0x40028
        // =====================================================

        instruction_in.op          = op::BEQ;
        instruction_in.rd_address  = 5'd0;
        instruction_in.rs1_address = 5'd1;
        instruction_in.rs2_address = 5'd2;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd16;

        rs1_data_in = 32'd5;
        rs2_data_in = 32'd5;

        program_counter_in = 32'h0004_0018;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        #1;

        check_outputs(
            "BEQ taken before clock"
        );


        @(posedge clk);

        check_outputs(
            "BEQ taken after clock"
        );


        // =====================================================
        // TEST 8: JAL
        //
        // Instruction:
        //
        //     JAL x1, +32
        //
        // Current PC:
        //
        //     0x40020
        //
        // JAL writes:
        //
        //     rd = PC + 4
        //
        //     x1 gets 0x40024
        //
        // It also jumps to:
        //
        //     PC + 32
        //
        //     = 0x40040
        //
        // Therefore:
        //
        //     rd_data = 0x40024
        //
        //     next_pc = 0x40040
        //
        //     status_backwards_out = JUMP
        //
        //     jump_address_backwards_out = 0x40040
        // =====================================================

        instruction_in.op          = op::JAL;
        instruction_in.rd_address  = 5'd1;
        instruction_in.rs1_address = 5'd0;
        instruction_in.rs2_address = 5'd0;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd32;

        rs1_data_in = 32'd0;
        rs2_data_in = 32'd0;

        program_counter_in = 32'h0004_0020;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        #1;

        check_outputs(
            "JAL before clock"
        );


        @(posedge clk);

        check_outputs(
            "JAL after clock"
        );


        // =====================================================
        // TEST 9: JALR
        //
        // Instruction:
        //
        //     JALR x1, 5(x2)
        //
        // rs1_data supplied to Execute:
        //
        //     0x5000
        //
        // Immediate:
        //
        //     5
        //
        // Raw target:
        //
        //     0x5000 + 5
        //     = 0x5005
        //
        // JALR clears bit 0:
        //
        //     0x5005 & 0xFFFFFFFE
        //     = 0x5004
        //
        // So:
        //
        //     jump target = 0x5004
        //
        // JALR also writes:
        //
        //     rd = PC + 4
        //
        // PC = 0x40024
        //
        // rd_data = 0x40028
        // =====================================================

        instruction_in.op          = op::JALR;
        instruction_in.rd_address  = 5'd1;
        instruction_in.rs1_address = 5'd2;
        instruction_in.rs2_address = 5'd0;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd5;

        rs1_data_in = 32'h0000_5000;
        rs2_data_in = 32'd0;

        program_counter_in = 32'h0004_0024;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        #1;

        check_outputs(
            "JALR before clock"
        );


        @(posedge clk);

        check_outputs(
            "JALR after clock"
        );


        // =====================================================
        // TEST 10: MISALIGNED JAL
        //
        // Instruction:
        //
        //     JAL x1, +2
        //
        // PC:
        //
        //     0x40028
        //
        // Target:
        //
        //     0x40028 + 2
        //     = 0x4002A
        //
        // 0x4002A is not divisible by 4.
        //
        // Its lowest two bits are not 00.
        //
        // Therefore Execute should generate:
        //
        //     FETCH_MISALIGNED
        // =====================================================

        instruction_in.op          = op::JAL;
        instruction_in.rd_address  = 5'd1;
        instruction_in.rs1_address = 5'd0;
        instruction_in.rs2_address = 5'd0;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd2;

        rs1_data_in = 32'd0;
        rs2_data_in = 32'd0;

        program_counter_in = 32'h0004_0028;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::READY;


        #1;

        check_outputs(
            "Misaligned JAL before clock"
        );


        @(posedge clk);

        check_outputs(
            "Misaligned JAL after clock"
        );


        // =====================================================
        // TEST 11: DOWNSTREAM STALL
        //
        // New instruction at Execute input:
        //
        //     ADD x10, x1, x2
        //
        // Values:
        //
        //     x1 = 100
        //     x2 = 200
        //
        // Normally this would produce:
        //
        //     300
        //
        // But the next pipeline stage says:
        //
        //     STALL
        //
        // Therefore Execute must:
        //
        // 1. Immediately pass STALL backwards.
        //
        // 2. At the next rising edge, NOT overwrite its
        //    registered outputs.
        // =====================================================

        instruction_in.op          = op::ADD;
        instruction_in.rd_address  = 5'd10;
        instruction_in.rs1_address = 5'd1;
        instruction_in.rs2_address = 5'd2;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd0;

        rs1_data_in = 32'd100;
        rs2_data_in = 32'd200;

        program_counter_in = 32'h0004_002C;

        status_forwards_in = pipeline_status::VALID;
        status_backwards_in = pipeline_status::STALL;


        #1;

        check_outputs(
            "STALL before clock"
        );


        @(posedge clk);

        check_outputs(
            "STALL after clock"
        );


        // =====================================================
        // TEST 12: JUMP FROM LATER STAGE
        //
        // Execute receives:
        //
        //     status_backwards_in = JUMP
        //
        //     jump_address_backwards_in = 0x60000
        //
        // This means Memory/Writeback already decided that the
        // processor must jump.
        //
        // Execute must not replace it with its own decision.
        //
        // It must immediately pass:
        //
        //     status_backwards_out = JUMP
        //
        //     jump_address_backwards_out = 0x60000
        //
        // At the next clock edge, Execute's current pipeline
        // entry should be flushed.
        // =====================================================

        status_backwards_in =
            pipeline_status::JUMP;

        jump_address_backwards_in =
            32'h0006_0000;


        #1;

        check_outputs(
            "Downstream JUMP before clock"
        );


        @(posedge clk);

        check_outputs(
            "Downstream JUMP after clock"
        );


        // =====================================================
        // TEST 13: INCOMING BUBBLE
        //
        // Decode says:
        //
        //     status_forwards_in = BUBBLE
        //
        // Therefore the instruction payload is not valid.
        //
        // Execute should not execute it as a real instruction.
        //
        // Forward status should remain BUBBLE.
        //
        // Exact invalid payload behavior is compared against
        // the golden reference.
        // =====================================================

        instruction_in.op          = op::ADDI;
        instruction_in.rd_address  = 5'd0;
        instruction_in.rs1_address = 5'd0;
        instruction_in.rs2_address = 5'd0;
        instruction_in.csr         = csr::t'(0);
        instruction_in.immediate   = 32'd0;

        rs1_data_in = 32'd0;
        rs2_data_in = 32'd0;

        program_counter_in = 32'h0004_0030;

        status_forwards_in =
            pipeline_status::BUBBLE;

        status_backwards_in =
            pipeline_status::READY;

        jump_address_backwards_in =
            32'b0;


        @(posedge clk);

        check_outputs(
            "Incoming BUBBLE"
        );


        // =====================================================
        // FINISHED
        // =====================================================

        $display("");
        $display(
            "======================================"
        );

        $display(
            "ALL EXECUTE STAGE COMPARISONS PASSED"
        );

        $display(
            "======================================"
        );

        $finish();

    end

endmodule