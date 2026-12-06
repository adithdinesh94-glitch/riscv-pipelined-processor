module single_cycle_cpu #(
    parameter PROGRAM_FILE = "tests/program.hex",
    parameter PROGRAM_WORDS = 4,
    parameter DATA_FILE = "",
    parameter DATA_WORDS = 0
) (
    input clk,
    input reset,
    input [4:0] debug_reg_address,
    output [31:0] debug_reg_data,
    input [7:0] debug_mem_address,
    output [31:0] debug_mem_data,
    output retire_valid,
    output [31:0] retire_pc,
    output [31:0] retire_instruction,
    output [31:0] retire_next_pc,
    output retire_reg_write,
    output [4:0] retire_rd,
    output [31:0] retire_rd_data,
    output retire_mem_write,
    output [31:0] retire_mem_address,
    output [31:0] retire_mem_data
);
    wire [31:0] current_pc, next_pc, instruction, immediate;
    wire [31:0] operand_a, operand_b, result, load_data, writeback_data;
    wire [4:0] rs1, rs2, rd;
    wire legal, reg_write, load, store, branch, subtract, select_immediate, zero;
    wire commit_reg = legal && reg_write && rd != 0;
    wire commit_store = legal && store && result[31:10] == 0 && result[1:0] == 0;

    assign next_pc = branch && zero ? current_pc + immediate : current_pc + 32'd4;
    assign writeback_data = load ? load_data : result;

    pc #(.EXTERNAL_NEXT(1)) fetch_pc (
        .clk(clk), .reset(reset), .pc_out(current_pc), .next_pc(next_pc)
    );
    instruction_memory #(
        .PROGRAM_FILE(PROGRAM_FILE), .PROGRAM_WORDS(PROGRAM_WORDS), .ALIAS_BYTE_OFFSETS(0)
    ) rom (.address(current_pc), .instruction(instruction));

    decode decoder (
        .instruction(instruction), .rs1(rs1), .rs2(rs2), .rd(rd),
        .immediate(immediate), .legal(legal), .uses_rs1(), .uses_rs2(),
        .reg_write(reg_write), .load(load), .store(store), .branch(branch),
        .alu_subtract(subtract), .alu_immediate(select_immediate)
    );
    regfile register_bank (
        .clk(clk), .reset(reset), .write_enable(commit_reg), .rs1(rs1), .rs2(rs2),
        .rd(rd), .write_data(writeback_data), .read_data1(operand_a), .read_data2(operand_b),
        .debug_address(debug_reg_address), .debug_data(debug_reg_data)
    );
    alu execute (
        .A(operand_a), .B(select_immediate ? immediate : operand_b),
        .alu_control(subtract), .result(result), .zero(zero)
    );
    data_memory #(.DATA_FILE(DATA_FILE), .DATA_WORDS(DATA_WORDS)) ram (
        .clk(clk), .reset(reset), .read_address(result), .read_data(load_data),
        .write_enable(commit_store), .write_address(result), .write_data(operand_b),
        .debug_address(debug_mem_address), .debug_data(debug_mem_data)
    );
    retirement trace (
        .clk(clk), .reset(reset), .valid(legal), .pc(current_pc),
        .instruction(instruction), .next_pc(next_pc), .reg_write(commit_reg),
        .rd(rd), .rd_data(writeback_data), .mem_write(commit_store),
        .mem_address(result), .mem_data(operand_b),
        .retire_valid(retire_valid), .retire_pc(retire_pc),
        .retire_instruction(retire_instruction), .retire_next_pc(retire_next_pc),
        .retire_reg_write(retire_reg_write), .retire_rd(retire_rd),
        .retire_rd_data(retire_rd_data), .retire_mem_write(retire_mem_write),
        .retire_mem_address(retire_mem_address), .retire_mem_data(retire_mem_data)
    );
endmodule
