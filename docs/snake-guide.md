# How Snake runs on the processor

## From C to pixels

1. `snake.c` is ordinary C. The compiler turns it into RV32I instructions, such as `addi`, `lw` and `beq`.
2. Those instructions are saved as hex in `snake.hex` and loaded into memory. The program and its data use about 6 KB of the 16 KB.
3. The processor runs them one per clock cycle, starting at address 0 with `start.S`, which sets up the stack and then calls `main`.

There is no operating system and no graphics chip.

## Talking to the screen and keys

The processor needed no new instructions. Some addresses lead to a device instead of memory, which is called **memory-mapped input/output**. An address decoder in `riscv_soc.v` looks at the top 4 bits of the address:

| Address | Goes to | Used with |
|---|---|---|
| `0000_0000` | Memory | `lw`, `sw` |
| `1000_0000` | Screen, 160 x 120 pixels | `sw` draws one pixel |
| `2000_0000` | Keys | `lw` |
| `2000_0004` | Frame counter (60 per second in the game) | `lw` |
| `2000_0008` | Clock cycle counter | `lw` |
| `2000_000C` | Pointer: mouse or finger, for the digit drawing page | `lw` |
| `3000_0000` | [AI accelerator](accelerator-guide.md), for the digit drawing page | `lw`, `sw` |

**Example:** the pixel at x = 10, y = 2 is number 160 x 2 + 10 = 330. Each pixel takes one 4-byte word, so its address is 1000_0000 hex + 1320.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Drawing | Redraw only the squares that changed | A full board is 16,640 pixels, one store each. A step changes about 4 squares |
| Snake's body | Circular buffer | Moving means adding a head and dropping a tail, however long the snake is |
| Hitting itself | A grid that marks used squares | One lookup instead of checking every segment |
| Random apples | Xorshift | Needs only shifts and XORs, and RV32I has no multiply |
| Key presses | Queue of 2 turns | Two quick taps both count |
| Keys in hardware | Two flip-flops in a row | A key can change at any moment, and this gives the signal time to settle |

## How it was tested

An automatic player reads the pixels, finds the snake and apple by colour, and presses keys, as a person would. After every step it checks that the snake moved one square, grew only after eating, and left nothing behind on the grass. It tested hitting a wall, hitting itself, reversing, pausing, filling the whole board and playing again.

## Speed

In the browser the processor runs at a simulated 3 MHz (50,000 cycles per frame, 60 frames per second). That is a setting for the simulation. [Quartus results](quartus-results.md) has the speed on an FPGA.
