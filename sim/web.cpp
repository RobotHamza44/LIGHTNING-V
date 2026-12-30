// web.cpp - connects the simulated computer to the web page (sim/page.html)
#include <emscripten.h>
#include "computer.h"
#include "program.h"          // the compiled program, made by build_web.sh

static Computer computer;

extern "C" {
EMSCRIPTEN_KEEPALIVE void start() { computer.load(program, sizeof program / 4); }
EMSCRIPTEN_KEEPALIVE uint8_t *screen() { return computer.screen; }
EMSCRIPTEN_KEEPALIVE void point(int x, int y, int down) { computer.set_pointer(x, y, down); }
EMSCRIPTEN_KEEPALIVE void run(int keys, int cycles) { computer.set_keys(keys); computer.run(cycles); }
EMSCRIPTEN_KEEPALIVE double cycles() { return (double)computer.cycles; }
EMSCRIPTEN_KEEPALIVE double pixels() { return (double)computer.pixels; }
EMSCRIPTEN_KEEPALIVE int halted() { return computer.halted(); }
}
