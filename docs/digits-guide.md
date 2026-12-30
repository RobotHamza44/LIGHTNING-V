# How the processor recognizes digits

Open `digits.html`, draw a digit, and the processor works out which one it is. The network, the drawing and the page layout all run as C code on the processor.

Every drawing is recognized twice. The grey number is the clock cycles the processor needs on its own, and the green one is with the [AI accelerator](accelerator-guide.md). The bars show the score of each digit.

![Drawing page](drawings/digits-page.png)

## The network

    28 x 28 drawing -> shrink to 14 x 14 = 196 pixels -> 32 neurons -> 10 scores

- Each **neuron** multiplies every pixel by a weight and adds up the results. A weight says how much ink in that spot counts for or against.
- Negative totals become 0. This step is called ReLU, and without it two layers could do no more than one.
- The digit with the highest score is the answer.
- That is 196 x 32 + 32 x 10 = **6,592 multiply-and-adds** for each drawing.

**Example, one neuron with 3 pixels:** pixels 200, 0, 100 and weights 5, 7, -2 give 200 x 5 + 0 x 7 + 100 x (-2) = 800.

## Training

`programs/digits/train.py` learns the weights from 60,000 handwritten digits in MNIST, a public set. Another 10,000 are kept aside for testing. Training happens once, on a normal computer. The processor only uses the finished weights, which is called **inference**.

Training uses decimals, but the processor only has whole numbers. So every weight is scaled and rounded to a whole number from -127 to 127, which fits in one byte. This is called **quantization**. It cost almost nothing: 97.08% correct before, 97.05% after.

## Results

Measured on the simulated processor with digits it never saw in training:

| | Simple version | Fast version | AI accelerator |
|---|---|---|---|
| Digits tested | 1,000 | 10,000 | 10,000 |
| Correct | 97.70% | 97.05% | 97.05% |
| Clock cycles per digit, average | 154,953 | **50,837** | **428** |
| Fewest to most cycles | 119,108 to 205,031 | 16,709 to 115,239 | 425 to 435 |
| Time spent multiplying and adding | 70% | 96% | 57% |

All three give identical scores, and every score matched the Python version exactly. The simple version's 97.70% is only because it ran on fewer digits.

**Why the fast version is 3 times faster**, with no new hardware:

1. It skips blank pixels, which are most of the page.
2. RV32I has no multiply, so 13 x w is worked out as (w << 3) + (w << 2) + w. The fast version goes through the bits of a pixel once for 32 weights, instead of once for each weight.

At the highest clock speed Quartus reached, 48.81 MHz, that is about 1 ms per digit ([Quartus results](quartus-results.md)).

**The fast version is the "before" number for the accelerator.** Comparing with the simple one would make the accelerator look 3 times better than it is.

**With the accelerator, it takes 428 cycles, which is 119 times faster.** An earlier version of this page said 25 times was the most possible, because multiplying and adding was 96% of the time and the other 4% would remain. That was wrong. The accelerator also takes over almost all of the other 4%: the loops, the biases and ReLU.

## Decisions

| Decision | Choice | Why | Other option |
|---|---|---|---|
| Picture size | 14 x 14 | A quarter of the work, and it still gets 97% | 28 x 28: 4 times more weights, too big for 16 KB |
| Neurons | 32 | Fits in memory with room for the program | 40: 97.4% in a quick trial, but 25% more work |
| Weights | 1 byte each | Small, and suits simple hardware | 4-byte decimals: no hardware for them here |
| Before recognizing | Resize and center the drawing | MNIST digits were prepared this way. In a trial with moved digits, this raised accuracy from 41% to 96% | Use the drawing as it is |

## Limits

- 97% means about 3 in 100 are wrong. People draw differently from MNIST, so your own drawings may do worse. In the automatic drawing test, 29 of 30 were right: a small 9 was read as a 4.
- It always answers with a digit, even for a scribble.
- It runs in the simulation. The board version plays Snake, because the DE1-SoC design has no mouse.
