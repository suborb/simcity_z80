#!/usr/bin/env python3
"""The PC-8001mkII's map pictures for z88dk's tile engine (TILE_FMT_CHUNKY2): the 345 pictures of the engine, drawn from the Amstrad CPC game's art
(assets/cpc_tiles.bin, four pens a pixel, see tools/extract_cpc_tiles.py) as 16 bytes each, 8 rows of 2 bytes, four pixels a byte (the pen in two bits,
the left pixel in the top bits).  The machine's pens show blue (0), magenta (1), cyan (2) and yellow (3); each class of picture has its own map from the
CPC's four pens (grey ground, black lines, red, white) to them (PALETTES).  Then, for each picture, the byte the cursor xors into it.
  usage: tools/make_mk2_tiles.py OUTFILE [--sheet FILE.png]        (from the repository root)
"""
import argparse, os, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import extract_cpc_tiles as cpc

BLUE, MAGENTA, CYAN, YELLOW = 0, 1, 2, 3
B, M, C, Y = BLUE, MAGENTA, CYAN, YELLOW
# CPC pen 0..3 (ground, lines, accent, highlight) -> the machine's pen
PALETTES = {
    'land':        (Y, B, M, C),
    'water':       (Y, B, M, C),
    'shore':       (Y, B, M, C),
    'trees':       (Y, B, B, C),
    'fire':        (B, B, M, Y),
    'road':        (Y, B, M, C),
    'rail':        (Y, B, M, C),
    'power':       (Y, B, M, B),
    'power crossing': (Y, B, M, C),
    'residential': (Y, B, M, C),
    'commercial':  (Y, B, C, C),
    'industrial':  (Y, B, M, C),
    'police':      (Y, B, C, C),
    'fire station': (Y, B, M, C),
    'church':      (Y, B, M, C),
    'hospital':    (Y, B, C, C),
    'stadium':     (Y, B, M, C),
    'coal':        (Y, B, M, C),
    'nuclear':     (Y, B, M, C),
    'port':        (Y, B, C, C),
    'airport':     (Y, B, C, C),
}
CURSOR = 0xFF                       # every pen xor 3: blue <-> yellow, magenta <-> cyan
PICS = 94 + 251


def palette_of(c):
    return PALETTES[cpc.picture_class(c)]


def baked(n, table):
    c = cpc.cpc_picture(n)
    pal = palette_of(c)
    out = bytearray()
    for row in cpc.pixels(table[c * 16:c * 16 + 16]):
        for half in range(2):
            b = 0
            for p in range(4):
                b |= pal[row[4 * half + p]] << (6 - 2 * p)
            out.append(b)
    return bytes(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('--sheet')
    a = ap.parse_args()
    table = open(os.path.join(ROOT, 'assets', 'cpc_tiles.bin'), 'rb').read()
    tiles = b''.join(baked(n, table) for n in range(PICS))
    open(a.out, 'wb').write(tiles + bytes([CURSOR]) * PICS)
    print(a.out, len(tiles) + PICS, 'bytes')
    if a.sheet:
        from PIL import Image
        rgb = [(0, 0, 255), (255, 0, 255), (0, 255, 255), (255, 255, 0)]
        cols = 32
        img = Image.new('RGB', (cols * 9, ((PICS + cols - 1) // cols) * 9), (0, 0, 0))
        for n in range(PICS):
            t = tiles[n * 16:n * 16 + 16]
            for y in range(8):
                for x in range(8):
                    pen = (t[y * 2 + x // 4] >> (6 - 2 * (x % 4))) & 3
                    img.putpixel((n % cols * 9 + x, n // cols * 9 + y), rgb[pen])
        img.resize((img.width * 3, img.height * 3), Image.NEAREST).save(a.sheet)


main()
