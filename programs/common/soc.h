// soc.h - the devices a program can use (see rtl/riscv_soc.v)
#ifndef SOC_H
#define SOC_H

#include <stdint.h>

#define SCREEN_WIDTH  160
#define SCREEN_HEIGHT 120

// "volatile" tells the compiler that these can change on their own, so every
// read and write must really happen.
#define SCREEN ((volatile uint32_t *)0x10000000)
#define KEYS   (*(volatile uint32_t *)0x20000000)
#define FRAME  (*(volatile uint32_t *)0x20000004)
#define CYCLES (*(volatile uint32_t *)0x20000008)
#define POINTER (*(volatile uint32_t *)0x2000000C)

// The AI accelerator (see rtl/accelerator.v). Whole words only.
#define ACCELERATOR         (*(volatile uint32_t *)0x30000000)
#define ACCELERATOR_INPUTS  ((volatile uint32_t *)0x30001000)
#define ACCELERATOR_TOTALS  ((volatile int32_t *)0x30002000)
#define ACCELERATOR_WEIGHTS ((volatile uint32_t *)0x30004000)

// What to store in ACCELERATOR to start a layer. "input" is the first of the
// 32 inputs that the results become, and must be a multiple of 4.
#define LAYER(first, last)         ((first) | (last) << 8)
#define SAVE_RESULTS(shift, input) (1 << 16 | (shift) << 17 | (input) / 4 << 24)

#define POINTER_X(p)    ((int)((p) & 255))
#define POINTER_Y(p)    ((int)((p) >> 8 & 127))
#define POINTER_DOWN(p) ((p) >> 16 & 1)

enum { KEY_UP = 1, KEY_DOWN = 2, KEY_LEFT = 4, KEY_RIGHT = 8, KEY_SPACE = 16 };

// Colour from red 0-7, green 0-7, blue 0-3
#define RGB(r, g, b) ((r) << 5 | (g) << 2 | (b))

#endif
