
module instruction_memory (
    input [31:0] address,
    output [31:0] instruction
);

    // Instruction memory: 256 locations, 32 bits each
    reg [31:0] memory [0:255];

    // Load program instructions
    initial begin
        $readmemh("tests/program.hex", memory, 0, 3);
    end

    // Read instruction using the PC address
    assign instruction = memory[address >> 2];

endmodule
