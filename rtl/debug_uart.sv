// =============================================================
// DEBUG UART
//
// The "keyboard and screen" of the debugger. It reads the
// commands you type in a serial terminal and sends back the
// answers of the debug unit.
//
// Commands (type them in the terminal):
//
//   h          halt the CPU
//   s          step: run one instruction
//   c          continue running
//   b400b0     add a breakpoint at address 0x400b0, finish
//              with Enter (hex, 1 to 8 digits). Up to 4.
//   d400b0     delete the breakpoint at 0x400b0, finish with
//              Enter
//   d          (then Enter, no address) delete all breakpoints
//   p          print the PC
//   r          print all 32 registers (only while halted)
//
// Every answer is one line: a word and a hex number, e.g.
//
//   HALT 000400B0     CPU halted, next instruction at 0x400B0
//   STEP 000400B4     one step done, next instruction 0x400B4
//   BRK  00040108     breakpoint reached
//   RUN  000400B4     CPU is running again
//   SET  00040108     breakpoint added
//   FULL 00040108     not added: all 4 breakpoints in use
//   DEL  00040108     breakpoint deleted
//   NONE 00040108     not deleted: there is no breakpoint there
//   CLR  00000000     all breakpoints deleted
//   PC   000400B4     answer to "p"
//
// "r" answers with 32 lines: one per register, from x0 to
// x31, e.g.
//
//   x0   00000000
//   x1   0000002A
//   ...
//   x31  00000000
// =============================================================

