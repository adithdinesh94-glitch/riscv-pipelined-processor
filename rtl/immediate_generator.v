module immediate_generator (
    input [31:20] upper_bits,
    input [11:7] lower_bits,
    input [1:0] format,
    output reg [31:0] immediate
);
    always @* begin
        case (format)
            2'd1: immediate = {{20{upper_bits[31]}}, upper_bits[31:20]};
            2'd2: immediate = {{20{upper_bits[31]}}, upper_bits[31:25],
                               lower_bits[11:7]};
            2'd3: immediate = {{19{upper_bits[31]}}, upper_bits[31],
                               lower_bits[7], upper_bits[30:25],
                               lower_bits[11:8], 1'b0};
            default: immediate = 32'b0;
        endcase
    end
endmodule
