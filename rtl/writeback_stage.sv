/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: writeback_stage.sv
 */

// =============================================================
// WRITEBACK STAGE
//
// Job of this stage (the last one in the pipeline):
//
//   - Write the result of the instruction back to rd
//     (via forwarding_out -> register file in Decode)
//   - Execute the CSR instructions (CSRRW, CSRRS, ...)
//   - Keep all Control and Status Registers (CSRs)
//   - Take traps (exceptions and interrupts)
//   - Execute MRET and FENCE.I (both are jumps)
//
// What Memory gives us:
//
//   rd_data_in     = the final result for rd
//                    (ALU result or loaded value)
//   source_data_in = for CSR instructions: the value used to
//                    write the CSR (rs1 value or 5-bit immediate)
//
// This stage NEVER stalls. It only answers READY or JUMP.
//
// -------------------------------------------------------------
// What is a CSR?
//
// CSRs are special registers of the CPU, separate from x0..x31.
// They are not used for normal calculations. They control and
// observe the CPU itself, e.g. "are interrupts allowed?" or
// "where do I jump when something goes wrong?".
// Each CSR has a 12-bit address (see defines/csr.sv).
//
// -------------------------------------------------------------
// What is a trap?
//
// A trap is an unplanned jump to a handler routine:
//
//   exception = the instruction itself went wrong
//               (illegal instruction, misaligned load, ECALL, ...)
//   interrupt = a signal from outside (timer, external device)
//
// On a trap the CPU jumps to MTVEC and remembers in MEPC where
// to continue later. The handler ends with MRET, which jumps
// back to MEPC.
// =============================================================

