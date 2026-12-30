"""Turn a raw program file into hex, one 32-bit word per line."""
import sys

data = open(sys.argv[1], "rb").read()
data += bytes(-len(data) % 4)
with open(sys.argv[2], "w") as out:
    for i in range(0, len(data), 4):
        out.write(f"{int.from_bytes(data[i:i + 4], 'little'):08x}\n")
