# Quartus results

Quartus turned the Verilog into a design for a real FPGA: the Cyclone V chip on a DE1-SoC board (5CSEMA5F31C6). Compiled on 2026-12-26 with Quartus Prime Lite 25.1. The full reports are in `quartus/reports/`, with one folder for each compile.

| | Processor alone | With the AI accelerator | Board version, with the accelerator |
|---|---|---|---|
| Highest clock speed, worst case | 45.95 MHz | **48.81 MHz** | 34.03 MHz (it runs at 25 MHz) |
| Logic (ALMs) | 1,401 of 32,070 (4%) | 2,474 (8%) | 2,425 (8%) |
| Flip-flops | 1,162 | 1,970 | 2,002 |
| Memory blocks (M10K) | 32 of 397 (8%) | 41 (10%) | 61 (15%) |
| Multiplier blocks (DSP) | 0 of 87 | 32 (37%) | 32 (37%) |
| Errors | 0 | 0 | 0 |

The first two columns are the `speed` version, which leaves out the board connections to find the highest clock speed. The board version (`de1_soc`) only has to reach 25 MHz, so Quartus stops trying once it does.

**The accelerator does not slow the processor down.** None of the slowest routes goes through it. The clock is even a little faster than before, but do not call that an improvement: the processor's own logic did not change. Any change to the design makes Quartus place the blocks differently, so the result moves a little.

An **ALM** is one small block of logic on the chip: a lookup table, which is a truth table in hardware, plus 4 flip-flops.

A **DSP** block is a ready-made multiplier on the chip. The accelerator uses one for each of its 32 neurons.

No two chips are exactly alike, so Quartus works out the speed for a slow and a fast one, each at 85 °C and at 0 °C. "Worst case" is the lowest of those four. Quote that one, because every chip has to work.

## What sets the clock speed

Every gate and wire takes a little time, called propagation delay. The clock can only tick once the slowest route through the logic has settled, like a group that can only leave when its slowest person is ready. That route is the **critical path**.

Here, the critical path is finding the address for a load. Data memory reads halfway through the cycle, so this has to fit in **half** a cycle.

Each row includes the wires leading to that step. All the times are for a slow chip at 85 °C.

| Step | First compile | After the fix | With the accelerator |
|---|---|---|---|
| Read the instruction | 0.906 ns | 0.910 ns | 0.906 ns |
| Control decodes it | 2.199 ns | 2.375 ns | not on the path |
| Read the registers | not on the path | not on the path | 3.250 ns |
| ALUSrc multiplexer | 1.609 ns | 2.260 ns | 0.660 ns |
| Shifter | 2.181 ns | not on the path | not on the path |
| The ALU's final multiplexer | 1.456 ns | not on the path | not on the path |
| Adder | not on the path | 1.669 ns | 1.854 ns |
| Data memory's address input | 2.072 ns | 1.916 ns | 1.758 ns |
| The clock edge not arriving everywhere at once | 1.578 ns | 1.751 ns | 1.783 ns |
| **Half a cycle** | **12.001 ns** | **10.881 ns** | **10.211 ns** |
| Full cycle: twice that | 24.002 ns | 21.762 ns | 20.422 ns |
| **Clock speed: 1 / full cycle** | **41.66 MHz** | **45.95 MHz** | **48.97 MHz** |

In the last column, the slowest route goes through the registers instead of the control unit. The two take almost the same time, so a small change in placement decides which one is slower.

The last column ends at 48.97 MHz, not 48.81 MHz, because of the temperature. For the first two columns, 85 °C was the worst case. With the accelerator, 0 °C is slightly worse, and that gives 48.81 MHz.

**Why was the shifter there, when a load only adds?** The ALU works out every answer at once, and a multiplexer picks one at the end. Data memory was connected after that multiplexer, so Quartus had to allow time for the slowest answer.

**The fix:** connect data memory straight to the adder's output. It is one extra connection and it does not change any answer, so all the tests still pass. The clock can run about 10% faster. Any change makes Quartus place the blocks differently, so the other rows move a little too.

**What limits the speed next**

| Route | Highest clock speed it allows |
|---|---|
| First half of the cycle: instruction to data memory's address | 49.0 MHz |
| Whole cycle: instruction, through the ALU and the error check, to the registers | 55.3 MHz |
| Second half: data memory to a register | 58.1 MHz |

The three are close together, so fixing one only moves the limit to the next. Going much faster needs a **pipeline**, which splits each instruction over several short cycles.

## What takes the space

| Block | ALMs | Share |
|---|---|---|
| Processor | 1,269 | 51% |
| AI accelerator | 911 | 37% |
| Screen, keys, timer and connections | 294 | 12% |
| **Total** | **2,474** | |

Inside the processor, the registers are the largest part, at about 670 ALMs: 31 registers x 32 bits = 992 flip-flops, plus two 32-to-1 multiplexers, each 32 bits wide, to read two registers at once. The ALU is next, at about 290.

The memories need almost no logic, because they use the chip's memory blocks: 16 each for instructions and data, 8 for the accelerator's weights and 1 for its inputs.

## Time to recognize one digit

| Clock speed | Processor alone | With the accelerator |
|---|---|---|
| 25 MHz, the board design | 2.03 ms | 0.017 ms |
| 48.81 MHz, the highest | 1.04 ms | 0.0088 ms |

Worked out from the average clock cycles measured in simulation: 50,837 and 428.

## The board design

- `quartus/output_files/de1_soc.sof` is ready to load onto a DE1-SoC board. It plays Snake on a VGA monitor, steered with the four buttons. Switch SW0 acts as the space bar.
- At 25 MHz, the slowest path has 5.3 ns to spare out of the 20 ns in half a cycle.
- It contains the accelerator, but Snake does not use it. The digit page needs a mouse, which this design does not have.
- This file was compiled just before the renaming in [bug 7](bug-log.md). The renaming does not change the hardware: the `speed` version came out exactly the same before and after it.
- In simulation, its VGA signal was turned back into a picture, and it matched the game exactly.
- **It has never been tried on a real board.** Say "compiled for a DE1-SoC", not "runs on a DE1-SoC".

![The simulated monitor picture](drawings/vga-monitor.png)

## Warnings worth knowing

| Warning | Why it is fine |
|---|---|
| Timing requirements not met (`speed` only) | The target is 62.5 MHz, faster than the design can go, so that Quartus keeps trying |
| The register file is not built from memory blocks | It is read without a clock, and memory blocks cannot do that. It uses flip-flops instead |
| Reading and writing data memory at the same moment is undefined | It never happens: writes are on the rising edge and reads on the falling edge, half a cycle apart |
| `snake.hex` is shorter than the memory | The rest is filled with 0 |
| Some switches and lights are not used | The board has more than this design needs |
| A value in `accelerator.v` is cut from 32 bits to 5 | It is a count that never goes above 31, so nothing is lost |

## Compile it yourself

1. Copy the whole project folder to a place outside OneDrive, because Quartus writes many large temporary files.
2. Open `quartus/riscv.qpf` in Quartus.
3. Pick `speed` or `de1_soc` under Project > Revisions.
4. Choose Processing > Start Compilation. It usually takes 10 to 15 minutes.
5. In the report, the clock speed is under Timing Analyzer, in the Fmax Summary of the two slow models (85C and 0C). Take the lower one. The size is in the Flow Summary.

To see the critical path step by step, open a terminal in the `quartus` folder after compiling and run this. It writes `reports/speed-timing.txt`.

    C:\altera_lite\25.1std\quartus\bin64\quartus_sta -t report.tcl speed
