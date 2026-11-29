// =============================================================
// DEBUG UNIT
//
// Lets you halt the CPU, step one instruction at a time and
// stop at up to 4 breakpoints.
//
// How it works:
//
//   CPU fetch port ---> [ DEBUG UNIT ] ---> RAM
//
// The debug unit sits on the fetch bus, between the CPU and
// the RAM. It decides whether a fetch request is passed on
// to the RAM ("gate open") or held back ("gate closed").
//
//   gate open   -> the CPU runs normally
//   gate closed -> the CPU gets no new instructions and waits,
//                  just like with a slow memory. Instructions
//                  already inside the pipeline still finish.
//
// So the CPU itself does not need any debug logic.
//
// The address the CPU is fetching is the PC of the next
// instruction. This is the PC that is reported.
//
// Commands come from debug_uart (one-cycle pulses), replies
// go back to debug_uart.
//
// Registers: after every step, and on "r", the 32 registers
// are sent, one line each. The pipeline is empty at that
// moment, so every instruction before has written its result:
// the values are exactly the ones at this PC.
// =============================================================

module debug_unit (
    input logic clk,
    input logic rst,

    // 1 = debug mode on (switch SW15). 0 = gate always open.
    input logic debug_mode,

    // Fetch bus: CPU side and RAM side
    wishbone_interface.slave  cpu_fetch,
    wishbone_interface.master ram_fetch,

    // 1 = no instruction left inside the pipeline
    input logic pipeline_empty,

    // Commands (each one is a pulse of one clock cycle)
    input logic        cmd_halt,
    input logic        cmd_step,
    input logic        cmd_continue,
    input logic        cmd_set_break,     // add a breakpoint at address_in
    input logic        cmd_clear_break,   // delete the breakpoint at address_in
    input logic        cmd_clear_all,     // delete all breakpoints
    input logic        cmd_print_pc,
    input logic        cmd_print_registers,
    input logic [31:0] address_in,        // address typed after "b" or "d"

    // 1 = debug_uart can take the next reply now
    input logic        reply_ready,

    // Read one register of the CPU (for the register lines)
    output logic [4:0]  register_address_out,
    input  logic [31:0] register_data_in,

    // Reply: "send this word and this number" (pulse)
    output logic        reply_out,
    output logic [31:0] reply_word_out,     // 4 ASCII letters, e.g. "HALT"
    output logic [31:0] reply_value_out,    // shown as 8 hex digits

    // 1 = CPU is halted (for an LED)
    output logic halted_out
);

    // =========================================================
    // The PC of the next instruction
    //
    // The fetch bus uses word addresses, so add 2 zero bits
    // to get the byte address.
    // =========================================================

    logic [31:0] next_pc;
    assign next_pc = {cpu_fetch.adr[29:0], 2'b00};

    // The typed address, rounded down to a whole instruction
    // (instructions are 4 bytes, so the lowest 2 bits are 0)
    logic [31:0] typed_address;
    assign typed_address = {address_in[31:2], 2'b00};


    // =========================================================
    // States
    //
    //   RUN        gate open, CPU runs
    //   STOPPING   gate closed, wait until the pipeline is empty
    //   HALTED     gate closed, CPU stands still
    //   STEP_GO    gate open for one cycle: one instruction in
    //   STEP_WAIT  gate closed, wait until that one is done
    //   RESUME_GO  gate open for one cycle, then RUN
    //              (so we can leave a breakpoint we stand on)
    //   SEND_REGS  gate closed, send the 32 register lines,
    //              then back to HALTED
    // =========================================================

    typedef enum logic [2:0] {
        RUN,
        STOPPING,
        HALTED,
        STEP_GO,
        STEP_WAIT,
        RESUME_GO,
        SEND_REGS
    } state_t;

    state_t state;

    logic stopped_by_break;   // 1 = STOPPING because of a breakpoint

    // Sending the registers still counts as halted (LED stays on)
    assign halted_out = (state == HALTED) || (state == SEND_REGS);


    // =========================================================
    // Register lines
    //
    // register_index counts 0 to 31 while the lines are sent.
    // The register file answers with the value of that
    // register right away (no clock cycle needed).
    // =========================================================

    logic [4:0] register_index;
    assign register_address_out = register_index;

    // The name at the start of the line, 4 letters long:
    //   5  -> "x5  "
    //   31 -> "x31 "
    function automatic logic [31:0] register_name(input logic [4:0] n);
        logic [7:0] number;
        logic [7:0] tens;
        logic [7:0] ones;
        number = {3'b0, n};
        tens   = "0" + number / 8'd10;
        ones   = "0" + number % 8'd10;
        if (number < 8'd10) return {"x", ones, " ", " "};
        else                return {"x", tens, ones, " "};
    endfunction


    // =========================================================
    // Breakpoints: 4 slots
    //
    // Each slot holds one address. "used" says if the slot
    // holds a breakpoint or is empty.
    // =========================================================

    localparam int NUM_BREAKS = 4;
    localparam int SLOT_BITS  = $clog2(NUM_BREAKS);

    logic        break_used    [NUM_BREAKS];   // 1 = slot holds a breakpoint
    logic [31:0] break_address [NUM_BREAKS];   // its address


    // =========================================================
    // Look through the 4 slots
    //
    //   break_hit     the CPU wants to fetch a breakpoint
    //                 address -> stop BEFORE that instruction
    //                 gets into the pipeline
    //
    //   typed_found   the typed address is already a breakpoint
    //   typed_slot    ... in this slot (for "d")
    //
    //   free_found    there is an empty slot
    //   free_slot     ... the first one (for "b")
    // =========================================================

    logic                 break_hit;
    logic                 typed_found;
    logic [SLOT_BITS-1:0] typed_slot;
    logic                 free_found;
    logic [SLOT_BITS-1:0] free_slot;

    always_comb begin
        break_hit   = 1'b0;
        typed_found = 1'b0;
        typed_slot  = '0;
        free_found  = 1'b0;
        free_slot   = '0;

        for (int i = 0; i < NUM_BREAKS; i++) begin

            if (break_used[i] && break_address[i] == next_pc)
                break_hit = 1'b1;

            if (break_used[i] && break_address[i] == typed_address) begin
                typed_found = 1'b1;
                typed_slot  = SLOT_BITS'(i);
            end

            if (!break_used[i] && !free_found) begin
                free_found = 1'b1;
                free_slot  = SLOT_BITS'(i);
            end
        end
    end


    // =========================================================
    // The gate
    // =========================================================

    logic gate_open;

    always_comb begin
        case (state)
            RUN:       gate_open = !break_hit;
            STEP_GO:   gate_open = 1'b1;
            RESUME_GO: gate_open = 1'b1;
            default:   gate_open = 1'b0;
        endcase

        if (!debug_mode)
            gate_open = 1'b1;
    end

    // CPU -> RAM: pass everything, but only request when open
    assign ram_fetch.cyc      = cpu_fetch.cyc;
    assign ram_fetch.stb      = cpu_fetch.stb && gate_open;
    assign ram_fetch.adr      = cpu_fetch.adr;
    assign ram_fetch.sel      = cpu_fetch.sel;
    assign ram_fetch.we       = cpu_fetch.we;
    assign ram_fetch.dat_mosi = cpu_fetch.dat_mosi;

    // RAM -> CPU: pass the answer back unchanged
    assign cpu_fetch.ack      = ram_fetch.ack;
    assign cpu_fetch.err      = ram_fetch.err;
    assign cpu_fetch.dat_miso = ram_fetch.dat_miso;


    // =========================================================
    // State machine
    // =========================================================

    // Reply words (4 ASCII letters each)
    localparam logic [31:0] WORD_HALT = "HALT";
    localparam logic [31:0] WORD_STEP = "STEP";
    localparam logic [31:0] WORD_BRK  = "BRK ";
    localparam logic [31:0] WORD_RUN  = "RUN ";
    localparam logic [31:0] WORD_SET  = "SET ";   // breakpoint added
    localparam logic [31:0] WORD_FULL = "FULL";   // all 4 slots in use
    localparam logic [31:0] WORD_DEL  = "DEL ";   // breakpoint deleted
    localparam logic [31:0] WORD_NONE = "NONE";   // no breakpoint at that address
    localparam logic [31:0] WORD_CLR  = "CLR ";   // all breakpoints deleted
    localparam logic [31:0] WORD_PC   = "PC  ";

    always_ff @(posedge clk) begin

        // No reply unless set below
        reply_out <= 1'b0;

        if (rst || !debug_mode) begin
            state            <= RUN;
            stopped_by_break <= 1'b0;
            register_index   <= 5'd0;
            for (int i = 0; i < NUM_BREAKS; i++) begin
                break_used[i]    <= 1'b0;
                break_address[i] <= 32'b0;
            end
        end

        else begin

            // -------------------------------------------------
            // Breakpoint commands work in every state, except
            // while the register lines are being sent (their
            // answer would get mixed into the list).
            // -------------------------------------------------

            // "b": add a breakpoint
            if (cmd_set_break && state != SEND_REGS) begin
                reply_out       <= 1'b1;
                reply_value_out <= typed_address;

                if (typed_found) begin
                    // Already a breakpoint: nothing to do
                    reply_word_out <= WORD_SET;
                end
                else if (free_found) begin
                    // Put it into the first empty slot
                    break_used[free_slot]    <= 1'b1;
                    break_address[free_slot] <= typed_address;
                    reply_word_out           <= WORD_SET;
                end
                else begin
                    // No empty slot left
                    reply_word_out <= WORD_FULL;
                end
            end

            // "d" + address: delete that breakpoint
            if (cmd_clear_break && state != SEND_REGS) begin
                reply_out       <= 1'b1;
                reply_value_out <= typed_address;

                if (typed_found) begin
                    break_used[typed_slot] <= 1'b0;
                    reply_word_out         <= WORD_DEL;
                end
                else begin
                    reply_word_out <= WORD_NONE;
                end
            end

            // "d" alone: delete all breakpoints
            if (cmd_clear_all && state != SEND_REGS) begin
                for (int i = 0; i < NUM_BREAKS; i++)
                    break_used[i] <= 1'b0;
                reply_out       <= 1'b1;
                reply_word_out  <= WORD_CLR;
                reply_value_out <= 32'b0;
            end

            // "p": print the PC
            if (cmd_print_pc && state != SEND_REGS) begin
                reply_out       <= 1'b1;
                reply_word_out  <= WORD_PC;
                reply_value_out <= next_pc;
            end

            // -------------------------------------------------
            // Halt / step / continue
            // -------------------------------------------------
            case (state)

                // CPU runs. Stop on "h" or at a breakpoint.
                RUN: begin
                    if (cmd_halt) begin
                        state            <= STOPPING;
                        stopped_by_break <= 1'b0;
                    end
                    else if (break_hit) begin
                        state            <= STOPPING;
                        stopped_by_break <= 1'b1;
                    end
                end

                // Gate is closed. Wait until the instructions that
                // are still in the pipeline have finished.
                STOPPING: begin
                    if (pipeline_empty) begin

                        // The breakpoint address was only fetched
                        // "by mistake": an older instruction (a
                        // jump or branch) went somewhere else.
                        // The breakpoint was not really reached,
                        // so keep running.
                        if (stopped_by_break && !break_hit) begin
                            state <= RUN;
                        end

                        else begin
                            state           <= HALTED;
                            reply_out       <= 1'b1;
                            reply_word_out  <= stopped_by_break ? WORD_BRK : WORD_HALT;
                            reply_value_out <= next_pc;
                        end
                    end
                end

                // CPU stands still. Wait for "s", "c" or "r".
                HALTED: begin
                    if (cmd_step) begin
                        state <= STEP_GO;
                    end
                    else if (cmd_print_registers) begin
                        state          <= SEND_REGS;
                        register_index <= 5'd0;
                    end
                    else if (cmd_continue) begin
                        state           <= RESUME_GO;
                        reply_out       <= 1'b1;
                        reply_word_out  <= WORD_RUN;
                        reply_value_out <= next_pc;
                    end
                end

                // Gate open for exactly one cycle: one instruction
                // is fetched.
                STEP_GO: begin
                    state <= STEP_WAIT;
                end

                // Wait until that instruction has finished, then
                // report where the CPU is now, followed by the
                // registers.
                STEP_WAIT: begin
                    if (pipeline_empty) begin
                        state           <= SEND_REGS;
                        register_index  <= 5'd0;
                        reply_out       <= 1'b1;
                        reply_word_out  <= WORD_STEP;
                        reply_value_out <= next_pc;
                    end
                end

                // Send one register line each time debug_uart
                // is ready for it: x0 first, x31 last.
                SEND_REGS: begin
                    if (reply_ready) begin
                        reply_out       <= 1'b1;
                        reply_word_out  <= register_name(register_index);
                        reply_value_out <= register_data_in;

                        if (register_index == 5'd31)
                            state <= HALTED;
                        else
                            register_index <= register_index + 5'd1;
                    end
                end

                // Gate open for one cycle without the breakpoint
                // check, so we can leave the breakpoint address.
                RESUME_GO: begin
                    state <= RUN;
                end

                default: state <= RUN;

            endcase
        end
    end

endmodule
