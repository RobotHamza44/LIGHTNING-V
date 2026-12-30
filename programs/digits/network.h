// network.h - the neural network, using only what RV32I has: no multiply
//
//   196 pixels -> 32 neurons -> 10 scores. The highest score is the answer.
//
// Each neuron adds up (pixel x weight) for every pixel. That is
// 196 x 32 + 32 x 10 = 6,592 multiply-and-adds for each drawing.
//
// There are two versions with exactly the same answers:
//   classify_simple   the obvious way, letting the compiler multiply
//   classify_fast     the same sums, arranged to suit this processor
// A third one, in accelerator.h, uses the AI accelerator.
#ifndef NETWORK_H
#define NETWORK_H

#include <stdint.h>
#include "weights.h"

// Negative totals become 0 and large ones become 255. Turning negatives into
// 0 is called ReLU. Without it, two layers could do no more than one.
static inline int activate(int32_t total)
{
    total >>= HIDDEN_SHIFT;
    return total < 0 ? 0 : total > 255 ? 255 : total;
}

static inline int highest(const int32_t scores[10])
{
    int best = 0;
    for (int d = 1; d < 10; d++)
        if (scores[d] > scores[best]) best = d;
    return best;
}

// ---- The simple version ----------------------------------------------------------
// The processor has no multiply instruction, so the compiler turns every *
// into a call to a library function that shifts and adds.
static inline int classify_simple(const uint8_t pixels[PIXELS], int32_t scores[10])
{
    uint8_t hidden[HIDDEN];
    for (int h = 0; h < HIDDEN; h++) {
        int32_t total = bias_1[h];
        for (int p = 0; p < PIXELS; p++)
            total += weights_1[p][h] * pixels[p];
        hidden[h] = activate(total);
    }
    for (int d = 0; d < 10; d++) {
        int32_t total = bias_2[d];
        for (int h = 0; h < HIDDEN; h++)
            total += weights_2[h][d] * hidden[h];
        scores[d] = total;
    }
    return highest(scores);
}

// ---- The fast version --------------------------------------------------------------
// totals[i] += value * weights[i], for a whole row of weights.
// 13 in binary is 1101, so 13 x w = (w << 3) + (w << 2) + (w << 0). Every
// weight in the row uses the same value, so go through its bits only once.
// "unroll 4" repeats the inner line 4 times per loop, to save on loop steps.
__attribute__((noinline))
static void add_row(int32_t *totals, const int8_t *weights, int count, unsigned value)
{
    for (int bit = 0; value; bit++, value >>= 1)
        if (value & 1) {
            #pragma GCC unroll 4
            for (int i = 0; i < count; i++)
                totals[i] += (int32_t)((uint32_t)weights[i] << bit);
        }
}

static inline int classify_fast(const uint8_t pixels[PIXELS], int32_t scores[10])
{
    int32_t totals[HIDDEN];
    for (int h = 0; h < HIDDEN; h++) totals[h] = bias_1[h];
    for (int p = 0; p < PIXELS; p++)
        if (pixels[p])                   // most of the page is blank: skip it
            add_row(totals, weights_1[p], HIDDEN, pixels[p]);

    for (int d = 0; d < 10; d++) scores[d] = bias_2[d];
    for (int h = 0; h < HIDDEN; h++) {
        int value = activate(totals[h]);
        if (value) add_row(scores, weights_2[h], 10, value);
    }
    return highest(scores);
}

#endif
