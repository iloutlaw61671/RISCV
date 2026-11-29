module decode_stage (
    input logic clk,
    input logic rst,

    // Inputs
    input logic [31:0]  instruction_in,
    input logic [31:0]  program_counter_in,
    input forwarding::t exe_forwarding_in,
    input forwarding::t mem_forwarding_in,
    input forwarding::t wb_forwarding_in,

    // Output Registers
    output logic [31:0]   rs1_data_reg_out,
    output logic [31:0]   rs2_data_reg_out,
    output logic [31:0]   program_counter_reg_out,
    output instruction::t instruction_reg_out,

    // Pipeline control
    input  pipeline_status::forwards_t  status_forwards_in,
    output pipeline_status::forwards_t  status_forwards_out,

    input  pipeline_status::backwards_t status_backwards_in,
    output pipeline_status::backwards_t status_backwards_out,

    input  logic [31:0] jump_address_backwards_in,
    output logic [31:0] jump_address_backwards_out,

    // For the debugger: read any register (only used while halted)
    input  logic [4:0]  debug_register_address_in,
    output logic [31:0] debug_register_data_out
);


    // =========================================================
    // Instruction Decoder
    // =========================================================

    instruction::t decoded_instruction;

    instruction_decoder decoder (
        .instruction_in  (instruction_in),
        .instruction_out (decoded_instruction)
    );


    // =========================================================
    // Register File
    // =========================================================

    logic [31:0] rs1_register_data;
    logic [31:0] rs2_register_data;

    register_file registers (
        .clk           (clk),
        .rst           (rst),

        // Read rs1
        .read_address1 (decoded_instruction.rs1_address),
        .read_data1    (rs1_register_data),

        // Read rs2
        .read_address2 (decoded_instruction.rs2_address),
        .read_data2    (rs2_register_data),

        // Write the result that reaches Writeback
        .write_address (wb_forwarding_in.address),
        .write_data    (wb_forwarding_in.data),

        .write_enable  (
            wb_forwarding_in.data_valid &&
            (wb_forwarding_in.address != 5'b0)
        ),

        // Read for the debugger
        .debug_read_address (debug_register_address_in),
        .debug_read_data    (debug_register_data_out)
    );


    // =========================================================
    // Forwarding
    // =========================================================

    logic [31:0] rs1_data;
    logic [31:0] rs2_data;

    logic rs1_valid;
    logic rs2_valid;


    always_comb begin

        // Normally take values from the register file
        rs1_data  = rs1_register_data;
        rs2_data  = rs2_register_data;

        rs1_valid = 1'b1;
        rs2_valid = 1'b1;


        // -----------------------------------------------------
        // RS1 forwarding
        // -----------------------------------------------------

        // x0 is always zero and never needs forwarding
        if (decoded_instruction.rs1_address == 5'b0) begin

            rs1_data  = 32'b0;
            rs1_valid = 1'b1;

        end

        // Execute has highest priority because it contains
        // the newest instruction.
        else if (
            exe_forwarding_in.address ==
            decoded_instruction.rs1_address
        ) begin

            rs1_data  = exe_forwarding_in.data;
            rs1_valid = exe_forwarding_in.data_valid;

        end

        else if (
            mem_forwarding_in.address ==
            decoded_instruction.rs1_address
        ) begin

            rs1_data  = mem_forwarding_in.data;
            rs1_valid = mem_forwarding_in.data_valid;

        end

        else if (
            wb_forwarding_in.address ==
            decoded_instruction.rs1_address
        ) begin

            rs1_data  = wb_forwarding_in.data;
            rs1_valid = wb_forwarding_in.data_valid;

        end


        // -----------------------------------------------------
        // RS2 forwarding
        // -----------------------------------------------------

        if (decoded_instruction.rs2_address == 5'b0) begin

            rs2_data  = 32'b0;
            rs2_valid = 1'b1;

        end

        else if (
            exe_forwarding_in.address ==
            decoded_instruction.rs2_address
        ) begin

            rs2_data  = exe_forwarding_in.data;
            rs2_valid = exe_forwarding_in.data_valid;

        end

        else if (
            mem_forwarding_in.address ==
            decoded_instruction.rs2_address
        ) begin

            rs2_data  = mem_forwarding_in.data;
            rs2_valid = mem_forwarding_in.data_valid;

        end

        else if (
            wb_forwarding_in.address ==
            decoded_instruction.rs2_address
        ) begin

            rs2_data  = wb_forwarding_in.data;
            rs2_valid = wb_forwarding_in.data_valid;

        end

    end


    // =========================================================
    // Do we need to stall because forwarded data is not ready?
    // =========================================================

    logic forwarding_stall;

    always_comb begin

        forwarding_stall = 1'b0;

        if (status_forwards_in == pipeline_status::VALID) begin

            if (!rs1_valid || !rs2_valid)
                forwarding_stall = 1'b1;

        end

    end


    // =========================================================
    // Backwards Pipeline Control
    //
    // IMPORTANT:
    // This must be combinational.
    // =========================================================

    always_comb begin

        // Jump address simply passes backwards
        jump_address_backwards_out =
            jump_address_backwards_in;


        // A later stage gets priority
        if (status_backwards_in == pipeline_status::JUMP) begin

            status_backwards_out =
                pipeline_status::JUMP;

        end

        else if (status_backwards_in == pipeline_status::STALL) begin

            status_backwards_out =
                pipeline_status::STALL;

        end

        // Decode itself needs to stall because data is unavailable
        else if (forwarding_stall) begin

            status_backwards_out =
                pipeline_status::STALL;

        end

        else begin

            status_backwards_out =
                pipeline_status::READY;

        end

    end


    // =========================================================
    // Decode Stage Output Registers
    // =========================================================

    always_ff @(posedge clk) begin

if (rst) begin
    rs1_data_reg_out        <= 32'b0;
    rs2_data_reg_out        <= 32'b0;
    program_counter_reg_out <= program_counter_in;
    instruction_reg_out.op          <= op::ADDI;
    instruction_reg_out.rd_address  <= 5'd0;
    instruction_reg_out.rs1_address <= 5'd0;
    instruction_reg_out.rs2_address <= 5'd0;
    instruction_reg_out.csr         <= csr::t'(0);
    instruction_reg_out.immediate   <= 32'd0;
    status_forwards_out     <= pipeline_status::BUBBLE;
end


        // -----------------------------------------------------
        // A later stage requests a jump.
        // Abort the current Decode instruction.
        // -----------------------------------------------------

        else if (status_backwards_in == pipeline_status::JUMP) begin

            status_forwards_out <= pipeline_status::BUBBLE;
                rs1_data_reg_out <= 32'b0;
                rs2_data_reg_out <= 32'b0;

                program_counter_reg_out <= program_counter_in;  //Just to satisfy golden reference
                instruction_reg_out     <= decoded_instruction;



        end


        // -----------------------------------------------------
        // Execute/later stage is stalled.
        // Hold all Decode output registers.
        // -----------------------------------------------------

        else if (status_backwards_in == pipeline_status::STALL) begin

            // No assignments:
            // registers keep their previous values.

        end


        // -----------------------------------------------------
        // We need a source register value that is not ready yet.
        //
        // Stall Fetch and send a bubble into Execute.
        // -----------------------------------------------------

else if (forwarding_stall) begin

    // Keep information about the current instruction
    program_counter_reg_out <= program_counter_in;
    instruction_reg_out     <= decoded_instruction;

    rs1_data_reg_out <= rs1_data;
    rs2_data_reg_out <= rs2_data;

    // But do NOT let Execute process it yet
    status_forwards_out <= pipeline_status::BUBBLE;

end


        // -----------------------------------------------------
        // Normal Decode operation
        // -----------------------------------------------------

        else begin

            program_counter_reg_out <= program_counter_in;


            // If Fetch gave us a valid instruction,
            // decode it normally.
            if (status_forwards_in == pipeline_status::VALID) begin

                instruction_reg_out <= decoded_instruction;

                rs1_data_reg_out <= rs1_data;
                rs2_data_reg_out <= rs2_data;


                // Decode-specific exceptions
                case (decoded_instruction.op)

                    op::ILLEGAL: begin
                        status_forwards_out <=
                            pipeline_status::ILLEGAL_INSTRUCTION;
                    end

                    op::ECALL: begin
                        status_forwards_out <=
                            pipeline_status::ECALL;
                    end

                    op::EBREAK: begin
                        status_forwards_out <=
                            pipeline_status::EBREAK;
                    end

                    default: begin
                        status_forwards_out <=
                            pipeline_status::VALID;
                    end

                endcase

            end


            // Fetch sent a BUBBLE or an earlier exception.
            // Decode simply passes that status onward.
           else begin

        status_forwards_out <= status_forwards_in;

        // Match golden-reference BUBBLE payload
        if (status_forwards_in == pipeline_status::BUBBLE) begin

            instruction_reg_out <= decoded_instruction;

            rs1_data_reg_out <= rs1_data;
            rs2_data_reg_out <= rs2_data;

    end

end

        end

    end

endmodule