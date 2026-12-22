#!/usr/bin/env bash
# Pictures written by gfx_png.eigs, read back by a decoder that shares no code
# with it: every chunk's checksum and every pixel must be right. The temporary
# folder gets pictures only, no program, so it needs no eigs.json (EigenScript
# #1106).
set -uo pipefail
cd "$(dirname "$0")/.."
KIT=${1:-$PWD}
EIGENSCRIPT=$(command -v "${EIGENSCRIPT:-eigenscript}") || { echo "FAIL no EigenScript binary; set EIGENSCRIPT"; exit 2; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
(cd "$KIT/tests" && "$EIGENSCRIPT" test_gfx_png.eigs "$T" 30) || { echo "FAIL the writer stopped"; exit 1; }
python3 - "$T" <<'PY' && echo "gfx_png: all passed"
import glob, os, struct, sys, zlib

def decode(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG"
    at, body, head = 8, b"", None
    while at < len(data):
        n, = struct.unpack(">I", data[at:at + 4])
        kind, part = data[at + 4:at + 8], data[at + 8:at + 8 + n]
        crc, = struct.unpack(">I", data[at + 8 + n:at + 12 + n])
        assert zlib.crc32(kind + part) == crc, f"checksum of {kind}"
        if kind == b"IHDR":
            head = struct.unpack(">IIBBBBB", part)
        elif kind == b"IDAT":
            body += part
        at += 12 + n
    w, h, depth, colour, *rest = head
    assert (depth, colour, rest) == (8, 6, [0, 0, 0]), f"header {head}"
    raw, stride, out = zlib.decompress(body), w * 4, bytearray()
    assert len(raw) == h * (stride + 1), "row count"
    before = bytes(stride)
    for y in range(h):
        rule, row = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for x in range(stride):
            a = row[x - 4] if x >= 4 else 0
            b = before[x]
            c = before[x - 4] if x >= 4 else 0
            p = a + b - c
            paeth = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
            row[x] = (row[x] + (0, a, b, (a + b) // 2, paeth)[rule]) & 255
        out += row
        before = row
    return w, h, bytes(out), len(data)

bad = seen = size = plain = 0
for path in sorted(glob.glob(os.path.join(sys.argv[1], "*.png"))):
    want = open(path[:-4] + ".raw", "rb").read()
    name = os.path.basename(path)
    w, h = map(int, name.split(".")[1].split("x"))
    seen += 1
    try:
        gw, gh, got, n = decode(path)
        assert (gw, gh) == (w, h), f"size {gw}x{gh}"
        assert got == want, "pixels differ"
        size += n
        plain += len(want)
    except Exception as e:
        bad += 1
        print(f"FAIL {name}: {e}")
print(f"{seen} pictures, {plain} bytes of pixels in {size}")
if seen != 40:
    print(f"FAIL expected 40 pictures, found {seen}")
    bad += 1
# the point of compressing: a flat picture is tiny, a soft ball well under a third
for name, top in (("flat.300x60", 700), ("ball.80x80", 80 * 80 * 4 // 3)):
    n = os.path.getsize(os.path.join(sys.argv[1], name + ".png"))
    if n > top:
        print(f"FAIL {name} takes {n} bytes, more than {top}")
        bad += 1
sys.exit(bad > 0)
PY
