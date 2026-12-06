
`timescale 1ns/1ps

module tb_regfile;

    reg clk;
    reg write_enable;
    reg [4:0] rs1;
    reg [4:0] rs2;
    reg [4:0] rd;
    reg [31:0] write_data;

    wire [31:0] read_data1;
    wire [31:0] read_data2;

    // Module instantiation
    regfile dut (
        .clk(clk),
        .reset(1'b0),
        .debug_address(5'b0),
        .debug_data(),
        .write_enable(write_enable),
        .rs1(rs1),
        .rs2(rs2),
        .rd(rd),
        .write_data(write_data),
        .read_data1(read_data1),
        .read_data2(read_data2)
    );

    // Clock generation
    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin

        // Waveform generation
        $dumpfile("build/regfile.vcd");
        $dumpvars(0, tb_regfile);

        // Initialize inputs
        rs1 = 5'd0;
        rs2 = 5'd0;
        rd = 5'd0;
        write_data = 32'd0;
        write_enable = 1'b0;

        // TEST 1: Write into x1 and x2
        rd = 5'd1;
        write_data = 32'd10;
        write_enable = 1'b1;

        #10;

        rd = 5'd2;
        write_data = 32'd20;

        #10;

        write_enable = 1'b0;

        // Read both registers
        rs1 = 5'd1;
        rs2 = 5'd2;

        #1;

        if (read_data1 === 32'd10 &&
            read_data2 === 32'd20)
            $display("Register read/write test PASSED");
        else
            $fatal(1, "Register read/write test FAILED");


        // TEST 2: Write enable verification
        rd = 5'd1;
        write_data = 32'd100;
        write_enable = 1'b0;

        #10;

        if (read_data1 === 32'd10)
            $display("Write enable test PASSED");
        else
            $fatal(1, "Write enable test FAILED");


        // TEST 3: x0 protection
        rd = 5'd0;
        write_data = 32'd50;
        write_enable = 1'b1;

        #10;

        write_enable = 1'b0;
        rs1 = 5'd0;
        rs2 = 5'd0;

        #1;

        if (read_data1 === 32'd0 &&
            read_data2 === 32'd0)
            $display("x0 protection test PASSED");
        else
            $fatal(1, "x0 protection test FAILED");


        // TEST 4: Clock-controlled writing
        @(negedge clk);

        rd = 5'd1;
        write_data = 32'd200;
        write_enable = 1'b1;
        rs1 = 5'd1;

        #1;

        // Check before rising edge
        if (read_data1 === 32'd10)
            $display("Before clock edge test PASSED");
        else
            $fatal(1, "Before clock edge test FAILED");

        @(posedge clk);

        #1;

        // Check after rising edge
        if (read_data1 === 32'd200)
            $display("After clock edge test PASSED");
        else
            $fatal(1, "After clock edge test FAILED");

        write_enable = 1'b0;

        $display("ALL REGISTER FILE TESTS PASSED");

        $finish;

    end

endmodule
