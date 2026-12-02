#!/usr/bin/env python3
"""The PC-8001mkII's map pictures for z88dk's tile engine (TILE_FMT_CHUNKY2): the 345 pictures of the game's art (assets/map_art_mk2.bin: 8 bytes of one bit a pixel
and a colour byte, ink pen in bits 0-1 and paper pen in bits 2-3) as 16 bytes each, 8 rows of 2 bytes, four pixels a byte (the pen in two bits, the left pixel in the top
bits), the pens the machine's own: the PC-6001mkII's logical pen + 2, mod 4 (green to cyan, yellow to yellow, blue to blue, red to magenta).  Then, for each picture, the
byte that swaps its ink and paper (the cursor): the pens' xor in all four pixels of a byte.
  usage: tools/make_mk2_tiles.py OUTFILE        (from the repository root; run tools/make_mk2_assets.py first)
"""
import os, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
PICS = 94 + 251
art = open(os.path.join(ROOT, 'assets', 'map_art_mk2.bin'), 'rb').read()

def attr_of(n):
    return art[2760 + n] if n < 94 else art[2854 + n - 94]

tiles, swaps = bytearray(), bytearray()
for n in range(PICS):
    attr = attr_of(n)
    ink, paper = ((attr & 3) + 2) & 3, (((attr >> 2) & 3) + 2) & 3
    for row in range(8):
        bits = art[8 * n + row]
        for half in range(2):
            b = 0
            for p in range(4):
                pen = ink if bits & (0x80 >> (4 * half + p)) else paper
                b |= pen << (6 - 2 * p)
            tiles.append(b)
    swaps.append((ink ^ paper) * 0x55)
open(sys.argv[1], 'wb').write(bytes(tiles + swaps))
print(sys.argv[1], len(tiles) + len(swaps), 'bytes')
