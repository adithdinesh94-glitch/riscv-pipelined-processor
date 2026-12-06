
`timescale 1ns/1ps

module tb_alu;

    reg [31:0] A;
    reg [31:0] B;
    reg alu_control;

    wire [31:0] result;
    wire zero;

    alu dut (
        .A(A),
        .B(B),
        .alu_control(alu_control),
        .result(result),
        .zero(zero)
    );

    initial begin

        // Waveform generation
        $dumpfile("build/alu.vcd");
        $dumpvars(0, tb_alu);

        // Test 1: Addition
        A = 32'd10;
        B = 32'd5;
        alu_control = 1'b0;

        #10;

        if (result === 32'd15 && zero === 1'b0)
            $display("Addition test PASSED");
        else
            $fatal(1, "Addition test FAILED");

        // Test 2: Subtraction
        A = 32'd15;
        B = 32'd10;
        alu_control = 1'b1;

        #10;

        if (result === 32'd5 && zero === 1'b0)
            $display("Subtraction test PASSED");
        else
            $fatal(1, "Subtraction test FAILED");

        // Test 3: Zero flag
        A = 32'd20;
        B = 32'd20;
        alu_control = 1'b1;

        #10;

        if (result === 32'd0 && zero === 1'b1)
            $display("Zero flag test PASSED");
        else
            $fatal(1, "Zero flag test FAILED");

        $finish;

    end

endmodule
