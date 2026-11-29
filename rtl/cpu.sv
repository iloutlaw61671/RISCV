/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: cpu.sv
 */



module cpu (
     input logic clk,
     input logic rst,



    wishbone_interface.master memory_fetch_port,
    wishbone_interface.master memory_mem_port,

     input logic external_interrupt_in,
     input logic timer_interrupt_in,

     // For the debugger: 1 = no instruction inside the pipeline
     output logic pipeline_empty_out,

     // For the debugger: read any register (only used while halted)
     input  logic [4:0]  debug_register_address_in,
     output logic [31:0] debug_register_data_out

);

// FETCH -> DECODE
     logic [31:0]  INSTRUCTION_FETCH_TO_DECODE;
     logic [31:0]  PC_FETCH_TO_DECODE;


// FORWARDING TO DECODE
     forwarding::t EXE_FORWARDING;
     forwarding::t MEM_FORWARDING;
     forwarding::t WB_FORWARDING;


// DECODE -> EXECUTE
     logic [31:0]   RS1_DATA;
     logic [31:0]   RS2_DATA;
     logic [31:0]   PC_DECODE_TO_EXECUTE;
     instruction::t INSTRUCTION_DECODE_TO_EXECUTE;


// EXECUTE -> MEMORY
     logic [31:0]   SOURCE_DATA_EXECUTE_TO_MEMORY;
     logic [31:0]   RD_DATA_EXECUTE_TO_MEMORY;
     instruction::t INSTRUCTION_EXECUTE_TO_MEMORY;
     logic [31:0]   PC_EXECUTE_TO_MEMORY;
     logic [31:0]   NEXT_PC_EXECUTE_TO_MEMORY;


// MEMORY -> WRITEBACK
     logic [31:0]   SOURCE_DATA_MEMORY_TO_WRITEBACK;
     logic [31:0]   RD_DATA_MEMORY_TO_WRITEBACK;
     instruction::t INSTRUCTION_MEMORY_TO_WRITEBACK;
     logic [31:0]   PC_MEMORY_TO_WRITEBACK;
     logic [31:0]   NEXT_PC_MEMORY_TO_WRITEBACK;


// PIPELINE CONTROL FETCH <-> DECODE
     pipeline_status::forwards_t  STATUS_FORWARDS_FETCH_TO_DECODE;
     pipeline_status::backwards_t STATUS_BACKWARDS_DECODE_TO_FETCH;
     logic [31:0] JUMP_ADDRESS_DECODE_TO_FETCH;


// PIPELINE CONTROL DECODE <-> EXECUTE
     pipeline_status::forwards_t  STATUS_FORWARDS_DECODE_TO_EXECUTE;
     pipeline_status::backwards_t STATUS_BACKWARDS_EXECUTE_TO_DECODE;
     logic [31:0] JUMP_ADDRESS_EXECUTE_TO_DECODE;


// PIPELINE CONTROL EXECUTE <-> MEMORY
     pipeline_status::forwards_t  STATUS_FORWARDS_EXECUTE_TO_MEMORY;
     pipeline_status::backwards_t STATUS_BACKWARDS_MEMORY_TO_EXECUTE;
     logic [31:0] JUMP_ADDRESS_MEMORY_TO_EXECUTE;


// PIPELINE CONTROL MEMORY <-> WRITEBACK
     pipeline_status::forwards_t  STATUS_FORWARDS_MEMORY_TO_WRITEBACK;
     pipeline_status::backwards_t STATUS_BACKWARDS_WRITEBACK_TO_MEMORY;
     logic [31:0] JUMP_ADDRESS_WRITEBACK_TO_MEMORY;



// FETCH STAGE
fetch_stage fetch(
        .clk                         (clk),
        .rst                         (rst),

        .wb                          (memory_fetch_port),

        .instruction_reg_out         (INSTRUCTION_FETCH_TO_DECODE),
        .program_counter_reg_out     (PC_FETCH_TO_DECODE),

        .status_forwards_out         (STATUS_FORWARDS_FETCH_TO_DECODE),
        .status_backwards_in         (STATUS_BACKWARDS_DECODE_TO_FETCH),
        .jump_address_backwards_in   (JUMP_ADDRESS_DECODE_TO_FETCH)
);


// DECODE STAGE
decode_stage decode(
        .clk                         (clk),
        .rst                         (rst),

        .instruction_in              (INSTRUCTION_FETCH_TO_DECODE),
        .program_counter_in          (PC_FETCH_TO_DECODE),

        .exe_forwarding_in           (EXE_FORWARDING),
        .mem_forwarding_in           (MEM_FORWARDING),
        .wb_forwarding_in            (WB_FORWARDING),

        .rs1_data_reg_out            (RS1_DATA),
        .rs2_data_reg_out            (RS2_DATA),
        .program_counter_reg_out     (PC_DECODE_TO_EXECUTE),
        .instruction_reg_out         (INSTRUCTION_DECODE_TO_EXECUTE),

        .status_forwards_in          (STATUS_FORWARDS_FETCH_TO_DECODE),
        .status_forwards_out         (STATUS_FORWARDS_DECODE_TO_EXECUTE),

        .status_backwards_in         (STATUS_BACKWARDS_EXECUTE_TO_DECODE),
        .status_backwards_out        (STATUS_BACKWARDS_DECODE_TO_FETCH),

        .jump_address_backwards_in   (JUMP_ADDRESS_EXECUTE_TO_DECODE),
        .jump_address_backwards_out  (JUMP_ADDRESS_DECODE_TO_FETCH),

        .debug_register_address_in   (debug_register_address_in),
        .debug_register_data_out     (debug_register_data_out)
);


