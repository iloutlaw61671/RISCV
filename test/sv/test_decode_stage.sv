module test_decode_stage;

    logic clk;
    logic rst;

    // =========================================================
    // Inputs shared by DUT and golden reference
    // =========================================================

    logic [31:0] instruction_in;
    logic [31:0] program_counter_in;

    forwarding::t exe_forwarding_in;
    forwarding::t mem_forwarding_in;
    forwarding::t wb_forwarding_in;

    pipeline_status::forwards_t  status_forwards_in;
    pipeline_status::backwards_t status_backwards_in;

    logic [31:0] jump_address_backwards_in;


    // =========================================================
    // DUT outputs
    // =========================================================

    logic [31:0]   dut_rs1_data;
    logic [31:0]   dut_rs2_data;
    logic [31:0]   dut_pc;
    instruction::t dut_instruction;

    pipeline_status::forwards_t  dut_status_forwards;
    pipeline_status::backwards_t dut_status_backwards;

    logic [31:0] dut_jump_address;


    // =========================================================
    // Golden-reference outputs
    // =========================================================

    logic [31:0]   ref_rs1_data;
    logic [31:0]   ref_rs2_data;
    logic [31:0]   ref_pc;
    instruction::t ref_instruction;

    pipeline_status::forwards_t  ref_status_forwards;
    pipeline_status::backwards_t ref_status_backwards;

    logic [31:0] ref_jump_address;


    // =========================================================
    // DUT
    // =========================================================

    decode_stage dut (
        .clk                       (clk),
        .rst                       (rst),

        .instruction_in            (instruction_in),
        .program_counter_in        (program_counter_in),

        .exe_forwarding_in         (exe_forwarding_in),
        .mem_forwarding_in         (mem_forwarding_in),
        .wb_forwarding_in          (wb_forwarding_in),

        .rs1_data_reg_out          (dut_rs1_data),
        .rs2_data_reg_out          (dut_rs2_data),
        .program_counter_reg_out    (dut_pc),
        .instruction_reg_out        (dut_instruction),

        .status_forwards_in         (status_forwards_in),
        .status_forwards_out        (dut_status_forwards),

        .status_backwards_in        (status_backwards_in),
        .status_backwards_out       (dut_status_backwards),

        .jump_address_backwards_in  (jump_address_backwards_in),
        .jump_address_backwards_out (dut_jump_address)
    );


    // =========================================================
    // Golden reference
    // =========================================================

    ref_decode_stage golden (
        .clk                       (clk),
        .rst                       (rst),

        .instruction_in            (instruction_in),
        .program_counter_in        (program_counter_in),

        .exe_forwarding_in         (exe_forwarding_in),
        .mem_forwarding_in         (mem_forwarding_in),
        .wb_forwarding_in          (wb_forwarding_in),

        .rs1_data_reg_out          (ref_rs1_data),
        .rs2_data_reg_out          (ref_rs2_data),
        .program_counter_reg_out    (ref_pc),
        .instruction_reg_out        (ref_instruction),

        .status_forwards_in         (status_forwards_in),
        .status_forwards_out        (ref_status_forwards),

        .status_backwards_in        (status_backwards_in),
        .status_backwards_out       (ref_status_backwards),

        .jump_address_backwards_in  (jump_address_backwards_in),
        .jump_address_backwards_out (ref_jump_address)
    );


    // =========================================================
    // Clock
    // =========================================================

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end


    // =========================================================
    // Compare DUT against golden reference
    // =========================================================

    task automatic check_outputs(input string test_name);

        #1;

        assert (dut_rs1_data === ref_rs1_data)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "RS1 mismatch: DUT=%h REF=%h",
                dut_rs1_data,
                ref_rs1_data
            );
        end

        assert (dut_rs2_data === ref_rs2_data)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "RS2 mismatch: DUT=%h REF=%h",
                dut_rs2_data,
                ref_rs2_data
            );
        end

        assert (dut_pc === ref_pc)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "PC mismatch: DUT=%h REF=%h",
                dut_pc,
                ref_pc
            );
        end

   assert (dut_instruction === ref_instruction)
