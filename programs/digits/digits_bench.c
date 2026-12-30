// digits_bench.c - recognizes one digit and stops, to measure the network.
// The simulator (sim/digits_test.cpp) fills in "job", runs the program and
// reads the answer back.
#include "accelerator.h"
#include "network.h"
#include "soc.h"

enum { SIMPLE, FAST, ACCELERATED };

struct job {
    uint32_t method;
    uint8_t pixels[PIXELS];
    int32_t scores[10];
    uint32_t cycles;
    uint32_t setup_cycles;               // loading the accelerator's weights
};
// In .data, because start.S sets ordinary empty variables to 0
struct job job __attribute__((section(".data"))) = {.method = FAST};

__attribute__((noinline)) static int measure_accelerated(void)
{
    uint32_t start = CYCLES;
    accelerator_setup();
    job.setup_cycles = CYCLES - start;

    start = CYCLES;
    int digit = classify_accelerated(job.pixels, job.scores);
    job.cycles = CYCLES - start;
    return digit;
}

__attribute__((noinline)) static int measure_software(void)
{
    uint32_t start = CYCLES;
    int digit = job.method ? classify_fast(job.pixels, job.scores)
                           : classify_simple(job.pixels, job.scores);
    job.cycles = CYCLES - start;
    return digit;
}

int main(void)
{
    return job.method == ACCELERATED ? measure_accelerated() : measure_software();
}
