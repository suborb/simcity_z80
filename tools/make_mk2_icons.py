#!/usr/bin/env python3
"""The PC-8001mkII's tool icons: the Amstrad CPC game's (assets/cpc_icons.bin: 14 icons of four cells, each cell 8 rows of two bytes, the first the pixels that are
cyan or white and the second the pixels that are red or white, the leftmost pixel in bit 7) as cells of z88dk's TILE_FMT_CHUNKY2 (16 bytes, 8 rows of 2 bytes, four 2-bit
pens a byte, the left pixel in the top bits).  The CPC's pens are a grey face, black lines, red and a white bevel; the machine shows blue (0), magenta (1), cyan (2) and
yellow (3), and each icon has its own face (as the PC-88's and Multi 8's do: FACE), lines blue, red magenta and the bevel cyan, one of the two other pens where that
would be the face.  After the 14 * 4 cells, the face's pen in all four pixels of a byte for each icon (what a tool there is no money for is thinned to).
  usage: tools/make_mk2_icons.py OUTFILE        (from the repository root)
"""
import os, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
BLUE, MAGENTA, CYAN, YELLOW = 0, 1, 2, 3
B, M, C, Y = BLUE, MAGENTA, CYAN, YELLOW
# bulldozer, road, power lines, rail, park, residential, commercial, industrial, police, fire, stadium, power station, seaport, airport
FACE = (Y, C, C, C, Y, Y, C, Y, M, M, Y, Y, C, C)
src = open(os.path.join(ROOT, 'assets', 'cpc_icons.bin'), 'rb').read()
assert len(src) == 14 * 64
out = bytearray()
for i in range(14):
    face = FACE[i]
    red = Y if face == M else M
    bevel = Y if face == C else C
    pens = (face, B, red, bevel)                # the CPC's pens 0 to 3
    for cell in range(4):
        for row in range(8):
            a, r = src[i * 64 + cell * 16 + row * 2:i * 64 + cell * 16 + row * 2 + 2]
            for half in range(2):
                b = 0
                for p in range(4):
                    bit = 0x80 >> (4 * half + p)
                    pen = {(1, 0): 0, (0, 0): 1, (0, 1): 2, (1, 1): 3}[(1 if a & bit else 0, 1 if r & bit else 0)]
                    b |= pens[pen] << (6 - 2 * p)
                out.append(b)
out += bytes(FACE[i] * 0x55 for i in range(14))
open(sys.argv[1], 'wb').write(out)
print(sys.argv[1], len(out), 'bytes')
