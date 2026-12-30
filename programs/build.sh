#!/bin/sh
# Compile a C program for the processor.
#   sh programs/build.sh programs/snake/snake.c     makes programs/snake/snake.hex
# Set KEEP_ELF=file to also keep the full program, with its function names.
set -e
here=$(cd "$(dirname "$0")" && pwd)
source=$1
out=${source%.c}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -O2 -Wall -Wextra \
    -ffreestanding -nostdlib -msmall-data-limit=0 -Wl,--no-warn-rwx-segments -I"$here/common" \
    -T"$here/common/link.ld" "$here/common/start.S" "$source" -lgcc -o "$tmp/program.elf"
riscv64-unknown-elf-size "$tmp/program.elf"
riscv64-unknown-elf-objcopy -O binary "$tmp/program.elf" "$tmp/program.bin"
python3 "$here/../tests/bin2hex.py" "$tmp/program.bin" "$out.hex"
if [ -n "$KEEP_ELF" ]; then cp "$tmp/program.elf" "$KEEP_ELF"; fi
