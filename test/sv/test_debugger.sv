// =============================================================
// test_debugger
//
// Tests the debugger on the whole MCU, the same way you use it
// on the board: commands are sent over the UART, the answers
// come back over the UART.
//
// Program in RAM (a counting loop):
//
//   0x40000:  addi x1, x0, 0     x1 = 0
//   0x40004:  addi x1, x1, 1     x1 = x1 + 1      <-+
//   0x40008:  jal  x0, -4        jump back to 0x40004
//   0x4000C:  addi x2, x0, 7     never executed (after the jump)
//
// The test checks the PC in every answer and the value of x1
// (read directly from the register file).
// =============================================================

module test_debugger;

    import clk_params::*;

    // UART speed in simulation: 15 clock cycles per bit
    // (the same as sim/top.sv)
    localparam int CLKS_PER_BIT = 15;

    // The UART modules count from CLKS_PER_BIT down to 0, so one
    // bit really lasts CLKS_PER_BIT + 1 clock cycles.
    localparam int BIT_CYCLES = CLKS_PER_BIT + 1;


    // =========================================================
    // MCU
    // =========================================================

    /* verilator lint_off UNUSEDSIGNAL */
    logic        clk;
    logic        clk_vga;
    logic [15:0] switches_async = 0;
    logic [15:0] leds;
    logic  [7:0] segments;
    logic  [3:0] segments_select;
    logic  [4:0] buttons_async = 0;
    logic  [3:0] vga_red;
    logic  [3:0] vga_blue;
    logic  [3:0] vga_green;
    logic        vga_hsync;
    logic        vga_vsync;
    logic        uart_rx_async = 1;   // 1 = idle line
    logic        uart_tx;
    /* verilator lint_on UNUSEDSIGNAL */

    mcu #(
        .CLK_FREQUENCY_MHZ(SYS_CLK_FREQUENCY_MHZ),
        .UART_BAUD_RATE(int'((SYS_CLK_FREQUENCY_MHZ * 1_000_000) / CLKS_PER_BIT))
    ) mcu (
        .clk(clk),
        .clk_mem(~clk),
        .clk_vga(clk_vga),
        .switches_async(switches_async),
        .leds(leds),
        .segments(segments),
        .segments_select(segments_select),
        .buttons_async(buttons_async),
        .vga_red(vga_red),
        .vga_blue(vga_blue),
        .vga_green(vga_green),
        .vga_hsync(vga_hsync),
        .vga_vsync(vga_vsync),
        .uart_rx_async(uart_rx_async),
        .uart_tx(uart_tx)
    );


    // =========================================================
    // Clocks
    // =========================================================

    initial begin
        clk = 1;
        forever begin
            #(int'(SIM_CYCLES_PER_SYS_CLK / 2));
            clk = ~clk;
        end
    end

    initial begin
        clk_vga = 1;
        forever begin
            #(int'(SIM_CYCLES_PER_VGA_CLK / 2));
            clk_vga = ~clk_vga;
        end
    end


    // =========================================================
    // Helpers: program, register x1, LED15
    // =========================================================

    task automatic load_program();
        mcu.ram.memory[0] = 32'h0000_0093;   // 0x40000: addi x1, x0, 0
        mcu.ram.memory[1] = 32'h0010_8093;   // 0x40004: addi x1, x1, 1
        mcu.ram.memory[2] = 32'hFFDF_F06F;   // 0x40008: jal  x0, -4
        mcu.ram.memory[3] = 32'h0070_0113;   // 0x4000C: addi x2, x0, 7
        mcu.ram.memory[4] = 32'h0070_0113;   // 0x40010: addi x2, x0, 7
    endtask

    function automatic logic [31:0] x1();
        return mcu.cpu.decode.registers.registers[1];
    endfunction

    function automatic logic halted_led();
        return leds[15];
    endfunction


    // =========================================================
    // UART: send a byte to the MCU (like typing a key)
    // =========================================================

    task automatic send_byte(input logic [7:0] b);
        uart_rx_async = 1'b0;                          // start bit
        repeat (BIT_CYCLES) @(posedge clk);

        for (int i = 0; i < 8; i++) begin              // 8 data bits, LSB first
            uart_rx_async = b[i];
            repeat (BIT_CYCLES) @(posedge clk);
        end

        uart_rx_async = 1'b1;                          // stop bit (+ a pause)
        repeat (2 * BIT_CYCLES) @(posedge clk);
    endtask

    task automatic type_text(input string text);
        $display("  type: \"%s\"", text);
        for (int i = 0; i < text.len(); i++)
            send_byte(text[i]);
    endtask


    // =========================================================
    // UART: receive the answers of the MCU
    //
    // Runs all the time in the background. Every complete line
    // (ending with "\n") is put into the "lines" list.
    // =========================================================

    string lines [$];
    string current_line = "";

    initial begin
        logic [7:0] b;

        forever begin
            @(negedge uart_tx);                            // start bit begins
            repeat (BIT_CYCLES / 2) @(posedge clk);      // go to the middle of it

            for (int i = 0; i < 8; i++) begin              // read 8 data bits
                repeat (BIT_CYCLES) @(posedge clk);
                b[i] = uart_tx;
            end

            repeat (BIT_CYCLES) @(posedge clk);          // middle of the stop bit

            if (b == 8'h0A) begin                          // "\n": line complete
                lines.push_back(current_line);
                current_line = "";
            end
            else if (b != 8'h0D) begin                     // ignore "\r"
                current_line = $sformatf("%s%c", current_line, b);
            end
        end
    end


    // =========================================================
    // Check helpers
    // =========================================================

    // Wait for the next answer line. It must start with "word".
    // Returns the hex number of the line.
    task automatic expect_reply(input string word, output logic [31:0] value);
        string line;
        int    waited = 0;

        while (lines.size() == 0) begin
            @(posedge clk);
            waited++;
            if (waited > 10000)
                $fatal(1, "FAILED: no answer, expected \"%s ...\"", word);
        end

        line = lines.pop_front();
        $display("  got:  \"%s\"", line);

        if (line.len() != 13 || line.substr(0, 3) != word)
            $fatal(1, "FAILED: expected \"%s ...\", got \"%s\"", word, line);

        value = line.substr(5, 12).atohex();
    endtask

    // There must be NO answer for the given number of cycles
    task automatic expect_no_reply(input int cycles);
        repeat (cycles) @(posedge clk);
        if (lines.size() != 0)
            $fatal(1, "FAILED: unexpected answer \"%s\"", lines[0]);
        $display("  (no answer for %0d cycles, as expected)", cycles);
    endtask

    task automatic check(input logic condition, input string what);
        if (!condition)
            $fatal(1, "FAILED: %s", what);
        $display("  ok:   %s", what);
    endtask


    // =========================================================
    // Waveform
    // =========================================================

    initial begin
        $dumpfile("test_debugger.fst");
        $dumpvars(0, test_debugger);
    end


    // =========================================================
    // Tests
    // =========================================================

    logic [31:0] pc;
    logic [31:0] new_pc;
    logic [31:0] value;
    logic [31:0] x1_before;

    initial begin

        // -----------------------------------------------------
        // Start: reset held (center button), debug mode on
        // (SW15), program loaded, then reset released.
        // -----------------------------------------------------

        buttons_async[0]   = 1'b1;
        switches_async[15] = 1'b1;
        #1;
        load_program();

        repeat (10) @(posedge clk);
        buttons_async[0] = 1'b0;

        repeat (200) @(posedge clk);   // let the loop run a bit


        // =====================================================
        // TEST 1: halt
        //
        // Type "h". The CPU stops. The answer gives the PC of
        // the next instruction: 0x40004 or 0x40008 (we are
        // somewhere in the loop). LED15 is on.
        // =====================================================

        $display("\nTEST 1: halt");
        type_text("h");
        expect_reply("HALT", pc);

        check(pc == 32'h0004_0004 || pc == 32'h0004_0008, "halted inside the loop");
        check(halted_led() == 1'b1, "LED15 on (halted)");


        // =====================================================
        // TEST 2: the CPU really stands still
        //
        // Wait a long time: x1 must not change.
        // =====================================================

        $display("\nTEST 2: halted CPU stands still");
        x1_before = x1();
        repeat (2000) @(posedge clk);
        check(x1() == x1_before, "x1 did not change while halted");


        // =====================================================
        // TEST 3: step 6 times
        //
        // Each "s" runs exactly one instruction:
        //   at 0x40004 (addi): x1 + 1, next PC 0x40008
        //   at 0x40008 (jal):  x1 same, next PC 0x40004
        // =====================================================

        $display("\nTEST 3: step");
        for (int k = 0; k < 6; k++) begin
            x1_before = x1();
            type_text("s");
            expect_reply("STEP", new_pc);

            if (pc == 32'h0004_0004) begin
                check(new_pc == 32'h0004_0008, "addi stepped, next PC 0x40008");
                check(x1() == x1_before + 1,   "x1 went up by 1");
            end
            else begin
                check(new_pc == 32'h0004_0004, "jal stepped, next PC 0x40004");
                check(x1() == x1_before,       "x1 unchanged");
            end

            pc = new_pc;
        end


        // =====================================================
        // TEST 4: print the PC
        //
        // Type "p". The answer is the same PC as after the last
        // step.
        // =====================================================

        $display("\nTEST 4: print PC");
        type_text("p");
        expect_reply("PC  ", value);
        check(value == pc, "printed PC = PC after last step");


        // =====================================================
        // TEST 5: breakpoint on an instruction that never runs
        //
        // 0x4000C comes right after the jal. The CPU fetches it
        // in every loop (before it knows about the jump), but
        // it is never executed. So the debugger must NOT stop.
        // =====================================================

        $display("\nTEST 5: breakpoint on 0x4000C (never executed)");
        type_text("b4000c\r");
        expect_reply("SET ", value);
        check(value == 32'h0004_000C, "breakpoint set to 0x4000C");

        x1_before = x1();
        type_text("c");
        expect_reply("RUN ", value);
        expect_no_reply(3000);
        check(x1() > x1_before, "loop kept running (x1 went up)");

        type_text("h");
        expect_reply("HALT", pc);

        type_text("d4000c\r");
        expect_reply("DEL ", value);
        check(value == 32'h0004_000C, "breakpoint 0x4000C deleted");


        // =====================================================
        // TEST 6: breakpoint on the jal (0x40008)
        //
        // Type "c": the CPU runs until the jal is next.
        // Type "c" again: exactly one more loop, so x1 is
        // exactly 1 higher at the next stop.
        // =====================================================

        $display("\nTEST 6: breakpoint on 0x40008");
        type_text("b40008\r");
        expect_reply("SET ", value);
        check(value == 32'h0004_0008, "breakpoint set to 0x40008");

        type_text("c");
        expect_reply("RUN ", value);
        expect_reply("BRK ", pc);
        check(pc == 32'h0004_0008, "stopped at 0x40008");
        check(halted_led() == 1'b1, "LED15 on (halted)");

        x1_before = x1();
        type_text("c");
        expect_reply("RUN ", value);
        expect_reply("BRK ", pc);
        check(pc == 32'h0004_0008, "stopped at 0x40008 again");
        check(x1() == x1_before + 1, "exactly one loop: x1 went up by 1");


        // =====================================================
        // TEST 7: step away from the breakpoint
        //
        // Standing on the breakpoint, "s" runs the jal.
        // =====================================================

        $display("\nTEST 7: step from the breakpoint");
        type_text("s");
        expect_reply("STEP", pc);
        check(pc == 32'h0004_0004, "jal stepped, next PC 0x40004");


        // =====================================================
        // TEST 8: delete the breakpoint
        //
        // After "d40008" and "c" the CPU runs without stopping.
        // =====================================================

        $display("\nTEST 8: delete breakpoint");
        type_text("d40008\r");
        expect_reply("DEL ", value);
        check(value == 32'h0004_0008, "breakpoint 0x40008 deleted");

        type_text("c");
        expect_reply("RUN ", value);
        expect_no_reply(3000);

        type_text("h");
        expect_reply("HALT", pc);


        // =====================================================
        // TEST 9: two breakpoints, on both loop instructions
        //
        // Breakpoints on 0x40004 (addi) and 0x40008 (jal).
        // Every "c" runs exactly one instruction and stops at
        // the other breakpoint:
        //   standing on 0x40004: addi runs, x1 + 1, stop at 0x40008
        //   standing on 0x40008: jal runs, x1 same, stop at 0x40004
        // =====================================================

        $display("\nTEST 9: two breakpoints");
        type_text("b40004\r");
        expect_reply("SET ", value);
        type_text("b40008\r");
        expect_reply("SET ", value);

        for (int k = 0; k < 4; k++) begin
            x1_before = x1();
            type_text("c");
            expect_reply("RUN ", value);
            expect_reply("BRK ", new_pc);

            if (pc == 32'h0004_0004) begin
                check(new_pc == 32'h0004_0008, "addi ran, stopped at 0x40008");
                check(x1() == x1_before + 1,   "x1 went up by 1");
            end
            else begin
                check(new_pc == 32'h0004_0004, "jal ran, stopped at 0x40004");
                check(x1() == x1_before,       "x1 unchanged");
            end

            pc = new_pc;
        end


        // =====================================================
        // TEST 10: all 4 slots, FULL, NONE, delete all
        //
        // 2 slots are used (0x40004, 0x40008).
        //   b40004 again   -> SET, but uses no new slot
        //   b50000, b50004 -> SET (now all 4 used)
        //   b50008         -> FULL
        //   d50008         -> NONE (it was never added)
        //   d alone        -> CLR, then the CPU runs freely
        // =====================================================

        $display("\nTEST 10: full, none, delete all");
        type_text("b40004\r");
        expect_reply("SET ", value);
        type_text("b50000\r");
        expect_reply("SET ", value);
        type_text("b50004\r");
        expect_reply("SET ", value);
        check(value == 32'h0005_0004, "4th breakpoint set");

        type_text("b50008\r");
        expect_reply("FULL", value);
        check(value == 32'h0005_0008, "5th breakpoint refused");

        type_text("d50008\r");
        expect_reply("NONE", value);
        check(value == 32'h0005_0008, "no breakpoint at 0x50008 to delete");

        type_text("d\r");
        expect_reply("CLR ", value);

        x1_before = x1();
        type_text("c");
        expect_reply("RUN ", value);
        expect_no_reply(3000);
        check(x1() > x1_before, "no breakpoints left: loop runs");

        type_text("h");
        expect_reply("HALT", pc);


        // =====================================================
        // TEST 11: debug mode off
        //
        // SW15 off: the debugger lets go, the CPU runs on its
        // own (even though it was halted).
        // =====================================================

        $display("\nTEST 11: debug mode off");
        x1_before = x1();
        switches_async[15] = 1'b0;
        repeat (500) @(posedge clk);
        check(x1() > x1_before, "CPU runs again (x1 went up)");
        check(halted_led() == 1'b0, "LED15 shows the program again (off)");


        $display("");
        $display("======================================");
        $display("ALL DEBUGGER TESTS PASSED");
        $display("======================================");

        $finish();
    end

endmodule
