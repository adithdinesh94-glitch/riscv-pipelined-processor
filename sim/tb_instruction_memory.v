`timescale 1ns/1ps

module tb_instruction_memory;
    // Expected words from tests/program.hex, independent of the DUT's loader.
    localparam [31:0] WORD_0 = 32'h00A00093;
    localparam [31:0] WORD_1 = 32'h00500113;
    localparam [31:0] WORD_2 = 32'h002081B3;
    localparam [31:0] WORD_3 = 32'h40208233;

    reg clk;
    reg reset;
    reg [31:0] address;
    wire [31:0] instruction;
    wire [31:0] pc_out;
    wire [31:0] fetched_instruction;

    instruction_memory direct_memory (
        .address(address),
        .instruction(instruction)
    );

    pc fetch_pc (
        .clk(clk),
        .reset(reset),
        .next_pc(32'b0),
        .pc_out(pc_out)
    );

    instruction_memory fetch_memory (
        .address(pc_out),
        .instruction(fetched_instruction)
    );

    task check_read;
        input [31:0] byte_address;
        input [31:0] expected_word;
        begin
            address = byte_address;
            #1;
            if (instruction !== expected_word)
                $fatal(1, "Direct read at byte address %0d: expected %08h, got %08h",
                       byte_address, expected_word, instruction);
        end
    endtask

    task check_fetch;
        input [31:0] expected_pc;
        input [31:0] expected_word;
        begin
            if (pc_out !== expected_pc || fetched_instruction !== expected_word)
                $fatal(1, "PC fetch: expected PC %0d and word %08h, got PC %0d and word %08h",
                       expected_pc, expected_word, pc_out, fetched_instruction);
        end
    endtask

    task clock_and_check_fetch;
        input [31:0] expected_pc;
        input [31:0] expected_word;
        begin
            #5 clk = 1'b1;
            #1;
            check_fetch(expected_pc, expected_word);
            #4 clk = 1'b0;
        end
    endtask

    integer byte_offset;

    initial begin
        $dumpfile("build/tb_instruction_memory.vcd");
        $dumpvars(0, tb_instruction_memory);

        clk = 1'b0;
        reset = 1'b1;
        // Let the DUT's initial hex load settle before driving the first read.
        #1;

        check_read(32'd0, WORD_0);
        check_read(32'd4, WORD_1);
        check_read(32'd8, WORD_2);
        check_read(32'd12, WORD_3);
        $display("PASS: hex words at byte addresses 0, 4, 8, and 12");

        for (byte_offset = 1; byte_offset < 4; byte_offset = byte_offset + 1) begin
            check_read(32'd0 + byte_offset, WORD_0);
            check_read(32'd4 + byte_offset, WORD_1);
            check_read(32'd8 + byte_offset, WORD_2);
            check_read(32'd12 + byte_offset, WORD_3);
        end
        $display("PASS: all three byte offsets within each word select that word");

        // Change addresses out of order while clk is still held low.
        check_read(32'd12, WORD_3);
        check_read(32'd0, WORD_0);
        check_read(32'd8, WORD_2);
        $display("PASS: asynchronous reads with no clock edges");

        clock_and_check_fetch(32'd0, WORD_0);
        reset = 1'b0;
        clock_and_check_fetch(32'd4, WORD_1);
        clock_and_check_fetch(32'd8, WORD_2);
        clock_and_check_fetch(32'd12, WORD_3);

        reset = 1'b1;
        #1;
        check_fetch(32'd12, WORD_3);
        clock_and_check_fetch(32'd0, WORD_0);
        reset = 1'b0;
        clock_and_check_fetch(32'd4, WORD_1);
        $display("PASS: PC-driven fetch, synchronous reset, and restart");

        $display("ALL INSTRUCTION MEMORY TESTS PASSED");
        $finish;
    end
endmodule
