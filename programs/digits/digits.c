// digits.c - draw a digit and the processor recognizes it, twice: once on its
// own and once with the AI accelerator
//
//   Left side     the page. Draw with the mouse or a finger
//   Right side    the answer, and the clock cycles it took: grey for the
//                 processor alone, green with the accelerator. Below, a bar
//                 for the score of each digit. Press here, or press space,
//                 to clear

#include "accelerator.h"
#include "graphics.h"
#include "network.h"
#include "normalize.h"
#include "soc.h"

#define CELL      4                      // each page pixel is 4 x 4 on screen
#define LEFT      4                      // where the page starts on screen
#define TOP       4
#define PANEL     (LEFT + PAGE * CELL + 4)
#define BARS_TOP  40

#define INK_STEPS 4                      // shades between background and ink
static const uint8_t shades[INK_STEPS + 1] = {
    RGB(0, 0, 0), RGB(2, 2, 1), RGB(4, 4, 2), RGB(5, 5, 2), RGB(7, 7, 3)
};
#define BACKGROUND RGB(0, 1, 1)
#define GREY       RGB(4, 4, 2)
#define BLUE       RGB(1, 4, 3)
#define GREEN      RGB(2, 7, 1)
#define RED        RGB(7, 2, 1)

static uint8_t page[PAGE][PAGE];         // 0 = blank, 255 = full ink

static void draw_cell(int x, int y)
{
    int shade = page[y][x] == 255 ? INK_STEPS : page[y][x] >> 6;
    fill(LEFT + x * CELL, TOP + y * CELL, CELL, CELL, shades[shade]);
}

// Put a soft round spot of ink on the page. x and y are screen positions.
static void add_ink(int x, int y)
{
    x -= LEFT;
    y -= TOP;
    int column = x >> 2, row = y >> 2;
    for (int r = row - 2; r <= row + 2; r++)
        for (int c = column - 2; c <= column + 2; c++) {
            if (r < 0 || c < 0 || r >= PAGE || c >= PAGE) continue;
            // Distance from the pen to the middle of this square, squared
            int dx = c * CELL + 2 - x, dy = r * CELL + 2 - y;
            int distance = dx * dx + dy * dy;
            int ink = distance <= 10 ? 255 : distance >= 42 ? 0 : (42 - distance) << 3;
            if (ink > page[r][c]) {
                page[r][c] = ink > 255 ? 255 : ink;
                draw_cell(c, r);
            }
        }
}

// Ink along a straight line, so that fast strokes have no gaps
static void add_line(int x0, int y0, int x1, int y1)
{
    int dx = x1 - x0, dy = y1 - y0;
    int far_x = dx < 0 ? -dx : dx, far_y = dy < 0 ? -dy : dy;
    int steps = ((far_x > far_y ? far_x : far_y) >> 1) + 1;
    int step_x = (dx << 8) / steps, step_y = (dy << 8) / steps;
    int x = (x0 << 8) + 128, y = (y0 << 8) + 128;
    for (int i = 0; i < steps; i++) {
        x += step_x;
        y += step_y;
        add_ink(x >> 8, y >> 8);
    }
}

// Show a number of up to 7 digits, right aligned
static void draw_number(int right, int y, uint32_t value, uint32_t color)
{
    char text[8];
    int i = 7;
    text[i] = 0;
    do {
        text[--i] = '0' + value % 10;
        value /= 10;
    } while (value && i);
    draw_text(right - 6 * (7 - i) + 1, y, text + i, 1, color);
}

static void clear_answer(void)
{
    fill(PANEL, 0, SCREEN_WIDTH - PANEL, BARS_TOP, BACKGROUND);
    for (int d = 0; d < 10; d++)
        fill(PANEL + 8, BARS_TOP + 8 * d, SCREEN_WIDTH - PANEL - 8, 7, BACKGROUND);
}

static void clear_page(void)
{
    for (int y = 0; y < PAGE; y++)
        for (int x = 0; x < PAGE; x++) page[y][x] = 0;
    fill(LEFT, TOP, PAGE * CELL, PAGE * CELL, shades[0]);
    clear_answer();
}

static void recognize(void)
{
    static _Alignas(4) uint8_t small[PIXELS];
    static int32_t scores[10], accelerated_scores[10];
    clear_answer();
    if (!normalize(page, small)) return;

    uint32_t start = CYCLES;
    int digit = classify_fast(small, scores);
    uint32_t alone = CYCLES - start;

    start = CYCLES;
    classify_accelerated(small, accelerated_scores);
    uint32_t accelerated = CYCLES - start;

    // Both must give exactly the same scores. A red answer means they did not.
    uint32_t color = GREEN;
    for (int d = 0; d < 10; d++)
        if (scores[d] != accelerated_scores[d]) color = RED;

    char text[2] = {'0' + digit, 0};
    draw_text(PANEL + 14, 3, text, 2, color);
    draw_number(SCREEN_WIDTH - 3, 20, alone, GREY);
    draw_number(SCREEN_WIDTH - 3, 30, accelerated, GREEN);

    // Bars: the highest score gets the full width, and the lowest gets none
    int32_t low = scores[0];
    for (int d = 1; d < 10; d++)
        if (scores[d] < low) low = scores[d];
    uint32_t range = scores[digit] - low;
    int shift = 0;
    while (range >> shift >= 1024) shift++;      // keep the sums small
    range = (range >> shift) + 1;
    for (int d = 0; d < 10; d++) {
        int width = ((uint32_t)(scores[d] - low) >> shift) * 26 / range;
        fill(PANEL + 8, BARS_TOP + 8 * d + 1, width, 5, d == digit ? GREEN : BLUE);
    }
}

int main(void)
{
    fill(0, 0, SCREEN_WIDTH, SCREEN_HEIGHT, BACKGROUND);
    for (int d = 0; d < 10; d++) {
        char text[2] = {'0' + d, 0};
        draw_text(PANEL, BARS_TOP + 8 * d, text, 1, GREY);
    }
    clear_page();
    accelerator_setup();

    int drawing = 0, last_x = 0, last_y = 0;
    for (;;) {
        uint32_t pointer = POINTER;
        int x = POINTER_X(pointer), y = POINTER_Y(pointer);
        if (KEYS & KEY_SPACE || (POINTER_DOWN(pointer) && !drawing && x >= PANEL - 2)) {
            clear_page();
            drawing = 0;
            while (KEYS & KEY_SPACE || POINTER_DOWN(POINTER)) { }
        } else if (POINTER_DOWN(pointer)) {
            if (!drawing)
                add_ink(x, y);
            else if (x != last_x || y != last_y)
                add_line(last_x, last_y, x, y);
            drawing = 1;
            last_x = x;
            last_y = y;
        } else if (drawing) {            // the pen was lifted
            drawing = 0;
            recognize();
        }
    }
}
