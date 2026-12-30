OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
  . = 0x0;
  .text : { *(.text.init) *(.text*) }
  . = ALIGN(64);
  .data : { *(.data*) *(.rodata*) *(.sdata*) *(.bss*) *(.sbss*) }
}
