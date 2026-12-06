#include "reference.hpp"
#include "Vpipelined_cpu.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <memory>
#include <optional>
#include <random>
#include <sstream>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace {
using rv32::Reference;
using rv32::Retirement;
using rv32::Word;

struct TestCase {
    std::string name;
    std::vector<Word> program;
    std::vector<Word> initial_data;
    std::optional<std::pair<unsigned, Word>> signature;
    std::optional<Word> park_pc;
    bool waveform = false;
    bool reset_in_flight = false;
};

Word immediate(Word opcode, Word funct3, Word rd, Word rs1, int imm) {
    return ((static_cast<Word>(imm) & 0xfff) << 20) |
           (rs1 << 15) | (funct3 << 12) | (rd << 7) | opcode;
}

Word store(Word rs2, Word rs1, int offset) {
    const Word imm = static_cast<Word>(offset) & 0xfff;
    return ((imm >> 5) << 25) | (rs2 << 20) | (rs1 << 15) |
           (2 << 12) | ((imm & 31) << 7) | 0x23;
}

Word arithmetic(Word rd, Word rs1, Word rs2, bool subtract) {
    return (subtract ? 0x40000000u : 0) | (rs2 << 20) | (rs1 << 15) | (rd << 7) | 0x33;
}

Word branch(Word rs1, Word rs2, Word offset) {
    return ((offset & 0x1000) << 19) | ((offset & 0x7e0) << 20) |
           (rs2 << 20) | (rs1 << 15) | ((offset & 0x1e) << 7) |
           ((offset & 0x800) >> 4) | 0x63;
}

std::vector<Word> random_program(unsigned seed) {
    std::mt19937 random(seed);
    std::vector<Word> program;
    // x31 holds constant base address 128. Signed offsets land in the RAM.
    program.push_back(immediate(0x13, 0, 31, 0, 128));
    for (Word rd = 1; rd < 16; ++rd)
        program.push_back(immediate(0x13, 0, rd, 0, static_cast<int>(random() % 4096) - 2048));

    while (program.size() < 253) {
        const Word rd = random() % 31;
        // Dense use of low registers increases back-to-back dependencies.
        const Word rs1 = random() % 16;
        const Word rs2 = random() % 16;
        const int offset = (static_cast<int>(random() % 64) - 32) * 4;
        switch (random() % 9) {
        case 0: program.push_back(arithmetic(rd, rs1, rs2, false)); break;
        case 1: program.push_back(arithmetic(rd, rs1, rs2, true)); break;
        case 2: program.push_back(immediate(0x13, 0, rd, rs1, offset)); break;
        case 3: program.push_back(immediate(0x03, 2, rd, 31, offset)); break;
        case 4: program.push_back(store(rs2, 31, offset)); break;
        case 5: program.push_back(branch(rs1, rs2, 8)); break;
        case 6: program.push_back(branch(rs1, rs1, 12)); break;
        case 7:
            program.push_back(immediate(0x03, 2, rd, 31, offset));
            program.push_back(arithmetic(rs2, rd, rs1, false));
            break;
        case 8:
            program.push_back(store(rs2, 31, offset));
            program.push_back(immediate(0x03, 2, rd, 31, offset));
            break;
        }
    }
    // Observable write at the highest ROM word. Forward branches stay in range.
    while (program.size() < 255)
        program.push_back(immediate(0x13, 0, 0, 0, 0));
    program.push_back(store(1, 0, 1020));
    return program;
}

void write_image(const char* path, const std::vector<Word>& words) {
    std::ofstream image(path);
    image << std::hex << std::setfill('0');
    for (unsigned i = 0; i < rv32::memory_words; ++i)
        image << std::setw(8) << (i < words.size() ? words[i] : 0) << '\n';
    image.close();
    if (!image)
        throw std::runtime_error(std::string("could not write simulator image ") + path);
}

std::string hex(Word value) {
    std::ostringstream result;
    result << "0x" << std::hex << std::setw(8) << std::setfill('0') << value;
    return result.str();
}

Retirement read_retirement(const Vpipelined_cpu& cpu) {
    return {cpu.retire_pc, cpu.retire_instruction, cpu.retire_next_pc,
            cpu.retire_reg_write != 0, cpu.retire_rd, cpu.retire_rd_data,
            cpu.retire_mem_write != 0, cpu.retire_mem_address, cpu.retire_mem_data};
}

