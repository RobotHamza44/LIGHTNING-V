// riscv_test.h - connects the official RISC-V tests to this processor.
//
// The official version sets up privileged registers that this processor does
// not have. Here a test simply ends with ecall:
//   a7 = 93, a0 = 0             passed
//   a7 = 93, a0 = 2*test + 1    failed at that test number

#ifndef _ENV_SIMPLE_H
#define _ENV_SIMPLE_H

#define RVTEST_RV32U
#define RVTEST_RV64U
#define TESTNUM gp

#define RVTEST_CODE_BEGIN  .section .text.init; .globl _start; _start: li TESTNUM, 0;
#define RVTEST_CODE_END    unimp;
#define RVTEST_PASS        li TESTNUM, 1; li a7, 93; li a0, 0; ecall;
#define RVTEST_FAIL        1: beqz TESTNUM, 1b; sll TESTNUM, TESTNUM, 1; or TESTNUM, TESTNUM, 1; li a7, 93; mv a0, TESTNUM; ecall;

#define EXTRA_DATA
#define RVTEST_DATA_BEGIN  .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END    .align 4; .global end_signature; end_signature:

#endif
