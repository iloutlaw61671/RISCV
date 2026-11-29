module register_file (
    input logic clk,
    input logic rst,

    input  logic [4:0]  read_address1,
    output logic [31:0] read_data1,

    input  logic [4:0]  read_address2,
    output logic [31:0] read_data2,

    input logic [4:0]  write_address,
    input logic [31:0] write_data,
    input logic        write_enable,

    // Extra read port for the debugger, so it can show the
    // registers while the CPU is halted. Decode never uses it.
    input  logic [4:0]  debug_read_address,
    output logic [31:0] debug_read_data
);

    // 32 general-purpose registers: x0 to x31
    logic [31:0] registers [0:31];


    // =====================================================
    // Combinational reads
    // =====================================================

    always_comb begin

        // x0 must always read as zero
        if (read_address1 == 5'd0)
            read_data1 = 32'b0;
        else
            read_data1 = registers[read_address1];


        if (read_address2 == 5'd0)
            read_data2 = 32'b0;
        else
            read_data2 = registers[read_address2];


        if (debug_read_address == 5'd0)
            debug_read_data = 32'b0;
        else
            debug_read_data = registers[debug_read_address];

    end


    // =====================================================
    // Synchronous write
    // =====================================================

    always_ff @(posedge clk) begin

        if (rst) begin

            // Reset all registers to zero
            for (int i = 0; i < 32; i = i + 1) begin
                registers[i] <= 32'b0;
            end

        end

        else begin

            // Never write to x0
            if (write_enable && (write_address != 5'd0)) begin
                registers[write_address] <= write_data;
            end

        end

    end

endmodule