// c_test.c - a small C program that checks its own answers.
// It uses the things Snake needs: loops, functions, arrays, structures,
// signed bytes, recursion, and multiplying and dividing in software.
// main returns 0 if everything is right, otherwise the number of the failure.
#include <stdint.h>

static int numbers[10] = {42, -7, 19, 0, 88, -100, 3, 3, 56, 1};
static int zeroed[4];                    // must start as 0
static const char text[] = "RISC-V";
struct point { int8_t x, y; uint16_t tag; };

static int fibonacci(int n) { return n < 2 ? n : fibonacci(n - 1) + fibonacci(n - 2); }

static void sort(int *a, int n)
{
    for (int i = 1; i < n; i++)
        for (int j = i; j > 0 && a[j - 1] > a[j]; j--) {
            int t = a[j];
            a[j] = a[j - 1];
            a[j - 1] = t;
        }
}

int main(void)
{
    volatile int a = 123, b = -45;       // volatile: work it out when running
    if (a + b != 78) return 1;
    if (a * b != -5535) return 2;
    if (a / 10 != 12 || a % 10 != 3) return 3;
    if (b / 7 != -6) return 4;
    if (fibonacci(12) != 144) return 5;

    sort(numbers, 10);
    for (int i = 1; i < 10; i++)
        if (numbers[i - 1] > numbers[i]) return 6;
    if (numbers[0] != -100 || numbers[9] != 88) return 7;

    for (int i = 0; i < 4; i++)
        if (zeroed[i] != 0) return 8;

    volatile struct point p = {-3, 100, 60000};
    p.x += -120;                         // -123 still fits in a signed byte
    if (p.x != -123 || p.y != 100 || p.tag != 60000) return 9;

    int length = 0;
    while (text[length]) length++;
    if (length != 6) return 10;
    return 0;
}
