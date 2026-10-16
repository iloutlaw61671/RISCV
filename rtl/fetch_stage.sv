/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: fetch_stage.sv
 */



module fetch_stage (
    input logic clk,
    input logic rst,

    // Memory interface
    wishbone_interface.master wb,

    //  Output data
    output logic [31:0] instruction_reg_out,
    output logic [31:0] program_counter_reg_out,

    // Pipeline control
    output pipeline_status::forwards_t  status_forwards_out,
    input  pipeline_status::backwards_t status_backwards_in,
    input  logic [31:0] jump_address_backwards_in
);
logic [31:0] current_pc;

always_comb begin
    wb.cyc      = 1'b1;
    wb.stb      = 1'b1;
    wb.adr      = current_pc >> 2;
    wb.sel      = 4'b1111;
    wb.we       = 1'b0;
    wb.dat_mosi = 32'b0;
end

always_ff @(posedge clk) begin

    if (rst) begin
            current_pc<= constants::RESET_ADDRESS;

            instruction_reg_out     <= 32'b0;
           program_counter_reg_out <= constants::RESET_ADDRESS;

            status_forwards_out     <= pipeline_status::BUBBLE;

        // pipeline starts empty

    end


    else if (status_backwards_in == pipeline_status::JUMP) begin
        // redirect PC
        // flush current instruction
        program_counter_reg_out <= current_pc;  //JUST TO SATISFY GOLDEN REFERENCE
        current_pc<=jump_address_backwards_in;
        status_forwards_out <= pipeline_status::BUBBLE;




    end
    else if (status_backwards_in == pipeline_status::STALL) begin
        // hold current registers

            instruction_reg_out     <= instruction_reg_out;
            program_counter_reg_out <= program_counter_reg_out;
            current_pc              <= current_pc;
            status_forwards_out     <= status_forwards_out;


            end


    else begin

        // normal Wishbone fetch handling
        // Request one 32-bit instruction from RAM
       
            if(wb.err==1'b1) begin
                program_counter_reg_out <= current_pc;
                status_forwards_out     <= pipeline_status::FETCH_FAULT;
            end   
            else if(wb.ack==1'b1) begin

                   instruction_reg_out<= wb.dat_miso;
                   program_counter_reg_out<=current_pc;
                   current_pc<=current_pc+4;
                   status_forwards_out<=pipeline_status::VALID;
            end

            else begin
                    status_forwards_out<=pipeline_status::BUBBLE;


     end
     
end
end
endmodule
