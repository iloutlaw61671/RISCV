module instruction_decoder (
    input  logic [31:0]   instruction_in,
    output instruction::t instruction_out
);

always_comb begin

    // Default values.
    // If no case matches, the instruction is illegal.
    instruction_out.op          = op::ILLEGAL;
    instruction_out.rd_address  = 5'b0;
    instruction_out.rs1_address = 5'b0;
    instruction_out.rs2_address = 5'b0;
   instruction_out.csr = csr::t'(instruction_in[31:20]);
    instruction_out.immediate   = 32'b0;


    casez (instruction_in)

        // =====================================================
        // LUI - Load Upper Immediate
        //
        // Put the immediate into the upper 20 bits of rd.
        // rd = immediate
        // =====================================================
        32'b????????????????????_?????_0110111: begin

            instruction_out.op         = op::LUI;
            instruction_out.rd_address = instruction_in[11:7];

            instruction_out.immediate[31:12] =
                instruction_in[31:12];

            instruction_out.immediate[11:0] =
                12'b0;

        end


        // =====================================================
        // AUIPC - Add Upper Immediate to PC
        //
        // rd = PC + immediate
        // =====================================================
        32'b????????????????????_?????_0010111: begin

            instruction_out.op         = op::AUIPC;
            instruction_out.rd_address = instruction_in[11:7];

            instruction_out.immediate[31:12] =
                instruction_in[31:12];

            instruction_out.immediate[11:0] =
                12'b0;

        end


        // =====================================================
        // JAL - Jump And Link
        //
        // Jump to PC + immediate.
        // Store PC + 4 into rd.
        // =====================================================
        32'b?????????????????????????_1101111: begin

            instruction_out.op         = op::JAL;
            instruction_out.rd_address = instruction_in[11:7];

            // Table:
            // imm[20 | 10:1 | 11 | 19:12]

            instruction_out.immediate[20] =
                instruction_in[31];

            instruction_out.immediate[10:1] =
                instruction_in[30:21];

            instruction_out.immediate[11] =
                instruction_in[20];

            instruction_out.immediate[19:12] =
                instruction_in[19:12];

            instruction_out.immediate[0] =
                1'b0;

            // Sign extension
            instruction_out.immediate[31:21] =
                {11{instruction_in[31]}};

        end


        // =====================================================
        // JALR - Jump And Link Register
        //
        // Jump to rs1 + immediate.
        // Store PC + 4 into rd.
        // =====================================================
        32'b????????????_?????_000_?????_1100111: begin

            instruction_out.op          = op::JALR;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // BEQ - Branch if Equal
        //
        // If rs1 == rs2:
        //     PC = PC + immediate
        // Otherwise:
        //     PC = PC + 4
        // =====================================================
        32'b???????_?????_?????_000_?????_1100011: begin

            instruction_out.op          = op::BEQ;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[12] =
                instruction_in[31];

            instruction_out.immediate[10:5] =
                instruction_in[30:25];

            instruction_out.immediate[4:1] =
                instruction_in[11:8];

            instruction_out.immediate[11] =
                instruction_in[7];

            instruction_out.immediate[0] =
                1'b0;

            instruction_out.immediate[31:13] =
                {19{instruction_in[31]}};

        end


        // =====================================================
        // BNE - Branch if Not Equal
        //
        // Branch if rs1 != rs2.
        // =====================================================
        32'b???????_?????_?????_001_?????_1100011: begin

            instruction_out.op          = op::BNE;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[12]   = instruction_in[31];
            instruction_out.immediate[10:5] = instruction_in[30:25];
            instruction_out.immediate[4:1]  = instruction_in[11:8];
            instruction_out.immediate[11]   = instruction_in[7];
            instruction_out.immediate[0]    = 1'b0;

            instruction_out.immediate[31:13] =
                {19{instruction_in[31]}};

        end


        // =====================================================
        // BLT - Branch if Less Than
        //
        // Branch if signed rs1 < signed rs2.
        // =====================================================
        32'b???????_?????_?????_100_?????_1100011: begin

            instruction_out.op          = op::BLT;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[12]   = instruction_in[31];
            instruction_out.immediate[10:5] = instruction_in[30:25];
            instruction_out.immediate[4:1]  = instruction_in[11:8];
            instruction_out.immediate[11]   = instruction_in[7];
            instruction_out.immediate[0]    = 1'b0;

            instruction_out.immediate[31:13] =
                {19{instruction_in[31]}};

        end


        // =====================================================
        // BGE - Branch if Greater Than or Equal
        //
        // Branch if signed rs1 >= signed rs2.
        // =====================================================
        32'b???????_?????_?????_101_?????_1100011: begin

            instruction_out.op          = op::BGE;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[12]   = instruction_in[31];
            instruction_out.immediate[10:5] = instruction_in[30:25];
            instruction_out.immediate[4:1]  = instruction_in[11:8];
            instruction_out.immediate[11]   = instruction_in[7];
            instruction_out.immediate[0]    = 1'b0;

            instruction_out.immediate[31:13] =
                {19{instruction_in[31]}};

        end


        // =====================================================
        // BLTU
        //
        // Branch if unsigned rs1 < unsigned rs2.
        // =====================================================
        32'b???????_?????_?????_110_?????_1100011: begin

            instruction_out.op          = op::BLTU;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[12]   = instruction_in[31];
            instruction_out.immediate[10:5] = instruction_in[30:25];
            instruction_out.immediate[4:1]  = instruction_in[11:8];
            instruction_out.immediate[11]   = instruction_in[7];
            instruction_out.immediate[0]    = 1'b0;

            instruction_out.immediate[31:13] =
                {19{instruction_in[31]}};

        end


        // =====================================================
        // BGEU
        //
        // Branch if unsigned rs1 >= unsigned rs2.
        // =====================================================
        32'b???????_?????_?????_111_?????_1100011: begin

            instruction_out.op          = op::BGEU;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[12]   = instruction_in[31];
            instruction_out.immediate[10:5] = instruction_in[30:25];
            instruction_out.immediate[4:1]  = instruction_in[11:8];
            instruction_out.immediate[11]   = instruction_in[7];
            instruction_out.immediate[0]    = 1'b0;

            instruction_out.immediate[31:13] =
                {19{instruction_in[31]}};

        end


        // =====================================================
        // LB - Load Byte
        //
        // Load signed 8-bit value from memory.
        // Address = rs1 + immediate.
        // Store result into rd.
        // =====================================================
        32'b????????????_?????_000_?????_0000011: begin

            instruction_out.op          = op::LB;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // LH - Load Halfword
        //
        // Load signed 16-bit value from memory.
        // =====================================================
        32'b????????????_?????_001_?????_0000011: begin

            instruction_out.op          = op::LH;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // LW - Load Word
        //
        // Load 32-bit value from memory.
        // Address = rs1 + immediate.
        // =====================================================
        32'b????????????_?????_010_?????_0000011: begin

            instruction_out.op          = op::LW;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // LBU - Load Byte Unsigned
        //
        // Load an 8-bit value and zero-extend it.
        // =====================================================
        32'b????????????_?????_100_?????_0000011: begin

            instruction_out.op          = op::LBU;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // LHU - Load Halfword Unsigned
        //
        // Load a 16-bit value and zero-extend it.
        // =====================================================
        32'b????????????_?????_101_?????_0000011: begin

            instruction_out.op          = op::LHU;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // SB - Store Byte
        //
        // Store low 8 bits of rs2 into memory.
        // Address = rs1 + immediate.
        // =====================================================
        32'b???????_?????_?????_000_?????_0100011: begin

            instruction_out.op          = op::SB;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[11:5] =
                instruction_in[31:25];

            instruction_out.immediate[4:0] =
                instruction_in[11:7];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // SH - Store Halfword
        //
        // Store low 16 bits of rs2 into memory.
        // =====================================================
        32'b???????_?????_?????_001_?????_0100011: begin

            instruction_out.op          = op::SH;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[11:5] =
                instruction_in[31:25];

            instruction_out.immediate[4:0] =
                instruction_in[11:7];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // SW - Store Word
        //
        // Store 32-bit value from rs2 into memory.
        // Address = rs1 + immediate.
        // =====================================================
        32'b???????_?????_?????_010_?????_0100011: begin

            instruction_out.op          = op::SW;
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

            instruction_out.immediate[11:5] =
                instruction_in[31:25];

            instruction_out.immediate[4:0] =
                instruction_in[11:7];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // ADDI
        //
        // rd = rs1 + immediate
        // =====================================================
        32'b????????????_?????_000_?????_0010011: begin

            instruction_out.op          = op::ADDI;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // SLTI
        //
        // rd = 1 if signed rs1 < signed immediate,
        // otherwise rd = 0.
        // =====================================================
        32'b????????????_?????_010_?????_0010011: begin

            instruction_out.op          = op::SLTI;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // SLTIU
        //
        // Unsigned less-than comparison with immediate.
        // =====================================================
        32'b????????????_?????_011_?????_0010011: begin

            instruction_out.op          = op::SLTIU;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // XORI
        //
        // rd = rs1 XOR immediate
        // =====================================================
        32'b????????????_?????_100_?????_0010011: begin

            instruction_out.op          = op::XORI;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // ORI
        //
        // rd = rs1 OR immediate
        // =====================================================
        32'b????????????_?????_110_?????_0010011: begin

            instruction_out.op          = op::ORI;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // ANDI
        //
        // rd = rs1 AND immediate
        // =====================================================
        32'b????????????_?????_111_?????_0010011: begin

            instruction_out.op          = op::ANDI;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[11:0] =
                instruction_in[31:20];

            instruction_out.immediate[31:12] =
                {20{instruction_in[31]}};

        end


        // =====================================================
        // SLLI
        //
        // Shift rs1 left by the immediate shift amount.
        // rd = rs1 << shamt
        // =====================================================
        32'b0000000_?????_?????_001_?????_0010011: begin

            instruction_out.op          = op::SLLI;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[4:0] =
                instruction_in[24:20];

            instruction_out.immediate[31:5] =
                27'b0;

        end


        // =====================================================
        // SRLI
        //
        // Logical right shift.
        // Fill new upper bits with zero.
        // =====================================================
        32'b0000000_?????_?????_101_?????_0010011: begin

            instruction_out.op          = op::SRLI;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[4:0] =
                instruction_in[24:20];

            instruction_out.immediate[31:5] =
                27'b0;

        end


        // =====================================================
        // SRAI
        //
        // Arithmetic right shift.
        // Preserve the sign bit while shifting.
        // =====================================================
        32'b0100000_?????_?????_101_?????_0010011: begin

            instruction_out.op          = op::SRAI;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.immediate[4:0] =
                instruction_in[24:20];

            instruction_out.immediate[31:5] =
                27'b0;

        end


        // =====================================================
        // ADD
        //
        // rd = rs1 + rs2
        // =====================================================
        32'b0000000_?????_?????_000_?????_0110011: begin

            instruction_out.op          = op::ADD;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // SUB
        //
        // rd = rs1 - rs2
        // =====================================================
        32'b0100000_?????_?????_000_?????_0110011: begin

            instruction_out.op          = op::SUB;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // SLL
        //
        // Shift rs1 left by amount contained in rs2.
        // =====================================================
        32'b0000000_?????_?????_001_?????_0110011: begin

            instruction_out.op          = op::SLL;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // SLT
        //
        // rd = 1 if signed rs1 < signed rs2.
        // =====================================================
        32'b0000000_?????_?????_010_?????_0110011: begin

            instruction_out.op          = op::SLT;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // SLTU
        //
        // rd = 1 if unsigned rs1 < unsigned rs2.
        // =====================================================
        32'b0000000_?????_?????_011_?????_0110011: begin

            instruction_out.op          = op::SLTU;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // XOR
        //
        // rd = rs1 XOR rs2
        // =====================================================
        32'b0000000_?????_?????_100_?????_0110011: begin

            instruction_out.op          = op::XOR;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // SRL
        //
        // Logical right shift.
        // =====================================================
        32'b0000000_?????_?????_101_?????_0110011: begin

            instruction_out.op          = op::SRL;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // SRA
        //
        // Arithmetic right shift.
        // =====================================================
        32'b0100000_?????_?????_101_?????_0110011: begin

            instruction_out.op          = op::SRA;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // OR
        //
        // rd = rs1 OR rs2
        // =====================================================
        32'b0000000_?????_?????_110_?????_0110011: begin

            instruction_out.op          = op::OR;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // AND
        //
        // rd = rs1 AND rs2
        // =====================================================
        32'b0000000_?????_?????_111_?????_0110011: begin

            instruction_out.op          = op::AND;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];
            instruction_out.rs2_address = instruction_in[24:20];

        end


        // =====================================================
        // FENCE
        //
        // Memory-ordering instruction.
        // HaDes-V handles it effectively as a NOP.
        // =====================================================
        32'b????????????_?????_000_?????_0001111: begin

            instruction_out.op = op::FENCE;

        end


        // =====================================================
        // FENCE.I
        //
        // Synchronize instruction fetching after memory changes.
        // HaDes-V handles this later in Writeback.
        // =====================================================
        32'b????????????_?????_001_?????_0001111: begin

            instruction_out.op = op::FENCE_I;

        end


        // =====================================================
        // ECALL
        //
        // Request an environment/system call.
        // HaDes-V handles this as an exception.
        // =====================================================
        32'b000000000000_00000_000_00000_1110011: begin

            instruction_out.op = op::ECALL;

        end


        // =====================================================
        // EBREAK
        //
        // Trigger a breakpoint exception.
        // =====================================================
        32'b000000000001_00000_000_00000_1110011: begin

            instruction_out.op = op::EBREAK;

        end


        // =====================================================
        // MRET
        //
        // Return from a machine-mode trap/exception.
        // =====================================================
        32'b001100000010_00000_000_00000_1110011: begin

            instruction_out.op = op::MRET;

        end


        // =====================================================
        // WFI
        //
        // Wait For Interrupt.
        // In HaDes-V it is treated as a NOP.
        // =====================================================
        32'b000100000101_00000_000_00000_1110011: begin

            instruction_out.op = op::WFI;

        end


        // =====================================================
        // CSRRW
        //
        // Read CSR into rd.
        // Write value from rs1 into CSR.
        // =====================================================
        32'b????????????_?????_001_?????_1110011: begin

            instruction_out.op          = op::CSRRW;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.csr =
                csr::t'(instruction_in[31:20]);

        end


        // =====================================================
        // CSRRS
        //
        // Read CSR into rd.
        // Set selected CSR bits using rs1.
        // =====================================================
        32'b????????????_?????_010_?????_1110011: begin

            instruction_out.op          = op::CSRRS;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.csr =
                csr::t'(instruction_in[31:20]);

        end


        // =====================================================
        // CSRRC
        //
        // Read CSR into rd.
        // Clear selected CSR bits using rs1.
        // =====================================================
        32'b????????????_?????_011_?????_1110011: begin

            instruction_out.op          = op::CSRRC;
            instruction_out.rd_address  = instruction_in[11:7];
            instruction_out.rs1_address = instruction_in[19:15];

            instruction_out.csr =
                csr::t'(instruction_in[31:20]);

        end


        // =====================================================
        // CSRRWI
        //
        // Read CSR into rd.
        // Write a 5-bit immediate value into CSR.
        // =====================================================
        32'b????????????_?????_101_?????_1110011: begin

            instruction_out.op         = op::CSRRWI;
            instruction_out.rd_address = instruction_in[11:7];

            instruction_out.csr =
                csr::t'(instruction_in[31:20]);

            instruction_out.immediate[4:0] =
                instruction_in[19:15];

            instruction_out.immediate[31:5] =
                27'b0;

        end


        // =====================================================
        // CSRRSI
        //
        // Read CSR into rd.
        // Set CSR bits using a 5-bit immediate mask.
        // =====================================================
        32'b????????????_?????_110_?????_1110011: begin

            instruction_out.op         = op::CSRRSI;
            instruction_out.rd_address = instruction_in[11:7];

            instruction_out.csr =
                csr::t'(instruction_in[31:20]);

            instruction_out.immediate[4:0] =
                instruction_in[19:15];

            instruction_out.immediate[31:5] =
                27'b0;

        end


        // =====================================================
        // CSRRCI
        //
        // Read CSR into rd.
        // Clear CSR bits using a 5-bit immediate mask.
        // =====================================================
        32'b????????????_?????_111_?????_1110011: begin

            instruction_out.op         = op::CSRRCI;
            instruction_out.rd_address = instruction_in[11:7];

            instruction_out.csr =
                csr::t'(instruction_in[31:20]);

            instruction_out.immediate[4:0] =
                instruction_in[19:15];

            instruction_out.immediate[31:5] =
                27'b0;

        end


        // Anything not listed above is illegal
        default: begin

            instruction_out.op = op::ILLEGAL;
                instruction_out.rd_address =
        instruction_in[11:7];

    instruction_out.rs1_address =
        instruction_in[19:15];

        end

    endcase

end

endmodule