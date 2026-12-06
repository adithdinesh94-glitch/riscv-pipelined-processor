
`timescale 1ns/1ps

module tb_pc;

    reg clk;
    reg reset;

    wire [31:0] pc_out;

    // Module instantiation
    pc dut (
        .clk(clk),
        .reset(reset),
        .next_pc(32'b0),
        .pc_out(pc_out)
    );

    // Clock generation
    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin

        // Waveform generation
        $dumpfile("build/pc.vcd");
        $dumpvars(0, tb_pc);

        // TEST 1: Initial reset
        reset = 1'b1;

        @(posedge clk);
        #1;

        if (pc_out === 32'd0)
            $display("Initial reset test PASSED");
        else
            $fatal(1, "Initial reset test FAILED");


        // TEST 2: Sequential increment
        @(negedge clk);
        reset = 1'b0;

        @(posedge clk);
        #1;

        if (pc_out !== 32'd4)
            $fatal(1, "PC increment to 4 FAILED");

        @(posedge clk);
        #1;

        if (pc_out !== 32'd8)
            $fatal(1, "PC increment to 8 FAILED");

        @(posedge clk);
        #1;

        if (pc_out !== 32'd12)
            $fatal(1, "PC increment to 12 FAILED");

        $display("Sequential increment test PASSED");


        // TEST 3: Clock-controlled update
        @(negedge clk);
        #1;

        if (pc_out === 32'd12)
            $display("Clock-controlled update test PASSED");
        else
            $fatal(1, "Clock-controlled update test FAILED");


        // TEST 4: Reset during execution
        reset = 1'b1;

        #1;

        // PC should not reset before rising edge
        if (pc_out !== 32'd12)
            $fatal(1, "Synchronous reset test FAILED");

        @(posedge clk);
        #1;

        if (pc_out === 32'd0)
            $display("Reset during execution test PASSED");
        else
            $fatal(1, "Reset during execution test FAILED");


        // TEST 5: Restart after reset
        @(negedge clk);
        reset = 1'b0;

        @(posedge clk);
        #1;

        if (pc_out === 32'd4)
            $display("Restart after reset test PASSED");
        else
            $fatal(1, "Restart after reset test FAILED");


        $display("ALL PC TESTS PASSED");

        $finish;

    end

endmodule
