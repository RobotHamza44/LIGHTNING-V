// normalize.h - make a drawing look like the digits the network learned from
//
// MNIST digits were all scaled to fit a 20 x 20 box and then placed with their
// centre of mass in the middle of a 28 x 28 page. A drawing can be any size,
// anywhere, so it gets the same treatment before the network sees it.
#ifndef NORMALIZE_H
#define NORMALIZE_H

#include <stdint.h>

#define PAGE 28                          // the drawing is PAGE x PAGE
#define BOX  20

static inline int page_at(const uint8_t page[PAGE][PAGE], int y, int x)
{
    return x < 0 || y < 0 || x >= PAGE || y >= PAGE ? 0 : page[y][x];
}

// Fill "small" (14 x 14) from the drawing. Returns 0 if the page is blank.
// Positions are in 1/256 of a pixel, because there are no decimals.
static int normalize(const uint8_t page[PAGE][PAGE], uint8_t small[196])
{
    int left = PAGE, right = -1, top = PAGE, bottom = -1;
    for (int y = 0; y < PAGE; y++)
        for (int x = 0; x < PAGE; x++)
            if (page[y][x] >= 64) {
                if (x < left) left = x;
                if (x > right) right = x;
                if (y < top) top = y;
                if (y > bottom) bottom = y;
            }
    if (right < 0) return 0;

    int width = right - left + 1, height = bottom - top + 1;
    int step = ((width > height ? width : height) << 8) / BOX;
    // Where the middle of the first box pixel falls on the page
    int first = (step >> 1) - (BOX / 2) * step - 128;
    int start_x = ((left + right + 1) << 7) + first;
    int start_y = ((top + bottom + 1) << 7) + first;

    // Resize to 20 x 20, blending the 4 nearest pixels
    static uint8_t box[BOX][BOX];
    int total = 0, total_x = 0, total_y = 0;
    for (int y = 0, sy = start_y; y < BOX; y++, sy += step)
        for (int x = 0, sx = start_x; x < BOX; x++, sx += step) {
            int px = sx >> 8, py = sy >> 8, fx = sx & 255, fy = sy & 255;
            int a = page_at(page, py, px),     b = page_at(page, py, px + 1);
            int c = page_at(page, py + 1, px), d = page_at(page, py + 1, px + 1);
            int value = 0;
            if (a | b | c | d) {
                int upper = (a << 8) + (b - a) * fx;
                int lower = (c << 8) + (d - c) * fx;
                value = ((upper << 8) + (lower - upper) * fy) >> 16;
            }
            box[y][x] = value;
            total += value;
            total_x += value * x;
            total_y += value * y;
        }
    if (total == 0) return 0;

    // Put the centre of mass in the middle and shrink to 14 x 14
    int move_x = PAGE / 2 - (total_x + (total >> 1)) / total;
    int move_y = PAGE / 2 - (total_y + (total >> 1)) / total;
    int sums[196];
    for (int i = 0; i < 196; i++) sums[i] = 0;
    for (int y = 0; y < BOX; y++)
        for (int x = 0; x < BOX; x++) {
            int to_x = x + move_x, to_y = y + move_y;
            if (to_x >= 0 && to_x < PAGE && to_y >= 0 && to_y < PAGE)
                sums[(to_y >> 1) * 14 + (to_x >> 1)] += box[y][x];
        }
    for (int i = 0; i < 196; i++) small[i] = sums[i] >> 2;
    return 1;
}

#endif
