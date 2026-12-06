module pipelined_cpu #(
    parameter PROGRAM_FILE = "tests/program.hex",
    parameter PROGRAM_WORDS = 4,
    parameter DATA_FILE = "",
    parameter DATA_WORDS = 0
) (
    input clk,
    input reset,
    input [4:0] debug_reg_address,
    output [31:0] debug_reg_data,
    input [7:0] debug_mem_address,
    output [31:0] debug_mem_data,
    output retire_valid,
    output [31:0] retire_pc,
    output [31:0] retire_instruction,
    output [31:0] retire_next_pc,
    output retire_reg_write,
    output [4:0] retire_rd,
    output [31:0] retire_rd_data,
    output retire_mem_write,
    output [31:0] retire_mem_address,
    output [31:0] retire_mem_data
);
    typedef struct packed {
        logic [31:0] pc, instruction;
    } fetch_stage;

    typedef struct packed {
        logic valid, reg_write, load, store, branch, subtract, select_immediate;
        logic [4:0] rs1, rs2, rd;
        logic [31:0] pc, instruction, operand_a, operand_b, immediate;
    } decode_stage;

    typedef struct packed {
        logic valid, reg_write, load, store;
        logic [4:0] rd;
        logic [31:0] pc, instruction, next_pc, result, store_data;
    } execute_stage;

    typedef struct packed {
        logic valid, reg_write, store;
        logic [4:0] rd;
        logic [31:0] pc, instruction, next_pc, rd_data, store_address, store_data;
    } memory_stage;

    fetch_stage if_id;
    decode_stage id_ex;
    execute_stage ex_mem;
    memory_stage mem_wb;

    // IF: a zero word decodes as a bubble, including a flushed IF/ID register.
    wire [31:0] fetch_pc, fetched_instruction, next_fetch_pc;
    wire stall, taken;
    wire [31:0] branch_target = id_ex.pc + id_ex.immediate;

    assign next_fetch_pc = taken ? branch_target : stall ? fetch_pc : fetch_pc + 32'd4;

    pc #(.EXTERNAL_NEXT(1)) fetch_address (
        .clk(clk), .reset(reset), .pc_out(fetch_pc), .next_pc(next_fetch_pc)
    );
    instruction_memory #(
        .PROGRAM_FILE(PROGRAM_FILE), .PROGRAM_WORDS(PROGRAM_WORDS), .ALIAS_BYTE_OFFSETS(0)
    ) rom (.address(fetch_pc), .instruction(fetched_instruction));

    // ID: bypass a register being committed on the edge that latches ID/EX.
    wire [4:0] rs1, rs2, rd;
    wire [31:0] immediate, read_a, read_b;
    wire legal, uses_rs1, uses_rs2, reg_write, load, store, branch, subtract, select_immediate;
    wire commit_reg = mem_wb.valid && mem_wb.reg_write && mem_wb.rd != 0;
    wire commit_store = mem_wb.valid && mem_wb.store;
    wire [31:0] decoded_a = commit_reg && mem_wb.rd == rs1 ? mem_wb.rd_data : read_a;
    wire [31:0] decoded_b = commit_reg && mem_wb.rd == rs2 ? mem_wb.rd_data : read_b;

    decode decoder (
        .instruction(if_id.instruction), .rs1(rs1), .rs2(rs2), .rd(rd),
        .immediate(immediate), .legal(legal), .uses_rs1(uses_rs1), .uses_rs2(uses_rs2),
        .reg_write(reg_write), .load(load), .store(store), .branch(branch),
        .alu_subtract(subtract), .alu_immediate(select_immediate)
    );
    regfile register_bank (
        .clk(clk), .reset(reset), .write_enable(commit_reg), .rs1(rs1), .rs2(rs2),
        .rd(mem_wb.rd), .write_data(mem_wb.rd_data), .read_data1(read_a), .read_data2(read_b),
        .debug_address(debug_reg_address), .debug_data(debug_reg_data)
    );

    assign stall = id_ex.valid && id_ex.load && id_ex.rd != 0 &&
                   ((uses_rs1 && id_ex.rd == rs1) || (uses_rs2 && id_ex.rd == rs2));

    // EX: the youngest available producer wins. A dependent load already
    // inserted a bubble, so EX/MEM provides only non-load results.
    wire forward_ex = ex_mem.valid && ex_mem.reg_write && !ex_mem.load && ex_mem.rd != 0;
    wire [31:0] operand_a = forward_ex && ex_mem.rd == id_ex.rs1 ? ex_mem.result :
                            commit_reg && mem_wb.rd == id_ex.rs1 ? mem_wb.rd_data :
                            id_ex.operand_a;
    wire [31:0] operand_b = forward_ex && ex_mem.rd == id_ex.rs2 ? ex_mem.result :
                            commit_reg && mem_wb.rd == id_ex.rs2 ? mem_wb.rd_data :
                            id_ex.operand_b;
    wire [31:0] result;
    wire zero;

    alu execute (
        .A(operand_a), .B(id_ex.select_immediate ? id_ex.immediate : operand_b),
        .alu_control(id_ex.subtract), .result(result), .zero(zero)
    );
    assign taken = id_ex.valid && id_ex.branch && zero;

    // MEM: an adjacent load sees the older store committing from WB.
    wire [31:0] memory_data;
    wire same_address_store = commit_store && mem_wb.store_address == ex_mem.result;
    wire [31:0] load_data = same_address_store ? mem_wb.store_data : memory_data;
    wire store_in_range = ex_mem.result[31:10] == 0 && ex_mem.result[1:0] == 0;

    data_memory #(.DATA_FILE(DATA_FILE), .DATA_WORDS(DATA_WORDS)) ram (
        .clk(clk), .reset(reset), .read_address(ex_mem.result), .read_data(memory_data),
        .write_enable(commit_store), .write_address(mem_wb.store_address),
        .write_data(mem_wb.store_data), .debug_address(debug_mem_address),
        .debug_data(debug_mem_data)
    );

    always @(posedge clk) begin
        if (reset) begin
            if_id <= '0;
            id_ex <= '0;
            ex_mem <= '0;
            mem_wb <= '0;
        end else begin
            if (taken)
                if_id <= '0;
            else if (!stall) begin
                if_id.pc <= fetch_pc;
                if_id.instruction <= fetched_instruction;
            end

            if (taken || stall)
                id_ex <= '0;
            else begin
                id_ex.valid <= legal;
                id_ex.pc <= if_id.pc;
                id_ex.instruction <= if_id.instruction;
                id_ex.rs1 <= rs1;
                id_ex.rs2 <= rs2;
                id_ex.rd <= rd;
                id_ex.operand_a <= decoded_a;
                id_ex.operand_b <= decoded_b;
                id_ex.immediate <= immediate;
                id_ex.reg_write <= reg_write;
                id_ex.load <= load;
                id_ex.store <= store;
                id_ex.branch <= branch;
                id_ex.subtract <= subtract;
                id_ex.select_immediate <= select_immediate;
            end

            ex_mem.valid <= id_ex.valid;
            ex_mem.pc <= id_ex.pc;
            ex_mem.instruction <= id_ex.instruction;
            ex_mem.next_pc <= taken ? branch_target : id_ex.pc + 32'd4;
            ex_mem.rd <= id_ex.rd;
            ex_mem.reg_write <= id_ex.reg_write;
            ex_mem.load <= id_ex.load;
            ex_mem.store <= id_ex.store;
            ex_mem.result <= result;
            ex_mem.store_data <= operand_b;

            mem_wb.valid <= ex_mem.valid;
            mem_wb.pc <= ex_mem.pc;
            mem_wb.instruction <= ex_mem.instruction;
            mem_wb.next_pc <= ex_mem.next_pc;
            mem_wb.rd <= ex_mem.rd;
            mem_wb.reg_write <= ex_mem.reg_write;
            mem_wb.rd_data <= ex_mem.load ? load_data : ex_mem.result;
            mem_wb.store <= ex_mem.store && store_in_range;
            mem_wb.store_address <= ex_mem.result;
            mem_wb.store_data <= ex_mem.store_data;
        end
    end

    // WB: both kinds of architectural writes take effect on the retirement edge.
    retirement trace (
        .clk(clk), .reset(reset), .valid(mem_wb.valid), .pc(mem_wb.pc),
        .instruction(mem_wb.instruction), .next_pc(mem_wb.next_pc), .reg_write(commit_reg),
        .rd(mem_wb.rd), .rd_data(mem_wb.rd_data), .mem_write(commit_store),
        .mem_address(mem_wb.store_address), .mem_data(mem_wb.store_data),
        .retire_valid(retire_valid), .retire_pc(retire_pc),
        .retire_instruction(retire_instruction), .retire_next_pc(retire_next_pc),
        .retire_reg_write(retire_reg_write), .retire_rd(retire_rd),
        .retire_rd_data(retire_rd_data), .retire_mem_write(retire_mem_write),
        .retire_mem_address(retire_mem_address), .retire_mem_data(retire_mem_data)
    );
endmodule
