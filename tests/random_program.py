"""Make random but legal programs to try unusual instruction combinations.

Three registers are kept for the generator, so random instructions never
overwrite them: x29 counts loops, x30 points at the data area and x31 holds
jump addresses. Every backward branch is a counted loop, so programs finish.
"""
import random

DATA = 0x2000                             # start of the data area
TRICKY = [0, 1, 2, 31, 32, -1, -2, 0x7FF, -0x800]


def r_type(f7, rs2, rs1, f3, rd):
    return f7 << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | rd << 7 | 0x33


def i_type(imm, rs1, f3, rd, op):
    return (imm & 0xFFF) << 20 | rs1 << 15 | f3 << 12 | rd << 7 | op


def s_type(imm, rs2, rs1, f3):
    return (imm >> 5 & 0x7F) << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | (imm & 31) << 7 | 0x23


def b_type(imm, rs2, rs1, f3):
    return ((imm >> 12 & 1) << 31 | (imm >> 5 & 0x3F) << 25 | rs2 << 20 | rs1 << 15
            | f3 << 12 | (imm >> 1 & 0xF) << 8 | (imm >> 11 & 1) << 7 | 0x63)


def j_type(imm, rd):
    return ((imm >> 20 & 1) << 31 | (imm >> 1 & 0x3FF) << 21 | (imm >> 11 & 1) << 20
            | (imm >> 12 & 0xFF) << 12 | rd << 7 | 0x6F)


def make(seed, length=400):
    rng = random.Random(seed)
    any_reg = lambda: rng.randrange(32)
    dest = lambda: rng.randrange(29)
    constant = lambda: rng.choice(TRICKY) if rng.random() < 0.3 else rng.randrange(-2048, 2048)

    words = []
    for reg in range(1, 29):              # random starting values
        words.append(rng.getrandbits(20) << 12 | reg << 7 | 0x37)
        words.append(i_type(constant(), reg, 0, reg, 0x13))
    words.append(i_type(0, 0, 0, 29, 0x13))
    words.append(DATA + 0x800 >> 12 << 12 | 30 << 7 | 0x37)

    jumps = []                            # (position, hop, builder), filled in at the end
    no_entry = set()                      # places a jump must not land
    loop_start = loop_end = 0

    end = len(words) + length
    while len(words) < end:
        here = len(words)
        if loop_start and here >= loop_end:            # close the loop
            words.append(i_type(-1, 29, 0, 29, 0x13))
            no_entry.add(len(words))                  # never skip the countdown
            back = 4 * (loop_start - len(words))
            words.append(b_type(back, 29, 0, 4))       # repeat while 0 < x29
            loop_start = 0
            continue
        if not loop_start and rng.random() < 0.05:     # open a loop
            words.append(i_type(rng.randrange(2, 6), 0, 0, 29, 0x13))
            loop_start = len(words)
            loop_end = loop_start + rng.randrange(3, 12)
            continue
        hop = rng.randrange(1, 9)
        kind = rng.random()
        if kind < 0.30:
            f3 = rng.randrange(8)
            f7 = 0x20 if f3 in (0, 5) and rng.random() < 0.5 else 0
            words.append(r_type(f7, any_reg(), any_reg(), f3, dest()))
        elif kind < 0.52:
            f3 = rng.randrange(8)
            imm = constant()
            if f3 == 1:
                imm &= 31
            elif f3 == 5:
                imm = imm & 31 | rng.choice([0, 0x400])
            words.append(i_type(imm, any_reg(), f3, dest(), 0x13))
        elif kind < 0.65:
            f3 = rng.choice([0, 1, 2, 4, 5])
            size = 1 << (f3 & 3)
            words.append(i_type(rng.randrange(-32, 32) // size * size, 30, f3, dest(), 0x03))
        elif kind < 0.77:
            f3 = rng.randrange(3)
            size = 1 << f3
            words.append(s_type(rng.randrange(-32, 32) // size * size, any_reg(), 30, f3))
        elif kind < 0.89:
            r1, r2, f3 = any_reg(), any_reg(), rng.choice([0, 1, 4, 5, 6, 7])
            if rng.random() < 0.2:
                r2 = r1                                # equal values
            jumps.append((here, hop, lambda d, r1=r1, r2=r2, f3=f3: b_type(d, r2, r1, f3)))
            words.append(0)
        elif kind < 0.92:
            jumps.append((here, hop, lambda d, rd=dest(): j_type(d, rd)))
            words.append(0)
        elif kind < 0.94:                 # auipc then jalr
            words.append(31 << 7 | 0x17)
            no_entry.add(here + 1)                     # x31 must be set first
            jumps.append((here, hop + 1, lambda d, rd=dest(): i_type(d, 31, 0, rd, 0x67)))
            words.append(0)
        elif kind < 0.96:
            words.append(rng.getrandbits(20) << 12 | dest() << 7 | 0x17)
        elif kind < 0.99:
            words.append(rng.getrandbits(20) << 12 | dest() << 7 | 0x37)
        else:
            words.append(0x0FF0000F)      # fence
    # Room for the last jumps to land, then a stop. Some programs stop on
    # purpose with a misaligned load or an invalid instruction.
    words += [0x00000013] * 12
    for position, hop, build in jumps:
        while position + hop in no_entry:
            hop += 1
        # For jalr the distance counts from its auipc, one word earlier
        slot = position + 1 if position + 1 in no_entry else position
        words[slot] = build(4 * hop)
    words.append(rng.choice([0x00100073, 0x00000073, i_type(2, 30, 2, 5, 0x03),
                             s_type(1, 5, 30, 1), 0xFFFFFFFF, 0x022081B3]))
    return words
