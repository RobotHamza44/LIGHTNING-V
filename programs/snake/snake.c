// snake.c - Snake for our RISC-V processor
//
// The processor has no operating system and no graphics chip. Everything on
// the screen is drawn by storing colours to screen addresses, one pixel at a
// time. Keys and time are read with ordinary loads.

#include "graphics.h"
#include "soc.h"

// ---- The board ---------------------------------------------------------------
#define CELL      8                      // each square is 8 x 8 pixels
#define COLUMNS   20
#define ROWS      13
#define TOP       16                     // pixel rows kept for the score
#define CELLS     (COLUMNS * ROWS)
#define RING      512                    // power of two, larger than CELLS

// ---- Speed, in frames per step (60 frames = 1 second) --------------------------
#define SLOWEST   9
#define FASTEST   4
#define APPLES_PER_SPEEDUP 5

// ---- Colours -------------------------------------------------------------------
#define BLACK     RGB(0, 0, 0)
#define WHITE     RGB(7, 7, 3)
#define GREY      RGB(4, 4, 2)
#define BAR       RGB(0, 1, 1)
#define GRASS_1   RGB(1, 3, 0)
#define GRASS_2   RGB(1, 4, 0)
#define BODY      RGB(1, 4, 3)
#define HEAD      RGB(2, 6, 3)
#define DEAD      RGB(4, 2, 1)
#define APPLE     RGB(7, 1, 0)
#define LEAF      RGB(2, 7, 0)
#define GOLD      RGB(7, 6, 0)

enum direction { UP, DOWN, LEFT, RIGHT };
static const int8_t step_x[4] = {0, 0, -1, 1};
static const int8_t step_y[4] = {-1, 1, 0, 0};

struct cell { int8_t x, y; };

// ---- Game state ----------------------------------------------------------------
static struct cell snake[RING];          // circular buffer, tail to head
static unsigned head, tail;              // positions in the buffer
static uint8_t occupied[ROWS][COLUMNS];  // 1 where the snake is
static struct cell apple;
static enum direction heading;
static enum direction turns[2];          // next turns, so quick taps both count
static int turn_count;
static int score, best;
static uint32_t old_keys;
static uint32_t random_state;

// ---- Drawing -------------------------------------------------------------------
static void draw_centered(int y, const char *text, int size, uint32_t color)
{
    int length = 0;
    while (text[length]) length++;
    draw_text((SCREEN_WIDTH - (6 * length - 1) * size) / 2, y, text, size, color);
}

// Draw a number from 0 to 999 as three digits
static void draw_number(int x, int y, int value, uint32_t color)
{
    char text[4] = "000";
    while (value >= 100) { value -= 100; text[0]++; }
    while (value >= 10)  { value -= 10;  text[1]++; }
    text[2] += value;
    fill(x, y, 17, 7, BAR);
    draw_text(x, y, text, 1, color);
}

static void draw_scores(void)
{
    draw_number(42, 5, score, WHITE);
    draw_number(138, 5, best, GOLD);
}

static void draw_grass(struct cell c)
{
    fill(c.x * CELL, TOP + c.y * CELL, CELL, CELL,
         (c.x + c.y) & 1 ? GRASS_1 : GRASS_2);
}

static void draw_apple(void)
{
    int x = apple.x * CELL, y = TOP + apple.y * CELL;
    fill(x + 2, y + 2, 4, 6, APPLE);
    fill(x + 1, y + 3, 6, 4, APPLE);
    fill(x + 4, y, 2, 2, LEAF);
    fill(x + 2, y + 3, 1, 2, WHITE);     // shine
}

// Fill the gap between a square and its neighbour, so the snake looks joined
static void draw_joint(struct cell c, struct cell next, uint32_t color)
{
    int x = c.x * CELL, y = TOP + c.y * CELL;
    if (next.x > c.x)      fill(x + 7, y + 1, 1, 6, color);
    else if (next.x < c.x) fill(x,     y + 1, 1, 6, color);
    else if (next.y > c.y) fill(x + 1, y + 7, 6, 1, color);
    else                   fill(x + 1, y,     6, 1, color);
}

static void draw_segment(unsigned position, uint32_t body_color)
{
    struct cell c = snake[position];
    int x = c.x * CELL, y = TOP + c.y * CELL;
    uint32_t color = position == head && body_color == BODY ? HEAD : body_color;

    draw_grass(c);
    fill(x + 1, y + 1, 6, 6, color);
    if (position != tail) draw_joint(c, snake[(position - 1) % RING], color);
    if (position != head) {
        draw_joint(c, snake[(position + 1) % RING], color);
        return;
    }
    // Eyes, on the side the snake is facing
    int dx = step_x[heading], dy = step_y[heading];
    int eye_x = x + 3 + 2 * dx, eye_y = y + 3 + 2 * dy;
    if (dx) {
        fill(eye_x, y + 2, 1, 1, BLACK);
        fill(eye_x, y + 5, 1, 1, BLACK);
    } else {
        fill(x + 2, eye_y, 1, 1, BLACK);
        fill(x + 5, eye_y, 1, 1, BLACK);
    }
}

static void draw_board(void)
{
    struct cell c;
    fill(0, 0, SCREEN_WIDTH, TOP, BAR);
    draw_text(6, 5, "SCORE", 1, GREY);
    draw_text(108, 5, "BEST", 1, GREY);
    draw_scores();
    for (c.y = 0; c.y < ROWS; c.y++)
        for (c.x = 0; c.x < COLUMNS; c.x++)
            draw_grass(c);
}

