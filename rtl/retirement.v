// Register the event on the same edge that commits its architectural effects.
module retirement (
    input clk,
    input reset,
    input valid,
    input [31:0] pc,
    input [31:0] instruction,
    input [31:0] next_pc,
    input reg_write,
    input [4:0] rd,
    input [31:0] rd_data,
    input mem_write,
    input [31:0] mem_address,
    input [31:0] mem_data,
    output reg retire_valid,
    output reg [31:0] retire_pc,
    output reg [31:0] retire_instruction,
    output reg [31:0] retire_next_pc,
    output reg retire_reg_write,
    output reg [4:0] retire_rd,
    output reg [31:0] retire_rd_data,
    output reg retire_mem_write,
    output reg [31:0] retire_mem_address,
    output reg [31:0] retire_mem_data
);
    always @(posedge clk) begin
        retire_valid <= !reset && valid;
        retire_reg_write <= !reset && valid && reg_write;
        retire_mem_write <= !reset && valid && mem_write;
        if (!reset && valid) begin
            retire_pc <= pc;
            retire_instruction <= instruction;
            retire_next_pc <= next_pc;
            retire_rd <= reg_write ? rd : 5'b0;
            retire_rd_data <= reg_write ? rd_data : 32'b0;
            retire_mem_address <= mem_write ? mem_address : 32'b0;
            retire_mem_data <= mem_write ? mem_data : 32'b0;
        end else begin
            retire_pc <= 32'b0;
            retire_instruction <= 32'b0;
            retire_next_pc <= 32'b0;
            retire_rd <= 5'b0;
            retire_rd_data <= 32'b0;
            retire_mem_address <= 32'b0;
            retire_mem_data <= 32'b0;
        end
    end
endmodule
