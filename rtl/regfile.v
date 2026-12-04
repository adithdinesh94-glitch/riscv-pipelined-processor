module regfile(
  input clk,
  input write_enable,
  input [4:0] rs1,
  input [4:0] rs2,
  input [4:0] rd,
  input [31:0] write_data,
  output [31:0] read_data1,
  output [31:0] read_data2
);

reg [31:0] registers [0:31];

// Write operation (sequential)
    always @(posedge clk) begin
        if (write_enable && (rd != 5'd0))
            registers[rd] <= write_data;
    end

// Read operations
assign read_data1 = (rs1 == 5'd0) ? 32'd0 : registers[rs1];
assign read_data2 = (rs2 == 5'd0) ? 32'd0 : registers[rs2];

endmodule