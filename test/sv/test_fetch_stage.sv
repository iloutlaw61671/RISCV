module test_fetch_stage;

    logic clk;
    logic rst;

    pipeline_status::backwards_t status_backwards_in;
    logic [31:0] jump_address_backwards_in;

    logic [31:0] dut_instruction;
    logic [31:0] dut_pc;
    pipeline_status::forwards_t dut_status_forwards;

    logic [31:0] ref_instruction;
    logic [31:0] ref_pc;
    pipeline_status::forwards_t ref_status_forwards;


    // =========================================================
    // Separate Wishbone interfaces
    //
    // Both the DUT and the golden reference are Wishbone masters.
    // Therefore they cannot share the exact same master interface
    // instance, because both would drive the same master signals.
    //
    // We instead create two interfaces:
    //
    //     dut_wb -> connected to our fetch_stage
    //     ref_wb -> connected to ref_fetch_stage
    //
    // The testbench gives both interfaces exactly the same slave
    // responses:
    //
    //     ack
    //     err
    //     dat_miso
    //
    // Then we compare the master outputs produced by DUT and REF.
    // =========================================================

    wishbone_interface dut_wb();
    wishbone_interface ref_wb();


    // =========================================================
    // DUT
    // =========================================================

    fetch_stage dut (
        .clk                        (clk),
        .rst                        (rst),

        .wb                         (dut_wb.master),

        .instruction_reg_out        (dut_instruction),
        .program_counter_reg_out    (dut_pc),

        .status_forwards_out        (dut_status_forwards),
        .status_backwards_in        (status_backwards_in),
        .jump_address_backwards_in  (jump_address_backwards_in)
    );


    // =========================================================
    // Golden reference
    // =========================================================

    ref_fetch_stage golden (
        .clk                        (clk),
        .rst                        (rst),

        .wb                         (ref_wb.master),

        .instruction_reg_out        (ref_instruction),
        .program_counter_reg_out    (ref_pc),

        .status_forwards_out        (ref_status_forwards),
        .status_backwards_in        (status_backwards_in),
        .jump_address_backwards_in  (jump_address_backwards_in)
    );


    // =========================================================
    // Clock
    //
    // Period = 10 time units.
    // Rising edges happen every 10 time units.
    // =========================================================

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end


    // =========================================================
    // Compare DUT against golden reference
    //
    // #1 is used so that nonblocking assignments triggered by
    // the clock edge have time to update before comparison.
    //
    // We compare:
    //
    //     Fetch pipeline outputs
    //         instruction
    //         PC
    //         forwards status
    //
    //     Wishbone master outputs
    //         cyc
    //         stb
    //         adr
    //         sel
    //         we
    //         dat_mosi
    //
    // The slave-side signals ack, err and dat_miso are driven by
    // the testbench itself, so there is no reason to compare them.
    // =========================================================

    task automatic check_outputs(input string test_name);

        #1;

        assert (dut_instruction === ref_instruction)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "Instruction mismatch: DUT=%h REF=%h",
                dut_instruction,
                ref_instruction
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


        assert (dut_status_forwards === ref_status_forwards)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "Forward status mismatch: DUT=%0d REF=%0d",
                dut_status_forwards,
                ref_status_forwards
            );
        end


        assert (dut_wb.cyc === ref_wb.cyc)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "wb.cyc mismatch: DUT=%b REF=%b",
                dut_wb.cyc,
                ref_wb.cyc
            );
        end


        assert (dut_wb.stb === ref_wb.stb)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "wb.stb mismatch: DUT=%b REF=%b",
                dut_wb.stb,
                ref_wb.stb
            );
        end


        assert (dut_wb.adr === ref_wb.adr)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "wb.adr mismatch: DUT=%h REF=%h",
                dut_wb.adr,
                ref_wb.adr
            );
        end


        assert (dut_wb.sel === ref_wb.sel)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "wb.sel mismatch: DUT=%b REF=%b",
                dut_wb.sel,
                ref_wb.sel
            );
        end


        assert (dut_wb.we === ref_wb.we)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "wb.we mismatch: DUT=%b REF=%b",
                dut_wb.we,
                ref_wb.we
            );
        end


        assert (dut_wb.dat_mosi === ref_wb.dat_mosi)
        else begin
            $display("FAILED: %s", test_name);
            $fatal(
                1,
                "wb.dat_mosi mismatch: DUT=%h REF=%h",
                dut_wb.dat_mosi,
                ref_wb.dat_mosi
            );
        end


        $display("PASSED: %s", test_name);

    endtask


    // =========================================================
    // Test sequence
    // =========================================================

    initial begin

        $dumpfile("test_fetch_stage.fst");
        $dumpvars(0, test_fetch_stage);


        // -----------------------------------------------------
        // Initial values
        //
        // Start with reset asserted.
        //
        // No Wishbone slave response is active yet:
        //
        //     ack = 0
        //     err = 0
        //
        // The pipeline behind Fetch is initially READY.
        // -----------------------------------------------------

        rst = 1'b1;

        status_backwards_in =
            pipeline_status::READY;

        jump_address_backwards_in =
            32'b0;


        dut_wb.ack      = 1'b0;
        dut_wb.err      = 1'b0;
        dut_wb.dat_miso = 32'b0;

        ref_wb.ack      = 1'b0;
        ref_wb.err      = 1'b0;
        ref_wb.dat_miso = 32'b0;


        // =====================================================
        // TEST 0: Reset
        //
        // Situation:
        //
        //     rst = 1
        //
        // Fetch should initialize its internal state.
        //
        // In particular, the internal current PC should become:
        //
        //     constants::RESET_ADDRESS
        //
        // The Fetch -> Decode pipeline initially contains no valid
        // instruction, so status_forwards_out should represent an
        // empty pipeline entry.
        //
        // We keep reset active for two rising edges so that both
        // implementations are definitely in their reset state.
        // =====================================================

        repeat (2) @(posedge clk);

        check_outputs(
            "Reset"
        );


        // Release reset.
        //
        // current_pc should now contain RESET_ADDRESS, but no
        // instruction has been returned by memory yet.

        rst = 1'b0;


        // =====================================================
        // TEST 1: First Wishbone request after reset
        //
        // Situation:
        //
        //     rst = 0
        //     downstream pipeline = READY
        //     current_pc = RESET_ADDRESS
        //
        // There has not been another clock edge yet.
        //
        // Expected combinational behavior:
        //
        //     Fetch should immediately start a Wishbone read.
        //
        // Therefore the master should generate:
        //
        //     cyc = 1
        //     stb = 1
        //     we  = 0
        //     sel = 1111
        //
        // and adr should correspond to RESET_ADDRESS.
        //
        // The HaDes-V Wishbone address is a WORD address, so Fetch
        // may convert the byte PC into a word address.
        //
        // No clock is needed to check this because the Wishbone
        // request signals are combinational outputs.
        // =====================================================

        #1;

        check_outputs(
            "First Wishbone request after reset"
        );


        // =====================================================
        // TEST 2: Successful first instruction fetch
        //
        // Situation:
        //
        // Fetch is requesting the instruction located at
        // RESET_ADDRESS.
        //
        // The simulated memory now returns:
        //
        //     0x00500093
        //
        // which is:
        //
        //     ADDI x1, x0, 5
        //
        // The slave also raises ACK, meaning:
        //
        //     "The read transfer completed successfully and
        //      dat_miso contains the requested instruction."
        //
        // At the rising edge Fetch should accept this instruction.
        //
        // Expected registered state after the edge:
        //
        //     instruction_reg_out = 0x00500093
        //     program_counter_reg_out corresponds to RESET_ADDRESS
        //     status_forwards_out = VALID
        //
        // The internal current_pc should advance to PC + 4 so the
        // next instruction can be requested.
        // =====================================================

        dut_wb.dat_miso =
        32'h0020_81B3;

    ref_wb.dat_miso =
        32'h0020_81B3;

    dut_wb.ack = 1'b1;
    ref_wb.ack = 1'b1;

    @(posedge clk);

    check_outputs(
        "Successful second instruction fetch"
    );

    dut_wb.ack = 1'b0;
    ref_wb.ack = 1'b0;

        // =====================================================
        // TEST 3: Sequential fetch of PC + 4
        //
        // Situation:
        //
        // The previous instruction was successfully fetched.
        //
        // Therefore current_pc should now point to the next
        // instruction:
        //
        //     RESET_ADDRESS + 4
        //
        // The downstream pipeline is still READY.
        //
        // Expected combinational behavior:
        //
        //     Fetch immediately begins another Wishbone read,
        //     now using the address corresponding to PC + 4.
        //
        // We check before another clock because the bus request
        // itself is combinational.
        // =====================================================

        #1;

        check_outputs(
            "Sequential request for PC plus 4"
        );


        // =====================================================
        // TEST 4: Successful second instruction fetch
        //
        // The memory responds to the second request with:
        //
        //     0x002081B3
        //
        // which is:
        //
        //     ADD x3, x1, x2
        //
        // ACK is asserted, therefore Fetch should capture both:
        //
        //     the instruction
        //     the PC belonging to that instruction
        //
        // at the next rising edge.
        //
        // current_pc should then advance by another 4 bytes.
        // =====================================================

        dut_wb.dat_miso =
            32'h0020_81B3;

        ref_wb.dat_miso =
            32'h0020_81B3;

        dut_wb.ack = 1'b1;
        ref_wb.ack = 1'b1;


        @(posedge clk);





        check_outputs(
            "Successful second instruction fetch"
        );

        dut_wb.ack = 1'b0;
        ref_wb.ack = 1'b0;
        // =====================================================
        // TEST 5: Downstream STALL
        //
        // Situation:
        //
        // A later pipeline stage cannot currently accept another
        // instruction and sends:
        //
        //     status_backwards_in = STALL
        //
        // STALL travels backwards through the pipeline.
        //
        //
        // BEFORE THE CLOCK:
        //
        // Fetch sees STALL immediately.
        //
        // Since the Wishbone request generation is combinational,
        // this allows us to check whether Fetch immediately changes
        // its bus behavior when the pipeline is stalled.
        //
        // The registered Fetch outputs have not changed yet because
        // no rising edge has occurred.
        //
        //
        // AT THE NEXT RISING EDGE:
        //
        // Fetch is still stalled.
        //
        // Therefore it must not advance the internal PC and must not
        // replace the current Fetch -> Decode pipeline entry.
        //
        // Expected:
        //
        //     instruction_reg_out stays unchanged
        //     program_counter_reg_out stays unchanged
        //     status_forwards_out stays unchanged
        //     current_pc does not advance
        //
        // This is why we intentionally check both BEFORE and AFTER
        // the rising edge.
        // =====================================================

        status_backwards_in =
            pipeline_status::STALL;


        // Check immediate combinational response to STALL.

        #1;

        check_outputs(
            "STALL combinational behavior before clock"
        );


        // Check sequential state after a rising edge while stalled.

        @(posedge clk);

        check_outputs(
            "STALL holds Fetch registers after clock"
        );


        // =====================================================
        // TEST 6: Downstream JUMP
        //
        // Situation:
        //
        // A later pipeline stage has resolved a jump and sends:
        //
        //     status_backwards_in = JUMP
        //
        // with destination:
        //
        //     0x00040100
        //
        // The instruction that Fetch was following on the old
        // sequential path must now be abandoned.
        //
        //
        // BEFORE THE CLOCK:
        //
        // JUMP has already reached Fetch because the backwards
        // status path is combinational.
        //
        // However current_pc is a register, so it cannot become the
        // jump target until a rising edge occurs.
        //
        // We therefore check the immediate Wishbone/control behavior
        // separately before the clock.
        //
        //
        // AT THE NEXT RISING EDGE:
        //
        // Fetch should process the JUMP.
        //
        // The important state transition is:
        //
        //     current_pc = jump_address_backwards_in
        //
        // The old sequential instruction must be flushed, so the
        // Fetch -> Decode pipeline should contain a BUBBLE.
        //
        // The actual instruction at the jump destination has NOT
        // been fetched yet at this edge.
        //
        // That happens in the following READY cycle.
        //
        // Again, this is why we check once before and once after
        // the clock.
        // =====================================================

        status_backwards_in =
            pipeline_status::JUMP;

        jump_address_backwards_in =
            32'h0004_0100;


        // Immediate combinational reaction to JUMP.

        #1;

        check_outputs(
            "JUMP combinational behavior before redirect"
        );


        // Rising edge performs the registered redirect.

        @(posedge clk);

        check_outputs(
            "JUMP redirects PC and flushes Fetch"
        );


        // =====================================================
        // TEST 7: First request from the jump target
        //
        // Situation:
        //
        // The previous rising edge stored:
        //
        //     current_pc = 0x00040100
        //
        // Now the downstream pipeline becomes READY again.
        //
        // Fetch should therefore begin a new Wishbone read using the
        // jump target as its current PC.
        //
        // No ACK has been supplied yet, so this test is only checking
        // the new bus request.
        //
        // The instruction at the jump destination has not entered
        // the Fetch output registers yet.
        // =====================================================

        status_backwards_in =
            pipeline_status::READY;

        jump_address_backwards_in =
            32'b0;


        #1;

        check_outputs(
            "Wishbone request from jump target"
        );


        // =====================================================
        // TEST 8: Successful fetch at jump target
        //
        // Memory responds to the request at 0x00040100.
        //
        // We return:
        //
        //     0x00000013
        //
        // which is:
        //
        //     ADDI x0, x0, 0
        //
        // commonly used as a NOP.
        //
        // ACK is asserted.
        //
        // At the next rising edge Fetch should register:
        //
        //     instruction = 0x00000013
        //     PC          = 0x00040100
        //     status      = VALID
        //
        // and current_pc should advance to 0x00040104.
        // =====================================================

        dut_wb.dat_miso =
            32'h0000_0013;

        ref_wb.dat_miso =
            32'h0000_0013;

        dut_wb.ack = 1'b1;
        ref_wb.ack = 1'b1;


        @(posedge clk);



        check_outputs(
            "Successful instruction fetch after jump"
        );

        dut_wb.ack = 1'b0;
        ref_wb.ack = 1'b0;


        // =====================================================
        // TEST 9: Wishbone fetch error
        //
        // Situation:
        //
        // Fetch has started another instruction-memory read.
        //
        // Instead of ACK, the Wishbone slave reports:
        //
        //     err = 1
        //
        // This means the instruction fetch itself failed.
        //
        // According to the Fetch-stage interface, Fetch is the stage
        // responsible for generating FETCH_FAULT.
        //
        // At the rising edge we expect the golden implementation to
        // capture the PC associated with the failing access and set
        // the forward status appropriately.
        //
        // The differential comparison will reveal the exact payload
        // behavior used by the golden implementation.
        // =====================================================

        dut_wb.err = 1'b1;
        ref_wb.err = 1'b1;


        @(posedge clk);



        check_outputs(
            "Wishbone instruction fetch fault"
        );

        dut_wb.err = 1'b0;
        ref_wb.err = 1'b0;


        // =====================================================
        // TEST 10: Wishbone wait state
        //
        // Situation:
        //
        // Fetch is requesting an instruction, but the slave has not
        // completed the transfer yet.
        //
        // Therefore:
        //
        //     ack = 0
        //     err = 0
        //
        // This represents a memory wait state.
        //
        // There is no completed instruction to send forward yet.
        //
        // At the next rising edge we compare our implementation
        // directly against the golden reference to determine exactly
        // how Fetch represents this waiting state.
        //
        // This is especially useful because Wishbone permits a slave
        // to take multiple cycles before asserting ACK or ERR.
        // =====================================================

        dut_wb.ack = 1'b0;
        dut_wb.err = 1'b0;

        ref_wb.ack = 1'b0;
        ref_wb.err = 1'b0;


        @(posedge clk);


        check_outputs(
            "Wishbone wait state"
        );


        // =====================================================
        // Finished
        // =====================================================

        $display("");
        $display("======================================");
        $display("ALL FETCH STAGE COMPARISONS PASSED");
        $display("======================================");
        $display("");

        $finish;

    end

endmodule