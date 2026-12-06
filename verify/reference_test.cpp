#include "reference.hpp"

#include <iostream>
#include <stdexcept>

using rv32::Reference;
using rv32::Retirement;

int main() {
    try {
        Reference smoke(rv32::read_hex("tests/program.hex"));
        Retirement event;
        const unsigned expected[] = {10, 5, 15, 5};
        for (unsigned i = 0; i < 4; ++i) {
            if (!smoke.step(event) || event.pc != i * 4 || event.next_pc != (i + 1) * 4 ||
                !event.reg_write || event.rd != i + 1 || event.rd_data != expected[i] ||
                event.mem_write)
                throw std::runtime_error("unexpected arithmetic effect");
        }
        if (smoke.inside_program() || smoke.registers()[0] != 0)
            throw std::runtime_error("incorrect end of program or x0");

        // Fixed RV32 encodings exercise signed immediates and branch bit placement.
        Reference signed_cases({0x80000093, 0x00102223, 0xffc02103, 0x00402183,
                                0x00118463, 0x00100213, 0x80000063});
        for (unsigned i = 0; i < 5; ++i) {
            if (!signed_cases.step(event) || event.pc != i * 4)
                throw std::runtime_error("unexpected signed test PC");
        }
        if (event.next_pc != 24 || signed_cases.memory()[1] != 0xfffff800u ||
            signed_cases.registers()[2] != 0 || signed_cases.registers()[3] != 0xfffff800u ||
            !signed_cases.step(event) || event.next_pc != 24u - 4096u)
            throw std::runtime_error("signed immediate or memory check failed");

        signed_cases.reset();
        if (signed_cases.memory()[1] != 0 || signed_cases.registers()[3] != 0 ||
            !signed_cases.step(event) || event.pc != 0)
            throw std::runtime_error("reference reset failed");

        Reference array_sum(rv32::read_hex("tests/sum/imem.hex"), rv32::read_hex("tests/sum/dmem.hex"));
        unsigned steps = 0;
        do {
            if (++steps > 100 || !array_sum.step(event))
                throw std::runtime_error("array sum did not complete");
        } while (!event.mem_write);
        if (steps != 21 || array_sum.memory()[3] != 15 ||
            event.pc != 0x24 || event.mem_address != 12 || event.mem_data != 15)
            throw std::runtime_error("incorrect reference array sum");
        if (!array_sum.step(event) || event.pc != 0x28 || event.next_pc != 0x28)
            throw std::runtime_error("incorrect reference park branch");
        array_sum.reset();
        if (array_sum.memory()[0] != 3 || array_sum.memory()[1] != 5 ||
            array_sum.memory()[2] != 7 || array_sum.memory()[3] != 0)
            throw std::runtime_error("reset did not restore the data image");

        std::cout << "PASS reference model (arithmetic, signed offsets, branches, reset, array sum)\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAIL reference model: " << error.what() << '\n';
        return 1;
    }
}
