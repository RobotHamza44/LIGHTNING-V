# start.S - runs before main(): C needs a stack and zeroed variables first

    .section .text.start
    .globl _start
_start:
    la   sp, __stack_top        # the stack grows down from the end of memory
    la   t0, __bss_start        # set variables without a starting value to 0
    la   t1, __bss_end
1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:  call main                   # main's return value ends up in a0
    ebreak                      # stop the processor
