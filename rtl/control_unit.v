module control_unit (
    input [6:0] opcode,
    input [2:0] funct3,
    input [6:0] funct7,
    output wire legal,
    output wire uses_rs1,
    output wire uses_rs2,
    output wire reg_write,
    output wire load,
    output wire store,
    output wire branch,
    output wire alu_subtract,
    output wire [1:0] immediate_format
);
    wire add = opcode == 7'h33 && funct3 == 0 && funct7 == 7'h00;
    wire sub = opcode == 7'h33 && funct3 == 0 && funct7 == 7'h20;
    wire addi = opcode == 7'h13 && funct3 == 0;
    assign load = opcode == 7'h03 && funct3 == 3'd2;
    assign store = opcode == 7'h23 && funct3 == 3'd2;
    assign branch = opcode == 7'h63 && funct3 == 0;

    assign reg_write = add || sub || addi || load;
    assign legal = reg_write || store || branch;
    assign uses_rs1 = legal;
    assign uses_rs2 = add || sub || store || branch;
    assign alu_subtract = sub || branch;
    assign immediate_format = branch ? 2'd3 : store ? 2'd2 : (addi || load) ? 2'd1 : 2'd0;
endmodule
