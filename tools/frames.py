#!/usr/bin/env python3
"""Look at frames an EigenScript program drew: convert, tile, compare, measure.

    frames.py png    in.ppm out.png
    frames.py sheet  out.png in1 in2 ...        one labelled picture of them all
    frames.py diff   a b [out.png]              where two frames differ
    frames.py stats  in1 in2 ...                size, colours, coverage

Reads the PPM files the runtime writes (EIGS_GFX_DUMP) and PNG files this
tool or `gfx_image_load`-style encoders write (8-bit RGB or RGBA, not
interlaced). Standard library only, so it runs wherever Python does.

`diff` exits 0 when the frames are identical, 1 when they differ and 2 when
they cannot be compared, so a test can use it as a check.
"""
import os
import struct
import sys
import zlib


class Bad(Exception):
    """A file this tool cannot read, said in one line."""


def read_ppm(data, name):
    fields, at = [], 0
    while len(fields) < 4:
        while at < len(data) and data[at:at + 1].isspace():
            at += 1
        if data[at:at + 1] == b"#":
            at = data.index(b"\n", at)
            continue
        end = at
        while end < len(data) and not data[end:end + 1].isspace():
            end += 1
        if end == at:
            raise Bad(f"{name}: the PPM header is cut short")
        fields.append(data[at:end])
        at = end
    if fields[0] != b"P6" or fields[3] != b"255":
        raise Bad(f"{name}: not an 8-bit binary PPM")
    w, h = int(fields[1]), int(fields[2])
    body = data[at + 1:]
    if len(body) != w * h * 3:
        raise Bad(f"{name}: {w}x{h} needs {w * h * 3} bytes of pixels, found {len(body)}")
    return w, h, body


def read_png(data, name):
    at, idat, head = 8, [], None
    while at + 8 <= len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        chunk = data[at + 8:at + 8 + size]
        if kind == b"IHDR":
            head = struct.unpack(">IIBBBBB", chunk)
        elif kind == b"IDAT":
            idat.append(chunk)
        at += 12 + size
    if head is None or head[2] != 8 or head[3] not in (2, 6) or head[6] != 0:
        raise Bad(f"{name}: only 8-bit RGB or RGBA PNG without interlacing")
    w, h, channels = head[0], head[1], 3 if head[3] == 2 else 4
    raw, stride = zlib.decompress(b"".join(idat)), w * channels
    if len(raw) != (stride + 1) * h:
        raise Bad(f"{name}: the PNG pixel data is cut short")
    prev, out = bytearray(stride), []
    for y in range(h):
        kind = raw[y * (stride + 1)]
        row = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if kind == 1:
            for i in range(channels, stride):
                row[i] = (row[i] + row[i - channels]) & 255
        elif kind == 2:
            row = bytearray((a + b) & 255 for a, b in zip(row, prev))
        elif kind == 3:
            for i in range(stride):
                left = row[i - channels] if i >= channels else 0
                row[i] = (row[i] + ((left + prev[i]) >> 1)) & 255
        elif kind == 4:
            for i in range(stride):
                a = row[i - channels] if i >= channels else 0
                b = prev[i]
                c = prev[i - channels] if i >= channels else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                best = a if pa <= pb and pa <= pc else b if pb <= pc else c
                row[i] = (row[i] + best) & 255
        elif kind != 0:
            raise Bad(f"{name}: unknown PNG row filter {kind}")
        prev = row
        if channels == 4:
            rgb = bytearray(w * 3)
            rgb[0::3], rgb[1::3], rgb[2::3] = row[0::4], row[1::4], row[2::4]
            row = rgb
        out.append(bytes(row))
    return w, h, b"".join(out)


def read(path):
    try:
        with open(path, "rb") as f:
            data = f.read()
    except OSError as err:
        raise Bad(f"{path}: {err.strerror}") from None
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return read_png(data, path)
    return read_ppm(data, path)


def write_png(path, w, h, rgb):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    rows = b"".join(b"\0" + rgb[y * w * 3:(y + 1) * w * 3] for y in range(h))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(rows, 6)))
        f.write(chunk(b"IEND", b""))


