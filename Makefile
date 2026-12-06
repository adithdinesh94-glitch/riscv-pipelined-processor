IVERILOG ?= iverilog
VVP ?= vvp
VERILATOR ?= verilator
CXX ?= c++
CXXFLAGS ?= -O2 -Wall -Wextra
RTL := $(wildcard rtl/*.v rtl/*.sv)
UNIT_TESTS := alu pc regfile instruction_memory components
UNIT_BINS := $(addprefix build/tb_,$(addsuffix .vvp,$(UNIT_TESTS)))
LOCKSTEP := build/obj_lockstep/Vpipelined_cpu
REFERENCE := build/reference_test
.DEFAULT_GOAL := test

.PHONY: test icarus reference lockstep negative lint

test: icarus reference lockstep negative

build:
	mkdir -p $@

build/tb_%.vvp: sim/tb_%.v $(RTL) | build
	$(IVERILOG) -g2012 -s tb_$* -o $@ $(RTL) $<

build/tb_components.vvp: sim/tb_components.sv $(RTL) | build
	$(IVERILOG) -g2012 -s tb_components -o $@ $(RTL) $<

build/tb_array_sum.vvp: sim/tb_cores.sv $(RTL) | build
	$(IVERILOG) -g2012 -s tb_cores -o $@ $(RTL) $<

build/tb_hazards.vvp: sim/tb_cores.sv $(RTL) | build
	$(IVERILOG) -g2012 -s tb_cores -Ptb_cores.HAZARDS=1 -o $@ $(RTL) $<

icarus: $(UNIT_BINS) build/tb_array_sum.vvp build/tb_hazards.vvp
	@set -e; for test in $^; do $(VVP) "$$test"; done

$(REFERENCE): verify/reference_test.cpp verify/reference.cpp verify/reference.hpp | build
	$(CXX) $(CXXFLAGS) -std=c++17 verify/reference_test.cpp verify/reference.cpp -o $@

reference: $(REFERENCE)
	./$(REFERENCE)

$(LOCKSTEP): $(RTL) verify/lockstep.cpp verify/reference.cpp verify/reference.hpp Makefile | build
	$(VERILATOR) --cc --exe --build --trace --trace-structs --timescale 1ns/1ns \
		-Wall --top-module pipelined_cpu \
		-Wno-PINCONNECTEMPTY -GPROGRAM_FILE='"program.hex"' -GPROGRAM_WORDS=256 \
		-GDATA_FILE='"data.hex"' -GDATA_WORDS=256 \
		--Mdir build/obj_lockstep -CFLAGS "-std=c++17" $(RTL) \
		"$(CURDIR)/verify/lockstep.cpp" "$(CURDIR)/verify/reference.cpp"

lockstep: $(LOCKSTEP)
	mkdir -p build/lockstep-run
	cd build/lockstep-run && ../obj_lockstep/Vpipelined_cpu ../..

negative: build/tb_array_sum.vvp $(LOCKSTEP)
	mkdir -p build/negative-run/build
	ln -sfn ../../tests build/negative-run/tests
	@status=0; (cd build/negative-run && $(VVP) ../tb_array_sum.vvp +wrong_signature) \
		> build/negative_icarus.log 2>&1 || status=$$?; \
		cat build/negative_icarus.log; test "$$status" -eq 1 && \
		grep -q 'Signature mismatch at byte address 12: expected 16, single 15, pipe 15' \
			build/negative_icarus.log && echo "PASS Icarus rejected the wrong signature (exit $$status)"
	@status=0; (cd build/negative-run && ../obj_lockstep/Vpipelined_cpu ../.. --inject-mismatch) \
		> build/negative_lockstep.log 2>&1 || status=$$?; \
		cat build/negative_lockstep.log; test "$$status" -eq 1 && \
		grep -q 'rd data expected 0x0000000a, got 0x0000000b' build/negative_lockstep.log && \
		echo "PASS Verilator rejected the corrupt retirement (exit $$status)"

lint:
	$(VERILATOR) --lint-only -Wall -Wno-PINCONNECTEMPTY --top-module single_cycle_cpu $(RTL)
	$(VERILATOR) --lint-only -Wall -Wno-PINCONNECTEMPTY --top-module pipelined_cpu $(RTL)
