// accelerator.h - the neural network on the AI accelerator
//
// The processor only moves numbers and starts each layer. The accelerator
// (rtl/accelerator.v) does the multiplying and adding, 32 at a time. Its inputs:
//
//     0-195   the pixels            layer 1 uses inputs 0 to 197
//   196, 197  always 255 and 1
//   200-231   the 32 neurons        layer 2 uses inputs 200 to 233
//   232, 233  always 255 and 1
//
// The inputs that never change are for the biases. A bias is a fixed number
// that a neuron adds to its total. It is too big for one weight, so train.py
// splits it into two: bias = 255 x a + 1 x b.
#ifndef ACCELERATOR_H
#define ACCELERATOR_H

#include "network.h"
#include "soc.h"

#define LAYER_2 200                      // the first input of layer 2

// Four pixels or weights, moved together with one lw and one sw
typedef uint32_t __attribute__((may_alias)) four_bytes;

// Copy rows of numbers to the accelerator. "step" is how many words further
// each row starts. "from" must be a multiple of 4. "unroll" writes out every
// step of the inner loop, to save the instructions that count and jump.
__attribute__((always_inline))
static inline void copy_rows(volatile uint32_t *to, int step,
                             const void *from, int rows, int words)
{
    const four_bytes *next = from;
    for (int r = 0; r < rows; r++) {
        #pragma GCC unroll 8
        for (int w = 0; w < words; w++) to[w] = next[w];
        to += step;
        next += words;
    }
}

// Needed once, when the program starts. A row of weights is 8 words, but
// layer 2 has only 10 neurons, so it fills 3 words of each row.
static inline void accelerator_setup(void)
{
    copy_rows(ACCELERATOR_WEIGHTS,               8, weights_1, PIXELS + 2, 8);
    copy_rows(ACCELERATOR_WEIGHTS + 8 * LAYER_2, 8, weights_2, HIDDEN + 2, 3);
    ACCELERATOR_INPUTS[PIXELS / 4]             = 1 << 8 | 255;
    ACCELERATOR_INPUTS[(LAYER_2 + HIDDEN) / 4] = 1 << 8 | 255;
}

// The address of "pixels" must be a multiple of 4
static inline int classify_accelerated(const uint8_t pixels[PIXELS], int32_t scores[10])
{
    copy_rows(ACCELERATOR_INPUTS, 7, pixels, 7, 7);      // 196 pixels, 49 words

    // Layer 1. The results become the inputs of layer 2.
    ACCELERATOR = LAYER(0, PIXELS + 1) | SAVE_RESULTS(HIDDEN_SHIFT, LAYER_2);
    while (ACCELERATOR) { }              // reads 1 while it is busy

    ACCELERATOR = LAYER(LAYER_2, LAYER_2 + HIDDEN + 1);
    while (ACCELERATOR) { }

    int best = 0;
    int32_t top = INT32_MIN;
    #pragma GCC unroll 10
    for (int d = 0; d < 10; d++) {
        int32_t score = scores[d] = ACCELERATOR_TOTALS[d];
        if (score > top) top = score, best = d;
    }
    return best;
}

#endif
