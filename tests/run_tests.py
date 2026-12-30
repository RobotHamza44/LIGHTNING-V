"""Run every test for the processor.

    python3 tests/run_tests.py [--random N] [--riscv-tests FOLDER] [--programs]

Needs Icarus Verilog. The official tests also need the RISC-V compiler
(riscv64-unknown-elf-gcc) and a copy of
https://github.com/riscv-software-src/riscv-tests
--programs needs Verilator and a C++ compiler. The digit accuracy test is
separate: tests/test_digits.py
"""
import argparse
import collections
import concurrent.futures
import glob
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import model
import random_program

VERILOG = sorted(glob.glob(f"{ROOT}/rtl/*.v") + glob.glob(f"{ROOT}/rtl/*.sv"))

# Not run: fence_i needs a separate extension, and ma_data needs misaligned
# loads and stores, which this processor treats as a fault.
SKIPPED = {"fence_i", "ma_data"}

NAMES = {0x37: "lui", 0x17: "auipc", 0x6F: "jal", 0x67: "jalr", 0x0F: "fence"}
BY_F3 = {
    0x03: ["lb", "lh", "lw", "", "lbu", "lhu"], 0x23: ["sb", "sh", "sw"],
    0x63: ["beq", "bne", "", "", "blt", "bge", "bltu", "bgeu"],
    0x13: ["addi", "slli", "slti", "sltiu", "xori", "srli", "ori", "andi"],
    0x33: ["add", "sll", "slt", "sltu", "xor", "srl", "or", "and"],
}


def name(ins):
    op, f3 = ins & 0x7F, ins >> 12 & 7
    if op in NAMES:
        return NAMES[op]
    text = BY_F3[op][f3]
    if ins >> 30 & 1 and (op == 0x33 or f3 == 5 and op == 0x13):
        text = {"add": "sub", "srl": "sra", "srli": "srai"}[text]
    return text


def sh(*command):
    done = subprocess.run(command, capture_output=True, text=True)
    if done.returncode:
        sys.exit(f"Command failed: {' '.join(command)}\n{done.stdout}{done.stderr}")
    return done.stdout


def compile_verilog(tmp, top):
    out = os.path.join(tmp, top)
    sh("iverilog", "-g2012", "-s", top, "-o", out, *VERILOG,
       f"{ROOT}/tb/{top}.v")
    return out


def compare(simulator, hex_file, limit):
    """Run a program on the Verilog and the model. Return (error, trace, summary)."""
    trace_file = hex_file + ".trace"
    output = sh("vvp", "-n", simulator, f"+hex={hex_file}", f"+trace={trace_file}",
                f"+max={limit}", "+quiet")
    actual = open(trace_file).read().splitlines()
    wanted = model.run(model.read_hex(hex_file), limit)
    if wanted[-1].endswith("limit"):      # still running: compare the PC only
        wanted[-1] = " ".join(wanted[-1].split()[:2])
        actual[-1] = " ".join(actual[-1].split()[:2])
    summary = next(l for l in output.splitlines() if l.startswith("stopped="))
    for number, (got, want) in enumerate(zip(actual, wanted), 1):
        if got != want:
            return f"line {number}: Verilog '{got}', model '{want}'", wanted, summary
    if len(actual) != len(wanted):
        return f"lengths differ: {len(actual)} and {len(wanted)}", wanted, summary
    return None, wanted, summary


def run_simulator(tmp, test, top, options, arguments):
    """Build a C++ simulator with Verilator and run it. Return (passed, output)."""
    build = os.path.join(tmp, test + "_build")
    sh("verilator", "--cc", "--exe", "--build", "-j", "2", "-O3",
       "-CFLAGS", f"-O2 -I{ROOT}/sim", "-Wno-fatal", "-Wno-WIDTH", "-Wno-PINCONNECTEMPTY",
       "--top-module", top, *options, "--Mdir", build, "-o", test, f"{ROOT}/sim/visible.vlt",
       *VERILOG, *([f"{ROOT}/quartus/de1_soc.v"] if top == "de1_soc" else []),
       f"{ROOT}/sim/{test}.cpp")
    # The board design finds its program from the quartus folder
    done = subprocess.run([f"{build}/{test}", *arguments], cwd=f"{ROOT}/quartus",
                          capture_output=True, text=True)
    return done.returncode == 0, done.stdout