void check(const std::string& where, const std::string& field, Word expected, Word observed) {
    if (expected != observed)
        throw std::runtime_error(where + " " + field + " expected " + hex(expected) +
                                 ", got " + hex(observed));
}

void compare_state(Vpipelined_cpu& cpu, const Reference& reference, const std::string& where) {
    for (unsigned reg = 0; reg < reference.registers().size(); ++reg) {
        cpu.debug_reg_address = reg;
        cpu.eval();
        check(where, "x" + std::to_string(reg), reference.registers()[reg], cpu.debug_reg_data);
    }
    for (unsigned word = 0; word < reference.memory().size(); ++word) {
        cpu.debug_mem_address = word;
        cpu.eval();
        check(where, "RAM[" + hex(word * 4) + "]", reference.memory()[word], cpu.debug_mem_data);
    }
}

void compare_event(const std::string& where, const Retirement& expected, const Retirement& actual) {
    check(where, "PC", expected.pc, actual.pc);
    check(where, "instruction", expected.instruction, actual.instruction);
    check(where, "next PC", expected.next_pc, actual.next_pc);
    check(where, "register write enable", expected.reg_write, actual.reg_write);
    check(where, "rd", expected.rd, actual.rd);
    check(where, "rd data", expected.rd_data, actual.rd_data);
    check(where, "memory write enable", expected.mem_write, actual.mem_write);
    check(where, "store address", expected.mem_address, actual.mem_address);
    check(where, "store data", expected.mem_data, actual.mem_data);
}

