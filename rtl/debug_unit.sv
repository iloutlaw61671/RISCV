// =============================================================
// DEBUG UNIT
//
// Lets you halt the CPU, step one instruction at a time and
// stop at a breakpoint.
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
    input logic        cmd_set_break,
    input logic        cmd_clear_break,
    input logic        cmd_print_pc,
    input logic [31:0] break_address_in,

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
    // =========================================================

    typedef enum logic [2:0] {
        RUN,
        STOPPING,
        HALTED,
        STEP_GO,
        STEP_WAIT,
        RESUME_GO
    } state_t;

    state_t state;

    logic        break_enabled;
    logic [31:0] break_address;
    logic        stopped_by_break;   // 1 = STOPPING because of the breakpoint

    assign halted_out = (state == HALTED);


    // =========================================================
    // Breakpoint check
    //
    // The CPU wants to fetch the breakpoint address -> stop
    // BEFORE that instruction gets into the pipeline.
    // =========================================================

    logic break_hit;
    assign break_hit = break_enabled && (next_pc == break_address);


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
    localparam logic [31:0] WORD_SET  = "SET ";
    localparam logic [31:0] WORD_DEL  = "DEL ";
    localparam logic [31:0] WORD_PC   = "PC  ";

    always_ff @(posedge clk) begin

        // No reply unless set below
        reply_out <= 1'b0;

        if (rst || !debug_mode) begin
            state            <= RUN;
            break_enabled    <= 1'b0;
            break_address    <= 32'b0;
            stopped_by_break <= 1'b0;
        end

        else begin

            // -------------------------------------------------
            // Breakpoint commands work in every state
            // -------------------------------------------------
            if (cmd_set_break) begin
                break_enabled   <= 1'b1;
                break_address   <= {break_address_in[31:2], 2'b00};
                reply_out       <= 1'b1;
                reply_word_out  <= WORD_SET;
                reply_value_out <= {break_address_in[31:2], 2'b00};
            end

            if (cmd_clear_break) begin
                break_enabled   <= 1'b0;
                reply_out       <= 1'b1;
                reply_word_out  <= WORD_DEL;
                reply_value_out <= break_address;
            end

            if (cmd_print_pc) begin
                reply_out       <= 1'b1;
                reply_word_out  <= WORD_PC;
                reply_value_out <= next_pc;
            end

            // -------------------------------------------------
            // Halt / step / continue
            // -------------------------------------------------
            case (state)

                // CPU runs. Stop on "h" or at the breakpoint.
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
                        if (stopped_by_break && next_pc != break_address) begin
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

                // CPU stands still. Wait for "s" or "c".
                HALTED: begin
                    if (cmd_step) begin
                        state <= STEP_GO;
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
                // report where the CPU is now.
                STEP_WAIT: begin
                    if (pipeline_empty) begin
                        state           <= HALTED;
                        reply_out       <= 1'b1;
                        reply_word_out  <= WORD_STEP;
                        reply_value_out <= next_pc;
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