// EXECUTE STAGE
execute_stage execute(
        .clk                         (clk),
        .rst                         (rst),

        .rs1_data_in                 (RS1_DATA),
        .rs2_data_in                 (RS2_DATA),
        .instruction_in              (INSTRUCTION_DECODE_TO_EXECUTE),
        .program_counter_in          (PC_DECODE_TO_EXECUTE),

        .source_data_reg_out         (SOURCE_DATA_EXECUTE_TO_MEMORY),
        .rd_data_reg_out             (RD_DATA_EXECUTE_TO_MEMORY),
        .instruction_reg_out         (INSTRUCTION_EXECUTE_TO_MEMORY),
        .program_counter_reg_out     (PC_EXECUTE_TO_MEMORY),
        .next_program_counter_reg_out(NEXT_PC_EXECUTE_TO_MEMORY),

        .forwarding_out              (EXE_FORWARDING),

        .status_forwards_in          (STATUS_FORWARDS_DECODE_TO_EXECUTE),
        .status_forwards_out         (STATUS_FORWARDS_EXECUTE_TO_MEMORY),

        .status_backwards_in         (STATUS_BACKWARDS_MEMORY_TO_EXECUTE),
        .status_backwards_out        (STATUS_BACKWARDS_EXECUTE_TO_DECODE),

        .jump_address_backwards_in   (JUMP_ADDRESS_MEMORY_TO_EXECUTE),
        .jump_address_backwards_out  (JUMP_ADDRESS_EXECUTE_TO_DECODE)
);


// MEMORY STAGE
memory_stage memory(
        .clk                         (clk),
        .rst                         (rst),

        .wb                          (memory_mem_port),

        .source_data_in              (SOURCE_DATA_EXECUTE_TO_MEMORY),
        .rd_data_in                  (RD_DATA_EXECUTE_TO_MEMORY),
        .instruction_in              (INSTRUCTION_EXECUTE_TO_MEMORY),
        .program_counter_in          (PC_EXECUTE_TO_MEMORY),
        .next_program_counter_in     (NEXT_PC_EXECUTE_TO_MEMORY),

        .source_data_reg_out         (SOURCE_DATA_MEMORY_TO_WRITEBACK),
        .rd_data_reg_out             (RD_DATA_MEMORY_TO_WRITEBACK),
        .instruction_reg_out         (INSTRUCTION_MEMORY_TO_WRITEBACK),
        .program_counter_reg_out     (PC_MEMORY_TO_WRITEBACK),
        .next_program_counter_reg_out(NEXT_PC_MEMORY_TO_WRITEBACK),

        .forwarding_out              (MEM_FORWARDING),

        .status_forwards_in          (STATUS_FORWARDS_EXECUTE_TO_MEMORY),
        .status_forwards_out         (STATUS_FORWARDS_MEMORY_TO_WRITEBACK),

        .status_backwards_in         (STATUS_BACKWARDS_WRITEBACK_TO_MEMORY),
        .status_backwards_out        (STATUS_BACKWARDS_MEMORY_TO_EXECUTE),

        .jump_address_backwards_in   (JUMP_ADDRESS_WRITEBACK_TO_MEMORY),
        .jump_address_backwards_out  (JUMP_ADDRESS_MEMORY_TO_EXECUTE)
);


// WRITEBACK STAGE
writeback_stage writeback(
        .clk                         (clk),
        .rst                         (rst),

        .source_data_in              (SOURCE_DATA_MEMORY_TO_WRITEBACK),
        .rd_data_in                  (RD_DATA_MEMORY_TO_WRITEBACK),
        .instruction_in              (INSTRUCTION_MEMORY_TO_WRITEBACK),
        .program_counter_in          (PC_MEMORY_TO_WRITEBACK),
        .next_program_counter_in     (NEXT_PC_MEMORY_TO_WRITEBACK),

        .external_interrupt_in       (external_interrupt_in),
        .timer_interrupt_in          (timer_interrupt_in),

        .forwarding_out              (WB_FORWARDING),

        .status_forwards_in          (STATUS_FORWARDS_MEMORY_TO_WRITEBACK),

        .status_backwards_out        (STATUS_BACKWARDS_WRITEBACK_TO_MEMORY),
        .jump_address_backwards_out  (JUMP_ADDRESS_WRITEBACK_TO_MEMORY)
);

// -----------------------------------------------------
// For the debugger: the pipeline is empty when every
// stage passes a BUBBLE to the next one.
// -----------------------------------------------------

assign pipeline_empty_out =
    (STATUS_FORWARDS_FETCH_TO_DECODE     == pipeline_status::BUBBLE) &&
    (STATUS_FORWARDS_DECODE_TO_EXECUTE   == pipeline_status::BUBBLE) &&
    (STATUS_FORWARDS_EXECUTE_TO_MEMORY   == pipeline_status::BUBBLE) &&
    (STATUS_FORWARDS_MEMORY_TO_WRITEBACK == pipeline_status::BUBBLE);

// -----------------------------------------------------
// Waveform generation
// -----------------------------------------------------

initial begin
    $dumpfile("test_cpu.fst");
    $dumpvars(0, test_cpu);
end
endmodule
