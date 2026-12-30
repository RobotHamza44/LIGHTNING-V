# The AI accelerator

`rtl/accelerator.v` is a separate block beside the processor. It does the multiplying and adding for a neural network, 32 neurons at a time. With it, recognizing a digit takes **428 clock cycles instead of 50,837. That is 119 times faster**, and every score is exactly the same.

![Block diagram of the accelerator](drawings/accelerator.png)

## The idea

Every neuron does the same job: multiply each input by its own weight, and keep a running total.

Picture 32 cashiers. Each one has their own price list (the weights) and their own till (the running total). Someone calls out one basket, item by item: "item 1, quantity 200". All 32 cashiers multiply that by their own price and add it to their own total, at the same moment. After the last item, 32 totals are ready.

The processor alone is one person doing all 32 bills. So there are two reasons for the speedup:

1. **32 at once.** One input goes to all 32 neurons in the same clock cycle.
2. **No instructions.** The processor needs separate instructions to load, shift, add, count and jump, and it has no multiply instruction. The accelerator's circuit does all of that in one cycle.

## One neuron, clock by clock

The example from the [digits guide](digits-guide.md): inputs 200, 0, 100 and weights 5, 7, -2.

| Clock cycle | State | Being read | Being multiplied | Total afterwards |
|---|---|---|---|---|
| Start | IDLE | | | 0 |
| 1 | RUN | input 0 | | 0 |
| 2 | RUN | input 1 | 200 x 5 = 1,000 | 1,000 |
| 3 | RUN | input 2 | 0 x 7 = 0 | 1,000 |
| 4 | LAST | | 100 x (-2) = -200 | **800** |

While one input is being multiplied, the next one is already being read. It is like laundry: the second load is in the washer while the first is in the dryer. This is a small **pipeline**, and it is why there is one extra cycle at the end.

## The state machine

This is the same kind of circuit as a pattern detector from a digital logic course: flip-flops hold the state, and logic picks the next one. It has 4 states, so the state needs only 2 flip-flops.

| State | What happens | Next state |
|---|---|---|
| IDLE | Waits for the processor. A start command clears the totals | RUN, when told to start |
| RUN | Reads one input and its 32 weights in each cycle | LAST, after the last input |
| LAST | Adds the last product | SAVE if asked, otherwise IDLE |
| SAVE | Saves 4 results per cycle as new inputs, for 8 cycles | IDLE |

Saving is what connects the two layers. Each total is shifted right and limited to 0 to 255, so negative totals become 0. That is the ReLU step.

## How the processor uses it

There is no new instruction. Like Snake's screen, the accelerator has its own addresses, so ordinary `sw` and `lw` reach it.

| Address | Contents | Used with |
|---|---|---|
| `3000_0000` | Start a layer, or ask if it is still busy | `sw`, `lw` |
| `3000_1000` | 256 inputs, one byte each | `sw` |
| `3000_2000` | 32 totals | `lw` |
| `3000_4000` | 256 rows of 32 weights. Row i belongs to input i | `sw` |

One digit (`programs/digits/accelerator.h`):

| Step | Who does it | Clock cycles |
|---|---|---|
| Copy the 196 pixels, 4 in each word | Processor | 119 |
| Layer 1: go through 198 inputs, then save 32 results | Accelerator | 207 |
| Layer 2: go through 34 inputs | Accelerator | 35 |
| Start each layer, wait, read the 10 scores and pick the highest | Processor | 67 |
| **Total** | | **428** |

A layer takes 1 cycle per input, 1 for the last addition, and 8 to save: 198 + 1 + 8 = 207.

**Why 198 inputs, when there are 196 pixels?** The other two are for the biases. A bias is a fixed number that each neuron adds to its total. Instead of extra hardware, there are two inputs that are always 255 and 1, so bias = 255 x a + 1 x b. For example, -1,440 = 255 x (-6) + 90.

**Example of a start command:** layer 2 uses inputs 200 to 233. In hex, 200 is C8 and 233 is E9, so the processor stores `0000E9C8`.

## How many bits does a running total need?

Work out the largest total possible, then choose enough bits to hold it in two's complement.

**Worked example:** 4 inputs from 0 to 15, and weights from -8 to 7.

- The furthest from zero is 4 x 15 x (-8) = -480.
- 9 bits hold -256 to 255, which is too small. 10 bits hold -512 to 511, so the answer is 10 bits.

