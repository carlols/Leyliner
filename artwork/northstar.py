"""Rebuild the four Northstar atlas cells with subpixel coverage."""
from math import hypot
from pathlib import Path
from struct import pack

INK = (9, 21, 33)
GOLD = (255, 207, 128)
MINT = (98, 232, 213)
COLORS = ((194, 224, 250), GOLD, MINT, MINT)


def pixel(cell, x, y):
    r = hypot(x, y)
    if cell == 3:
        return INK if r < 24 else MINT if r < 28 else INK if r < 30 else None
    if cell == 1 and abs(x+18) + abs(y+18)*.78 < 10:
        return GOLD if abs(x+18) + abs(y+18)*.78 < 7 else INK
    if cell == 2 and hypot(x+17, y-17) < 8:
        return MINT if hypot(x+17, y-17) < 6 else INK
    if cell == 2 and 25 < r < 28:
        return MINT
    u, v = sorted((abs(x), abs(y)))
    if v + 3.2*u < 31:
        if v + 3.2*u > 27 or v + 3.2*u < 12:
            return INK
        return COLORS[cell]
    if r < 18 or 21 < r < 23:
        return INK
    return COLORS[cell] if r <= 21 else None


def render():
    data = bytearray(pack("<BBB9xHHBB", 0, 0, 2, 256, 64, 32, 40))
    for y in range(64):
        for x in range(256):
            samples = [pixel(x//64, x%64-32+(i+.5)/4, y-32+(j+.5)/4)
                       for i in range(4) for j in range(4)]
            colors = [c for c in samples if c]
            data.extend(round(sum(c[k] for c in colors)/max(1, len(colors))) for k in (2,1,0))
            data.append(round(len(colors)*255/16))
    return data


if __name__ == "__main__":
    (Path(__file__).resolve().parents[1]/"src/Media"/"Northstar.tga").write_bytes(render())
