"""Packs a font the way Sources/Core/PackedFile.swift unpacks it: pack_font.py font.otf type.dat"""
import sys
M = (1 << 64) - 1
def transform(data):
    state, out = 0x744154562D666F6E, bytearray(data)
    for i in range(0, len(out), 8):
        state = (state + 0x9E3779B97F4A7C15) & M
        z = state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
        z ^= z >> 31
        part = out[i:i + 8]
        out[i:i + 8] = bytes(a ^ b for a, b in zip(part, z.to_bytes(8, "little")))
    return bytes(out)
if __name__ == "__main__":
    open(sys.argv[2], "wb").write(transform(open(sys.argv[1], "rb").read()))
