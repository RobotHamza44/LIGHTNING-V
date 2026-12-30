// graphics.h - rectangles and text, drawn one pixel at a time with sw
#ifndef GRAPHICS_H
#define GRAPHICS_H

#include "soc.h"

static inline void fill(int x, int y, int width, int height, uint32_t color)
{
    volatile uint32_t *row = SCREEN + y * SCREEN_WIDTH + x;
    for (; height > 0; height--, row += SCREEN_WIDTH)
        for (int i = 0; i < width; i++)
            row[i] = color;
}

// Letters are 5 wide and 7 tall: one byte per row, highest of 5 bits on the left
static const uint8_t letters[26][7] = {
    {14, 17, 17, 31, 17, 17, 17}, {30, 17, 17, 30, 17, 17, 30},   // A B
    {14, 17, 16, 16, 16, 17, 14}, {30, 17, 17, 17, 17, 17, 30},   // C D
    {31, 16, 16, 30, 16, 16, 31}, {31, 16, 16, 30, 16, 16, 16},   // E F
    {14, 17, 16, 23, 17, 17, 14}, {17, 17, 17, 31, 17, 17, 17},   // G H
    {14,  4,  4,  4,  4,  4, 14}, { 7,  2,  2,  2,  2, 18, 12},   // I J
    {17, 18, 20, 24, 20, 18, 17}, {16, 16, 16, 16, 16, 16, 31},   // K L
    {17, 27, 21, 21, 17, 17, 17}, {17, 25, 21, 19, 17, 17, 17},   // M N
    {14, 17, 17, 17, 17, 17, 14}, {30, 17, 17, 30, 16, 16, 16},   // O P
    {14, 17, 17, 17, 21, 18, 13}, {30, 17, 17, 30, 20, 18, 17},   // Q R
    {15, 16, 16, 14,  1,  1, 30}, {31,  4,  4,  4,  4,  4,  4},   // S T
    {17, 17, 17, 17, 17, 17, 14}, {17, 17, 17, 17, 17, 10,  4},   // U V
    {17, 17, 17, 21, 21, 21, 10}, {17, 17, 10,  4, 10, 17, 17},   // W X
    {17, 17, 10,  4,  4,  4,  4}, {31,  1,  2,  4,  8, 16, 31},   // Y Z
};
static const uint8_t digits[10][7] = {
    {14, 17, 19, 21, 25, 17, 14}, { 4, 12,  4,  4,  4,  4, 14},   // 0 1
    {14, 17,  1,  2,  4,  8, 31}, {31,  2,  4,  2,  1, 17, 14},   // 2 3
    { 2,  6, 10, 18, 31,  2,  2}, {31, 16, 30,  1,  1, 17, 14},   // 4 5
    { 6,  8, 16, 30, 17, 17, 14}, {31,  1,  2,  4,  8,  8,  8},   // 6 7
    {14, 17, 17, 14, 17, 17, 14}, {14, 17, 17, 15,  1,  2, 12},   // 8 9
};

static inline void draw_text(int x, int y, const char *text, int size, uint32_t color)
{
    for (; *text; text++, x += 6 * size) {
        const uint8_t *shape;
        if (*text >= 'A' && *text <= 'Z')      shape = letters[*text - 'A'];
        else if (*text >= '0' && *text <= '9') shape = digits[*text - '0'];
        else continue;                   // anything else is a space
        for (int row = 0; row < 7; row++)
            for (int column = 0; column < 5; column++)
                if (shape[row] & (16 >> column))
                    fill(x + column * size, y + row * size, size, size, color);
    }
}

#endif
