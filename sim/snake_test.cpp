// snake_test.cpp - the computer plays Snake to test the processor and game.
//
//   snake_test snake.hex CYCLES_PER_FRAME [picture folder]
//
// It only does what a person could: look at the screen and press keys. It
// works out where the snake and apple are from the colours of the pixels, and
// checks after every step that the picture follows the rules of the game.

#include "computer.h"
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

enum { UP = 1, DOWN = 2, LEFT = 4, RIGHT = 8, SPACE = 16 };
static constexpr int COLUMNS = 20, ROWS = 13, TOP = 16;
static constexpr int color(int r, int g, int b) { return r << 5 | g << 2 | b; }
static constexpr int GRASS_1 = color(1, 3, 0), GRASS_2 = color(1, 4, 0),
                     BODY = color(1, 4, 3), HEAD = color(2, 6, 3), APPLE = color(7, 1, 0);

static Computer computer;
static int cycles_per_frame;
static std::string pictures;

static void fail(const char *why)
{
    printf("SNAKE TEST FAILED at cycle %llu: %s\n", (unsigned long long)computer.cycles, why);
    exit(1);
}

static void picture(const char *name)
{
    if (pictures.empty()) return;
    FILE *f = fopen((pictures + "/" + name + ".ppm").c_str(), "wb");
    if (!f) fail("cannot save a picture");
    fprintf(f, "P6 160 120 255\n");
    for (int p : computer.screen) {
        fputc((p >> 5) * 255 / 7, f);
        fputc((p >> 2 & 7) * 255 / 7, f);
        fputc((p & 3) * 255 / 3, f);
    }
    fclose(f);
}

static void frames(int count, int keys = 0)
{
    computer.set_keys(keys);
    computer.run(count * cycles_per_frame);
    if (computer.halted()) fail(computer.fault() ? "the processor hit a fault" : "the program ended");
}

static void tap(int key) { frames(2, key); frames(2); }

struct View { int head = -1, apple = -1, length = 0, unknown = 0; };

static View look()
{
    View v;
    for (int y = 0; y < ROWS; y++)
        for (int x = 0; x < COLUMNS; x++) {
            int p = computer.screen[(TOP + 8 * y + 4) * 160 + 8 * x + 4];
            if (p == HEAD)       { v.length++; v.head = v.head < 0 ? y * COLUMNS + x : -2; }
            else if (p == BODY)  v.length++;
            else if (p == APPLE) v.apple = v.apple < 0 ? y * COLUMNS + x : -2;
            else if (p != GRASS_1 && p != GRASS_2) v.unknown++;
        }
    return v;
}
static bool valid(const View &v) { return v.head >= 0 && v.unknown == 0; }

// Clear grass must show no leftovers: check every pixel of every empty square
static void check_grass(const View &v)
{
    for (int y = 0; y < ROWS; y++)
        for (int x = 0; x < COLUMNS; x++) {
            const uint8_t *corner = &computer.screen[(TOP + 8 * y) * 160 + 8 * x];
            int middle = corner[4 * 160 + 4];
            if ((middle != GRASS_1 && middle != GRASS_2) || y * COLUMNS + x == v.apple) continue;
            for (int i = 0; i < 64; i++)
                if (corner[i / 8 * 160 + i % 8] != ((x + y) & 1 ? GRASS_1 : GRASS_2))
                    fail("something was left behind on the grass");
        }
}

// One loop that visits every square: down and up through the columns, then
// back along the top row. Following it can never hit the snake.
static int key_for(int square)
{
    int x = square % COLUMNS, y = square / COLUMNS;
    if (y == 0) return x > 0 ? LEFT : DOWN;
    if (x % 2 == 0) return y < ROWS - 1 ? DOWN : RIGHT;
    if (y > 1) return UP;
    return x == COLUMNS - 1 ? UP : RIGHT;
}

