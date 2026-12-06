# RV32I subset processor

A 32-bit single-cycle core and a single-issue, in-order, five-stage core for
`add`, `sub`, `addi`, `lw`, `sw`, and `beq`. The cores share the decode,
ALU, register file, and memory blocks. An independent C++ interpreter checks
the pipeline one retirement at a time.

## Verification at a glance

**1,801 instruction retirements matched across 11 programs** in Verilator
lockstep with the independent C++ reference. The count runs through image exit
or the sample result store. Four additional park-loop retirements also matched.

| Check | Result |
| --- | --- |
| Verilator lockstep | 3 fixed programs and 8 deterministic random programs. Compared PC, next PC, instruction, writes, all 32 registers, and all 256 data words. |
| Icarus array sum | Both cores store `15` at `0x0c` at retirement 21. The pipeline takes 34 cycles. |
| Icarus directed hazards | 44 retirements, 5 load-use stalls, and 2 taken-branch flushes. |
| Negative checks | Icarus rejects a wrong result signature and Verilator rejects a corrupted retirement. Each exits with status 1. |

## Run the project

From the repository root, including in the VS Code terminal, use GNU Make,
Icarus Verilog with `vvp`, Verilator 5.x, and a C++17 compiler.

```sh
make test          # component tests, both cores, reference, lockstep, and negative tests
make lint          # Verilator lint of both CPU tops
```

| Target | What it runs |
| --- | --- |
| `make icarus` | Original ALU, register, PC, and fetch benches, plus decode, RAM, and both CPU tops |
| `make reference` | Standalone C++ tests with known arithmetic, signed offsets, branches, reset, and sum |
| `make lockstep` | Verilator pipeline against C++ on the smoke image, report sample, directed hazards, and eight fixed-seed generated programs |
| `make negative` | Demands a nonzero exit and the expected diagnostic from each intentionally failing run |

Generated binaries, logs, and VCDs go under `build/`. The negative tests
deliberately expect 16 in the Icarus sample and flip one bit of the observed
first register write at the C++ comparison boundary. Both checks must report
exit 1 for the expected mismatch. Logs are `build/negative_icarus.log` and
`build/negative_lockstep.log`.

## Verified sample and regression

`tests/sum/imem.hex` and `tests/sum/dmem.hex` reproduce the instruction and data
images from page 10 of the original *RISC-V Processor Implementation & Study
Report*. RAM starts with 3, 5, 7, and 0. The program walks the first three words
and stores 15 at byte address `0x0c`. Both cores retire 21 instructions through
the store at PC `0x24`, and the pipeline takes 34 cycles after reset
deassertion to retire that store. The run observes three load-use stalls and
three taken-branch flushes before the park loop at PC `0x28`. The checker also
verifies that park retirements keep that PC and have zero write effects.

The directed hazard image checks newest-producer priority, bypassing into both
EX inputs and ID, branch forwarding, false-stall prevention, store/load
ordering, wrong-path writes, and valid and invalid addresses. It retires 44
instructions, with five load-use stalls and two taken-branch flushes. Icarus
checks the physical pipeline RAM write at each edge against the retirement
trace. Verilator also resets the pipeline with a store waiting to commit and
checks that reset cancels it and restarts execution. All tests passed with
Icarus 13.0 and Verilator 5.054.

## Five-stage processor architecture

```mermaid
flowchart LR
    IF["IF<br/>PC and instruction ROM"] -->|IF/ID| ID["ID<br/>Decode and register reads"]
    ID -->|ID/EX| EX["EX<br/>Operand muxes, ALU, branch compare"]
    EX -->|EX/MEM| MEM["MEM<br/>Data RAM read and store preparation"]
    MEM -->|MEM/WB| WB["WB<br/>Register/store commit and retirement"]
    MEM -. ALU result forwarding .-> EX
    WB -. Result forwarding .-> EX
    WB -. Register bypass .-> ID
    WB -. Store-to-load bypass .-> MEM
    EX -. Load destination and branch result .-> CTRL["Hazard and branch control"]
    ID -. Source dependencies .-> CTRL
    CTRL -. Hold or redirect fetch .-> IF
    CTRL -. Hold IF/ID or flush younger stages .-> ID
```

### Code walkthrough

1. **Decode and single-cycle execution.** Start at
   [`single_cycle_cpu.v`](rtl/single_cycle_cpu.v). `instruction_fields.v` extracts
   register IDs and opcode fields, `control_unit.v` recognizes supported
   encodings and actual source operands, and `immediate_generator.v` sign
   extends I, S, and B immediates. The datapath selects the ALU operand,
   register writeback value, and next PC with muxes. The existing ALU uses
   control 0 for addition and 1 for subtraction. Branch equality uses the
   subtraction zero flag.
