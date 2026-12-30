"""Run the digit recognizer on the simulated processor and measure it.

    python3 tests/test_digits.py FOLDER_WITH_MNIST
                                 [--accelerated N] [--fast N] [--simple N]

Checks that every score matches the Python version exactly, and reports how
many clock cycles each digit takes. Needs numpy, Verilator and the RISC-V
compiler.
"""
import argparse
import concurrent.futures
import glob
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "programs", "digits"))
import numpy as np
import train

VERILOG = sorted(glob.glob(f"{ROOT}/rtl/*.v") + glob.glob(f"{ROOT}/rtl/*.sv"))
WORKERS = os.cpu_count()


def sh(*command, **more):
    done = subprocess.run(command, capture_output=True, text=True, **more)
    if done.returncode:
        sys.exit(f"Command failed: {' '.join(command)}\n{done.stdout}{done.stderr}")
    return done.stdout


def read_weights():
    """The network as saved in weights.h, so that we test what the processor uses."""
    text = open(f"{ROOT}/programs/digits/weights.h").read()

    def numbers(name):
        body = text.split(f"_t {name}[")[1].split("=", 1)[1].split(";")[0]
        return np.array([int(n) for n in body.replace("{", " ").replace("}", " ").split(",")])

    shift = int(text.split("HIDDEN_SHIFT")[1].split()[0])
    # Leave out the extra rows and zeros that are there for the accelerator
    return (numbers("weights_1").reshape(-1, train.HIDDEN)[:196], numbers("bias_1"),
            numbers("weights_2").reshape(-1, 12)[:train.HIDDEN, :10], numbers("bias_2"), shift)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mnist")
    parser.add_argument("--accelerated", type=int, default=10000,
                        help="digits for the AI accelerator")
    parser.add_argument("--fast", type=int, default=10000, help="digits for the fast version")
    parser.add_argument("--simple", type=int, default=400, help="digits for the simple version")
    args = parser.parse_args()

    images, labels = train.load(args.mnist, "t10k")
    pixels = train.shrink(images)
    scores = train.classify(read_weights(), pixels)

    with tempfile.TemporaryDirectory() as tmp:
        with open(f"{tmp}/cases.bin", "wb") as out:
            for p, s, label in zip(pixels, scores, labels):
                out.write(p.astype(np.uint8).tobytes())
                out.write(np.append(s, label).astype("<i4").tobytes())

        source = f"{ROOT}/programs/digits/digits_bench.c"
        sh("sh", f"{ROOT}/programs/build.sh", source, env={**os.environ, "KEEP_ELF": f"{tmp}/bench.elf"})
        symbols = {}
        for line in sh("riscv64-unknown-elf-nm", "-S", f"{tmp}/bench.elf").splitlines():
            parts = line.split()
            if len(parts) == 4:
                symbols[parts[3]] = (int(parts[0], 16), int(parts[1], 16))

        sh("verilator", "--cc", "--exe", "--build", "-j", "4", "-O3",
           "-CFLAGS", f"-O2 -I{ROOT}/sim", "-Wno-fatal", "-Wno-WIDTH", "-Wno-PINCONNECTEMPTY",
           "--top-module", "riscv_soc", "--Mdir", f"{tmp}/sim", "-o", "digits_test",
           f"{ROOT}/sim/visible.vlt", *VERILOG, f"{ROOT}/sim/digits_test.cpp")

        failed = False
        average = {}
        for method, label, count, function in (
                (0, "Simple version", args.simple, "__mulsi3"),
                (1, "Fast version", args.fast, "add_row"),
                (2, "AI accelerator", args.accelerated, None)):
            if not count:
                continue
            edges = np.linspace(0, count, WORKERS + 1).astype(int)
            job, _ = symbols["job"]
            math, size = symbols[function] if function else (0, 0)
            commands = [[f"{tmp}/sim/digits_test", f"{ROOT}/programs/digits/digits_bench.hex",
                         f"{tmp}/cases.bin", str(method), str(a), str(b - a), str(job), str(math), str(size)]
                        for a, b in zip(edges, edges[1:]) if b > a]
            with concurrent.futures.ThreadPoolExecutor() as pool:
                parts = [list(map(int, out.split())) for out in pool.map(lambda c: sh(*c), commands)]
            done, correct, different, total, math_cycles, *_ = map(sum, zip(*parts))
            least, most = min(p[5] for p in parts), max(p[6] for p in parts)
            average[method] = total / done
            failed |= different > 0
            print(f"{label}: {done} digits, {correct / done:.2%} correct, "
                  f"{different} scores differ from the Python version")
            print(f"  clock cycles per digit: {total / done:,.0f} on average, {least:,} to {most:,}")
            if function:
                print(f"  {math_cycles / total:.0%} of the time is spent multiplying and adding ({function})")
            else:
                print(f"  the accelerator is busy for {math_cycles / done:,.0f} of those cycles")
                print(f"  loading its weights, once at the start: {parts[0][7]:,} cycles")
        if 1 in average and 2 in average:
            print(f"The accelerator is {average[1] / average[2]:.0f} times faster than the fast version")
    print("DIGIT TEST FAILED" if failed else "DIGIT TEST PASSED")
    return failed


if __name__ == "__main__":
    sys.exit(main())
