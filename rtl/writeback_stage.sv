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
    // bits always read as 0 (see section 4, CSR read).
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

    // MIP (0x344) - which interrupts are pending right now.
    //   It is not stored: it just shows the input pins.
    //   mip_mtip (bit 7)  = timer interrupt pending
    //   mip_meip (bit 11) = external interrupt pending
    logic mip_mtip;
    logic mip_meip;

    assign mip_mtip = timer_interrupt_in;
    assign mip_meip = external_interrupt_in;

    // MTVEC (0x305) - address of the trap handler.
    //   Lowest two bits are always 0 (aligned address).
    logic [31:0] mtvec;

    // MEPC (0x341) - where to continue after the trap handler
    //   (MRET jumps here). Lowest two bits are always 0.
    logic [31:0] mepc;

    // MCAUSE (0x342) - why the last trap happened.
    //   Bit 31 = 1 for an interrupt, 0 for an exception.
    //   Lower bits = the cause number (see section 6).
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
        is_exception = completes && !is_valid;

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
    // 4. CSR write
    //
    // What the three kinds of CSR instructions do:
    //
    //   CSRRW(I)  write:  csr = source
    //   CSRRS(I)  set:    csr = csr |  source   (set bits)
    //   CSRRC(I)  clear:  csr = csr & ~source   (clear bits)
    //
    // Example: CSRRS x0, mstatus, x5  with x5 = 8 (bit 3)
    //   -> sets mstatus.MIE, i.e. turns interrupts on.
    //
    // Special rule (RISC-V spec): CSRRS/CSRRC with source x0
    // (or immediate 0) only READ the CSR, they do not write it.
    // This is how "csrr rd, csr" (just read) is encoded.
    // =========================================================

    logic [31:0] csr_write_value;
    logic        csr_write;

    always_comb begin

        case (instruction_in.op)
            op::CSRRS, op::CSRRSI: csr_write_value = csr_read_value |  source_data_in;
            op::CSRRC, op::CSRRCI: csr_write_value = csr_read_value & ~source_data_in;
            default:               csr_write_value = source_data_in;   // CSRRW, CSRRWI
        endcase

        case (instruction_in.op)
            op::CSRRW, op::CSRRWI:  csr_write = 1'b1;
            op::CSRRS, op::CSRRC:   csr_write = (instruction_in.rs1_address != 5'd0);
            op::CSRRSI, op::CSRRCI: csr_write = (instruction_in.immediate != 32'd0);
            default:                csr_write = 1'b0;
        endcase

        // Only a VALID instruction may change a CSR
        if (!is_valid)
            csr_write = 1'b0;

    end


    // =========================================================
    // 5. Next CSR values
    //
    // All "next" values are calculated here, step by step.
    // The registers take them at the clock edge (section 8).
    //
    //   Step A: start with the old value (counters: +1)
    //   Step B: apply a CSR instruction
    //   Step C: apply MRET
    //   Step D: apply a trap (in section 6, it needs the
    //           values from step B and C first)
    // =========================================================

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
        // Step A: keep the old values
        // -----------------------------------------------------
        mstatus_mie_next  = mstatus_mie;
        mstatus_mpie_next = mstatus_mpie;
        mie_mtie_next     = mie_mtie;
        mie_meie_next     = mie_meie;
        mtvec_next        = mtvec;
        mepc_next         = mepc;
        mcause_next       = mcause;
        mscratch_next     = mscratch;

        // The counters count by themselves
        mcycle_next   = mcycle + 64'd1;
        minstret_next = is_valid ? (minstret + 64'd1) : minstret;

        // -----------------------------------------------------
        // Step B: CSR instruction writes a CSR
        //
        // Only the bits that exist are taken from the value.
        // A written counter does not count in this cycle.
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
                csr::MCYCLEH:   mcycle_next   = {csr_write_value, mcycle[31:0]};
                csr::MINSTRET:  minstret_next = {minstret[63:32], csr_write_value};
                csr::MINSTRETH: minstret_next = {csr_write_value, minstret[31:0]};
                // MIP and all other CSRs are read-only: ignore
                default: ;
            endcase
        end

        // -----------------------------------------------------
        // Step C: MRET = return from the trap handler
        //
        // Restore the interrupt switch from its backup copy.
        // (The jump to MEPC happens in section 7.)
        // -----------------------------------------------------
        if (is_valid && is_mret) begin
            mstatus_mie_next  = mstatus_mpie;
            mstatus_mpie_next = 1'b1;
        end

        // Step D (trap) follows in section 6
    end


    // =========================================================
    // 6. Trap decision
    //
    // Exception: always traps, as soon as it arrives here.
    //
    // Interrupt: traps when an instruction completes and
    //   pending (MIP) AND enabled (MIE reg) AND global switch
    //   (mstatus.MIE) are all 1.
    //
    // The guide says: if the current instruction changes one
    // of these flags, use the NEW value. That is why the
    // *_next values from section 5 are used here.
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
        external_interrupt_trap = completes && mstatus_mie_next && mie_meie_next && mip_meip;
        timer_interrupt_trap    = completes && mstatus_mie_next && mie_mtie_next && mip_mtip;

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
    // 7. Jumps and backwards pipeline control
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
    // 8. Forwarding (= writing rd)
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

        if (!is_valid) begin
            forwarding_out.address    = 5'd0;
            forwarding_out.data_valid = 1'b0;
        end

    end


    // =========================================================
    // 9. CSR registers (clocked)
    //
    // Take the next values from section 5. A trap (step D)
    // overrides some of them, all at the same clock edge:
    //   - MEPC   = where to continue later
    //   - MCAUSE = why the trap happened
    //   - MPIE   = backup of MIE
    //   - MIE    = 0 (no interrupts inside the handler)
    // =========================================================

    always_ff @(posedge clk) begin

        // -----------------------------------------------------
        // Reset: interrupts off, MCAUSE cleared (guide).
        // The others are cleared too, to start in a known state.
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
            mcycle       <= 64'b0;
            minstret     <= 64'b0;
        end

        else begin

            // Normal update (steps A, B, C)
            mie_mtie     <= mie_mtie_next;
            mie_meie     <= mie_meie_next;
            mtvec        <= mtvec_next;
            mscratch     <= mscratch_next;
            mcycle       <= mcycle_next;
            minstret     <= minstret_next;

            // Step D: a trap overrides these four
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