// Run until the head moves, checking the picture. False if the game ended.
static bool wait_for_step(View &v, int keys)
{
    int old_head = v.head, old_length = v.length, old_apple = v.apple;
    computer.set_keys(keys);
    // Look often enough to never miss a step, which takes at least 4 frames
    for (int i = 0; i < 40; i++) {
        computer.run(cycles_per_frame / 2);
        if (computer.halted()) fail("the processor stopped");
        View now = look();
        if (now.unknown) return false;                      // a panel or a dead snake
        if (!valid(now) || now.head == old_head) continue;  // still drawing, or waiting
        computer.run(cycles_per_frame / 2);                 // let it finish drawing
        now = look();
        if (now.unknown) return false;
        if (!valid(now)) fail("cannot find the snake's head");
        int dx = abs(now.head % COLUMNS - old_head % COLUMNS);
        int dy = abs(now.head / COLUMNS - old_head / COLUMNS);
        if (dx + dy != 1) fail("the snake jumped");
        bool ate = now.head == old_apple;
        if (now.length != old_length + ate) fail("wrong snake length");
        if (!ate && now.apple != old_apple) fail("the apple moved by itself");
        if (ate && now.apple < 0 && now.length < COLUMNS * ROWS) fail("no new apple");
        check_grass(now);
        v = now;
        return true;
    }
    fail("the snake stopped moving");
    return false;
}

static void start()
{
    tap(SPACE);
    View v = look();
    // Drawing the whole board takes a few frames
    for (int i = 0; i < 60 && !(valid(v) && v.apple >= 0); i++) {
        frames(1);
        v = look();
    }
    if (!valid(v) || v.length != 3 || v.apple < 0) fail("the game did not start");
}

int main(int argc, char **argv)
{
    if (argc < 3) return printf("snake_test snake.hex CYCLES_PER_FRAME [folder]\n"), 1;
    cycles_per_frame = atoi(argv[2]);
    if (argc > 3) pictures = argv[3];

    std::vector<uint32_t> program;
    FILE *f = fopen(argv[1], "r");
    if (!f) return printf("cannot open %s\n", argv[1]), 1;
    for (unsigned word; fscanf(f, "%x", &word) == 1;) program.push_back(word);
    fclose(f);
    computer.load(program.data(), program.size());

    frames(30);
    picture("1-title");

    // Game 1: turn back on itself (must be ignored), then drive into a wall
    start();
    View v = look();
    int row = v.head / COLUMNS;
    if (!wait_for_step(v, LEFT) || v.head / COLUMNS != row) fail("reversing should be ignored");
    int steps = 0;
    while (wait_for_step(v, 0)) steps++;
    if (v.head % COLUMNS != COLUMNS - 1) fail("the game ended before the wall");
    frames(30);
    picture("2-game-over");
    printf("Wall: game over at the edge after %d more steps\n", steps);

    // Pause: nothing may move
    start();
    v = look();
    wait_for_step(v, 0);
    tap(SPACE);
    View before = look();
    frames(60);
    if (look().head != before.head) fail("the snake moved while paused");
    picture("3-paused");
    tap(SPACE);
    if (!wait_for_step(v, 0)) fail("the game did not continue after a pause");
    printf("Pause: works\n");
    while (wait_for_step(v, 0)) { }
    frames(30);

    // Game 3: grow to 8 squares, then turn right, up and left into its own body
    start();
    v = look();
    while (v.length < 8 || v.head % COLUMNS % 2 != 0 || v.head / COLUMNS < 6 || v.head / COLUMNS > 10)
        if (!wait_for_step(v, key_for(v.head))) fail("the game ended early");
    int corner = v.head;
    if (!wait_for_step(v, RIGHT) || !wait_for_step(v, UP)) fail("the game ended early");
    if (v.head != corner - COLUMNS + 1) fail("the turns went wrong");
    if (wait_for_step(v, LEFT)) fail("the snake went through itself");
    frames(30);
    printf("Self: game over when the snake hits itself\n");

    // Game 4: fill the whole board
    start();
    v = look();
    steps = 0;
    while (wait_for_step(v, key_for(v.head))) {
        steps++;
        if (v.length == 40) picture("4-playing");
    }
    frames(30);
    picture("5-win");
    if (v.length < COLUMNS * ROWS - 1) fail("the game ended before the board was full");
    printf("Full game: %d steps, ended with the board full\n", steps);

    // And it can be played again
    start();
    printf("Replay: works\n");
    printf("%llu clock cycles simulated, %llu pixels drawn\n",
           (unsigned long long)computer.cycles, (unsigned long long)computer.pixels);
    printf("SNAKE TEST PASSED\n");
    return 0;
}