**Your turn:** this accelerator has up to 256 inputs from 0 to 255, and weights from -128 to 127. The answer is in the table below.

## Decisions

| Decision | Choice | Why | Other option |
|---|---|---|---|
| How it connects | A separate block with its own addresses | The processor stays the same, and it works like the screen | A new instruction: smaller, but a register holds only 4 pixels, so only 4 multiplications at a time |
| Arrangement | One row of 32, all sharing one input | Suits one picture at a time. In layer 1, all 32 multipliers are in use | A square grid like Google's TPU: better when many pictures go through at once |
| Multipliers | 32 | Layer 1 has 32 neurons | Fewer: smaller and slower, see below |
| Weights | The program loads them when it starts | New training needs no new hardware | Fixed in the chip: no loading, but a new compile after every training |
| Blank pixels | Not skipped | Every input takes one cycle, so the time is always the same | Skip them: faster on thin digits, but needs logic that looks ahead |
| Bias | Two extra inputs | No extra hardware, for 2 more cycles per layer | A separate memory and adder input |
| Running total | 24 bits | The furthest from zero is 256 x 255 x (-128) = -8,355,840, and 24 bits hold down to -8,388,608 | 32 bits: 256 more flip-flops for nothing |
| Knowing when it is done | The processor keeps asking | Simple, and it only waits about 200 cycles | An interrupt: needs a part of RISC-V that this processor does not have |

**What if there were fewer multipliers?** With 16, layer 1 needs two rounds, so its 198 cycles become 396. Only the row for 32 was measured. The others are worked out the same way.

| Multipliers | Layer 1 | Layer 2 | Processor's part | Total | Faster by |
|---|---|---|---|---|---|
| 4 | 1,593 | 103 | 186 | 1,882 | 27 times |
| 8 | 801 | 69 | 186 | 1,056 | 48 times |
| 16 | 405 | 35 | 186 | 626 | 81 times |
| **32** | **207** | **35** | **186** | **428** | **119 times** |

Each doubling helps less, because the processor's part stays the same.

## Results

| | Processor alone | With the accelerator |
|---|---|---|
| Clock cycles per digit, average | 50,837 | **428** |
| Fewest to most cycles | 16,709 to 115,239 | 425 to 435 |
| Time per digit at 48.81 MHz | 1.04 ms | 0.0088 ms |
| Correct on 10,000 test digits | 97.05% | 97.05%, and every score is identical |

The cycles were measured in simulation. The clock speed comes from [Quartus](quartus-results.md).

- **Setup:** loading the weights takes 4,085 cycles, once, when the program starts.
- **Size:** 911 ALMs, 32 multiplier blocks (DSP) and 9 memory blocks. The processor itself is 1,269 ALMs.
- **Clock speed:** the accelerator does not slow the processor down.

**The whole page is only 1.8 times faster.** Before the network sees your own drawing, the processor has to find it, resize it and center it. That takes about 70,700 cycles, and the accelerator does not help with it. On the 30 test drawings, the time from lifting the pen to the answer fell from about 128,000 to 71,000 cycles.

This is **Amdahl's law**: speeding up one part only helps as much as that part mattered. If someone asks, give both numbers: 119 times for the network, and 1.8 times for the whole page.

## How it was tested

1. **On its own** (`tb/accelerator_tb.v`): the neuron above, the largest and smallest totals possible, and 500 random layers compared with a step-by-step model. 82,873 checks, 0 errors. In half of the random layers, the test keeps sending start commands while it is busy, which must do nothing.
2. **On the processor:** all 10 scores of all 10,000 test digits match the Python version exactly.
3. **On the page:** every drawing is recognized twice, with and without the accelerator. If any score differed, the answer would turn red.

## Limits

- It handles up to 256 inputs and 32 neurons at a time. The program would have to split up a larger layer.
- The processor only waits while the accelerator works.
- It has not been tried on a real board.

## What could come next

- **Overlap the copying.** Layer 1 could start while the pixels are still arriving. The accelerator uses one word every 4 cycles, and the processor delivers one about every 2.4 cycles. That would save roughly 100 of the 428 cycles.
- **Prepare drawings faster.** That is now the slowest part of the page. A multiply instruction in the processor would help there.
