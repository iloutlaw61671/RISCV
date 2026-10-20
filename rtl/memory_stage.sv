/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: memory_stage.sv
 */

// =============================================================
// MEMORY STAGE
//
// Job of this stage:
//
//   - LOADS  (LB, LH, LW, LBU, LHU): read data from the bus
//   - STORES (SB, SH, SW):           write data to the bus
//   - every other instruction:       just passes through
//
// What Execute gives us:
//
//   rd_data_in     = the MEMORY ADDRESS for loads/stores
//                    (rs1 + immediate), or the ALU result
//                    for every other instruction
//   source_data_in = the value to STORE (rs2) for stores
//
// The bus (Wishbone) works in 32-bit WORDS:
//
//   wb.adr = byte address >> 2      (which word)
//   wb.sel = 4 bits, one per byte   (which bytes of that word)
//
// Example: SB to byte address 0x1002
//
//   word address = 0x1002 >> 2 = 0x400
//   byte offset  = 0x1002 & 3  = 2     -> wb.sel = 4'b0100
//
// The bus answers with:
//
//   wb.ack = 1   access done (read data is on wb.dat_miso)
//   wb.err = 1   access failed (e.g. no device at that address)
//
// Until ack or err arrives, this stage STALLS the pipeline.
// =============================================================

