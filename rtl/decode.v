module decode (
    input [31:0] instruction,
    output [4:0] rs1,
    output [4:0] rs2,
    output [4:0] rd,
    output [31:0] immediate,
    output legal,
    output uses_rs1,
    output uses_rs2,
    output reg_write,
    output load,
    output store,
    output branch,
    output alu_subtract,
    output alu_immediate
);
    wire [6:0] opcode, funct7;
    wire [2:0] funct3;
    wire [1:0] immediate_format;

    instruction_fields fields (
        .instruction(instruction), .opcode(opcode), .funct3(funct3),
        .funct7(funct7), .rs1(rs1), .rs2(rs2), .rd(rd)
    );
    control_unit control (
        .opcode(opcode), .funct3(funct3), .funct7(funct7),
        .legal(legal), .uses_rs1(uses_rs1), .uses_rs2(uses_rs2),
        .reg_write(reg_write), .load(load), .store(store), .branch(branch),
        .alu_subtract(alu_subtract), .immediate_format(immediate_format)
    );
    immediate_generator extend (
        .upper_bits(instruction[31:20]), .lower_bits(instruction[11:7]),
        .format(immediate_format), .immediate(immediate)
    );

    assign alu_immediate = immediate_format == 2'd1 || immediate_format == 2'd2;
endmodule
