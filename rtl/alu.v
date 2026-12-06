module alu (
  input  [31:0] A,
  input  [31:0] B,
  input alu_control,
  output [31:0] result,
  output zero
);

  assign result = (alu_control) ? (A - B) : (A + B);
  assign zero = (result == 32'b0);

endmodule
