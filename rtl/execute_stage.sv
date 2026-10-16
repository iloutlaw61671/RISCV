/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: execute_stage.sv
 */

module execute_stage (
    input logic clk,
    input logic rst,

    // Inputs
    input logic [31:0]   rs1_data_in,
    input logic [31:0]   rs2_data_in,
    input instruction::t instruction_in,
    input logic [31:0]   program_counter_in,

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
    // Combinational Execute results
    // =========================================================

    logic [31:0] rd_data;
    logic [31:0] source_data;
    logic [31:0] next_program_counter;

    logic [31:0] execute_jump_address;
    logic        execute_jump;

    logic        fetch_misaligned;

    logic        forwarding_data_valid;


    // =========================================================
    // Execute / ALU logic
    //
    // These are combinational calculations.
    // The results are written into the Execute output registers
    // at the rising clock edge.
    // =========================================================

    always_comb begin

        // -----------------------------------------------------
        // Defaults
        // -----------------------------------------------------

        rd_data =
            32'b0;

        source_data =
            rs2_data_in;

        // Normal next instruction is PC + 4.
        next_program_counter =
            program_counter_in + 32'd4;

    execute_jump_address =
        program_counter_in +
        instruction_in.immediate;

        execute_jump =
            1'b0;

        fetch_misaligned =
            1'b0;

        forwarding_data_valid =
            1'b0;


        // Only execute a real instruction if the incoming
        // pipeline entry is VALID.

        if (status_forwards_in == pipeline_status::VALID) begin

            case (instruction_in.op)


                // =================================================
                // LUI load upper immediate
                //
                // rd = immediate
                // =================================================

                op::LUI: begin

                    rd_data =
                        instruction_in.immediate;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // AUIPC -  Add Upper Immediate to PC
                //
                // rd = PC + immediate
                // =================================================

                op::AUIPC: begin

                    rd_data =
                        program_counter_in +
                        instruction_in.immediate;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // JAL -- JUMP AND LINK (FOR FUNCTIONS)
                //
                // rd      = PC + 4
                // target  = PC + immediate
                // next_pc = target
                // =================================================

                op::JAL: begin

                    rd_data =
                        program_counter_in + 32'd4;

                    

                    execute_jump_address =
                        program_counter_in +
                        instruction_in.immediate;

                    next_program_counter =
                        execute_jump_address;


                    // RV32I instructions are 4-byte aligned so last 2 bits of address is always 00 .

                    if (
                        execute_jump_address[1:0] !=
                        2'b00
                    ) begin

                        fetch_misaligned =
                            1'b1;

                    end
                    

                        execute_jump =
                            1'b1;  //fwd even if misaligned

                   
                    forwarding_data_valid =
                        !fetch_misaligned;

                end


                // =================================================
                // JALR -  AND LINK REGISTER- (USE REGISTER FOR JUMP ADDRESS)
                //
                // rd = PC + 4
                //
                // target =
                //     (rs1 + immediate) with bit 0 cleared
                // =================================================

                op::JALR: begin

                    rd_data =
                        program_counter_in + 32'd4;

                    //forwarding_data_valid =
                        //1'b1; Not valid yet because bit not cleared

                    execute_jump_address =
                        (
                            rs1_data_in +
                            instruction_in.immediate
                        ); //NO clearing the last bin in execute

                    next_program_counter =
                        execute_jump_address;


                    if (
                        execute_jump_address[1:0] !=
                        2'b00  
                    ) begin

                        fetch_misaligned =
                            1'b1;

                    end

                   execute_jump=1'b1; //jump even if misaligned
                    forwarding_data_valid = !fetch_misaligned;

                end


                // =================================================
                // BEQ
                //
                // Branch when rs1 == rs2
                // =================================================

                op::BEQ: begin
                 forwarding_data_valid =
                        1'b1; //SATISFY GOLDEN REFERENCE
                      rd_data= (rs1_data_in == rs2_data_in);

                    if (rd_data) begin

                        execute_jump_address =
                            program_counter_in +
                            instruction_in.immediate;

                        next_program_counter =
                            execute_jump_address;

                       

                        if (
                            execute_jump_address[1:0] !=
                            2'b00
                        ) begin

                            fetch_misaligned =
                                1'b1;

                        end
                        else begin

                            execute_jump =
                                1'b1;

                        end

                    end

                end


                // =================================================
                // BNE
                //
                // Branch when rs1 != rs2
                // =================================================

                op::BNE: begin

                    if (rs1_data_in != rs2_data_in) begin

                        execute_jump_address =
                            program_counter_in +
                            instruction_in.immediate;

                        next_program_counter =
                            execute_jump_address;


                        if (
                            execute_jump_address[1:0] !=
                            2'b00
                        ) begin

                            fetch_misaligned =
                                1'b1;

                        end
                        else begin

                            execute_jump =
                                1'b1;

                        end

                    end

                end


                // =================================================
                // BLT
                //
                // Signed comparison
                // =================================================

                op::BLT: begin

                    if (
                        $signed(rs1_data_in) <
                        $signed(rs2_data_in)
                    ) begin

                        execute_jump_address =
                            program_counter_in +
                            instruction_in.immediate;

                        next_program_counter =
                            execute_jump_address;


                        if (
                            execute_jump_address[1:0] !=
                            2'b00
                        ) begin

                            fetch_misaligned =
                                1'b1;

                        end
                        else begin

                            execute_jump =
                                1'b1;

                        end

                    end

                end


                // =================================================
                // BGE
                //
                // Signed comparison
                // =================================================

                op::BGE: begin

                    if (
                        $signed(rs1_data_in) >=
                        $signed(rs2_data_in)
                    ) begin

                        execute_jump_address =
                            program_counter_in +
                            instruction_in.immediate;

                        next_program_counter =
                            execute_jump_address;


                        if (
                            execute_jump_address[1:0] !=
                            2'b00
                        ) begin

                            fetch_misaligned =
                                1'b1;

                        end
                        else begin

                            execute_jump =
                                1'b1;

                        end

                    end

                end


                // =================================================
                // BLTU
                //
                // Unsigned comparison
                // =================================================

                op::BLTU: begin

                    if (rs1_data_in < rs2_data_in) begin

                        execute_jump_address =
                            program_counter_in +
                            instruction_in.immediate;

                        next_program_counter =
                            execute_jump_address;


                        if (
                            execute_jump_address[1:0] !=
                            2'b00
                        ) begin

                            fetch_misaligned =
                                1'b1;

                        end
                        else begin

                            execute_jump =
                                1'b1;

                        end

                    end

                end


                // =================================================
                // BGEU
                //
                // Unsigned comparison
                // =================================================

                op::BGEU: begin

                    if (rs1_data_in >= rs2_data_in) begin

                        execute_jump_address =
                            program_counter_in +
                            instruction_in.immediate;

                        next_program_counter =
                            execute_jump_address;


                        if (
                            execute_jump_address[1:0] !=
                            2'b00
                        ) begin

                            fetch_misaligned =
                                1'b1;

                        end
                        else begin

                            execute_jump =
                                1'b1;

                        end

                    end

                end


                // =================================================
                // LOADS
                //
                // Execute does not actually read memory.
                //
                // It calculates:
                //
                //     address = rs1 + immediate
                //
                // and sends that address to Memory through
                // rd_data_reg_out.
                //
                // The actual register value is not known yet,
                // so Execute cannot forward valid data.
                // =================================================

                op::LB, ///LOAD BYTE
                op::LH, //LAOD HALFWORD
                op::LW, //LOAD WORD
                op::LBU, //LOAD BYE UNSIGNED
                op::LHU: begin //LOAD HALFWORD UNSIGNED

                    rd_data =
                        rs1_data_in +
                        instruction_in.immediate;

                    forwarding_data_valid =
                        1'b0;

                end


                // =================================================
                // STORES
                //
                // rd_data:
                //     memory address
                //
                // source_data:
                //     value that should be stored
                // =================================================

                op::SB, //STORE BYTE
                op::SH, //STORE HALFWORD
                op::SW: begin //STORE WORD

                    rd_data =
                        rs1_data_in +
                        instruction_in.immediate;

                    source_data =
                        rs2_data_in;

                    forwarding_data_valid =
                        1'b1; //SATISFY GOLDEN REFERENCE

                end


                // =================================================
                // ADDI
                // =================================================

                op::ADDI: begin

                    rd_data =
                        rs1_data_in +
                        instruction_in.immediate;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SLTI
                //
                // Signed less-than comparison
                // =================================================

                op::SLTI: begin

                    if (
                        $signed(rs1_data_in) <
                        $signed(instruction_in.immediate)
                    )
                        rd_data = 32'd1;
                    else
                        rd_data = 32'd0;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SLTIU
                //
                // Unsigned less-than comparison
                // =================================================

                op::SLTIU: begin

                    if (
                        rs1_data_in <
                        instruction_in.immediate
                    )
                        rd_data = 32'd1;
                    else
                        rd_data = 32'd0;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // XORI
                // =================================================

                op::XORI: begin

                    rd_data =
                        rs1_data_in ^
                        instruction_in.immediate;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // ORI
                // =================================================

                op::ORI: begin

                    rd_data =
                        rs1_data_in |
                        instruction_in.immediate;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // ANDI
                // =================================================

                op::ANDI: begin

                    rd_data =
                        rs1_data_in &
                        instruction_in.immediate;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SLLI SHIFT LEFT LOGICAL IMMEDIATE
                // =================================================

                op::SLLI: begin

                    rd_data =
                        rs1_data_in <<
                        instruction_in.immediate[4:0];

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SRLI SHIFT RIGHT LOGICAL IMMEDIATE
                // =================================================

                op::SRLI: begin

                    rd_data =
                        rs1_data_in >>
                        instruction_in.immediate[4:0];

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SRAI
                //
                // Arithmetic right shift
                // =================================================

                op::SRAI: begin

                    rd_data =
                        $signed(rs1_data_in) >>>
                        instruction_in.immediate[4:0];

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // ADD
                // =================================================

                op::ADD: begin

                    rd_data =
                        rs1_data_in +
                        rs2_data_in;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SUB
                // =================================================

                op::SUB: begin

                    rd_data =
                        rs1_data_in -
                        rs2_data_in;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SLL
                // =================================================

                op::SLL: begin

                    rd_data =
                        rs1_data_in <<
                        rs2_data_in[4:0];

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SLT
                //
                // Signed comparison
                // =================================================

                op::SLT: begin

                    if (
                        $signed(rs1_data_in) <
                        $signed(rs2_data_in)
                    )
                        rd_data = 32'd1;
                    else
                        rd_data = 32'd0;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SLTU
                //
                // Unsigned comparison
                // =================================================

                op::SLTU: begin

                    if (rs1_data_in < rs2_data_in)
                        rd_data = 32'd1;
                    else
                        rd_data = 32'd0;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // XOR
                // =================================================

                op::XOR: begin

                    rd_data =
                        rs1_data_in ^
                        rs2_data_in;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SRL
                // =================================================

                op::SRL: begin

                    rd_data =
                        rs1_data_in >>
                        rs2_data_in[4:0];

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // SRA
                //
                // Arithmetic right shift
                // =================================================

                op::SRA: begin

                    rd_data =
                        $signed(rs1_data_in) >>>
                        rs2_data_in[4:0];

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // OR
                // =================================================

                op::OR: begin

                    rd_data =
                        rs1_data_in |
                        rs2_data_in;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // AND
                // =================================================

                op::AND: begin

                    rd_data =
                        rs1_data_in &
                        rs2_data_in;

                    forwarding_data_valid =
                        1'b1;

                end


                // =================================================
                // CSR operations
                //
                // The guide says source_data_out contains source
                // data for CSR operations.
                //
                // For register-source CSR instructions, that source
                // is rs1_data.
                // =================================================

                op::CSRRW,
                op::CSRRS,
                op::CSRRC: begin

                    source_data =
                        rs1_data_in;

                    forwarding_data_valid =
                        1'b0;

                end


                // =================================================
                // CSR immediate operations
                //
                // The immediate value is passed forward as the
                // CSR source data.
                // =================================================

                op::CSRRWI,
                op::CSRRSI,
                op::CSRRCI: begin

                    source_data =
                        instruction_in.immediate;

                    forwarding_data_valid =
                        1'b0;

                end


                // =================================================
                // No normal ALU result required here.
                // =================================================

                op::FENCE,
                op::FENCE_I,
                op::ECALL,
                op::EBREAK,
                op::MRET,
                op::WFI,
                op::ILLEGAL: begin

                    forwarding_data_valid =
                        1'b0;

                end


                default: begin

                    forwarding_data_valid =
                        1'b0;

                end

            endcase

        end

    end


    // =========================================================
    // Forwarding
    //
    // This is combinational because Decode should see the
    // Execute result immediately.
    //
    // address:
    //     destination register of current Execute instruction
    //
    // data:
    //     calculated result
    //
    // data_valid:
    //     1 if Execute already knows the final rd value
    //
    // For a load:
    //
    //     address = destination register
    //     data_valid = 0
    //
    // because rd_data currently contains a MEMORY ADDRESS,
    // not the loaded register value.
    // =========================================================

    always_comb begin

        forwarding_out.address =
            instruction_in.rd_address;

        forwarding_out.data =
            rd_data;

        forwarding_out.data_valid =
            forwarding_data_valid;


        // Invalid pipeline entries must not forward.

      // Invalid pipeline entries must not forward.
        // Address x0 makes the entry invisible to Decode; otherwise a
        // bubble looks like a pending write to its rd and Decode can
        // deadlock waiting for it (see test_cpu.sv).

        if (
            status_forwards_in !=
            pipeline_status::VALID
        ) begin

            forwarding_out.data_valid =
                1'b0;

            forwarding_out.address =
                5'd0;

        end


        

    end


    // =========================================================
    // Backwards pipeline control
    //
    // This must be combinational.
    //
    // A later stage's STALL/JUMP has priority over Execute's
    // own branch or jump.
    // =========================================================

  always_comb begin

    // Default
    jump_address_backwards_out =
    execute_jump_address;


    // During reset, golden reference drives RESET_ADDRESS
    // on the backwards jump-address path.
    if (rst) begin

        status_backwards_out =
            pipeline_status::READY;

        jump_address_backwards_out =
            constants::RESET_ADDRESS;

    end


    else if (
        status_backwards_in ==
        pipeline_status::JUMP
    ) begin

        status_backwards_out =
            pipeline_status::JUMP;

        jump_address_backwards_out =
            jump_address_backwards_in;

    end


    else if (
        status_backwards_in ==
        pipeline_status::STALL
    ) begin

        status_backwards_out =
            pipeline_status::STALL;

    end


    else if (
        status_forwards_in ==
        pipeline_status::VALID
        &&
        execute_jump
    ) begin

        status_backwards_out =
            pipeline_status::JUMP;

        jump_address_backwards_out =
            execute_jump_address;

    end


    else begin

        status_backwards_out =
            pipeline_status::READY;

    end

end


    // =========================================================
    // Execute output registers
    //
    // The guide specifies these Execute outputs as registered.
    // =========================================================

    always_ff @(posedge clk) begin

        // -----------------------------------------------------
        // RESET
        // -----------------------------------------------------
if (rst) begin

    source_data_reg_out <= 32'b0;
    rd_data_reg_out     <= 32'b0;

    instruction_reg_out.op          <= op::ADDI;
    instruction_reg_out.rd_address  <= 5'd0;
    instruction_reg_out.rs1_address <= 5'd0;
    instruction_reg_out.rs2_address <= 5'd0;
    instruction_reg_out.csr         <= csr::t'(0);
    instruction_reg_out.immediate   <= 32'd0;

    program_counter_reg_out <= constants::RESET_ADDRESS;

    next_program_counter_reg_out <= constants::RESET_ADDRESS;

    status_forwards_out <= pipeline_status::BUBBLE;

end


        // -----------------------------------------------------
        // DOWNSTREAM JUMP
        //
        // The current Execute instruction is on the wrong path,
        // so flush it.
        // -----------------------------------------------------

     else if (status_backwards_in == pipeline_status::JUMP) begin

    // SATISFY GOLDEN REFERENCE: outputs are latched as in normal operation,
    // but the entry is marked BUBBLE, so none of these values are used.
    source_data_reg_out          <= source_data;
    rd_data_reg_out              <= rd_data;
    instruction_reg_out          <= instruction_in;
    program_counter_reg_out      <= program_counter_in;
    next_program_counter_reg_out <= next_program_counter;

    status_forwards_out <= pipeline_status::BUBBLE;

end


        // -----------------------------------------------------
        // DOWNSTREAM STALL
        //
        // Hold all registered outputs.
        //
        // No assignments are necessary: a flip-flop retains its
        // previous value if it is not assigned in this branch.
        // -----------------------------------------------------

        else if (
            status_backwards_in ==
            pipeline_status::STALL
        ) begin

            // Hold registers.

        end


        // -----------------------------------------------------
        // NORMAL OPERATION
        // -----------------------------------------------------

else begin

    // SATISFY GOLDEN REFERENCE: all outputs are latched every cycle.
    // Only the status decides whether later stages use them.
    instruction_reg_out          <= instruction_in;
    program_counter_reg_out      <= program_counter_in;
    source_data_reg_out          <= source_data;
    rd_data_reg_out              <= rd_data;
    next_program_counter_reg_out <= next_program_counter;


            // -------------------------------------------------
            // Valid instruction
            // -------------------------------------------------

            if (
                status_forwards_in ==
                pipeline_status::VALID
            ) begin

                source_data_reg_out <=
                    source_data;

                rd_data_reg_out <=
                    rd_data;

                next_program_counter_reg_out <=
                    next_program_counter;


                // Execute may generate FETCH_MISALIGNED
                // for an invalid jump/branch target.

                if (fetch_misaligned) begin

                    status_forwards_out <=
                        pipeline_status::FETCH_MISALIGNED;

                end

                else begin

                    status_forwards_out <=
                        pipeline_status::VALID;

                end

            end


            // -------------------------------------------------
            // Incoming BUBBLE or earlier exception
            //
            // Execute does not process it.
            // The status is propagated forward.
            // -------------------------------------------------

            else begin

                status_forwards_out <=
                    status_forwards_in;

            end

        end

    end

endmodule