def shrink(w, h, rgb, k):
    """Average each k by k block into one pixel."""
    if k <= 1:
        return w, h, rgb
    nw, nh, area = w // k, h // k, k * k
    out = []
    for y in range(nh):
        rows = [rgb[(y * k + j) * w * 3:(y * k + j + 1) * w * 3] for j in range(k)]
        line = bytearray(nw * 3)
        for c in range(3):
            taps = [r[c + 3 * i::3 * k][:nw] for r in rows for i in range(k)]
            line[c::3] = bytes(sum(t) // area for t in zip(*taps))
        out.append(bytes(line))
    return nw, nh, b"".join(out)


# The runtime's own 5x7 font, characters 32 to 126, a byte a row.
FONT = bytes.fromhex(
    "00000000000000040404040400040a0a0a000000000a0a1f0a1f0a0a040f140e051e04181902"
    "040813030c12140815120d0404080000000002040808080402080402020204080004150e1504"
    "000004041f040400000000000404080000001f00000000000000000004000102040810000e11"
    "131519110e040c040404040e0e11010204081f1f02040201110e02060a121f02021f101e0101"
    "110e0608101e11110e1f0102040808080e11110e11110e0e11110f01020c0000040004000000"
    "0004000404080204081008040200001f001f0000080402010204080e1101020400040e111715"
    "17100e0e11111f1111111e11111e11111e0e11101010110e1c12111111121c1f10101e10101f"
    "1f10101e1010100e11101711110f1111111f1111110e04040404040e0702020202120c111214"
    "181412111010101010101f111b1515111111111915131111110e11111111110e1e11111e1010"
    "100e11111115120d1e11111e1412110f10100e01011e1f0404040404041111111111110e1111"
    "1111110a0411111115151b1111110a040a111111110a040404041f01020408101f0e08080808"
    "080e001008040201000e02020202020e040a11000000000000000000001f0804020000000000"
    "000e010f110f1010161911111e00000e1010110e01010d1311110f00000e111f100e0609081c"
    "080808000f11110f010e1010161911111104000c0404040e0200060202120c10101214181412"
    "0c04040404040e00001a151511110000161911111100000e1111110e00001e111e101000000d"
    "130f01010000161910101000000e100e011e08081c080809060000111111130d00001111110a"
    "040000111115150a0000110a040a11000011110f010e00001f0204081f020404080404020404"
    "0404040404080404020404080004021f020400"
)


def label(canvas, cw, x, y, text, scale=2, ink=(230, 240, 240)):
    for ch in text:
        code = ord(ch) if 32 <= ord(ch) < 127 else 63
        rows = FONT[(code - 32) * 7:(code - 32) * 7 + 7]
        for r in range(7 * scale):
            bits = rows[r // scale]
            for c in range(5 * scale):
                if bits >> (4 - c // scale) & 1 and x + c < cw:
                    at = ((y + r) * cw + x + c) * 3
                    canvas[at:at + 3] = bytes(ink)
        x += 6 * scale


def cmd_png(args):
    if len(args) != 2:
        raise Bad("png takes an input and an output")
    write_png(args[1], *read(args[0]))


def cmd_sheet(args, width=1920):
    if len(args) < 2:
        raise Bad("sheet takes an output and at least one input")
    frames = [(os.path.splitext(os.path.basename(p))[0], *read(p)) for p in args[1:]]
    cols = 1
    while cols * cols < len(frames):
        cols += 1
    big = max(f[1] for f in frames)
    k = 1
    while (big // k + 8) * cols > width:
        k += 1
    tiles = [(name, *shrink(w, h, rgb, k)) for name, w, h, rgb in frames]
    tw, th = max(t[1] for t in tiles) + 8, max(t[2] for t in tiles) + 26
    rows = (len(tiles) + cols - 1) // cols
    cw, ch = tw * cols, th * rows
    canvas = bytearray(bytes((18, 22, 28)) * (cw * ch))
    for i, (name, w, h, rgb) in enumerate(tiles):
        x, y = i % cols * tw + 4, i // cols * th + 22
        label(canvas, cw, x, y - 18, name[:max(1, (tw - 8) // 12)])
        for r in range(h):
            at = ((y + r) * cw + x) * 3
            canvas[at:at + w * 3] = rgb[r * w * 3:(r + 1) * w * 3]
    write_png(args[0], cw, ch, bytes(canvas))
    print(f"{args[0]}: {len(tiles)} frame(s), {cols} across, 1/{k} size")


def cmd_diff(args):
    if len(args) not in (2, 3):
        raise Bad("diff takes two frames and an optional output")
    (aw, ah, a), (bw, bh, b) = read(args[0]), read(args[1])
    if (aw, ah) != (bw, bh):
        raise Bad(f"sizes differ: {aw}x{ah} and {bw}x{bh}")
    gaps = bytes(x - y if x > y else y - x for x, y in zip(a, b))
    worst = [max(t) for t in zip(gaps[0::3], gaps[1::3], gaps[2::3])]
    changed = [i for i, v in enumerate(worst) if v]
    if not changed:
        print("identical")
        return 0
    xs, ys = [i % aw for i in changed], [i // aw for i in changed]
    print(f"{len(changed)} of {aw * ah} pixels differ ({100 * len(changed) / (aw * ah):.2f}%), "
          f"largest step {max(worst)}, inside x {min(xs)}..{max(xs)}, y {min(ys)}..{max(ys)}")
    if len(args) == 3:
        dim = bytearray(v // 4 for v in a)
        for i in changed:
            hot = min(255, 90 + worst[i])
            dim[i * 3:i * 3 + 3] = bytes((hot, hot // 3, hot // 2))
        write_png(args[2], aw, ah, bytes(dim))
    return 1


def cmd_stats(args):
    if not args:
        raise Bad("stats takes at least one frame")
    for path in args:
        w, h, rgb = read(path)
        pixels = [rgb[i:i + 3] for i in range(0, len(rgb), 3)]
        counts = {}
        for p in pixels:
            counts[p] = counts.get(p, 0) + 1
        common = max(counts, key=counts.get)
        lum = sum(rgb[0::3]) * 0.2126 + sum(rgb[1::3]) * 0.7152 + sum(rgb[2::3]) * 0.0722
        print(f"{path}: {w}x{h}, {len(counts)} colours, "
              f"{100 * (1 - counts[common] / len(pixels)):.1f}% not the commonest colour "
              f"{tuple(common)}, mean brightness {lum / len(pixels):.1f}")


def main(argv):
    commands = {"png": cmd_png, "sheet": cmd_sheet, "diff": cmd_diff, "stats": cmd_stats}
    if len(argv) < 2 or argv[1] not in commands:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    try:
        return commands[argv[1]](argv[2:]) or 0
    except Bad as err:
        print(f"frames.py: {err}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
