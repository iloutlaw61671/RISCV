module test_cpu;

    // -----------------------------------------------------
    // Clock, reset and interrupts
    // -----------------------------------------------------

    logic clk;
    logic rst;

    logic external_interrupt_in;
    logic timer_interrupt_in;


    // -----------------------------------------------------
    // Wishbone buses
    // -----------------------------------------------------

    wishbone_interface fetch_bus();
    wishbone_interface mem_bus();


    // -----------------------------------------------------
    // CPU under test
    // -----------------------------------------------------

    cpu dut (
        .clk                  (clk),
        .rst                  (rst),

        .memory_fetch_port    (fetch_bus.master),
        .memory_mem_port      (mem_bus.master),

        .external_interrupt_in(external_interrupt_in),
        .timer_interrupt_in   (timer_interrupt_in)
    );


    // -----------------------------------------------------
    // Clock generation
    // -----------------------------------------------------

    initial begin
        clk = 1'b0;

        forever begin
            #5 clk = ~clk;
        end
    end


    // -----------------------------------------------------
    // Reset and interrupts
    // -----------------------------------------------------

    initial begin

        rst = 1'b1;

        external_interrupt_in = 1'b0;
        timer_interrupt_in    = 1'b0;

        // Keep CPU in reset for a few clock cycles
        #20;

        rst = 1'b0;

    end


    // -----------------------------------------------------
    // Fake instruction memory
    // -----------------------------------------------------

    always_comb begin

        // Default slave response
        fetch_bus.ack      = 1'b0;
        fetch_bus.err      = 1'b0;

        // Default instruction = NOP
        // addi x0, x0, 0
        fetch_bus.dat_miso = 32'h00000013;


        // CPU is requesting an instruction
        if (fetch_bus.cyc && fetch_bus.stb) begin

            fetch_bus.ack = 1'b1;

            case (fetch_bus.adr)

                // First instruction
                32'h00010000: begin

                    // add x1, x0, x0
                    fetch_bus.dat_miso = 32'h000000B3;

                end


                // Every other location contains a NOP
                default: begin

                    // addi x0, x0, 0
                    fetch_bus.dat_miso = 32'h00000013;

                end

            endcase

        end

    end


    // -----------------------------------------------------
    // Fake data memory
    // -----------------------------------------------------

    always_comb begin

        mem_bus.ack      = 1'b0;
        mem_bus.err      = 1'b0;
        mem_bus.dat_miso = 32'h00000000;


        // Our ADD instruction does not need data memory.
        // If the CPU nevertheless makes a transaction,
        // acknowledge it so that it cannot stall forever.

        if (mem_bus.cyc && mem_bus.stb) begin

            mem_bus.ack = 1'b1;

        end

    end


    // -----------------------------------------------------
    // End simulation
    // -----------------------------------------------------

    initial begin

        // Give the instruction enough time to travel through:
        //
        // Fetch -> Decode -> Execute -> Memory -> Writeback

        #200;

        $display("------------------------------");
        $display("CPU test finished");
        $display("------------------------------");

        $finish;

    end


endmodule