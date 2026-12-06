#pragma once

#include <array>
#include <cstdint>
#include <vector>

namespace rv32 {
using Word = std::uint32_t;
constexpr unsigned memory_words = 256;

struct Retirement {
    Word pc = 0;
    Word instruction = 0;
    Word next_pc = 0;
    bool reg_write = false;
    unsigned rd = 0;
    Word rd_data = 0;
    bool mem_write = false;
    Word mem_address = 0;
    Word mem_data = 0;
};

std::vector<Word> read_hex(const char* path);

class Reference {
public:
    explicit Reference(const std::vector<Word>& program, const std::vector<Word>& initial_data = {});
    void reset();
    bool inside_program() const;
    // Advance one sequential instruction. Unsupported encodings advance the
    // PC without producing an event. The caller bounds execution separately.
    bool step(Retirement& event);

    const std::array<Word, 32>& registers() const { return registers_; }
    const std::array<Word, memory_words>& memory() const { return memory_; }

private:
    std::vector<Word> program_;
    std::array<Word, 32> registers_{};
    std::array<Word, memory_words> reset_memory_{};
    std::array<Word, memory_words> memory_{};
    Word pc_ = 0;
};
} // namespace rv32
