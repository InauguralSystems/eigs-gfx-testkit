#!/usr/bin/env bash
# tools/frames.py against pictures small enough to check by hand.
# usage: test_frames.sh [kit directory]
set -uo pipefail
cd "$(dirname "$0")/.."
KIT=$(cd "${1:-.}" && pwd)
python3 - "$KIT/tools" <<'PY'
import contextlib
import io
import os
import struct
import sys
import tempfile
import zlib

sys.path.insert(0, sys.argv[1])
sys.dont_write_bytecode = True
import frames

bad = 0


def check(label, got, want):
    global bad
    if got == want:
        print("ok  ", label)
    else:
        print(f"FAIL {label}: got {got!r}, want {want!r}")
        bad = 1


def run(*args):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = frames.main(["frames.py", *args])
    return code, (out.getvalue() + err.getvalue()).strip()


os.chdir(tempfile.mkdtemp())
W, H = 7, 5
picture = bytes((x * 31 + y * 57 + c * 90 + x * y * 7) % 256 for y in range(H) for x in range(W) for c in range(3))
with open("a.ppm", "wb") as f:
    f.write(b"P6\n# made by hand\n7 5\n255\n" + picture)
check("a PPM reads back", frames.read("a.ppm"), (W, H, picture))
check("png converts", run("png", "a.ppm", "a.png"), (0, ""))
check("a PNG reads back", frames.read("a.png"), (W, H, picture))
check("a picture equals itself across formats", run("diff", "a.ppm", "a.png"), (0, "identical"))


def filtered(kind, channels):
    """The picture as a PNG whose rows all use one filter."""
    rows, raw, stride = [], b"", W * channels
    for y in range(H):
        row = b"".join(picture[(y * W + x) * 3:(y * W + x) * 3 + 3] + b"\xff" * (channels - 3) for x in range(W))
        rows.append(row)
        above = rows[y - 1] if y else bytes(stride)
        line = bytearray()
        for i, v in enumerate(row):
            a = row[i - channels] if i >= channels else 0
            b = above[i]
            c = above[i - channels] if i >= channels else 0
            p = a + b - c
            paeth = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
            line.append((v - [0, a, b, (a + b) // 2, paeth][kind]) % 256)
        raw += bytes([kind]) + bytes(line)
    chunk = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, {3: 2, 4: 6}[channels], 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


for kind in range(5):
    for channels in (3, 4):
        with open("f.png", "wb") as f:
            f.write(filtered(kind, channels))
        check(f"PNG filter {kind}, {channels} channels", frames.read("f.png"), (W, H, picture))

blue = bytearray(picture)
blue[(2 * W + 3) * 3 + 2] ^= 5
frames.write_png("blue.png", W, H, bytes(blue))
code, said = run("diff", "a.png", "blue.png", "d.png")
check("one blue pixel is found", (code, said.split(" (")[0], said.endswith("inside x 3..3, y 2..2")), (1, "1 of 35 pixels differ", True))
check("and marked", frames.read("d.png")[2][(2 * W + 3) * 3] > 80, True)
frames.write_png("small.png", 2, 2, bytes(12))
check("different sizes cannot be compared", run("diff", "a.png", "small.png"), (2, "frames.py: sizes differ: 7x5 and 2x2"))

square = bytes(v for y in range(4) for x in range(4) for v in ((x // 2) * 100, (y % 2) * 40, 8))
check("shrinking averages", frames.shrink(4, 4, square, 2), (2, 2, bytes([0, 20, 8, 100, 20, 8] * 2)))

names = []
for i in range(5):
    names.append(f"shot{i}.png")
    frames.write_png(names[-1], 40, 30, bytes([40 * i, 90, 10]) * 1200)
check("a sheet of five", run("sheet", "sheet.png", *names), (0, "sheet.png: 5 frame(s), 3 across, 1/1 size"))
w, h, rgb = frames.read("sheet.png")
at = lambda x, y: tuple(rgb[(y * w + x) * 3:(y * w + x) * 3 + 3])
check("each frame is in its place", [at(4 + 48 * (i % 3) + 20, 22 + 56 * (i // 3) + 15) for i in range(5)], [(40 * i, 90, 10) for i in range(5)])

with open("cut.ppm", "wb") as f:
    f.write(b"P6\n7 5\n255\n" + picture[:-1])
check("a cut file is refused", run("stats", "cut.ppm"), (2, "frames.py: cut.ppm: 7x5 needs 105 bytes of pixels, found 104"))
check("a missing file is refused", run("stats", "none.ppm"), (2, "frames.py: none.ppm: No such file or directory"))
code, said = run("stats", "shot2.png")
check("stats", (code, said), (0, "shot2.png: 40x30, 1 colours, 0.0% not the commonest colour (80, 90, 10), mean brightness 82.1"))
print("frames: all passed" if not bad else "frames: FAILED")
sys.exit(bad)
PY
