module data_memory #(
    parameter DATA_FILE = "",
    parameter DATA_WORDS = 0
) (
    input clk,
    input reset,
    input [31:0] read_address,
    output [31:0] read_data,
    input write_enable,
    input [31:0] write_address,
    input [31:0] write_data,
    input [7:0] debug_address,
    output [31:0] debug_data
);
    reg [31:0] memory [0:255];
    wire read_in_range = read_address[31:10] == 0 && read_address[1:0] == 0;
    wire write_in_range = write_address[31:10] == 0 && write_address[1:0] == 0;

    // Reload the configured reset image. An empty image uses constant zeros.
    wire [31:0] reset_data [0:255];
    generate
        if (DATA_WORDS > 0) begin : initialized
            reg [31:0] image [0:255];
            initial begin
                for (integer index = 0; index < 256; index = index + 1)
                    image[index] = 32'b0;
                $readmemh(DATA_FILE, image, 0, DATA_WORDS - 1);
            end
            for (genvar word_index = 0; word_index < 256; word_index = word_index + 1) begin : copy_word
                assign reset_data[word_index] = image[word_index];
            end
        end else begin : cleared
            for (genvar word_index = 0; word_index < 256; word_index = word_index + 1) begin : clear_word
                assign reset_data[word_index] = 32'b0;
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (reset) begin
            for (integer index = 0; index < 256; index = index + 1)
                memory[index] <= reset_data[index];
        end else if (write_enable && write_in_range)
            memory[write_address[9:2]] <= write_data;
    end

    assign read_data = read_in_range ? memory[read_address[9:2]] : 32'b0;
    assign debug_data = memory[debug_address];
endmodule
