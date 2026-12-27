#!/usr/bin/env python3
"""Turns `rex capture --format=vt` output (stdin) into a PNG: screenshot.py OUT.png"""
import glob, gzip, re, struct, sys, zlib

W, H = 8, 16


def load_font():
    for path in sorted(glob.glob("/usr/share/consolefonts/Lat15-*16.psf.gz")):
        data = gzip.open(path).read()
        if data[:2] == b"\x36\x04" and data[3] == 16:
            return {c: data[4 + c * 16:20 + c * 16] for c in range(32, 127)}
    return {}


def octants():
    older = {0x00: 0x20, 0x01: 0x1CEA8, 0x02: 0x1CEAB, 0x03: 0x1FB82, 0x05: 0x2598, 0x0A: 0x259D, 0x0F: 0x2580,
             0x14: 0x1FBE6, 0x28: 0x1FBE7, 0x3F: 0x1FB85, 0x40: 0x1CEA3, 0x50: 0x2596, 0x55: 0x258C, 0x5A: 0x259E,
             0x5F: 0x259B, 0x80: 0x1CEA0, 0xA0: 0x2597, 0xA5: 0x259A, 0xAA: 0x2590, 0xAF: 0x259C, 0xC0: 0x2582,
             0xF0: 0x2584, 0xF5: 0x2599, 0xFA: 0x259F, 0xFC: 0x2586, 0xFF: 0x2588}
    out, code = {}, 0x1CD00
    for mask in range(256):
        if mask in older:
            out[chr(older[mask])] = mask
        else:
            out[chr(code)], code = mask, code + 1
    return out


SHAPES = octants()


def color(text):
    return tuple(int(v) for v in text)


def main():
    font, rows = load_font(), []
    fg0, bg0 = (220, 220, 220), (20, 21, 29)
    fg, bg = fg0, bg0
    for line in sys.stdin.read().replace("\r", "").split("\n"):
        row = []
        for esc, char in re.findall(r"\x1b\[([\d;]*)m|([^\x1b])", line):
            if char:
                row.append((char, fg, bg))
                continue
            p = (esc or "0").split(";")
            while p:
                code = p.pop(0) or "0"
                if code == "0":
                    fg, bg = fg0, bg0
                elif code in ("38", "48") and p[:1] == ["2"]:
                    value, p = color(p[1:4]), p[4:]
                    fg, bg = (value, bg) if code == "38" else (fg, value)
        rows.append(row)
    while rows and not rows[-1]:
        rows.pop()
    cols = max(map(len, rows))
    raw = bytearray()
    for row in rows:
        row = row + [(" ", fg0, bg0)] * (cols - len(row))
        for y in range(H):
            raw += b"\0"
            for char, f, b in row:
                if char != " " and char in SHAPES:
                    mask = SHAPES[char] >> (y // (H // 4) * 2)
                    raw += bytes(f if mask & 1 else b) * (W // 2) + bytes(f if mask & 2 else b) * (W // 2)
                else:
                    bits = font.get(ord(char), b"\0" * 16)[y]
                    if ord(char) > 126 and char != " ":
                        bits = 0x3C if 5 <= y <= 11 else 0
                    raw += b"".join(bytes(f if bits & (128 >> x) else b) for x in range(W))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    with open(sys.argv[1], "wb") as out:
        out.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", cols * W, len(rows) * H, 8, 2, 0, 0, 0))
                  + chunk(b"IDAT", zlib.compress(bytes(raw))) + chunk(b"IEND", b""))


main()
