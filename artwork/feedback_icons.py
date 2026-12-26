"""Build four tintable 32px banner glyphs in a top-down BGRA TGA."""
from math import hypot
from pathlib import Path
from struct import pack


def stroke(x, y, points):
    distance = 32
    for (a, b), (c, d) in zip(points, points[1:]):
        dx, dy = c - a, d - b
        t = ((x - a) * dx + (y - b) * dy) / (dx * dx + dy * dy)
        t = max(0, min(1, t))
        distance = min(distance, hypot(x - a - t * dx, y - b - t * dy))
    return distance


def distance(cell, x, y):
    if cell == 0:
        return min(abs(hypot(x, y) - 13), stroke(x, y, [(-6, 0), (-2, 4), (6, -5)]))
    if cell == 1:
        return min(stroke(x, y, [(0, -13), (14, 11), (-14, 11), (0, -13)]),
                   stroke(x, y, [(0, -4), (0, 2)]), hypot(x, y - 6.5))
    if cell == 2:
        return min(stroke(abs(x), abs(y), [(0, 13), (5, 13), (13, 5), (13, 0)]),
                   stroke(abs(x), abs(y), [(0, 0), (5, 5)]))
    return stroke(abs(x), abs(y), [(0, 14), (3, 3), (12, 0)])


if __name__ == "__main__":
    data = bytearray(pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 128, 32, 32, 40))
    for row in range(32):
        for col in range(128):
            d = distance(col // 32, col % 32 - 15.5, row - 15.5)
            data.extend((255, 255, 255, round(255 * min(1, max(0, 1.7 - d)))))
    (Path(__file__).resolve().parents[1] / "src/Media" / "FeedbackIcons.tga").write_bytes(data)
