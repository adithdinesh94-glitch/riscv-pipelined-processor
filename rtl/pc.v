module pc #(
    parameter EXTERNAL_NEXT = 0
) (
    input clk,
    input reset,
    output reg [31:0] pc_out,
    input [31:0] next_pc
);
    always @(posedge clk) begin
        if (reset)
            pc_out <= 32'b0;
        else
            pc_out <= EXTERNAL_NEXT ? next_pc : pc_out + 32'd4;
    end
endmodule
