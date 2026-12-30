#!/bin/sh
# Turn the Verilog and a program into one web page.
#   sh sim/build_web.sh snake      makes snake.html
#   sh sim/build_web.sh digits     makes digits.html
# Needs Verilator and Emscripten.
set -e
name=$1
case $name in
    snake)  title="Snake on a RISC-V processor"
            help="Arrow keys or WASD to turn. Space to start and pause." ;;
    digits) title="Digit recognition on a RISC-V processor with an AI accelerator"
            help="Draw a digit from 0 to 9 in the black square. Press space or the right side to clear. The two numbers are the clock cycles it took to work out the answer: grey for the processor alone, green with the AI accelerator." ;;
    *)      echo "Usage: sh sim/build_web.sh snake|digits"; exit 1 ;;
esac
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

verilator --cc -O3 -Wno-fatal -Wno-WIDTH -Wno-PINCONNECTEMPTY --top-module riscv_soc \
    --Mdir "$tmp/soc" "$root/sim/visible.vlt" "$root"/rtl/*.v "$root"/rtl/*.sv

{ echo "static const uint32_t program[] = {"
  sed 's/.*/0x&,/' "$root/programs/$name/$name.hex"
  echo "};"; } > "$tmp/program.h"

include=$(verilator --getenv VERILATOR_ROOT)/include
em++ -O3 -std=c++17 -DVL_IGNORE_UNKNOWN_ARCH -include stdint.h -I"$tmp" -I"$tmp/soc" -I"$root/sim" -I"$include" -I"$include/vltstd" \
    "$root/sim/web.cpp" "$tmp"/soc/*.cpp "$include/verilated.cpp" "$include/verilated_threads.cpp" \
    -sSINGLE_FILE=1 -sENVIRONMENT=web -sALLOW_MEMORY_GROWTH=1 \
    -sEXPORTED_RUNTIME_METHODS=HEAPU8 -o "$tmp/simulator.js"

python3 - "$root/sim/page.html" "$tmp/simulator.js" "$root/$name.html" "$name" "$title" "$help" <<'PY'
import sys
page, simulator, out, name, title, help_text = sys.argv[1:]
code = open(simulator, encoding="utf-8").read().replace("</script", "<\\/script")
html = open(page, encoding="utf-8").read()
for key, value in (("PROGRAM", name), ("TITLE", title), ("HELP", help_text)):
    html = html.replace("{{" + key + "}}", value)
html = html.replace("/*SIMULATOR*/", code)
open(out, "w", encoding="utf-8").write(html)
PY
echo "Made $name.html"
