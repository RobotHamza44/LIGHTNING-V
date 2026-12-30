// computer.h - runs the Verilog computer (rtl/riscv_soc.v) from C++.
//
// Verilator turns the Verilog into the C++ class Vriscv_soc. This wraps it:
// load a program, press keys, run for a while and look at the screen.
#pragma once

#include <cstdint>
#include <cstring>
#include "Vriscv_soc.h"
#include "Vriscv_soc___024root.h"
#include "verilated.h"

double sc_time_stamp() { return 0; }

class Computer {
public:
    static constexpr int WIDTH = 160, HEIGHT = 120, WORDS = 4096;
    uint8_t screen[WIDTH * HEIGHT] = {};     // the display: remembers each pixel
    uint64_t cycles = 0, pixels = 0;

    void load(const uint32_t *program, int length) {
        auto &code = chip.rootp->riscv_soc__DOT__u_imem__DOT__mem;
        auto &data = chip.rootp->riscv_soc__DOT__u_dmem__DOT__mem;
        for (int i = 0; i < WORDS; i++)
            code[i] = data[i] = i < length ? program[i] : 0;
        std::memset(screen, 0, sizeof screen);
        restart();
    }

    // Start the program again. Memory keeps what it holds.
    void restart() {
        chip.reset = 1;
        run(2);
        chip.reset = 0;
        cycles = pixels = 0;
    }

    // Look into data memory. The address must be a multiple of 4.
    uint32_t &memory(uint32_t address) {
        return chip.rootp->riscv_soc__DOT__u_dmem__DOT__mem[address / 4];
    }
    uint32_t pc() { return chip.rootp->riscv_soc__DOT__core__DOT__pc; }
    bool accelerator_busy() { return chip.rootp->riscv_soc__DOT__u_accelerator__DOT__state; }

    // Bits: 1 up, 2 down, 4 left, 8 right, 16 space
    void set_keys(int keys) { chip.keys = keys; }

    // Mouse or finger: x 0-159, y 0-119
    void set_pointer(int x, int y, bool down) {
        chip.pointer_x = x;
        chip.pointer_y = y;
        chip.pointer_down = down;
    }

    void run(int count) {
        for (; count > 0; count--) {
            chip.clk = 0;
            chip.eval();
            // The write happens on the coming clock edge
            if (chip.pixel_write && !chip.reset) {
                if (chip.pixel_index < WIDTH * HEIGHT)
                    screen[chip.pixel_index] = chip.pixel_color;
                pixels++;
            }
            chip.clk = 1;
            chip.eval();
            cycles++;
        }
    }

    bool halted() { return chip.halted; }
    bool fault() { return chip.fault; }

private:
    Vriscv_soc chip;
};