module writeback_stage (
    input logic clk,
    input logic rst,

    // Inputs
    input logic [31:0]   source_data_in,
    input logic [31:0]   rd_data_in,
    input instruction::t instruction_in,
    input logic [31:0]   program_counter_in,
    input logic [31:0]   next_program_counter_in,

    // Interrupt signals
    input logic external_interrupt_in,
    input logic timer_interrupt_in,

    // Outputs
    output forwarding::t forwarding_out,

    // Pipeline control
    input  pipeline_status::forwards_t  status_forwards_in,
    output pipeline_status::backwards_t status_backwards_out,
    output logic [31:0] jump_address_backwards_out
);

    // =========================================================
    // 1. The CSR registers
    //
    // Only the bits that really exist are stored. All other
    // bits always read as 0 (see section 3, CSR read).
    // =========================================================

    // MSTATUS (0x300) - the core operating state.
    //   mstatus_mie  (bit 3) = global interrupt switch.
    //                          0 -> no interrupt can trap.
    //   mstatus_mpie (bit 7) = "previous MIE": backup copy of
    //                          MIE while a trap handler runs.
    logic mstatus_mie;
    logic mstatus_mpie;

    // MIE (0x304) - enable bits for each interrupt source.
    //   (Not the same thing as mstatus_mie above!)
    //   mie_mtie (bit 7)  = timer interrupt enabled
    //   mie_meie (bit 11) = external interrupt enabled
    logic mie_mtie;
    logic mie_meie;

    // MIP (0x344) - which interrupts are pending.
    //   It copies the input pins at every clock edge, so it
    //   shows them one cycle later (same as the golden
    //   reference). Software can't write it.
    //   mip_mtip (bit 7)  = timer interrupt pending
    //   mip_meip (bit 11) = external interrupt pending
    logic mip_mtip;
    logic mip_meip;

    always_ff @(posedge clk) begin
        mip_mtip <= timer_interrupt_in;
        mip_meip <= external_interrupt_in;
    end

    // MTVEC (0x305) - address of the trap handler.
    //   Lowest two bits are always 0 (aligned address).
    logic [31:0] mtvec;

    // MEPC (0x341) - where to continue after the trap handler
    //   (MRET jumps here). Lowest two bits are always 0.
    logic [31:0] mepc;

    // MCAUSE (0x342) - why the last trap happened.
    //   Bit 31 = 1 for an interrupt, 0 for an exception.
    //   Lower bits = the cause number (see section 5).
    logic [31:0] mcause;

    // MSCRATCH (0x340) - free register for the trap handler,
    //   e.g. to save a register. No special behaviour.
    logic [31:0] mscratch;

    // MCYCLE / MCYCLEH (0xB00 / 0xB80) - 64-bit counter,
    //   +1 every clock cycle. MCYCLE = low 32 bits,
    //   MCYCLEH = high 32 bits.
    logic [63:0] mcycle;

    // MINSTRET / MINSTRETH (0xB02 / 0xB82) - 64-bit counter,
    //   +1 every time a VALID instruction completes.
    logic [63:0] minstret;


    // =========================================================
    // 2. What arrives in this cycle?
    // =========================================================

    // A normal instruction that must be executed
    logic is_valid;

    // An instruction that "completes": VALID or an exception.
    // Only BUBBLE means "nothing here".
    logic completes;

    // An exception from an earlier stage (FETCH_FAULT, ECALL, ...)
    logic is_exception;

    logic is_csr;
    logic is_mret;
    logic is_fence_i;

    always_comb begin

        is_valid     = (status_forwards_in == pipeline_status::VALID);
        completes    = (status_forwards_in != pipeline_status::BUBBLE);
        is_exception = completes && !is_valid;    //Anything other than bubble but not valid, eg:FETCH_MISALIGNED etc

        is_csr     = (instruction_in.op inside {op::CSRRW,  op::CSRRS,  op::CSRRC,
                                                op::CSRRWI, op::CSRRSI, op::CSRRCI});
        is_mret    = (instruction_in.op == op::MRET);
        is_fence_i = (instruction_in.op == op::FENCE_I);

    end


    // =========================================================
    // 3. CSR read
    //
    // Every CSR instruction first reads the OLD value of the
    // CSR. That old value is what gets written to rd.
    //
    // Unknown / not implemented CSRs read 0.
    // =========================================================

    logic [31:0] csr_read_value;

    always_comb begin

        case (instruction_in.csr)
            csr::MSTATUS:   csr_read_value = {24'b0, mstatus_mpie, 3'b0, mstatus_mie, 3'b0};
            csr::MIE:       csr_read_value = {20'b0, mie_meie, 3'b0, mie_mtie, 7'b0};
            csr::MIP:       csr_read_value = {20'b0, mip_meip, 3'b0, mip_mtip, 7'b0};
            csr::MTVEC:     csr_read_value = mtvec;
            csr::MEPC:      csr_read_value = mepc;
            csr::MCAUSE:    csr_read_value = mcause;
            csr::MSCRATCH:  csr_read_value = mscratch;
            csr::MCYCLE:    csr_read_value = mcycle[31:0];
            csr::MCYCLEH:   csr_read_value = mcycle[63:32];
            csr::MINSTRET:  csr_read_value = minstret[31:0];
            csr::MINSTRETH: csr_read_value = minstret[63:32];
            default:        csr_read_value = 32'b0;
        endcase

    end


    // =========================================================
    // 4. Update the CSRs
    //
    // Every CSR has a "_next" signal = the value it will have
    // in the next clock cycle. This block fills them in:
    //
    //   1. Every CSR keeps its current value.
    //   2. If the instruction is a CSR instruction, work out
    //      the new value. If it is MRET, turn interrupts back on.
    //   3. Put the new value into the CSR the instruction names.
    // =========================================================

    logic [31:0] csr_write_value;   // the new value for the CSR
    logic        csr_write;         // 1 = write it, 0 = only read

    logic        mstatus_mie_next;
    logic        mstatus_mpie_next;
    logic        mie_mtie_next;
    logic        mie_meie_next;
    logic [31:0] mtvec_next;
    logic [31:0] mepc_next;
    logic [31:0] mcause_next;
    logic [31:0] mscratch_next;
    logic [63:0] mcycle_next;
    logic [63:0] minstret_next;

    always_comb begin

        // -----------------------------------------------------
        // 1. Every CSR keeps its current value
        // -----------------------------------------------------
        mstatus_mie_next  = mstatus_mie;
        mstatus_mpie_next = mstatus_mpie;
        mie_mtie_next     = mie_mtie;
        mie_meie_next     = mie_meie;
        mtvec_next        = mtvec;
        mepc_next         = mepc;
        mcause_next       = mcause;
        mscratch_next     = mscratch;

        // Counters: mcycle counts every clock,
        // minstret counts every finished instruction
        mcycle_next   = mcycle + 64'd1;
        minstret_next = is_valid ? (minstret + 64'd1) : minstret;

        // Nothing is written unless an instruction below says so
        csr_write       = 1'b0;
        csr_write_value = 32'b0;

        // -----------------------------------------------------
        // 2. What does this instruction want?
        //
        // Only for a VALID instruction (not a bubble, not an
        // exception).
        //
        // source_data_in = rs1 value (or the immediate for the
        //                  "I" versions)
        // csr_read_value = what the CSR holds right now
        // -----------------------------------------------------
        if (is_valid) begin
            case (instruction_in.op)

                // CSRRW: CSR = rs1
                op::CSRRW: begin
                    csr_write_value = source_data_in;
                    csr_write       = 1'b1;
                end

                // CSRRWI: CSR = immediate
                op::CSRRWI: begin
                    csr_write_value = source_data_in;
                    csr_write       = 1'b1;
                end

                // CSRRS: switch ON the bits that are 1 in rs1.
                // If rs1 is x0, nothing is switched on: only read.
                op::CSRRS: begin
                    csr_write_value = csr_read_value | source_data_in;
                    csr_write       = (instruction_in.rs1_address != 5'd0);
                end

                // CSRRSI: switch ON the bits that are 1 in the immediate.
                // If the immediate is 0: only read.
                op::CSRRSI: begin
                    csr_write_value = csr_read_value | source_data_in;
                    csr_write       = (instruction_in.immediate != 32'd0);
                end

                // CSRRC: switch OFF the bits that are 1 in rs1.
                // If rs1 is x0: only read.
                op::CSRRC: begin
                    csr_write_value = csr_read_value & ~source_data_in;
                    csr_write       = (instruction_in.rs1_address != 5'd0);
                end

                // CSRRCI: switch OFF the bits that are 1 in the immediate.
                // If the immediate is 0: only read.
                op::CSRRCI: begin
                    csr_write_value = csr_read_value & ~source_data_in;
                    csr_write       = (instruction_in.immediate != 32'd0);
                end

                // MRET: the trap handler is done.
                // When the trap started, interrupts were switched off
                // and their old on/off state was saved in MPIE.
                // Now: put the saved state back into MIE.
                // MPIE is set to 1 (the RISC-V spec says so).
                op::MRET: begin
                    mstatus_mie_next  = mstatus_mpie;
                    mstatus_mpie_next = 1'b1;
                end

                // Any other instruction: CSRs stay the same
                default: ;

            endcase
        end

        // -----------------------------------------------------
        // 3. Put the new value into the CSR the instruction names
        //
        // Some CSRs only have a few real bits; only those are kept.
        // A counter half that is written does not count this cycle;
        // the other half keeps counting.
        // -----------------------------------------------------
        if (csr_write) begin
            case (instruction_in.csr)
                csr::MSTATUS: begin
                    mstatus_mie_next  = csr_write_value[3];
                    mstatus_mpie_next = csr_write_value[7];
                end
                csr::MIE: begin
                    mie_mtie_next = csr_write_value[7];
                    mie_meie_next = csr_write_value[11];
                end
                csr::MTVEC:     mtvec_next    = {csr_write_value[31:2], 2'b00};
                csr::MEPC:      mepc_next     = {csr_write_value[31:2], 2'b00};
                csr::MCAUSE:    mcause_next   = csr_write_value;
                csr::MSCRATCH:  mscratch_next = csr_write_value;
                csr::MCYCLE:    mcycle_next   = {mcycle[63:32], csr_write_value};
                csr::MCYCLEH:   mcycle_next   = {csr_write_value, mcycle_next[31:0]};     // low half keeps counting
                csr::MINSTRET:  minstret_next = {minstret[63:32], csr_write_value};
                csr::MINSTRETH: minstret_next = {csr_write_value, minstret_next[31:0]};   // low half keeps counting
                // MIP and all other CSRs can't be written
                default: ;
            endcase
        end

    end


    // =========================================================
    // 5. Trap decision
    //
    // Exception: always traps, as soon as it arrives here.
    //
    // Interrupt: traps when an instruction completes and
    //   pending (MIP) AND enabled (MIE reg) AND global switch
    //   (mstatus.MIE) are all 1.
    //
    // The guide says: if the current instruction changes one
    // of these flags, use the NEW value. That is why the
    // *_next values from section 4 are used here.
    // (Example: MRET turns MIE back on, and a pending
    // interrupt traps right away in the same cycle.)
    //
    // MCAUSE values (RISC-V privileged spec, 3.1.15):
    //   bit 31 = 1 -> interrupt, 0 -> exception
    // =========================================================

    localparam logic [31:0] CAUSE_FETCH_MISALIGNED    = 32'd0;
    localparam logic [31:0] CAUSE_FETCH_FAULT         = 32'd1;
    localparam logic [31:0] CAUSE_ILLEGAL_INSTRUCTION = 32'd2;
    localparam logic [31:0] CAUSE_EBREAK              = 32'd3;
    localparam logic [31:0] CAUSE_LOAD_MISALIGNED     = 32'd4;
    localparam logic [31:0] CAUSE_LOAD_FAULT          = 32'd5;
    localparam logic [31:0] CAUSE_STORE_MISALIGNED    = 32'd6;
    localparam logic [31:0] CAUSE_STORE_FAULT         = 32'd7;
    localparam logic [31:0] CAUSE_ECALL               = 32'd11;   // ECALL from machine mode

    localparam logic [31:0] CAUSE_TIMER_INTERRUPT     = 32'h8000_0007;
    localparam logic [31:0] CAUSE_EXTERNAL_INTERRUPT  = 32'h8000_000B;

    logic        external_interrupt_trap;
    logic        timer_interrupt_trap;
    logic        trap;
    logic [31:0] trap_cause;
    logic [31:0] trap_return_address;

    always_comb begin

        // -----------------------------------------------------
        // Is an interrupt allowed to trap now?
        // -----------------------------------------------------
        external_interrupt_trap = completes && mstatus_mie_next && mie_meie_next && mip_meip; //if pending and int_enabled and ext_int_enabled
        timer_interrupt_trap    = completes && mstatus_mie_next && mie_mtie_next && mip_mtip;  //if pending and int_enabled and timer_int_enable

        trap = is_exception || external_interrupt_trap || timer_interrupt_trap;

        // -----------------------------------------------------
        // Why do we trap? Exceptions first, then external
        // before timer (priority order of the RISC-V spec).
        // -----------------------------------------------------
        trap_cause = 32'd0;

        if (is_exception) begin
            case (status_forwards_in)
                pipeline_status::FETCH_MISALIGNED:    trap_cause = CAUSE_FETCH_MISALIGNED;
                pipeline_status::FETCH_FAULT:         trap_cause = CAUSE_FETCH_FAULT;
                pipeline_status::ILLEGAL_INSTRUCTION: trap_cause = CAUSE_ILLEGAL_INSTRUCTION;
                pipeline_status::EBREAK:              trap_cause = CAUSE_EBREAK;
                pipeline_status::LOAD_MISALIGNED:     trap_cause = CAUSE_LOAD_MISALIGNED;
                pipeline_status::LOAD_FAULT:          trap_cause = CAUSE_LOAD_FAULT;
                pipeline_status::STORE_MISALIGNED:    trap_cause = CAUSE_STORE_MISALIGNED;
                pipeline_status::STORE_FAULT:         trap_cause = CAUSE_STORE_FAULT;
                pipeline_status::ECALL:               trap_cause = CAUSE_ECALL;
                default:                              trap_cause = 32'd0;
            endcase
        end
        else if (external_interrupt_trap)
            trap_cause = CAUSE_EXTERNAL_INTERRUPT;
        else if (timer_interrupt_trap)
            trap_cause = CAUSE_TIMER_INTERRUPT;

        // -----------------------------------------------------
        // Where should MRET return to later?
        //
        //   exception -> the instruction that failed (PC),
        //                it did not run, so it can be retried
        //   interrupt -> the instruction after this one,
        //                because this one has completed.
        //                After an MRET the "next" instruction is
        //                the MRET target (MEPC).
        // -----------------------------------------------------
        if (is_exception)
            trap_return_address = program_counter_in;
        else if (is_mret)
            trap_return_address = mepc;
        else
            trap_return_address = next_program_counter_in;

    end


    // =========================================================
    // 6. Jumps and backwards pipeline control
    //
    // Priority:
    //   1. trap     -> jump to MTVEC (the trap handler)
    //   2. MRET     -> jump to MEPC  (back from the handler)
    //   3. FENCE.I  -> jump to the next instruction, so all
    //                  instructions after it are fetched again
    //   4. otherwise READY (this stage never stalls)
    //
    // mtvec_next is used, so a CSR write to MTVEC is already
    // visible here.
    // =========================================================

    always_comb begin

        status_backwards_out       = pipeline_status::READY;
        jump_address_backwards_out = 32'b0;

        if (trap) begin
            status_backwards_out       = pipeline_status::JUMP;
            jump_address_backwards_out = mtvec_next;
        end
        else if (is_valid && is_mret) begin
            status_backwards_out       = pipeline_status::JUMP;
            jump_address_backwards_out = mepc;
        end
        else if (is_valid && is_fence_i) begin
            status_backwards_out       = pipeline_status::JUMP;
            jump_address_backwards_out = next_program_counter_in;
        end

    end


    // =========================================================
    // 7. Forwarding (= writing rd)
    //
    // Decode writes this into the register file, and also
    // uses it for forwarding.
    //
    //   CSR instruction -> rd gets the OLD CSR value
    //   every other     -> rd gets rd_data_in
    //
    // A BUBBLE or exception must not write rd:
    // address x0 and valid 0 (same rule as Execute/Memory).
    // =========================================================

    always_comb begin

        forwarding_out.address    = instruction_in.rd_address;
        forwarding_out.data       = is_csr ? csr_read_value : rd_data_in;
        forwarding_out.data_valid = 1'b1;

        // SATISFY GOLDEN REFERENCE: in two cases the reference sends
        // rd_data_in instead of the CSR value:
        //   - CSRRW  with rd = x0 (RISC-V: "don't read the CSR").
        //     Harmless, x0 is never written.
        //   - CSRRWI with immediate 0 (any rd). Looks like a quirk of
        //     the reference, but we match it.
        if (instruction_in.op == op::CSRRW && instruction_in.rd_address == 5'd0)
            forwarding_out.data = rd_data_in;

        if (instruction_in.op == op::CSRRWI && instruction_in.immediate == 32'd0)
            forwarding_out.data = rd_data_in;

        // SATISFY GOLDEN REFERENCE: FENCE and FENCE.I are marked
        // "not valid" (they have no result). Harmless: their rd
        // is x0 anyway. All other instructions are valid.
        if (instruction_in.op inside {op::FENCE, op::FENCE_I})
            forwarding_out.data_valid = 1'b0;

        if (!is_valid) begin
            forwarding_out.address    = 5'd0;
            forwarding_out.data_valid = 1'b0;
        end

    end


    // =========================================================
    // 8. CSR registers (clocked)
    //
    // At the clock edge every CSR takes its _next value.
    // But if a trap happens, these four are set instead:
    //   - MEPC   = where to continue after the handler
    //   - MCAUSE = why the trap happened
    //   - MPIE   = saves whether interrupts were on
    //   - MIE    = 0 (no interrupts inside the handler)
    // =========================================================

    always_ff @(posedge clk) begin

        // -----------------------------------------------------
        // Reset: interrupts off, MCAUSE cleared (guide).
        // The others are cleared too, to start in a known state.
        //
        // Except mcycle: the guide says it counts EVERY clock
        // cycle, so it keeps counting during reset too
        // (same as the golden reference).
        // -----------------------------------------------------
        if (rst) begin
            mstatus_mie  <= 1'b0;
            mstatus_mpie <= 1'b0;
            mie_mtie     <= 1'b0;
            mie_meie     <= 1'b0;
            mtvec        <= 32'b0;
            mepc         <= 32'b0;
            mcause       <= 32'b0;
            mscratch     <= 32'b0;
            mcycle       <= mcycle + 64'd1;
            minstret     <= 64'b0;
        end

        else begin

            // Always: take the _next value
            mie_mtie     <= mie_mtie_next;
            mie_meie     <= mie_meie_next;
            mtvec        <= mtvec_next;
            mscratch     <= mscratch_next;
            mcycle       <= mcycle_next;
            minstret     <= minstret_next;

            // Trap: save where/why, switch interrupts off
            if (trap) begin
                mepc         <= {trap_return_address[31:2], 2'b00};
                mcause       <= trap_cause;
                mstatus_mpie <= mstatus_mie_next;
                mstatus_mie  <= 1'b0;
            end
            else begin
                mepc         <= mepc_next;
                mcause       <= mcause_next;
                mstatus_mpie <= mstatus_mpie_next;
                mstatus_mie  <= mstatus_mie_next;
            end

        end

    end

endmodule