static void draw_panel(const char *title, uint32_t color, const char *message)
{
    fill(22, 42, 116, 46, WHITE);
    fill(23, 43, 114, 44, BLACK);
    draw_centered(51, title, 2, color);
    draw_centered(73, message, 1, WHITE);
}

// ---- Time, keys and chance -------------------------------------------------------
static void wait_for_next_frame(void)
{
    uint32_t now = FRAME;
    while (FRAME == now) { }
}

// Keys that went down since the last call
static uint32_t new_keys(void)
{
    uint32_t keys = KEYS;
    uint32_t pressed = keys & ~old_keys;
    old_keys = keys;
    return pressed;
}

static void wait_for_space(void)
{
    do wait_for_next_frame(); while (!(new_keys() & KEY_SPACE));
}

// Xorshift: a random-looking sequence made only from shifts and XORs, which
// suits a processor with no multiply instruction
static uint32_t next_random(void)
{
    random_state ^= random_state << 13;
    random_state ^= random_state >> 17;
    random_state ^= random_state << 5;
    return random_state;
}

// ---- Rules -----------------------------------------------------------------------
static void place_apple(void)
{
    uint32_t r;
    do {                                 // a random square on the board
        r = next_random();
        apple.x = r >> 8 & 31;
        apple.y = r >> 16 & 15;
    } while (apple.x >= COLUMNS || apple.y >= ROWS);

    // If the snake is there, move along to the next free square. Guessing
    // again would be very slow once the board is nearly full.
    while (occupied[apple.y][apple.x]) {
        if (++apple.x == COLUMNS) {
            apple.x = 0;
            if (++apple.y == ROWS) apple.y = 0;
        }
    }
    draw_apple();
}

static void add_head(struct cell c)
{
    head = (head + 1) % RING;
    snake[head] = c;
    occupied[c.y][c.x] = 1;
}

static void start_game(void)
{
    for (int y = 0; y < ROWS; y++)
        for (int x = 0; x < COLUMNS; x++)
            occupied[y][x] = 0;
    score = 0;
    turn_count = 0;
    heading = RIGHT;
    tail = 0;
    head = RING - 1;                     // the first add_head moves to 0
    draw_board();
    for (int x = 4; x <= 6; x++)
        add_head((struct cell){x, 6});
    for (unsigned i = tail; i <= head; i++)
        draw_segment(i, BODY);
    place_apple();
}

static void queue_turns(uint32_t pressed)
{
    static const uint8_t key[4] = {KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT};
    for (enum direction d = UP; d <= RIGHT; d++) {
        if (!(pressed & key[d]) || turn_count == 2) continue;
        enum direction last = turn_count ? turns[turn_count - 1] : heading;
        // UP and DOWN differ only in the lowest bit, and so do LEFT and RIGHT,
        // so this skips "same way" and "straight back"
        if ((d ^ last) <= 1) continue;
        turns[turn_count++] = d;
    }
}

enum outcome { MOVED, CRASHED, WON };

static enum outcome move_snake(void)
{
    if (turn_count) {
        heading = turns[0];
        turns[0] = turns[1];
        turn_count--;
    }
    struct cell next = snake[head];
    next.x += step_x[heading];
    next.y += step_y[heading];
    if (next.x < 0 || next.x >= COLUMNS || next.y < 0 || next.y >= ROWS)
        return CRASHED;

    int ate = next.x == apple.x && next.y == apple.y;
    if (!ate) {                          // the tail moves first, freeing its square
        struct cell end = snake[tail];
        occupied[end.y][end.x] = 0;
        if (occupied[next.y][next.x]) {
            occupied[end.y][end.x] = 1;
            return CRASHED;
        }
        tail = (tail + 1) % RING;
        draw_grass(end);
        draw_segment(tail, BODY);
    }
    add_head(next);
    draw_segment((head - 1) % RING, BODY);
    draw_segment(head, BODY);

    if (ate) {
        score++;
        if (score > best) best = score;
        draw_scores();
        if (score == CELLS - 3) return WON;   // the snake started with 3 squares
        place_apple();
    }
    return MOVED;
}

static enum outcome play(void)
{
    int until_step = SLOWEST, until_speedup = APPLES_PER_SPEEDUP;
    int speed = SLOWEST, last_score = 0;

    for (;;) {
        wait_for_next_frame();
        uint32_t pressed = new_keys();
        if (pressed & KEY_SPACE) {       // pause: a small label in the score bar
            draw_centered(5, "PAUSED", 1, GOLD);
            wait_for_space();
            fill(62, 5, 36, 7, BAR);
            continue;
        }
        queue_turns(pressed);
        if (--until_step > 0) continue;
        until_step = speed;

        enum outcome result = move_snake();
        if (result != MOVED) return result;
        if (score != last_score) {
            last_score = score;
            if (--until_speedup == 0) {
                until_speedup = APPLES_PER_SPEEDUP;
                if (speed > FASTEST) speed--;
            }
        }
    }
}

int main(void)
{
    draw_board();
    draw_panel("SNAKE", LEAF, "PRESS SPACE");
    wait_for_space();
    // How long the player waited is different every time, so use it as the seed
    random_state = CYCLES | 1;

    for (;;) {
        start_game();
        if (play() == WON) {
            draw_panel("YOU WIN", GOLD, "PRESS SPACE");
        } else {
            for (unsigned i = tail; i != head; i = (i + 1) % RING)
                draw_segment(i, DEAD);
            draw_segment(head, DEAD);
            draw_panel("GAME OVER", APPLE, "PRESS SPACE");
        }
        for (int i = 0; i < 20; i++)     // ignore keys still being pressed
            wait_for_next_frame();
        new_keys();
        wait_for_space();
    }
}