unsigned run(const TestCase& test, const std::filesystem::path& root, bool inject_mismatch) {
    write_image("program.hex", test.program);
    write_image("data.hex", test.initial_data);
    VerilatedContext context;
    context.threads(1);
    context.traceEverOn(test.waveform && !inject_mismatch);
    Vpipelined_cpu cpu(&context);
    std::unique_ptr<VerilatedVcdC> waveform;
    if (test.waveform && !inject_mismatch) {
        waveform = std::make_unique<VerilatedVcdC>();
        cpu.trace(waveform.get(), 8);
        waveform->open((root / "build" / (test.name + "_lockstep.vcd")).c_str());
    }

    const auto tick = [&]() {
        for (const bool high : {false, true}) {
            cpu.clk = high;
            context.timeInc(5);
            cpu.eval();
            if (waveform)
                waveform->dump(context.time());
        }
    };

    Reference reference(test.program, test.initial_data);
    cpu.reset = 1;
    tick();
    check(test.name, "retire during reset", 0, cpu.retire_valid);
    compare_state(cpu, reference, test.name + " after reset");
    cpu.reset = 0;

    if (test.reset_in_flight) {
        // In the directed program the first store reaches WB after cycle 7.
        // Reset on its write edge must cancel it and clear earlier register writes.
        for (unsigned cycle = 0; cycle < 7; ++cycle)
            tick();
        cpu.debug_mem_address = 0;
        cpu.debug_reg_address = 2;
        cpu.eval();
        check(test.name, "store before retirement", 0, cpu.debug_mem_data);
        check(test.name, "prior committed x2 before reset", 22, cpu.debug_reg_data);
        cpu.reset = 1;
        tick();
        check(test.name, "retire with pending store on reset", 0, cpu.retire_valid);
        compare_state(cpu, reference, test.name + " after in-flight reset");
        cpu.reset = 0;
    }

    // Run the reference to image exit or entry into the sample's park loop.
    // This bounds completion even when the DUT unexpectedly drops a retirement.
    Reference count_model(test.program, test.initial_data);
    unsigned expected_count = 0;
    for (unsigned steps = 0; count_model.inside_program(); ++steps) {
        if (steps == 3000)
            throw std::runtime_error(test.name + " reference program did not finish");
        Retirement event;
        if (count_model.step(event)) {
            ++expected_count;
            if (test.park_pc && event.next_pc == *test.park_pc)
                break;
        }
    }

    unsigned retired = 0;
    unsigned park_count = 0;
    unsigned last_retirement_cycle = 0;
    unsigned cycles = 0;
    for (; cycles < 6000 && (retired < expected_count || cycles < last_retirement_cycle + 12);
         ++cycles) {
        tick();
        const auto cycle_label = test.name + " cycle " + std::to_string(cycles + 1);
        if (!cpu.retire_valid) {
            compare_state(cpu, reference, cycle_label + " without retirement");
            continue;
        }

        Retirement expected;
        const bool parking = retired == expected_count;
        if (parking) {
            if (!test.park_pc || !reference.step(expected) || expected.pc != *test.park_pc ||
                expected.next_pc != *test.park_pc || expected.reg_write || expected.mem_write)
                throw std::runtime_error(cycle_label + " unexpected extra retirement at PC " +
                                         hex(cpu.retire_pc));
        } else {
            bool found_event = false;
            while (reference.inside_program() && !found_event)
                found_event = reference.step(expected);
            if (!found_event)
                throw std::logic_error("expected retirement count disagreed with the reference");
        }

        const auto where = cycle_label + " retirement " + std::to_string(retired + park_count + 1) +
                           " at " + hex(expected.pc);
        Retirement actual = read_retirement(cpu);
        if (inject_mismatch && retired == 0)
            actual.rd_data ^= 1;
        compare_event(where, expected, actual);
        compare_state(cpu, reference, where);
        if (parking)
            ++park_count;
        else {
            ++retired;
            last_retirement_cycle = cycles + 1;
        }
    }

    check(test.name, "retirement count", expected_count, retired);
    if (test.park_pc && park_count == 0)
        throw std::runtime_error(test.name + " did not retire a park branch");
    compare_state(cpu, count_model, test.name + " final state");
    if (test.signature) {
        const auto [byte_address, value] = *test.signature;
        cpu.debug_mem_address = byte_address / 4;
        cpu.eval();
        check(test.name, "signature at " + hex(byte_address), value, cpu.debug_mem_data);
    }
    if (!test.initial_data.empty()) {
        cpu.reset = 1;
        reference.reset();
        tick();
        check(test.name, "retire after sample reset", 0, cpu.retire_valid);
        compare_state(cpu, reference, test.name + " restored data image");
    }
    cpu.final();
    if (waveform)
        waveform->close();
    std::cout << "PASS " << test.name << ": " << retired << " retirements, "
              << last_retirement_cycle << " cycles through last retirement";
    if (park_count != 0)
        std::cout << ", plus " << park_count << " park retirements checked";
    if (test.signature)
        std::cout << ", RAM[" << hex(test.signature->first) << "] = " << test.signature->second;
    std::cout << '\n';
    return retired;
}
} // namespace

int main(int argc, char** argv) {
    if (argc < 2 || argc > 3 || (argc == 3 && std::string(argv[2]) != "--inject-mismatch")) {
        std::cerr << "usage: " << argv[0] << " REPO_ROOT [--inject-mismatch]\n";
        return 2;
    }
    try {
        const auto root = std::filesystem::absolute(argv[1]);
        const bool inject_mismatch = argc == 3;
        const auto read = [&](const char* name) {
            return rv32::read_hex((root / "tests" / name).c_str());
        };
        unsigned total = run({"smoke", read("program.hex"), {}, std::nullopt, std::nullopt},
                             root, inject_mismatch);
        if (inject_mismatch)
            throw std::logic_error("injected mismatch escaped the comparator");
        const auto sum_count = run({"array_sum", read("sum/imem.hex"), read("sum/dmem.hex"),
                                    {{12, 15}}, 0x28, true}, root, false);
        check("array_sum", "report retirement count", 21, sum_count);
        total += sum_count;
        total += run({"hazards", read("hazards.hex"), {}, {{20, 33}}, std::nullopt, true, true},
                     root, false);
        for (const unsigned seed : {1u, 7u, 23u, 42u, 12345u, 0xc0ffeeu, 2026u, 0xdeadbeefu})
            total += run({"random_" + std::to_string(seed), random_program(seed), {}, std::nullopt, std::nullopt},
                         root, false);
        std::cout << "PASS Verilator lockstep: 11 programs, " << total << " retirements before park or image exit\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL lockstep: " << error.what() << '\n';
        return 1;
    }
}
