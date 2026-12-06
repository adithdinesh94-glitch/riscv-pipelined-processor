module instruction_memory #(
    parameter PROGRAM_FILE = "tests/program.hex",
    parameter PROGRAM_WORDS = 4,
    parameter ALIAS_BYTE_OFFSETS = 1
) (
    input [31:0] address,
    output [31:0] instruction
);
    reg [31:0] memory [0:255];

    initial begin
        for (integer word_index = 0; word_index < 256; word_index = word_index + 1)
            memory[word_index] = 32'b0;
        if (PROGRAM_WORDS > 0)
            $readmemh(PROGRAM_FILE, memory, 0, PROGRAM_WORDS - 1);
    end

    assign instruction = (address[31:10] == 0 &&
                          (ALIAS_BYTE_OFFSETS || address[1:0] == 0))
                         ? memory[address[9:2]] : 32'b0;
endmodule
