// board_test.cpp - tests the DE1-SoC design (quartus/de1_soc.v) by acting as
// a VGA monitor: it follows the sync pulses, rebuilds the picture from the
// colour signals and compares it with the pixels the processor drew.
//
//   board_test [picture folder]        run from the quartus folder

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include "Vde1_soc.h"
#include "Vde1_soc___024root.h"
#include "verilated.h"

double sc_time_stamp() { return 0; }

static Vde1_soc board;
static uint8_t drawn[120 * 160];             // what the processor stored
static uint8_t shown[480][640][3];           // what the monitor received
static int dot, line, visible_dots, visible_lines, pictures;
static int hs_low, vs_low, dots_in_line, lines_in_picture;
static bool old_clock, old_hs = true, old_vs = true, line_had_dots;

static void fail(const char *why, int value)
{
    printf("BOARD TEST FAILED in picture %d: %s (%d)\n", pictures, why, value);
    exit(1);
}

// Called on each rising edge of VGA_CLK, as the video chip would
static void monitor()
{
    if (board.VGA_BLANK_N) {
        if (visible_lines < 480 && visible_dots < 640) {
            uint8_t *p = shown[visible_lines][visible_dots];
            p[0] = board.VGA_R; p[1] = board.VGA_G; p[2] = board.VGA_B;
        }
        visible_dots++;
        line_had_dots = true;
    }
    dots_in_line++;
    hs_low += !board.VGA_HS;
    if (old_hs && !board.VGA_HS) {           // a sync pulse starts: line finished
        if (pictures > 1) {
            if (dots_in_line != 800) fail("dots per line should be 800", dots_in_line);
            if (line_had_dots && visible_dots != 640) fail("visible dots should be 640", visible_dots);
        }
        visible_lines += line_had_dots;
        lines_in_picture++;
        dots_in_line = visible_dots = 0;
        line_had_dots = false;
    }
    if (!old_hs && board.VGA_HS) {
        if (pictures > 1 && hs_low != 96) fail("line sync should last 96 dots", hs_low);
        hs_low = 0;
    }
    vs_low += !board.VGA_VS;
    if (old_vs && !board.VGA_VS) {           // picture finished
        if (pictures > 1) {
            if (lines_in_picture != 525) fail("lines should be 525", lines_in_picture);
            if (visible_lines != 480) fail("visible lines should be 480", visible_lines);
        }
        pictures++;
        lines_in_picture = visible_lines = 0;
    }
    if (!old_vs && board.VGA_VS) {
        if (pictures > 1 && vs_low != 1600) fail("picture sync should last 2 lines", vs_low);
        vs_low = 0;
    }
    old_hs = board.VGA_HS;
    old_vs = board.VGA_VS;
}

static void run_pictures(int count)
{
    for (int end = pictures + count; pictures < end;) {
        board.CLOCK_50 = 0; board.eval();
        auto *r = board.rootp;
        bool before = r->de1_soc__DOT__clk;
        bool write = r->de1_soc__DOT__pixel_write;
        int index = r->de1_soc__DOT__pixel_index, color = r->de1_soc__DOT__pixel_color;
        board.CLOCK_50 = 1; board.eval();
        if (!before && r->de1_soc__DOT__clk && write && index < 19200) drawn[index] = color;
        if (!old_clock && board.VGA_CLK) monitor();
        old_clock = board.VGA_CLK;
        if (board.LEDR) fail("the processor stopped", board.LEDR);
    }
}

static void compare(const char *name, const char *folder)
{
    for (int y = 0; y < 480; y++)
        for (int x = 0; x < 640; x++) {
            int c = drawn[y / 4 * 160 + x / 4];
            int r = c >> 5, g = c >> 2 & 7, b = c & 3;
            int want[3] = {r << 5 | r << 2 | r >> 1, g << 5 | g << 2 | g >> 1, b * 85};
            for (int i = 0; i < 3; i++)
                if (shown[y][x][i] != want[i]) fail("wrong colour at dot", y * 640 + x);
        }
    if (folder) {
        FILE *f = fopen((std::string(folder) + "/" + name + ".ppm").c_str(), "wb");
        fprintf(f, "P6 640 480 255\n");
        fwrite(shown, 1, sizeof shown, f);
        fclose(f);
    }
    printf("%s: the monitor picture matches\n", name);
}

int main(int argc, char **argv)
{
    const char *folder = argc > 1 ? argv[1] : nullptr;
    board.KEY = 15;
    board.SW = 0;
    run_pictures(6);
    compare("vga-title", folder);
    static uint8_t title[sizeof drawn];
    memcpy(title, drawn, sizeof drawn);

    board.SW = 1;                            // space down, then up
    run_pictures(3);
    board.SW = 0;
    run_pictures(5);
    // A step may fall in the middle of a picture, so wait for a still moment
    if (!memcmp(title, drawn, sizeof drawn)) fail("space did not start the game", 0);
    static uint8_t copy[sizeof drawn];
    for (int i = 0;; i++) {
        memcpy(copy, drawn, sizeof drawn);
        run_pictures(2);
        if (!memcmp(copy, drawn, sizeof drawn)) break;
        if (i > 20) fail("no still moment", i);
    }
    compare("vga-game", folder);

    board.KEY = 15 & ~2;                     // KEY1 is down
    run_pictures(2);
    board.KEY = 15;
    run_pictures(20);
    int column = -1;
    for (int y = 7; y < 13; y++)             // the head should be below row 6
        for (int x = 0; x < 20; x++)
            if (drawn[(16 + 8 * y + 4) * 160 + 8 * x + 4] == (2 << 5 | 6 << 2 | 3)) column = x;
    if (column < 0) fail("KEY1 did not turn the snake down", 0);
    printf("The keys steer the snake\nBOARD TEST PASSED\n");
    return 0;
}
