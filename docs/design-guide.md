# LIGHTNING-V design guide

![Datapath](drawings/datapath.png)

The load/store unit is drawn together with the data memory. It picks out the right bytes for `lb`, `lh`, `sb` and `sh`.

The same drawing with the active path in blue, for one instruction of each kind:

| Instruction | What it does | Drawing |
|---|---|---|
| `add x3, x1, x2` | x3 = x1 + x2 | [datapath-add.png](drawings/datapath-add.png) |
| `addi x3, x1, 10` | x3 = x1 + 10 | [datapath-addi.png](drawings/datapath-addi.png) |
| `lw x6, 8(x1)` | x6 = memory[x1 + 8] | [datapath-lw.png](drawings/datapath-lw.png) |
| `sw x6, 8(x1)` | memory[x1 + 8] = x6 | [datapath-sw.png](drawings/datapath-sw.png) |
| `beq x1, x2, 16` | if x1 = x2, jump to PC + 16 | [datapath-beq.png](drawings/datapath-beq.png) |

All six are pages of one file, [datapath.drawio](drawings/datapath.drawio), which opens in draw.io (app.diagrams.net).

## What happens in one clock cycle

1. The **PC** holds the address of the current instruction.
2. **Instruction memory** returns the 32-bit instruction at that address.
3. **Control** reads the opcode, funct3 and funct7, and sets every multiplexer and write enable.
4. The **registers** output two values. The **immediate generator** outputs the constant.
5. The **ALU** works out an answer, an address or a comparison.
6. **Data memory** is read or written, for loads and stores only.
7. On the next clock edge, the result is saved in a register and the PC moves to the next instruction.

The control unit, the immediate generator, the ALU and the register outputs are combinational logic: they follow their inputs, with no clock. The two memories are different, because the memory blocks inside an FPGA only read on a clock edge. This is how a `lw` fits in one cycle, with a 25 MHz clock (40 ns per cycle):

| Time | What happens |
|---|---|
| 0 ns, rising edge | The PC changes, and instruction memory reads the instruction at the new address |
| 0 to 20 ns | Control sets its signals, and the ALU's adder works out the address |
| 20 ns, falling edge | Data memory reads that address |
| 20 to 40 ns | The value travels back to the registers |
| 40 ns, rising edge | The register saves the value, and the PC moves on |

Instruction memory reads at the same moment the PC changes, so it is given the *next* PC. Every instruction still takes exactly one cycle, and all writing happens on the rising edge at the end.

## Control table

X means the signal does not matter for that instruction.

| Instruction | RegWrite | ImmSrc | ALUSrc | ALU does | MemWrite | ResultSrc | Next PC |
|---|---|---|---|---|---|---|---|
| `add`, `sub`, `and`, ... | 1 | X | 0 (register) | the operation | 0 | ALU | PC + 4 |
| `addi`, `andi`, ... | 1 | I | 1 (constant) | the operation | 0 | ALU | PC + 4 |
| `lb`, `lh`, `lw`, `lbu`, `lhu` | 1 | I | 1 | add (address) | 0 | memory | PC + 4 |
| `sb`, `sh`, `sw` | 0 | S | 1 | add (address) | 1 | X | PC + 4 |
| `beq`, `bne` | 0 | B | 0 | subtract | 0 | X | target if taken |
| `blt`, `bge` | 0 | B | 0 | signed compare | 0 | X | target if taken |
| `bltu`, `bgeu` | 0 | B | 0 | unsigned compare | 0 | X | target if taken |
| `jal` | 1 | J | X | X | 0 | PC + 4 | target |
| `jalr` | 1 | I | 1 | add (address) | 0 | PC + 4 | ALU result |
| `lui` | 1 | U | X | X | 0 | constant | PC + 4 |
| `auipc` | 1 | U | X | X | 0 | target | PC + 4 |
| `fence` | 0 | X | X | X | 0 | X | PC + 4 |
| `ecall`, `ebreak` | 0 | X | X | X | 0 | X | stays (stopped) |

"Target" is PC + constant. PCSrc comes from the block called "Branch logic" in the drawing. It combines three control signals, `branch`, `jump` and `jump_reg`, with the ALU's `zero` output.

ResultSrc codes: 0 = ALU, 1 = memory, 2 = PC + 4, 3 = target, 4 = constant.

## Main decisions

| Decision | Choice | Why | Other option |
|---|---|---|---|
| Structure | Single cycle: one instruction per clock | Simplest to build, test and explain | Pipeline: faster clock, but must handle instructions that depend on each other |
| Memories | Separate instruction and data memory | One cycle may need both an instruction and a data value | One shared memory: needs two ports or extra cycles |
| Memory reads | On a clock edge: rising for instructions, falling for data | The FPGA's memory blocks only work this way, and each instruction still takes one cycle | No clock: 32 KB would need 262,144 flip-flops, about twice what the chip has. Two-cycle loads: a faster clock, but more control logic |
| Data memory address | Straight from the ALU's adder | Loads and stores only add, so they can skip the shifter. Quartus showed that the shifter was on the slowest path | The ALU's final answer: one connection less, but a slower clock |
| Branch decision | Reuse the ALU's `zero` output | No extra comparator needed | A separate comparator: useful later in a pipeline |
| Branch target | Its own adder | The ALU is busy comparing | Reuse the ALU: would take a second cycle |
| `lui` and `auipc` | Extra inputs on the result multiplexer | Leaves the ALU simple | Send them through the ALU: needs another input multiplexer |
| `ecall`, `ebreak` | Stop the processor | There is no operating system to call | Trap handling: needs the privileged extension |
| Errors | Stop and set `fault` | Mistakes in programs are easy to spot | Ignore them: bugs would stay hidden |

## Known limits

- **Speed:** data memory reads halfway through the cycle, so finding the address has to fit in the first half. That path sets the clock speed. [Quartus results](quartus-results.md) has the numbers. A pipeline would split the work over several shorter cycles.
- **Memory size:** 16 KB each for instructions and data. Higher addresses wrap around.
- **No multiply instruction:** RV32I does not have one, so multiplying takes many instructions. This is why recognizing a digit takes about 50,000 cycles without the [AI accelerator](accelerator-guide.md).

## How it was tested

1. **Each block alone**, so that a failure points to one place.
2. **Official RISC-V tests**, written by other people, so they do not share our misunderstandings.
3. **Random programs** run on both the Verilog and a separate Python model, comparing every register write, every memory write and the PC. All 38 instruction types that the random programs generate were used thousands of times. `ecall` and `ebreak` were used as endings.

4. **Real programs:** an automatic player fills the Snake board, 10,000 handwritten digits are compared with a Python version, and the DE1-SoC version's VGA signal is turned back into a picture and checked.

The Python model was written for this project, like the Verilog, so the official tests are the more independent check.
