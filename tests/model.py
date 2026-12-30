"""A separate software model of the processor.

It runs the same program as the Verilog and writes the same kind of trace, one
line per instruction. If the two traces differ, one of them has a bug.

    python3 model.py program.hex trace.txt [max_instructions]
"""
import sys

WORDS = 4096
MASK = 0xFFFFFFFF


def signed(value, bits=32):
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >> (bits - 1) else value


class Stop(Exception):
    def __init__(self, fault):
        self.fault = fault


class Model:
    def __init__(self, words):
        self.code = list(words) + [0] * (WORDS - len(words))
        self.data = bytearray(b"".join(w.to_bytes(4, "little") for w in self.code))
        self.x = [0] * 32
        self.pc = 0

    def step(self):
        """Run one instruction. Return (instruction, trace text) or raise Stop."""
        ins = self.code[(self.pc // 4) % WORDS]
        op, f3, f7 = ins & 0x7F, ins >> 12 & 7, ins >> 25
        rd, rs1, rs2 = ins >> 7 & 31, ins >> 15 & 31, ins >> 20 & 31
        a, b = self.x[rs1], self.x[rs2]
        i_imm = signed(ins >> 20, 12)
        next_pc = (self.pc + 4) & MASK
        write = None                      # value for rd
        text = ""

        if op == 0x33:                    # register math
            if f7 not in (0, 0x20) or (f7 == 0x20 and f3 not in (0, 5)):
                raise Stop(True)
            write = self.math(f3, f7 == 0x20, a, b)
        elif op == 0x13:                  # math with a constant
            if f3 == 1 and f7 != 0 or f3 == 5 and f7 not in (0, 0x20):
                raise Stop(True)
            write = self.math(f3, f3 == 5 and f7 == 0x20, a, i_imm & MASK)
        elif op == 0x03:                  # loads
            if f3 not in (0, 1, 2, 4, 5):
                raise Stop(True)
            size = 1 << (f3 & 3)
            addr = (a + i_imm) & MASK
            if addr % size:
                raise Stop(True)
            at = addr % (4 * WORDS)
            value = int.from_bytes(self.data[at:at + size], "little")
            write = value if f3 & 4 else signed(value, 8 * size) & MASK
        elif op == 0x23:                  # stores
            if f3 > 2:
                raise Stop(True)
            size = 1 << f3
            addr = (a + signed(f7 << 5 | rd, 12)) & MASK
            if addr % size:
                raise Stop(True)
            at = addr % (4 * WORDS)
            value = b & ((1 << 8 * size) - 1)
            self.data[at:at + size] = value.to_bytes(size, "little")
            text = f" m[{addr:08x}]={value << 8 * (addr % 4):08x}"
        elif op == 0x63:                  # branches
            if f3 in (2, 3):
                raise Stop(True)
            answer = {0: a == b, 1: a != b,
                      4: signed(a) < signed(b), 5: signed(a) >= signed(b),
                      6: a < b, 7: a >= b}[f3]
            if answer:
                distance = ((ins >> 31) << 12 | (ins >> 7 & 1) << 11
                            | (ins >> 25 & 0x3F) << 5 | (ins >> 8 & 0xF) << 1)
                next_pc = (self.pc + signed(distance, 13)) & MASK
        elif op == 0x6F:                  # jal
            distance = ((ins >> 31) << 20 | (ins >> 12 & 0xFF) << 12
                        | (ins >> 20 & 1) << 11 | (ins >> 21 & 0x3FF) << 1)
            write, next_pc = next_pc, (self.pc + signed(distance, 21)) & MASK
        elif op == 0x67:                  # jalr
            if f3:
                raise Stop(True)
            write, next_pc = next_pc, (a + i_imm) & MASK & ~1
        elif op == 0x37:                  # lui
            write = ins & 0xFFFFF000
        elif op == 0x17:                  # auipc
            write = (self.pc + (ins & 0xFFFFF000)) & MASK
        elif op == 0x0F:                  # fence: nothing to do
            if f3:
                raise Stop(True)
        elif ins in (0x00000073, 0x00100073):   # ecall, ebreak
            raise Stop(False)
        else:
            raise Stop(True)

        if next_pc % 4:
            raise Stop(True)
        if write is not None and rd:
            self.x[rd] = write
            text = f" x{rd}={write:08x}"
        self.pc = next_pc
        return ins, text

    @staticmethod
    def math(f3, alternate, a, b):
        shift = b & 31
        if f3 == 0:
            return (a - b if alternate else a + b) & MASK
        if f3 == 1:
            return (a << shift) & MASK
        if f3 == 2:
            return int(signed(a) < signed(b))
        if f3 == 3:
            return int(a < b)
        if f3 == 4:
            return a ^ b
        if f3 == 5:
            return (signed(a) >> shift) & MASK if alternate else a >> shift
        return a | b if f3 == 6 else a & b


def read_hex(path):
    lines = (line.split("//")[0].strip() for line in open(path))
    return [int(line, 16) for line in lines if line]


def run(words, limit):
    """Return the trace as a list of lines."""
    model = Model(words)
    lines = []
    halted = fault = 0
    try:
        while len(lines) < limit:
            pc = model.pc
            ins, text = model.step()
            lines.append(f"{pc:08x} {ins:08x}{text}")
    except Stop as stop:
        halted, fault = 1, int(stop.fault)
    if not halted:
        lines.append(f"end {model.pc:08x} limit")
    else:
        lines.append(f"end {model.pc:08x} halted=1 fault={fault}")
    return lines


if __name__ == "__main__":
    limit = int(sys.argv[3]) if len(sys.argv) > 3 else 100000
    open(sys.argv[2], "w").write("\n".join(run(read_hex(sys.argv[1]), limit)) + "\n")
