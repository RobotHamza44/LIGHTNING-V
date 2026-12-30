// drawing_test.cpp - tests programs/digits/digits.c the way a person uses it:
// draws each digit with the pointer, then reads the answer off the screen.
//
//   drawing_test digits.hex CYCLES_PER_FRAME [picture folder]

#include "computer.h"
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

struct Point { int x, y; };              // on a 100 x 100 page
typedef std::vector<std::vector<Point>> Strokes;

static const Strokes DIGITS[10] = {
    {{{50, 12}, {32, 22}, {25, 50}, {32, 78}, {50, 88}, {68, 78}, {75, 50}, {68, 22}, {50, 12}}},
    {{{50, 12}, {50, 88}}},
    {{{28, 28}, {38, 14}, {58, 12}, {70, 26}, {64, 46}, {44, 68}, {26, 87}, {50, 85}, {76, 87}}},
    {{{28, 18}, {50, 12}, {68, 22}, {64, 40}, {46, 48}, {66, 54}, {72, 72}, {54, 88}, {28, 82}}},
    {{{36, 14}, {28, 50}, {50, 54}, {74, 48}}, {{68, 14}, {66, 50}, {62, 88}}},
    {{{72, 14}, {36, 14}, {32, 44}, {54, 42}, {70, 56}, {66, 78}, {48, 88}, {28, 80}}},
    {{{62, 12}, {42, 30}, {30, 56}, {32, 78}, {50, 88}, {68, 76}, {64, 58}, {46, 54}, {33, 66}}},
    {{{26, 16}, {50, 15}, {74, 14}, {60, 46}, {46, 88}}},
    {{{66, 24}, {48, 12}, {34, 24}, {42, 42}, {60, 56}, {66, 76}, {50, 88}, {34, 76}, {42, 56}, {60, 40}, {66, 24}}},
    {{{68, 30}, {52, 14}, {34, 24}, {34, 42}, {52, 50}, {68, 32}, {66, 60}, {60, 88}}},
};
// The same shapes as in programs/common/graphics.h
static const uint8_t FONT[10][7] = {
    {14, 17, 19, 21, 25, 17, 14}, {4, 12, 4, 4, 4, 4, 14}, {14, 17, 1, 2, 4, 8, 31},
    {31, 2, 4, 2, 1, 17, 14}, {2, 6, 10, 18, 31, 2, 2}, {31, 16, 30, 1, 1, 17, 14},
    {6, 8, 16, 30, 17, 17, 14}, {31, 1, 2, 4, 8, 8, 8}, {14, 17, 17, 14, 17, 17, 14},
    {14, 17, 17, 15, 1, 2, 12},
};

static Computer computer;
static int cycles_per_frame;

static void frame(int x, int y, bool down)
{
    computer.set_pointer(x, y, down);
    computer.run(cycles_per_frame);
    if (computer.halted()) { printf("DRAWING TEST FAILED: the processor stopped\n"); exit(1); }
}

// Draw at a scale (percent), with the middle of the digit at (mx, my) on screen
static void draw(const Strokes &digit, int scale, int mx, int my)
{
    for (const auto &stroke : digit) {
        int x = 0, y = 0;
        for (size_t i = 0; i < stroke.size(); i++) {
            int nx = mx + (stroke[i].x - 50) * scale / 100, ny = my + (stroke[i].y - 50) * scale / 100;
            int steps = i ? 3 : 1;       // three frames per line, like a quick hand
            for (int s = 1; s <= steps; s++)
                frame(x + (nx - x) * s / steps, y + (ny - y) * s / steps, true);
            x = nx; y = ny;
        }
        for (int i = 0; i < 12; i++) frame(x, y, false);
    }
}

// Read a green digit with its top left corner at (x, y). Letters are 5 x 7
// blocks of size x size pixels. Returns -1 if there is no digit.
static int read_digit(int x, int y, int size)
{
    for (int d = 0; d < 10; d++) {
        bool same = true;
        for (int row = 0; row < 7; row++)
            for (int column = 0; column < 5; column++) {
                bool lit = computer.screen[(y + size * row) * 160 + x + size * column] == (2 << 5 | 7 << 2 | 1);
                same &= lit == (FONT[d][row] >> (4 - column) & 1);
            }
        if (same) return d;
    }
    return -1;
}
// The answer is only green if the accelerator's scores were the same
static int answer() { return read_digit(134, 3, 2); }
// The accelerator's clock cycles: three digits
static int cycles()
{
    return read_digit(140, 30, 1) * 100 + read_digit(146, 30, 1) * 10 + read_digit(152, 30, 1);
}

static void picture(const std::string &name)
{
    FILE *f = fopen(name.c_str(), "wb");
    if (!f) return;
    fprintf(f, "P6 160 120 255\n");
    for (int p : computer.screen) {
        fputc((p >> 5) * 255 / 7, f);
        fputc((p >> 2 & 7) * 255 / 7, f);
        fputc((p & 3) * 85, f);
    }
    fclose(f);
}

int main(int argc, char **argv)
{
    if (argc < 3) return 1;
    cycles_per_frame = atoi(argv[2]);
    std::vector<uint32_t> program;
    FILE *f = fopen(argv[1], "r");
    for (unsigned word; f && fscanf(f, "%x", &word) == 1;) program.push_back(word);
    if (f) fclose(f);
    computer.load(program.data(), program.size());
    for (int i = 0; i < 12; i++) frame(0, 0, false);

    struct { const char *name; int scale, x, y; } ways[] = {
        {"large, in the middle", 100, 60, 60}, {"small, top left", 50, 36, 34},
        {"medium, bottom right", 70, 76, 74}};
    int right = 0, total = 0, most = 0;
    for (auto &way : ways) {
        printf("%s:", way.name);
        for (int d = 0; d < 10; d++) {
            draw(DIGITS[d], way.scale, way.x, way.y);
            int got = answer();
            right += got == d;
            total++;
            if (got >= 0 && cycles() > most) most = cycles();
            printf(" %d%s", got, got == d ? "" : "(wrong)");
            if (argc > 3) picture(std::string(argv[3]) + "/" + std::to_string(way.scale) + "-" + std::to_string(d) + ".ppm");
            // Press the right side to clear, and check that the page is empty
            for (int i = 0; i < 3; i++) frame(150, 10, true);
            for (int i = 0; i < 8; i++) frame(150, 10, false);
            for (int y = 4; y < 116; y++)
                for (int x = 4; x < 116; x++)
                    if (computer.screen[y * 160 + x]) { printf("\nDRAWING TEST FAILED: not cleared\n"); return 1; }
        }
        printf("\n");
    }
    printf("%d of %d drawings recognized, with at most %d clock cycles on the accelerator\n",
           right, total, most);
    printf(right * 10 >= total * 9 ? "DRAWING TEST PASSED\n" : "DRAWING TEST FAILED\n");
    return right * 10 < total * 9;
}