2. **Follow an instruction through the pipeline.**
   [`pipelined_cpu.sv`](rtl/pipelined_cpu.sv) holds state between IF, ID, EX, MEM,
   and WB. EX selects the newest available producer from EX/MEM or MEM/WB for
   either register operand, including store data and branch comparisons. ID
   also receives a same-edge WB bypass. A load-use dependency holds PC and
   IF/ID for one cycle and clears ID/EX. A taken branch resolves in EX and
   clears both younger stages.
3. **Follow state updates.** MEM reads RAM and prepares stores. The physical
   store and register writes both commit in WB on the same rising edge as
   their registered event. An adjacent load in MEM gets the value of an older
   same-address store from WB. The project report describes stores writing in
   MEM with the event reported later. The WB commit here keeps the complete
   architectural state observable after each retirement. Sample the
   `retire_*` ports after the rising edge. PC, instruction, and next PC are
   meaningful when `retire_valid` is high. The register and memory flags
   qualify their payloads, and disabled payloads are zero.
4. **Read the checker.** [`reference.cpp`](verify/reference.cpp) owns its PC,
   registers, and memory and decodes raw words independently.
   [`lockstep.cpp`](verify/lockstep.cpp) compares PC, instruction, next PC, and
   both write events. It reads all 32 registers and all 256 RAM words at every
   retirement and also checks that state holds on cycles without retirement.

### Simulation waveforms

![Verilator waveform showing the load-use stall and forwarding of value 3 into the dependent add](docs/images/load-use-forwarding.png)

The load raises `stall` at 60 ns. The next edge holds fetch and inserts an
EX bubble. At 80 ns the dependent add receives 3 from MEM/WB while its
latched operand is still 0.

![Verilator waveform showing a taken branch redirecting fetch to 0x0c and flushing younger instructions](docs/images/taken-branch-flush.png)

The backward branch at `0x20` is taken at 120 ns. At 130 ns fetch redirects
to `0x0c` and discards the younger store at `0x24` and the instruction
fetched at `0x28`.

#### Inspect the load-use trace locally

Open `build/array_sum_lockstep.vcd` in a VCD viewer. Count cycles from the
first active rising edge after reset. Expand the pipeline stage records and
add `fetch_pc`, `stall`, `operand_b`, `taken`, and `retire_*`.

| Cycle after edge | Observed state |
| --- | --- |
| 5 | The load at PC `0x0c` is in EX and the dependent add at `0x10` is in ID. `stall` goes high with fetch PC at `0x14`. |
| 6 | Fetch PC and ID are held. EX contains a bubble and MEM holds the load. |
| 7 | The add enters EX and receives the loaded value 3 from MEM/WB. |
| 8 | The load retires with `x4 = 3`. |
| 10 | The add retires with `x3 = 3`. |
| 34 | The final store retires at `0x24`, writing 15 to byte address `0x0c`. |

The corresponding Icarus trace is `build/array_sum_icarus.vcd`. The two
`hazards_*.vcd` waveforms show the directed comparison and reset scenario.

## Memory, reset, and scope

- Each core has a 256-word instruction ROM and a separate 256-word data RAM.
  CPU addresses are byte addresses, with one aligned 32-bit word per four
  bytes. Core fetches beyond ROM or at misaligned PCs return a zero word.
  The standalone instruction memory defaults to byte-offset aliasing for the
  original fetch bench. Both CPU tops explicitly select strict alignment.
- Both tops take `PROGRAM_FILE` and `PROGRAM_WORDS` for the instruction image.
  The default is the original four-word `tests/program.hex`. Set
  `DATA_FILE` and `DATA_WORDS` for a data image. The default RAM reset image is
  all zero. Use 0–256 words per image, one 32-bit hex word per line, with
  optional `//` comments. Unfilled locations are zero. Byte order within a hex
  word is the displayed instruction encoding.
- Active-high synchronous reset clears PC, registers, pipeline state, and the
  retirement event, and restores the data image. x0 always reads zero.
  Arithmetic wraps at 32 bits. Invalid data reads return zero and invalid
  stores have no memory side effect. Unsupported instruction encodings
  advance fetch without retiring or changing registers or RAM.
- The scope is this six-instruction subset with fixed-latency local memories.
  Exceptions, interrupts, byte and halfword accesses, compressed instructions,
  caches, peripherals, and a hardware halt are outside scope. Tests bound
  execution at the image exit or sample park loop. Simulation and lint were run
  on macOS. FPGA/ASIC synthesis, RAM inference, and timing remain unmeasured.

## References

- Instruction encodings and behavior. [RISC-V International RV32I specification](https://docs.riscv.org/reference/isa/v20260120/unpriv/rv32.html) and [instruction listings](https://docs.riscv.org/reference/isa/v20260120/unpriv/rv-32-64g.html).
- Single-cycle datapath and pipeline hazards. [Harris & Harris DDCA RISC-V Edition Chapter 7 companion materials](https://pages.hmc.edu/harris/ddca/ddcarv/ddcarv_videos.html#chapter-7) and [the authors’ textbook overview](https://pages.hmc.edu/harris/research/WCAE_paper8_ddcariscv_HarrisHarris.pdf).