module debug_uart #(
    parameter int CLKS_PER_BIT
) (
    input logic clk,
    input logic rst,

    // Serial lines
    input  logic rx_serial_in,
    output logic tx_serial_out,

    // Commands to the debug unit (one-cycle pulses)
    output logic        cmd_halt,
    output logic        cmd_step,
    output logic        cmd_continue,
    output logic        cmd_set_break,
    output logic        cmd_clear_break,   // "d" + address
    output logic        cmd_clear_all,     // "d" alone
    output logic        cmd_print_pc,
    output logic        cmd_print_registers,
    output logic [31:0] address_out,       // address typed after "b" or "d"

    // Reply from the debug unit
    input logic        reply_in,
    input logic [31:0] reply_word_in,
    input logic [31:0] reply_value_in,

    // 1 = a new reply can be taken now without losing one.
    // The debug unit uses this to send the 32 register lines
    // one after the other.
    output logic       reply_ready_out
);

    // =========================================================
    // Receive: one byte at a time
    // =========================================================

    logic [7:0] rx_byte;
    logic       rx_done;
    logic       rx_error;

    uart_rx #(
        .CLKS_PER_BIT(CLKS_PER_BIT)
    ) receiver (
        .clk(clk),
        .rst(rst),
        .rx_serial_in(rx_serial_in),
        .rx_byte_out(rx_byte),
        .rx_done_out(rx_done),
        .rx_error_out(rx_error)
    );

    // A new, error-free byte has arrived
    logic got_byte;
    assign got_byte = rx_done && !rx_error;


    // =========================================================
    // Hex helpers
    // =========================================================

    // Is this ASCII character a hex digit (0-9, a-f, A-F)?
    function automatic logic is_hex(input logic [7:0] c);
        return (c >= "0" && c <= "9") || (c >= "a" && c <= "f") || (c >= "A" && c <= "F");
    endfunction

    // ASCII hex digit -> its value 0..15
    //   "0".."9" are 0x30..0x39: the low 4 bits are the value
    //   "a".."f" are 0x61..0x66, "A".."F" are 0x41..0x46:
    //   the low 4 bits are 1..6, so add 9 to get 10..15
    function automatic logic [3:0] hex_value(input logic [7:0] c);
        if (c <= "9") return c[3:0];
        else          return c[3:0] + 4'd9;
    endfunction

    // Value 0..15 -> ASCII hex digit (upper case)
    //   0..9   -> 0x30 + v  ("0".."9")
    //   10..15 -> 0x37 + v  ("A".."F", because "A" = 0x41 = 0x37 + 10)
    function automatic logic [7:0] hex_char(input logic [3:0] v);
        if (v < 4'd10) return 8'h30 + {4'b0, v};
        else           return 8'h37 + {4'b0, v};
    endfunction


    // =========================================================
    // Command decoder
    //
    // Normally every byte is one command letter.
    // After "b" or "d" we collect hex digits until Enter.
    // =========================================================

    logic        reading_address;   // 1 = after "b" or "d", collecting digits
    logic [7:0]  address_command;   // the letter that started it: "b" or "d"
    logic        got_digit;         // 1 = at least one digit typed
    logic [31:0] address;           // digits collected so far

    always_ff @(posedge clk) begin

        // All commands are pulses: 0 unless set below
        cmd_halt        <= 1'b0;
        cmd_step        <= 1'b0;
        cmd_continue    <= 1'b0;
        cmd_set_break   <= 1'b0;
        cmd_clear_break <= 1'b0;
        cmd_clear_all   <= 1'b0;
        cmd_print_pc    <= 1'b0;
        cmd_print_registers <= 1'b0;

        if (rst) begin
            reading_address <= 1'b0;
            address_command <= 8'b0;
            got_digit       <= 1'b0;
            address         <= 32'b0;
            address_out     <= 32'b0;
        end

        else if (got_byte) begin

            if (reading_address) 
            begin
                // Hex digit: add it at the right end
                if (is_hex(rx_byte))
                 begin
                    address   <= {address[27:0], hex_value(rx_byte)};
                    got_digit <= 1'b1;
                 end

                // Enter: the command is complete
                else if (rx_byte == 8'h0D || rx_byte == 8'h0A)
                 begin
                    reading_address <= 1'b0;
                    address_out     <= address;

                    if (address_command == "b") 
                    begin
                        if (got_digit) cmd_set_break <= 1'b1;   // "b" + Enter alone does nothing
                    end
                    else 
                    begin
                        if (got_digit) cmd_clear_break <= 1'b1; // "d400b0": delete one
                        else           cmd_clear_all   <= 1'b1; // "d": delete all
                    end
                end

                // Anything else: forget the half-typed command
                else begin
                    reading_address <= 1'b0;
                end
            end

            else begin
                case (rx_byte)
                    "h": cmd_halt     <= 1'b1;
                    "s": cmd_step     <= 1'b1;
                    "c": cmd_continue <= 1'b1;
                    "p": cmd_print_pc <= 1'b1;
                    "r": cmd_print_registers <= 1'b1;
                    "b", "d": begin
                        reading_address <= 1'b1;
                        address_command <= rx_byte;
                        got_digit       <= 1'b0;
                        address         <= 32'b0;
                    end
                    default: ;   // unknown letters (and Enter) are ignored
                endcase
            end
        end
    end


    // =========================================================
    // Reply sender
    //
    // Sends one answer as a line of 15 bytes:
    //   4 letters, a space, 8 hex digits, "\r\n"
    // e.g. "HALT 000400B0\r\n"
    //
    // It has two parts:
    //
    //   Mailbox     holds the next answer until the sender is
    //               free. Needed because an answer can arrive
    //               while a line is still being sent (example:
    //               "c" answers "RUN", and a breakpoint is hit
    //               while "RUN" is still going out).
    //
    //   Sender      a state machine that sends the line, one
    //               byte after the other, through uart_tx.
    // =========================================================

    localparam int LINE_LENGTH = 15;


    // ---------------------------------------------------------
    // The line that is being sent right now
    //
    // line_word and line_value stay the same for all 15 bytes.
    // byte_index says which byte of the line is next (0 to 14).
    // ---------------------------------------------------------

    logic [31:0] line_word;
    logic [31:0] line_value;
    logic [3:0]  byte_index;

    // The byte at position byte_index of the line
    logic [7:0] line_byte;

    always_comb
    begin
        case (byte_index)
            4'd0:    line_byte = line_word[31:24];
            4'd1:    line_byte = line_word[23:16];
            4'd2:    line_byte = line_word[15:8];
            4'd3:    line_byte = line_word[7:0];
            4'd4:    line_byte = " ";
            4'd5:    line_byte = hex_char(line_value[31:28]);
            4'd6:    line_byte = hex_char(line_value[27:24]);
            4'd7:    line_byte = hex_char(line_value[23:20]);
            4'd8:    line_byte = hex_char(line_value[19:16]);
            4'd9:    line_byte = hex_char(line_value[15:12]);
            4'd10:   line_byte = hex_char(line_value[11:8]);
            4'd11:   line_byte = hex_char(line_value[7:4]);
            4'd12:   line_byte = hex_char(line_value[3:0]);
            4'd13:   line_byte = 8'h0D;   // "\r"
            default: line_byte = 8'h0A;   // "\n"
        endcase
    end


    // ---------------------------------------------------------
    // Sender states
    //
    //   IDLE        nothing to send. When the mailbox has an
    //               answer, take it out and copy it into the
    //               line.
    //   SEND_BYTE   give the next byte to uart_tx (one cycle)
    //   WAIT_BYTE   wait until uart_tx has sent it, then go to
    //               the next byte, or back to IDLE after the
    //               last one
    // ---------------------------------------------------------

    typedef enum logic [1:0] {
        IDLE,
        SEND_BYTE,
        WAIT_BYTE
    } sender_state_t;

    sender_state_t sender_state;

    // Mailbox: the next answer to send
    logic        mailbox_full;
    logic [31:0] mailbox_word;
    logic [31:0] mailbox_value;


    // ---------------------------------------------------------
    // uart_tx: sends one byte on the serial line
    //
    //   tx_start   1 for one cycle: "send line_byte now"
    //   tx_done    1 for one cycle when the byte is sent
    // ---------------------------------------------------------

    logic tx_start;
    logic tx_done;

    uart_tx #(
        .CLKS_PER_BIT(CLKS_PER_BIT)
    ) transmitter (
        .clk(clk),
        .rst(rst),
        .tx_start_in(tx_start),
        .tx_byte_in(line_byte),
        .tx_serial_out(tx_serial_out),
        .tx_done_out(tx_done),
        .tx_active_out()        // not needed: SEND_BYTE only comes when uart_tx is free
    );


    // ---------------------------------------------------------
    // Sender state machine (with the mailbox)
    // ---------------------------------------------------------

    always_ff @(posedge clk)
    begin
        if (rst)
        begin
            sender_state  <= IDLE;
            byte_index    <= 4'd0;
            line_word     <= 32'b0;
            line_value    <= 32'b0;
            mailbox_full  <= 1'b0;
            mailbox_word  <= 32'b0;
            mailbox_value <= 32'b0;
        end

        else
        begin
            case (sender_state)

                // An answer is waiting: take it out of the
                // mailbox and start with the first byte.
                IDLE:
                begin
                    if (mailbox_full)
                    begin
                        line_word    <= mailbox_word;
                        line_value   <= mailbox_value;
                        mailbox_full <= 1'b0;
                        byte_index   <= 4'd0;
                        sender_state <= SEND_BYTE;
                    end
                end

                // uart_tx takes the byte in this cycle
                // (tx_start is 1 in SEND_BYTE, see below).
                SEND_BYTE:
                begin
                    sender_state <= WAIT_BYTE;
                end

                // Wait until the byte is out. Then the next
                // byte, or done after the last one ("\n").
                WAIT_BYTE:
                begin
                    if (tx_done)
                    begin
                        if (byte_index == 4'(LINE_LENGTH - 1))
                        begin
                            sender_state <= IDLE;
                        end
                        else
                        begin
                            byte_index   <= byte_index + 4'd1;
                            sender_state <= SEND_BYTE;
                        end
                    end
                end

                default:
                begin
                    sender_state <= IDLE;
                end

            endcase

            // A new answer from the debug unit goes into the
            // mailbox. This comes after the case on purpose:
            // if an answer arrives in the same cycle that IDLE
            // empties the mailbox, the new answer is kept.
            if (reply_in)
            begin
                mailbox_full  <= 1'b1;
                mailbox_word  <= reply_word_in;
                mailbox_value <= reply_value_in;
            end
        end
    end


    // ---------------------------------------------------------
    // Outputs of the sender, per state
    // ---------------------------------------------------------

    always_comb
    begin
        case (sender_state)
            SEND_BYTE: tx_start = 1'b1;   // send line_byte now
            default:   tx_start = 1'b0;
        endcase
    end

    // Tells the debug unit: "you can send me the next line now".
    // Used while sending the 32 register lines, so none is lost.
    //
    // Ready when:
    //   !mailbox_full   the mailbox has room
    //   !reply_in       no line is on its way right now
    //                   (a line takes one cycle to land in the
    //                   mailbox, so the mailbox still looks
    //                   empty in that cycle)
    assign reply_ready_out = !mailbox_full && !reply_in;

endmodule