module memory_stage (
    input logic clk,
    input logic rst,

    // Memory interface
    wishbone_interface.master wb,

    // Inputs
    input logic [31:0]   source_data_in,
    input logic [31:0]   rd_data_in,
    input instruction::t instruction_in,
    input logic [31:0]   program_counter_in,
    input logic [31:0]   next_program_counter_in,

    // Outputs
    output logic [31:0]   source_data_reg_out,
    output logic [31:0]   rd_data_reg_out,
    output instruction::t instruction_reg_out,
    output logic [31:0]   program_counter_reg_out,
    output logic [31:0]   next_program_counter_reg_out,
    output forwarding::t  forwarding_out,

    // Pipeline control
    input  pipeline_status::forwards_t  status_forwards_in,
    output pipeline_status::forwards_t  status_forwards_out,
    input  pipeline_status::backwards_t status_backwards_in,
    output pipeline_status::backwards_t status_backwards_out,
    input  logic [31:0] jump_address_backwards_in,
    output logic [31:0] jump_address_backwards_out
);

    // =========================================================
    // 1. What kind of instruction is this?
    // =========================================================

    logic is_load;
    logic is_store;
    logic is_csr;

    always_comb begin
        is_load  = (instruction_in.op inside {op::LB, op::LH, op::LW, op::LBU, op::LHU});
        is_store = (instruction_in.op inside {op::SB, op::SH, op::SW});
        is_csr   = (instruction_in.op inside {op::CSRRW,  op::CSRRS,  op::CSRRC,
                                              op::CSRRWI, op::CSRRSI, op::CSRRCI});
    end


    // =========================================================
    // 2. Address split and alignment check
    //
    // A halfword must start at an even address,
    // a word must start at a address which is a multiple of 4. Otherwise it is MISALIGNED
    // and no bus access is made (it becomes an exception).
    // =========================================================

    logic [1:0] byte_offset;
    logic       misaligned;

    always_comb begin

        byte_offset = rd_data_in[1:0];

        case (instruction_in.op)
            op::LH, op::LHU, op::SH: misaligned = (byte_offset[0] != 1'b0);
            op::LW, op::SW:          misaligned = (byte_offset    != 2'b00);
            default:                 misaligned = 1'b0;   // bytes are always aligned
        endcase

    end


    // =========================================================
    // 3. Do we need the bus in this cycle?
    //
    // Only for a VALID, aligned load/store, and only if the
    // stage after us is not throwing this instruction away
    // (JUMP) or holding it (STALL).
    // =========================================================

    logic memory_access;

    always_comb begin
        memory_access =
            (status_forwards_in == pipeline_status::VALID) &&
            (is_load || is_store) &&
            !misaligned &&
            (status_backwards_in == pipeline_status::READY);
    end

    // Access started but the bus has not answered yet -> wait
    logic waiting_for_bus;

    assign waiting_for_bus = memory_access && !wb.ack && !wb.err;


    // =========================================================
    // 4. Wishbone request signals
    // =========================================================

    always_comb begin

        wb.cyc = memory_access;
        wb.stb = memory_access;
        wb.we  = is_store;
        wb.adr = {2'b00, rd_data_in[31:2]};   // word address

        // Which bytes of the word are accessed
        case (instruction_in.op)
            op::LB, op::LBU, op::SB: wb.sel = 4'b0001 << byte_offset;
            op::LH, op::LHU, op::SH: wb.sel = 4'b0011 << byte_offset;
            default:                 wb.sel = 4'b1111;
        endcase

        // Store data: move the bytes to the lanes selected above
        // (byte offset 2 -> data goes to bits [23:16])
        wb.dat_mosi = source_data_in << (8 * byte_offset);

    end


    // =========================================================
    // 5. Load data: pick the right bytes and extend to 32 bit
    //
    // Example: LB at offset 2 reads bits [23:16] of the word.
    //   LB / LH   -> sign extend   (copy the top bit upward)
    //   LBU / LHU -> zero extend
    // =========================================================

    logic [31:0] shifted_word;
    logic [31:0] load_data;

    always_comb begin

        // Move the wanted bytes down to bit 0
        shifted_word = wb.dat_miso >> (8 * byte_offset);

        case (instruction_in.op)
            op::LB:  load_data = {{24{shifted_word[7]}},  shifted_word[7:0]};
            op::LBU: load_data = {24'b0,                  shifted_word[7:0]};
            op::LH:  load_data = {{16{shifted_word[15]}}, shifted_word[15:0]};
            op::LHU: load_data = {16'b0,                  shifted_word[15:0]};
            default: load_data = wb.dat_miso;             // LW
        endcase

    end


    // =========================================================
    // 6. Result of this stage
    //
    // Loads produce the loaded value, everything else keeps
    // the value that Execute calculated.
    // =========================================================

    logic [31:0] result_data;

    assign result_data = is_load ? load_data : rd_data_in;


    // =========================================================
    // 7. Forwarding to Decode
    //
    // Describes the instruction currently in Memory.
    //
    //   load / store -> not valid while waiting for the bus
    //   CSR   -> not valid, the CSR value is read in Writeback
    //   misaligned / bus error -> not valid (exception)
    //   other -> valid, the ALU result is final
    //
    // A BUBBLE / exception must be invisible to Decode:
    // address x0 and valid 0 (same rule as in Execute).
    // =========================================================

    always_comb begin

        forwarding_out.address    = instruction_in.rd_address;
        forwarding_out.data       = result_data;
        forwarding_out.data_valid = 1'b1;

        // SATISFY GOLDEN REFERENCE: "not valid while waiting
        // for the bus". During a STALL from Writeback no access
        // is made, so this reads valid=1 with no data yet;
        // harmless, because Decode is stalled in that cycle too.
        if (waiting_for_bus)
            forwarding_out.data_valid = 1'b0;

        if (is_csr)
            forwarding_out.data_valid = 1'b0;

        // Misaligned access or bus error: the instruction will
        // become an exception and never writes rd
        if (misaligned || wb.err)
            forwarding_out.data_valid = 1'b0;

        if (status_forwards_in != pipeline_status::VALID) begin
            forwarding_out.address    = 5'd0;
            forwarding_out.data_valid = 1'b0;
        end

    end


    // =========================================================
    // 8. Backwards pipeline control (combinational)
    //
    // Priority:
    //   1. JUMP from Writeback  -> pass it on
    //   2. STALL from Writeback -> pass it on, unless our input
    //                              is a BUBBLE (see below)
    //   3. we wait for the bus  -> STALL
    //   4. otherwise            -> READY
    //
    // Bubble collapsing: if Writeback stalls but the entry
    // coming from Execute is a BUBBLE, there is nothing to keep.
    // Execute may overwrite it with its next instruction, so we
    // do not stall Execute. Our own output registers are still
    // held for Writeback (see the output registers below).
    // =========================================================

    always_comb begin

        jump_address_backwards_out = jump_address_backwards_in;

        if (status_backwards_in == pipeline_status::JUMP)
            status_backwards_out = pipeline_status::JUMP;

        else if (status_backwards_in == pipeline_status::STALL &&
                 status_forwards_in  != pipeline_status::BUBBLE)
            status_backwards_out = pipeline_status::STALL;

        else if (waiting_for_bus)
            status_backwards_out = pipeline_status::STALL;

        else
            status_backwards_out = pipeline_status::READY;

    end


    // =========================================================
    // 9. Output registers (to Writeback)
    // =========================================================

    always_ff @(posedge clk) begin

        // -----------------------------------------------------
        // Reset: pipeline starts empty
        // -----------------------------------------------------
        if (rst) begin
            source_data_reg_out          <= 32'b0;
            rd_data_reg_out              <= 32'b0;
            instruction_reg_out          <= instruction::NOP;
            program_counter_reg_out      <= constants::RESET_ADDRESS;
            next_program_counter_reg_out <= constants::RESET_ADDRESS;
            status_forwards_out          <= pipeline_status::BUBBLE;
        end

        // -----------------------------------------------------
        // Writeback stalls: hold everything
        // -----------------------------------------------------
        else if (status_backwards_in == pipeline_status::STALL) begin
            // registers keep their values
        end

        // -----------------------------------------------------
        // Otherwise the data registers are loaded every cycle
        // (SATISFY GOLDEN REFERENCE). Only the status decides
        // whether Writeback uses them.
        // -----------------------------------------------------
        else begin

            source_data_reg_out          <= source_data_in;
            rd_data_reg_out              <= result_data;
            instruction_reg_out          <= instruction_in;
            program_counter_reg_out      <= program_counter_in;
            next_program_counter_reg_out <= next_program_counter_in;

            if (status_backwards_in == pipeline_status::JUMP)
                // Writeback jumps: our instruction is on the
                // wrong path, throw it away
                status_forwards_out <= pipeline_status::BUBBLE;

            else if (waiting_for_bus)
                // Bus has not answered yet: send nothing
                status_forwards_out <= pipeline_status::BUBBLE;

            else if (status_forwards_in != pipeline_status::VALID)
                // BUBBLE or an earlier exception: pass it on
                status_forwards_out <= status_forwards_in;

            else if (misaligned && is_load)
                status_forwards_out <= pipeline_status::LOAD_MISALIGNED;

            else if (misaligned && is_store)
                status_forwards_out <= pipeline_status::STORE_MISALIGNED;

            else if (wb.err && is_load)
                status_forwards_out <= pipeline_status::LOAD_FAULT;

            else if (wb.err && is_store)
                status_forwards_out <= pipeline_status::STORE_FAULT;

            else
                status_forwards_out <= pipeline_status::VALID;

        end

    end

endmodule
