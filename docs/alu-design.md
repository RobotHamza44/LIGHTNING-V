# ALU design notes

The ALU takes two 32-bit numbers and a 4-bit operation code, and gives one 32-bit answer. It is all combinational logic: no clock, no flip-flops.

## What the RISC-V standard fixes

- The operations and their exact answers (table below).
- Numbers are 32 bits in RV32I, and signed numbers use two's complement.
- Shifts use only the low 5 bits of the second number (0 to 31 places).
- Overflow is ignored: the answer wraps around, with no error or flag.
- How instructions are encoded, including funct3 and bit 30.

## What we chose

| Decision | Choice | Why | Other option |
|---|---|---|---|
| Adder | One shared adder for add, subtract and compare | Subtract is a + (NOT b) + 1, so it needs only an inverter row and a carry-in | Separate adder and subtractor: simpler to read, more hardware |
| Operation code | 4 bits: instruction bit 30, then funct3 | Control logic can mostly pass instruction bits through | Our own numbering: needs a translation table |
| `zero` output | 1 when the answer is 0 | `beq` subtracts, then checks for 0 | A separate comparator: could be faster, costs more |
| Shifts | Any distance in one clock cycle | Matches a single-cycle processor | One place per clock: smaller, but up to 31 cycles |
| Address output | `adder_result`, straight from the adder | Loads and stores only add, so their address can skip the shifter and the final multiplexer. Quartus showed that this was the slowest path | Use `result` for everything: one output less, but a slower clock |
| Unused codes | Answer is 0 | Predictable, and avoids creating a latch | Leave undefined: could be slightly smaller |

## Operations

| Code | Name | Answer | Example |
|---|---|---|---|
| `0000` | ADD | a + b | 20 + 7 = 27 |
| `1000` | SUB | a - b | 20 - 6 = 14 |
| `0001` | SLL | a shifted left | 3 << 4 = 48 |
| `0010` | SLT | 1 if a < b, signed | -1 < 1 gives 1 |
| `0011` | SLTU | 1 if a < b, unsigned | FFFFFFFF < 1 gives 0 |
| `0100` | XOR | bits that differ | 1100, 1010 gives 0110 |
| `0101` | SRL | shifted right, fill with 0 | 80000000 >> 4 = 08000000 |
| `1101` | SRA | shifted right, copy the sign | 80000000 >> 4 = F8000000 |
| `0110` | OR | either bit | 1100, 1010 gives 1110 |
| `0111` | AND | both bits | 1100, 1010 gives 1000 |

Watch out for `addi`: its bit 30 is part of the constant, so the control logic must send 0 there. Only `srai` uses bit 30 among the constant instructions.

## Test results (2026-12-26)

101,456 checks, 0 errors, in Icarus Verilog 12:

- 16 cases with answers worked out by hand
- 1,440 checks: every operation on every pair of 12 tricky values
- 100,000 random checks: 10,000 per operation

Every add and subtract also checks `adder_result`.

Verilator's code check gave no warnings, and a trial synthesis in Yosys created no latches. Quartus created no latches either, and used 289 logic blocks (ALMs) for the ALU, about a fifth of the whole design. [Quartus results](quartus-results.md) has the speed.

## Run the test

With Icarus Verilog, from this project's main folder:

    iverilog -g2001 -o alu_test rtl/alu.v tb/alu_tb.v
    vvp alu_test

The last lines should include `ALL TESTS PASSED`.
