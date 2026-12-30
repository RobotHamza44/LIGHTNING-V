# LIGHTNING-V

**A RISC-V processor with an AI accelerator, by Hamza Abbas**

LIGHTNING-V is a 32-bit processor (RV32I) written in Verilog, with a hardware block that speeds up neural networks. It plays Snake and recognizes handwritten digits, and it has been compiled for an FPGA with Quartus.

**The accelerator recognizes a digit in 428 clock cycles instead of 50,837. That is 119 times faster than the processor alone**, with exactly the same scores.

| Snake | Digit recognition |
|---|---|
| ![Snake running on LIGHTNING-V](docs/drawings/snake-playing.png) | ![Digit recognition running on LIGHTNING-V](docs/drawings/digits-page.png) |

**Try it:** download [snake.html](snake.html) or [digits.html](digits.html) and open it in a browser. Each page contains the real Verilog design, turned into a browser program, running a compiled C program.

## Results

| | Result (2026-12-26) |
|---|---|
| Clock speed | 48.81 MHz in the worst case, from Quartus's timing analysis for a Cyclone V FPGA |
| Size | 2,474 of 32,070 logic blocks (ALMs), 41 of 397 memory blocks and 32 of 87 multiplier blocks |
| Digit recognition | 97.05% of 10,000 handwritten digits |
| Clock cycles per digit, on average | 50,837 on the processor alone, 428 with the accelerator |

"Worst case" is the slowest of the four conditions that Quartus checks. [Quartus results](docs/quartus-results.md) explains what sets the clock speed and what takes the space.

## How it works

![Datapath](docs/drawings/datapath.png)

Every instruction finishes in one clock cycle. The [design guide](docs/design-guide.md) has the control table, the main design decisions, and drawings that highlight the path of `add`, `addi`, `lw`, `sw` and `beq`.

### The AI accelerator

![AI accelerator](docs/drawings/accelerator.png)

The accelerator is a separate block with 32 multipliers, so it works on 32 neurons at once. The processor starts it with an ordinary store instruction. The [accelerator guide](docs/accelerator-guide.md) follows one neuron clock cycle by clock cycle.

**Where the speedup stops:** the 119 times is for the neural network. When you draw a digit on the page, the processor first has to resize and center it, and that part is not accelerated. From lifting the pen to the answer, the page is 1.8 times faster.

## Testing

| Test | Result |
|---|---|
| ALU | 101,456 checks, 0 errors |
| Registers, immediate generator, control, load/store | 20,145 checks, 0 errors |
| AI accelerator on its own | 82,873 checks, 0 errors |
| First program: 5 + 7 = 12 | passed |
| Official RISC-V `rv32ui` tests | 41 of 41 run passed (2 skipped, see below) |
| Random programs compared with a software model | 1,000 of 1,000 matched, 522,555 instructions |
| C test program (sorting, recursion, multiply, divide) | passed |
| Snake, played by an automatic player that reads the screen | filled the whole board in 12,009 steps |
| Digit scores compared with a Python version | all matched, on 10,000 digits, with and without the accelerator |
| Digits drawn with the mouse, by an automatic test | 29 of 30 recognized |
| DE1-SoC board version, in simulation | the VGA picture and the buttons work |

The two skipped official tests are `fence_i`, which needs a separate extension, and `ma_data`, which needs misaligned loads and stores. The processor stops with a fault on those.

The [bug log](docs/bug-log.md) lists the 7 bugs found along the way, with the cause and the fix for each.

## Limits

- It has been compiled for a DE1-SoC board but never tried on a real one.
- It has no pipeline, so the clock speed is limited by the slowest instruction.
- RV32I has no multiply instruction, so multiplying outside the accelerator takes many instructions.

## Files

| Folder | Contents |
|---|---|
| `rtl/` | The hardware (Verilog). `riscv_core.v` is the processor, `accelerator.v` is the AI accelerator, and `riscv_soc.v` connects them to memories, a screen, keys and a timer |
| `tb/` | Testbenches: Verilog that tests the hardware |
| `tests/` | Test runners, software model and random program generator (Python) |
| `programs/` | Programs the processor runs: `snake/` and `digits/`, with the training script |
| `quartus/` | Quartus project, reports, and the file for a DE1-SoC board |
| `sim/` | The web pages and the automatic players |
| `results/` | Saved test output |
| `docs/` | Guides, Quartus results, bug log and drawings |

## Run it

The first program:

    iverilog -g2012 -s program_tb -o program_test rtl/*.v rtl/*.sv tb/program_tb.v
    vvp program_test +hex=programs/add_5_7.hex

It should show `x3 = 12` and `x6 = 1`.

All tests:

    python3 tests/run_tests.py --random 1000 --riscv-tests PATH_TO_RISCV_TESTS --programs

The official tests come from https://github.com/riscv-software-src/riscv-tests and need `riscv64-unknown-elf-gcc`. Leave out `--riscv-tests` to run everything else. `--programs` plays full games of Snake, draws digits and checks the board version. It needs Verilator and takes under a minute.

Digit recognition on real handwritten digits:

    python3 tests/test_digits.py FOLDER_WITH_MNIST

The MNIST files come from https://storage.googleapis.com/cvdf-datasets/mnist/ (four files, such as `t10k-images-idx3-ubyte.gz`).

Change a program and rebuild its web page (needs `riscv64-unknown-elf-gcc`, Verilator and Emscripten):

    sh programs/build.sh programs/snake/snake.c
    sh sim/build_web.sh snake

Compile for the FPGA: see [Quartus results](docs/quartus-results.md).

## Licenses of other software

The two web pages contain small parts of Verilator, Emscripten and musl. Their notices are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
