`timescale 1ns/1ps

module tb_cores #(parameter HAZARDS = 0);
    localparam PROGRAM_FILE = HAZARDS ? "tests/hazards.hex" : "tests/sum/imem.hex";
    localparam PROGRAM_WORDS = HAZARDS ? 49 : 11;
    localparam DATA_WORDS = HAZARDS ? 0 : 4;
    localparam [31:0] PARK_PC = 32'h28;

    typedef struct packed {
        logic [31:0] pc, instruction, next_pc;
        logic reg_write;
        logic [4:0] rd;
        logic [31:0] rd_data;
        logic mem_write;
        logic [31:0] mem_address, mem_data;
    } event_t;

    reg clk = 0;
    reg reset = 1;
    always #5 clk = !clk;

    reg [4:0] reg_address = 0;
    reg [7:0] mem_address = 0;
    wire [31:0] single_reg, pipe_reg, single_mem, pipe_mem;
    wire single_valid, pipe_valid;
    wire event_t single_event, pipe_event;
    event_t scoreboard [0:99];
    integer single_count = 0, pipe_count = 0, stalls = 0, flushes = 0;
    integer single_park = 0, pipe_park = 0;

    single_cycle_cpu #(
        .PROGRAM_FILE(PROGRAM_FILE), .PROGRAM_WORDS(PROGRAM_WORDS),
        .DATA_FILE("tests/sum/dmem.hex"), .DATA_WORDS(DATA_WORDS)
    ) single (
        .clk(clk), .reset(reset), .debug_reg_address(reg_address), .debug_reg_data(single_reg),
        .debug_mem_address(mem_address), .debug_mem_data(single_mem), .retire_valid(single_valid),
        .retire_pc(single_event.pc), .retire_instruction(single_event.instruction),
        .retire_next_pc(single_event.next_pc), .retire_reg_write(single_event.reg_write),
        .retire_rd(single_event.rd), .retire_rd_data(single_event.rd_data),
        .retire_mem_write(single_event.mem_write), .retire_mem_address(single_event.mem_address),
        .retire_mem_data(single_event.mem_data)
    );

    pipelined_cpu #(
        .PROGRAM_FILE(PROGRAM_FILE), .PROGRAM_WORDS(PROGRAM_WORDS),
        .DATA_FILE("tests/sum/dmem.hex"), .DATA_WORDS(DATA_WORDS)
    ) pipeline (
        .clk(clk), .reset(reset), .debug_reg_address(reg_address), .debug_reg_data(pipe_reg),
        .debug_mem_address(mem_address), .debug_mem_data(pipe_mem), .retire_valid(pipe_valid),
        .retire_pc(pipe_event.pc), .retire_instruction(pipe_event.instruction),
        .retire_next_pc(pipe_event.next_pc), .retire_reg_write(pipe_event.reg_write),
        .retire_rd(pipe_event.rd), .retire_rd_data(pipe_event.rd_data),
        .retire_mem_write(pipe_event.mem_write), .retire_mem_address(pipe_event.mem_address),
        .retire_mem_data(pipe_event.mem_data)
    );

    reg physical_store;
    reg [31:0] physical_address, physical_data;

    always @(posedge clk) begin
        physical_store = !reset && pipeline.ram.write_enable && pipeline.ram.write_in_range;
        physical_address = pipeline.ram.write_address;
        physical_data = pipeline.ram.write_data;
        if (!reset) begin
            if (pipeline.stall)
                stalls = stalls + 1;
            if (pipeline.taken && (HAZARDS || pipeline.id_ex.pc != PARK_PC))
                flushes = flushes + 1;
        end
        #1;
        if (physical_store !== pipe_event.mem_write ||
            (physical_store && (!pipe_valid || physical_address !== pipe_event.mem_address ||
                                physical_data !== pipe_event.mem_data)))
            $fatal(1, "Physical RAM write disagrees with pipeline retirement");
        if (reset) begin
            if (single_valid !== 0 || pipe_valid !== 0)
                $fatal(1, "Retirement valid during reset");
        end else begin
            if (single_valid === 1'bx || pipe_valid === 1'bx)
                $fatal(1, "Unknown retirement valid");
            if (!HAZARDS && single_valid && single_event.pc == PARK_PC) begin
                check_park(single_event);
                single_park = single_park + 1;
            end else if (single_valid) begin
                if (single_park != 0)
                    $fatal(1, "Single-cycle core retired an instruction after parking");
                if (single_count == 100)
                    $fatal(1, "Unexpected single-cycle retirement");
                scoreboard[single_count] = single_event;
                single_count = single_count + 1;
            end
            if (!HAZARDS && pipe_valid && pipe_event.pc == PARK_PC) begin
                check_park(pipe_event);
                pipe_park = pipe_park + 1;
            end else if (pipe_valid) begin
                if (pipe_park != 0)
                    $fatal(1, "Pipeline retired an instruction after parking");
                if (pipe_count >= single_count || pipe_event !== scoreboard[pipe_count])
                    $fatal(1, "Retirement %0d at PC %h mismatch: expected %h, got %h",
                           pipe_count + 1, pipe_event.pc, scoreboard[pipe_count], pipe_event);
                pipe_count = pipe_count + 1;
            end
        end
    end

    task check_park(input event_t event_data);
        begin
            if (event_data !== {PARK_PC, 32'h00000063, PARK_PC, 103'b0})
                $fatal(1, "Unexpected park retirement: %h", event_data);
        end
    endtask

    task check_memory(input [7:0] word_address, input [31:0] expected);
        begin
            mem_address = word_address;
            #1;
            if (single_mem !== expected || pipe_mem !== expected)
                $fatal(1, "Signature mismatch at byte address %0d: expected %0d, single %0d, pipe %0d",
                       {word_address, 2'b00}, expected, single_mem, pipe_mem);
        end
    endtask

    initial begin
        $dumpfile(HAZARDS ? "build/hazards_icarus.vcd" : "build/array_sum_icarus.vcd");
        $dumpvars(0, tb_cores);
        @(negedge clk);
        reset = 0;
        repeat (85) @(negedge clk);
        if (single_count == 0 || single_count != pipe_count)
            $fatal(1, "Incomplete retirement stream: single %0d, pipeline %0d", single_count, pipe_count);

        if (HAZARDS) begin
            if (stalls != 5 || flushes != 2)
                $fatal(1, "Expected 5 load-use stalls and 2 flushes, got %0d and %0d", stalls, flushes);
            check_memory(0, 22);
            check_memory(1, 11);
            check_memory(3, 11);
            check_memory(4, 11);
            check_memory(5, 33);
            check_memory(255, 11);
            reg_address = 22;
            #1;
            if (single_reg !== 5 || pipe_reg !== 5)
                $fatal(1, "WB/ID dependency failed");
        end else begin
            if (pipe_count != 21 || single_park == 0 || pipe_park == 0 ||
                scoreboard[20] !== {32'h24, 32'h0030a023, PARK_PC, 38'b0, 1'b1, 32'h0c, 32'd15})
                $fatal(1, "Array sum must retire exactly 21 instructions through the store at 0x24");
            if (stalls != 3 || flushes != 3)
                $fatal(1, "Expected 3 load-use stalls and 3 flushes, got %0d and %0d", stalls, flushes);
            check_memory(0, 3);
            check_memory(1, 5);
            check_memory(2, 7);
            check_memory(3, $test$plusargs("wrong_signature") ? 16 : 15);
        end

        for (integer index = 0; index < 32; index = index + 1) begin
            reg_address = index[4:0];
            #1;
            if (single_reg !== pipe_reg || ^pipe_reg === 1'bx || (index == 0 && pipe_reg !== 0))
                $fatal(1, "Final register state mismatch for x%0d", index);
        end
        for (integer index = 0; index < 256; index = index + 1) begin
            mem_address = index[7:0];
            #1;
            if (single_mem !== pipe_mem || ^pipe_mem === 1'bx)
                $fatal(1, "Final memory state mismatch for word %0d", index);
        end
        $display("PASS %s on both cores: %0d retirements, %0d pipeline stalls, %0d flushes",
                 HAZARDS ? "hazards" : "array sum", pipe_count, stalls, flushes);
        $finish;
    end
endmodule