def random_run(simulator, tmp, seed):
    """Test one random program. Return (error, instruction counts, how it ended)."""
    hex_file = os.path.join(tmp, f"random{seed}.hex")
    with open(hex_file, "w") as out:
        out.writelines(f"{word:08x}\n" for word in random_program.make(seed))
    error, trace, _ = compare(simulator, hex_file, 20000)
    used = collections.Counter(name(int(line.split()[1], 16)) for line in trace[:-1])
    return error, used, " ".join(trace[-1].split()[2:]) or "still running at the limit"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--random", type=int, default=500, help="number of random programs")
    parser.add_argument("--riscv-tests", help="folder with the official tests")
    parser.add_argument("--programs", action="store_true",
                        help="also play Snake, draw digits and check the board's VGA picture")
    args = parser.parse_args()
    failures = 0

    with tempfile.TemporaryDirectory() as tmp:
        for bench in ("alu_tb", "blocks_tb", "accelerator_tb"):
            passed = "ALL TESTS PASSED" in sh("vvp", "-n", compile_verilog(tmp, bench))
            failures += not passed
            print(f"{bench}: {'passed' if passed else 'FAILED'}")

        simulator = compile_verilog(tmp, "program_tb")

        first = os.path.join(tmp, "add_5_7.hex")
        shutil.copy(f"{ROOT}/programs/add_5_7.hex", first)
        error, trace, _ = compare(simulator, first, 1000)
        passed = not error and any(line.endswith("x4=0000000c") for line in trace)
        failures += not passed
        print(f"5 + 7 = 12 program: {'passed' if passed else f'FAILED {error}'}")

        c_test = os.path.join(tmp, "c_test.hex")
        shutil.copy(f"{ROOT}/programs/c_test/c_test.hex", c_test)
        error, _, summary = compare(simulator, c_test, 100000)
        passed = not error and "stopped=1 fault=0" in summary and " a0=0 " in summary
        failures += not passed
        print(f"C test program: {'passed' if passed else f'FAILED {error or summary}'}")

        if args.riscv_tests:
            isa = os.path.join(args.riscv_tests, "isa")
            count = bad = 0
            for source in sorted(glob.glob(f"{isa}/rv32ui/*.S")):
                test = os.path.basename(source)[:-2]
                if test in SKIPPED:
                    continue
                elf, raw, hex_file = (os.path.join(tmp, f"t.{e}") for e in ("elf", "bin", "hex"))
                sh("riscv64-unknown-elf-gcc", "-march=rv32i", "-mabi=ilp32", "-static",
                   "-nostdlib", "-nostartfiles", f"-I{HERE}/env", f"-I{isa}/macros/scalar",
                   f"-T{HERE}/env/link.ld", source, "-o", elf)
                sh("riscv64-unknown-elf-objcopy", "-O", "binary", elf, raw)
                sh(sys.executable, f"{HERE}/bin2hex.py", raw, hex_file)
                error, _, summary = compare(simulator, hex_file, 20000)
                count += 1
                if error or "stopped=1 fault=0" not in summary or "a0=0 a7=93" not in summary:
                    bad += 1
                    print(f"  FAILED {test}: {error or summary}")
            failures += bad
            print(f"Official RISC-V tests: {count - bad} of {count} passed")
        else:
            print("Official RISC-V tests: not run (give --riscv-tests FOLDER)")

        seen = collections.Counter()
        endings = collections.Counter()
        bad = 0
        with concurrent.futures.ProcessPoolExecutor() as pool:
            jobs = [pool.submit(random_run, simulator, tmp, seed) for seed in range(args.random)]
        for seed, job in enumerate(jobs):
            error, used, ending = job.result()
            seen.update(used)
            endings[ending] += 1
            if error:
                bad += 1
                if bad <= 5:
                    print(f"  FAILED random program {seed}: {error}")
        failures += bad
        print(f"Random programs: {args.random - bad} of {args.random} matched the model, "
              f"{sum(seen.values())} instructions")
        if seen:
            least, times = seen.most_common()[-1]
            print(f"  {len(seen)} of 38 instruction types used (least used: {least}, {times} times)")
            print(f"  endings: {dict(endings)}")

        if args.programs:
            print("Building the simulators for Snake, the drawing page and the board...", flush=True)
            # (name, top module, short frames so that Snake runs faster, arguments)
            tests = [("snake_test", "riscv_soc", ["-GCYCLES_PER_FRAME=8000"],
                      ["../programs/snake/snake.hex", "8000"]),
                     ("drawing_test", "riscv_soc", [], ["../programs/digits/digits.hex", "50000"]),
                     ("board_test", "de1_soc", [], [])]
            with concurrent.futures.ThreadPoolExecutor() as pool:
                results = list(pool.map(lambda test: run_simulator(tmp, *test), tests))
            for (test, *_), (passed, output) in zip(tests, results):
                failures += not passed
                print(f"{test}:")
                print("".join(f"  {line}\n" for line in output.splitlines()), end="")

    print("ALL TESTS PASSED" if not failures else f"{failures} TESTS FAILED")
    return bool(failures)


if __name__ == "__main__":
    sys.exit(main())
