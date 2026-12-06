#include "reference.hpp"

#include <algorithm>
#include <fstream>
#include <sstream>
#include <stdexcept>
#include <string>

namespace rv32 {
namespace {
// Sign extend as an unsigned bit pattern so RV32 additions wrap naturally.
Word sign_extend(Word value, unsigned width) {
    const Word sign = Word{1} << (width - 1);
    return (value ^ sign) - sign;
}

bool aligned(Word address) {
    return address % 4 == 0;
}

bool data_address(Word address) {
    return aligned(address) && address / 4 < memory_words;
}
} // namespace

std::vector<Word> read_hex(const char* path) {
    std::ifstream file(path);
    if (!file)
        throw std::runtime_error(std::string("cannot open ") + path);

    std::vector<Word> program;
    std::string line;
    while (std::getline(file, line)) {
        std::istringstream words(line.substr(0, line.find("//")));
        std::string token;
        while (words >> token) {
            if (token.size() > 8 || token.find_first_not_of("0123456789abcdefABCDEF")
                                      != std::string::npos)
                throw std::runtime_error(std::string("invalid hex word in ") + path);
            if (program.size() == memory_words)
                throw std::runtime_error(std::string("program exceeds 256 words in ") + path);
            program.push_back(static_cast<Word>(std::stoul(token, nullptr, 16)));
        }
    }
    return program;
}

Reference::Reference(const std::vector<Word>& program, const std::vector<Word>& initial_data)
    : program_(program) {
    if (program_.size() > memory_words || initial_data.size() > memory_words)
        throw std::invalid_argument("image exceeds 256 words");
    std::copy(initial_data.begin(), initial_data.end(), reset_memory_.begin());
    reset();
}

void Reference::reset() {
    pc_ = 0;
    registers_.fill(0);
    memory_ = reset_memory_;
}

bool Reference::inside_program() const {
    return aligned(pc_) && pc_ / 4 < program_.size();
}

bool Reference::step(Retirement& event) {
    if (!inside_program())
        throw std::logic_error("reference stepped outside the program image");

    event = {};
    event.pc = pc_;
    event.instruction = program_[pc_ / 4];
    pc_ += 4;

    const Word word = event.instruction;
    const unsigned opcode = word & 127;
    const unsigned rd = (word >> 7) & 31;
    const unsigned funct3 = (word >> 12) & 7;
    const Word a = registers_[(word >> 15) & 31];
    const Word b = registers_[(word >> 20) & 31];
    const Word i_offset = sign_extend(word >> 20, 12);
    Word result = 0;
    bool writes_rd = false;
    switch (opcode) {
    case 0x33: {
        const Word funct7 = word >> 25;
        if (funct3 != 0 || (funct7 != 0 && funct7 != 32))
            return false;
        result = funct7 == 0 ? a + b : a - b;
        writes_rd = true;
        break;
    }
    case 0x13:
        if (funct3 != 0)
            return false;
        result = a + i_offset;
        writes_rd = true;
        break;
    case 0x03: {
        if (funct3 != 2)
            return false;
        const Word address = a + i_offset;
        result = data_address(address) ? memory_[address / 4] : 0;
        writes_rd = true;
        break;
    }
    case 0x23: {
        if (funct3 != 2)
            return false;
        const Word offset = ((word >> 25) << 5) | rd;
        const Word address = a + sign_extend(offset, 12);
        if (data_address(address)) {
            memory_[address / 4] = b;
            event.mem_write = true;
            event.mem_address = address;
            event.mem_data = b;
        }
        break;
    }
    case 0x63:
        if (funct3 != 0)
            return false;
        if (a == b) {
            const Word offset = ((word >> 31) << 12) | (((word >> 7) & 1) << 11) |
                                (((word >> 25) & 63) << 5) | (((word >> 8) & 15) << 1);
            pc_ = event.pc + sign_extend(offset, 13);
        }
        break;
    default:
        return false;
    }

    event.next_pc = pc_;
    if (writes_rd && rd != 0) {
        registers_[rd] = result;
        event.reg_write = true;
        event.rd = rd;
        event.rd_data = result;
    }
    return true;
}
} // namespace rv32