else begin
    $display("FAILED: %s", test_name);

    $display(
        "DUT: op=%0d rd=%0d rs1=%0d rs2=%0d csr=%h imm=%h",
        dut_instruction.op,
        dut_instruction.rd_address,
        dut_instruction.rs1_address,
        dut_instruction.rs2_address,
        dut_instruction.csr,
        dut_instruction.immediate
    );

    $display(
        "REF: op=%0d rd=%0d rs1=%0d rs2=%0d csr=%h imm=%h",
        ref_instruction.op,
        ref_instruction.rd_address,
        ref_instruction.rs1_address,
        ref_instruction.rs2_address,
        ref_instruction.csr,
        ref_instruction.immediate
    );

    $fatal(
        1,
        "Decoded instruction mismatch"
    );
end

        assert (dut_status_forwards === ref_status_forwards)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "Forward status mismatch: DUT=%d REF=%d",
                dut_status_forwards,
                ref_status_forwards
            );
        end

        assert (dut_status_backwards === ref_status_backwards)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "Backward status mismatch: DUT=%d REF=%d",
                dut_status_backwards,
                ref_status_backwards
            );
        end

        assert (dut_jump_address === ref_jump_address)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "Jump address mismatch: DUT=%h REF=%h",
                dut_jump_address,
                ref_jump_address
            );
        end

        $display("PASSED: %s", test_name);

    endtask


    // =========================================================
    // Test sequence
    // =========================================================

    initial begin

        $dumpfile("test_decode_stage.fst");
        $dumpvars(0, test_decode_stage);


        // -----------------------------------------------------
        // Initial values
        // -----------------------------------------------------

        rst = 1'b1;

        instruction_in           = 32'b0;
        program_counter_in       = 32'h0004_0000;

        exe_forwarding_in        = '0;
        mem_forwarding_in        = '0;
        wb_forwarding_in         = '0;

        status_forwards_in       = pipeline_status::BUBBLE;
        status_backwards_in      = pipeline_status::READY;

        jump_address_backwards_in = 32'b0;


        // =====================================================
        // TEST 0: Reset
        // =====================================================

        repeat (2) @(posedge clk);

        check_outputs("Reset");

        rst = 1'b0;


        // =====================================================
        // CYCLE 1
        //
        // Decode:
        //     ADDI x1, x0, 5
        //
        // Result will eventually be written to x1.
        // =====================================================

        instruction_in =
            32'h0050_0093;       // ADDI x1, x0, 5

        program_counter_in =
            32'h0004_0000;

        status_forwards_in =
            pipeline_status::VALID;

        status_backwards_in =
            pipeline_status::READY;

        exe_forwarding_in = '0;
        mem_forwarding_in = '0;
        wb_forwarding_in  = '0;

        @(posedge clk);

        check_outputs(
            "ADDI x1,x0,5 normal decode"
        );


        // =====================================================
        // CYCLE 2
        //
        // Older instruction now in Execute:
        //
        //     ADDI x1, x0, 5
        //
        // It has calculated:
        //
        //     x1 = 5
        //
        // Current instruction in Decode:
        //
        //     ADD x3, x1, x2
        //
        // Therefore Decode needs x1.
        // The newest x1 is forwarded directly from Execute.
        // =====================================================

        instruction_in =
            32'h0020_81B3;       // ADD x3, x1, x2

        program_counter_in =
            32'h0004_0004;

        exe_forwarding_in.address =
            5'd1;

        exe_forwarding_in.data =
            32'd5;

        exe_forwarding_in.data_valid =
            1'b1;

        mem_forwarding_in = '0;
        wb_forwarding_in  = '0;

        @(posedge clk);

        check_outputs(
            "Execute forwarding x1=5 to ADD x3,x1,x2"
        );


        // =====================================================
        // CYCLE 3
        //
        // Previous ADD has now moved into Execute:
        //
        //     ADD x3, x1, x2
        //
        // x2 is currently 0, therefore it produces:
        //
        //     x3 = 5
        //
        // Current Decode instruction:
        //
        //     ADDI x4, x3, 1
        //
        // So x3 must now be forwarded from Execute.
        // =====================================================

        instruction_in =
            32'h0011_8213;       // ADDI x4, x3, 1

        program_counter_in =
            32'h0004_0008;

        exe_forwarding_in.address =
            5'd3;

        exe_forwarding_in.data =
            32'd5;

        exe_forwarding_in.data_valid =
            1'b1;

        mem_forwarding_in = '0;

        // The original ADDI x1 may now be farther down
        // the pipeline. It is not needed by this instruction.
        wb_forwarding_in = '0;

        @(posedge clk);

        check_outputs(
            "Execute forwarding x3=5 to ADDI x4,x3,1"
        );


        // =====================================================
        // CYCLE 4
        //
        // Decode a load:
        //
        //     LW x5, 0(x0)
        //
        // No dependency needed here.
        // =====================================================

        instruction_in =
            32'h0000_2283;       // LW x5, 0(x0)

        program_counter_in =
            32'h0004_000C;

        exe_forwarding_in = '0;
        mem_forwarding_in = '0;
        wb_forwarding_in  = '0;

        @(posedge clk);

        check_outputs(
            "LW x5,0(x0)"
        );


        // =====================================================
        // CYCLE 5
        //
        // Older LW is now in Execute.
        //
        // Current Decode:
        //
        //     ADD x6, x5, x1
        //
        // It needs x5.
        //
        // Execute says:
        //     destination = x5
        //     data_valid  = 0
        //
        // because the load value has not returned from
        // memory yet.
        //
        // Decode must handle this dependency exactly like
        // the golden reference.
        // =====================================================

        instruction_in =
            32'h0012_8333;       // ADD x6, x5, x1

        program_counter_in =
            32'h0004_0010;

        exe_forwarding_in.address =
            5'd5;

        exe_forwarding_in.data =
            32'b0;

        exe_forwarding_in.data_valid =
            1'b0;

        mem_forwarding_in = '0;
        wb_forwarding_in  = '0;

        // Backward status is combinational, so compare
        // before the clock as well.
        #1;

        check_outputs(
            "Load-use dependency before clock"
        );

        @(posedge clk);

        check_outputs(
            "Load-use dependency stalls Decode"
        );


        // =====================================================
        // CYCLE 6
        //
        // The LW has progressed to Memory.
        //
        // Suppose memory returned:
        //
        //     x5 = 0x12345678
        //
        // The ADD x6,x5,x1 is still waiting in Decode.
        //
        // Now Memory can forward valid x5 data.
        // =====================================================

        exe_forwarding_in = '0;

        mem_forwarding_in.address =
            5'd5;

        mem_forwarding_in.data =
            32'h1234_5678;

        mem_forwarding_in.data_valid =
            1'b1;

        wb_forwarding_in = '0;

        @(posedge clk);

        check_outputs(
            "Memory forwarding loaded x5 value"
        );


        // =====================================================
        // TEST: Register-file writeback
        //
        // Write x10 = 0xABCD1234 through the Writeback
        // forwarding input.
        //
        // Current instruction is a NOP and does not read x10.
        // =====================================================

        instruction_in =
            32'h0000_0013;       // NOP = ADDI x0,x0,0

        program_counter_in =
            32'h0004_0014;

        exe_forwarding_in = '0;
        mem_forwarding_in = '0;

        wb_forwarding_in.address =
            5'd10;

        wb_forwarding_in.data =
            32'hABCD_1234;

        wb_forwarding_in.data_valid =
            1'b1;

        @(posedge clk);

        check_outputs(
            "Writeback writes x10 register file"
        );


        // =====================================================
        // Next cycle:
        //
        // Clear forwarding completely.
        //
        // Decode:
        //
        //     ADDI x11, x10, 1
        //
        // x10 must now come from the REGISTER FILE,
        // because the Writeback forwarding signal is gone.
        //
        // This tests whether the previous cycle really stored
        // x10.
        // =====================================================

        wb_forwarding_in = '0;

        instruction_in =
            32'h0015_0593;       // ADDI x11, x10, 1

        program_counter_in =
            32'h0004_0018;

        @(posedge clk);

        check_outputs(
            "Read previously written x10 from register file"
        );


        // =====================================================
        // TEST: Incoming pipeline STALL
        //
        // A later pipeline stage says it cannot accept
        // new data.
        //
        // Decode must hold its registered outputs.
        // =====================================================

        status_backwards_in =
            pipeline_status::STALL;

        instruction_in =
            32'h0050_0093;

        program_counter_in =
            32'h0004_001C;

        exe_forwarding_in = '0;
        mem_forwarding_in = '0;
        wb_forwarding_in  = '0;

        #1;

        check_outputs(
            "Incoming STALL combinational control"
        );

        @(posedge clk);

        check_outputs(
            "Incoming STALL holds Decode registers"
        );


        // =====================================================
        // TEST: Incoming JUMP
        //
        // Later stage requests a jump.
        // Backward control must propagate without waiting
        // for a clock.
        // =====================================================

        status_backwards_in =
            pipeline_status::JUMP;

        jump_address_backwards_in =
            32'h0004_0100;

        #1;

        check_outputs(
            "Incoming JUMP combinational propagation"
        );

        @(posedge clk);

        check_outputs(
            "Incoming JUMP flushes Decode"
        );


        // =====================================================
        // Return pipeline to normal
        // =====================================================

        status_backwards_in =
            pipeline_status::READY;

        jump_address_backwards_in =
            32'b0;


        // =====================================================
        // TEST: Illegal instruction
        //
        // Decode should produce the same illegal-instruction
        // behavior as the golden reference.
        // =====================================================

        instruction_in =
            32'hFFFF_FFFF;

        program_counter_in =
            32'h0004_0020;

        status_forwards_in =
            pipeline_status::VALID;

        @(posedge clk);

        check_outputs(
            "Illegal instruction"
        );
    // =====================================================
    // TEST: Illegal instruction with distinct register fields
    //
    // Raw fields:
    //     rd  = 3
    //     rs1 = 7
    //     rs2 = 12
    //
    // This lets us see which fields the golden decoder
    // preserves for an illegal instruction.
    // =====================================================

    instruction_in =
        32'b0000000_01100_00111_000_00011_0000000;

    program_counter_in =
        32'h0004_0024;

    status_forwards_in =
        pipeline_status::VALID;

    @(posedge clk);

    $display(
        "ILLEGAL FIELD TEST REF: op=%0d rd=%0d rs1=%0d rs2=%0d csr=%h imm=%h",
        ref_instruction.op,
        ref_instruction.rd_address,
        ref_instruction.rs1_address,
        ref_instruction.rs2_address,
        ref_instruction.csr,
        ref_instruction.immediate
    );

    check_outputs(
        "Illegal instruction distinct register fields"
    );

        // =====================================================
        // TEST: Incoming BUBBLE
        //
        // Fetch says there is no valid instruction.
        // =====================================================

        instruction_in =
            32'h0000_0013;

        program_counter_in =
            32'h0004_0024;

        status_forwards_in =
            pipeline_status::BUBBLE;

        @(posedge clk);

        check_outputs(
            "Incoming BUBBLE"
        );


        // =====================================================
        // TEST: ECALL
        // =====================================================

        status_forwards_in =
            pipeline_status::VALID;

        instruction_in =
            32'h0000_0073;

        program_counter_in =
            32'h0004_0028;

        @(posedge clk);

        check_outputs(
            "ECALL"
        );


        // =====================================================
        // TEST: EBREAK
        // =====================================================

        instruction_in =
            32'h0010_0073;

        program_counter_in =
            32'h0004_002C;

        @(posedge clk);

        check_outputs(
            "EBREAK"
        );


        // =====================================================
        // Finished
        // =====================================================

        $display("");
        $display("======================================");
        $display("ALL DECODE STAGE COMPARISONS PASSED");
        $display("======================================");
        $display("");

        $finish;

    end

endmodule