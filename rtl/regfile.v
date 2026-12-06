module regfile (
    input clk,
    input write_enable,
    input [4:0] rs1,
    input [4:0] rs2,
    input [4:0] rd,
    input [31:0] write_data,
    output [31:0] read_data1,
    output [31:0] read_data2,
    input reset,
    input [4:0] debug_address,
    output [31:0] debug_data
);
    reg [31:0] registers [0:31];

    always @(posedge clk) begin
        if (reset) begin
            for (integer index = 0; index < 32; index = index + 1)
                registers[index] <= 32'b0;
        end else if (write_enable && rd != 0)
            registers[rd] <= write_data;
    end

    assign read_data1 = rs1 == 0 ? 32'b0 : registers[rs1];
    assign read_data2 = rs2 == 0 ? 32'b0 : registers[rs2];
    assign debug_data = debug_address == 0 ? 32'b0 : registers[debug_address];
endmodule
