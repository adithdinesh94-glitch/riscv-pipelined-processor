`timescale 1ns/1ps

module tb_components;
    reg clk = 0;
    always #5 clk = !clk;

    reg reset = 1;
    reg [31:0] instruction;
    wire [4:0] rs1, rs2, rd;
    wire [31:0] immediate;
    wire legal, uses_rs1, uses_rs2, reg_write, load, store, branch, subtract, alu_imm;

    decode dut (
        .instruction(instruction), .rs1(rs1), .rs2(rs2), .rd(rd), .immediate(immediate),
        .legal(legal), .uses_rs1(uses_rs1), .uses_rs2(uses_rs2), .reg_write(reg_write),
        .load(load), .store(store), .branch(branch), .alu_subtract(subtract), .alu_immediate(alu_imm)
    );

    reg write_enable = 0;
    reg [31:0] read_address = 0, write_address = 0;
    wire [31:0] read_data, debug_data;
    data_memory ram (
        .clk(clk), .reset(reset), .read_address(read_address), .read_data(read_data),
        .write_enable(write_enable), .write_address(write_address), .write_data(32'hdeadbeef),
        .debug_address(8'd255), .debug_data(debug_data)
    );

    reg [31:0] fetch_address = 0;
    wire [31:0] fetched;
    instruction_memory #(
        .PROGRAM_FILE("tests/sum/imem.hex"), .PROGRAM_WORDS(11), .ALIAS_BYTE_OFFSETS(0)
    ) rom (.address(fetch_address), .instruction(fetched));

    task check_decode(input [31:0] word, expected_imm, input [8:0] expected_controls);
        begin
            instruction = word;
            #1;
            if (immediate !== expected_imm ||
                {legal, uses_rs1, uses_rs2, reg_write, load, store, branch, subtract, alu_imm}
                    !== expected_controls)
                $fatal(1, "Decode mismatch for %08h, immediate %08h, controls %09b", word,
                       immediate, {legal, uses_rs1, uses_rs2, reg_write, load, store, branch,
                                   subtract, alu_imm});
        end
    endtask

    task check_fetch(input [31:0] address, expected);
        begin
            fetch_address = address;
            #1;
            if (fetched !== expected)
                $fatal(1, "Strict instruction fetch at %08h expected %08h got %08h",
                       address, expected, fetched);
        end
    endtask

    initial begin
        $dumpfile("build/components.vcd");
        $dumpvars(0, tb_components);
        check_decode(32'h002081b3, 0,            9'b111100000); // ADD
        if ({rs1, rs2, rd} !== {5'd1, 5'd2, 5'd3})
            $fatal(1, "Register field extraction failed");
        check_decode(32'h40208233, 0,            9'b111100010); // SUB
        check_decode(32'h7ff00513, 2047,         9'b110100001); // positive I limit
        check_decode(32'h80002503, 32'hfffff800, 9'b110110001); // negative I limit
        check_decode(32'h80102023, 32'hfffff800, 9'b111001001); // negative S limit
        check_decode(32'h7e102fa3, 2047,         9'b111001001); // positive S limit
        check_decode(32'h80000063, 32'hfffff000, 9'b111000110); // negative B limit
        check_decode(32'h7e000fe3, 4094,         9'b111000110); // positive B limit
        check_decode(32'h0020e1b3, 0,            9'b000000000); // unsupported OR
        check_decode(32'h022081b3, 0,            9'b000000000); // unsupported MUL
        check_decode(32'h00001063, 0,            9'b000000000); // unsupported BNE
        check_fetch(36, 32'h0030a023);
        check_fetch(37, 0);
        check_fetch(40, 32'h00000063);
        check_fetch(44, 0);
        check_fetch(1024, 0);

        @(negedge clk);
        if (read_data !== 0 || debug_data !== 0)
            $fatal(1, "RAM reset did not clear data");
        reset = 0;
        write_enable = 1;
        write_address = 1020;
        read_address = 1020;
        #1;
        if (read_data !== 0)
            $fatal(1, "RAM changed before rising edge");
        @(negedge clk);
        if (read_data !== 32'hdeadbeef || debug_data !== read_data)
            $fatal(1, "RAM did not store at last aligned word");
        write_address = 1024;
        read_address = 1024;
        @(negedge clk);
        if (read_data !== 0)
            $fatal(1, "RAM out-of-range read did not return zero");
        write_address = 1;
        read_address = 1;
        @(negedge clk);
        if (read_data !== 0)
            $fatal(1, "RAM misaligned read did not return zero");
        write_enable = 0;
        read_address = 0;
        #1;
        if (read_data !== 0)
            $fatal(1, "Invalid writes aliased word zero");
        reset = 1;
        @(negedge clk);
        if (debug_data !== 0)
            $fatal(1, "RAM reset during operation failed");
        $display("PASS decode, signed immediates, strict instruction fetch, and RAM");
        $finish;
    end
endmodule
