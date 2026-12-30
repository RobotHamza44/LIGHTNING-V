// digits_test.cpp - measures digit recognition on the processor.
//
//   digits_test bench.hex cases.bin METHOD FIRST COUNT JOB MATH MATH_SIZE
//
// cases.bin holds, for every picture: 196 pixels, the 10 scores that the
// Python version worked out (32-bit), and the correct digit (32-bit).
// JOB is the address of "job" in the program. MATH and MATH_SIZE say where the
// multiplying function is, to count the clock cycles spent inside it. For the
// accelerator, the cycles while it is busy are counted instead.

#include "computer.h"
#include <cstdio>
#include <cstdlib>
#include <vector>

struct Case { uint32_t pixels[49]; int32_t scores[10]; int32_t digit; };
// Layout of struct job in programs/digits/digits_bench.c
enum { METHOD = 0, PIXELS = 4, SCORES = 200, CYCLES = 240, SETUP_CYCLES = 244 };
enum { ACCELERATED = 2 };

static Computer computer;

int main(int argc, char **argv)
{
    if (argc != 9) return printf("wrong arguments\n"), 1;
    std::vector<uint32_t> program;
    FILE *f = fopen(argv[1], "r");
    for (unsigned word; f && fscanf(f, "%x", &word) == 1;) program.push_back(word);
    if (f) fclose(f);
    int method = atoi(argv[3]), first = atoi(argv[4]), count = atoi(argv[5]);
    uint32_t job = strtoul(argv[6], 0, 0), math = strtoul(argv[7], 0, 0);
    uint32_t math_size = strtoul(argv[8], 0, 0);

    std::vector<Case> cases(count);
    f = fopen(argv[2], "rb");
    if (!f || fseek(f, first * (long)sizeof(Case), SEEK_SET)
        || fread(cases.data(), sizeof(Case), count, f) != (size_t)count)
        return printf("cannot read the pictures\n"), 1;
    fclose(f);

    computer.load(program.data(), program.size());
    uint64_t total = 0, in_math = 0;
    uint32_t least = ~0u, most = 0;
    int correct = 0, different = 0;
    for (const Case &c : cases) {
        computer.memory(job + METHOD) = method;
        for (int i = 0; i < 49; i++) computer.memory(job + PIXELS + 4 * i) = c.pixels[i];
        computer.restart();
        while (!computer.halted()) {
            computer.run(1);
            in_math += method == ACCELERATED ? computer.accelerator_busy()
                                             : computer.pc() - math < math_size;
            if (computer.cycles > 20000000) return printf("the program did not finish\n"), 1;
        }
        if (computer.fault()) return printf("the processor hit a fault\n"), 1;

        int best = 0;
        for (int d = 0; d < 10; d++) {
            int32_t score = computer.memory(job + SCORES + 4 * d);
            different += score != c.scores[d];
            if (score > (int32_t)computer.memory(job + SCORES + 4 * best)) best = d;
        }
        correct += best == c.digit;
        uint32_t cycles = computer.memory(job + CYCLES);
        total += cycles;
        if (cycles < least) least = cycles;
        if (cycles > most) most = cycles;
    }
    // pictures, correct, wrong scores, total cycles, cycles multiplying, least,
    // most, cycles to load the accelerator
    printf("%d %d %d %llu %llu %u %u %u\n", count, correct, different,
           (unsigned long long)total, (unsigned long long)in_math, least, most,
           computer.memory(job + SETUP_CYCLES));
    return 0;
}
