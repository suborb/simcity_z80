#!/usr/bin/env python3
"""The PC-8001mkII's pixel doubling table: each byte of a picture (a bit a pixel) as the two bytes of its 2 bit pixels (11 for a set bit, the left pixel in the high bits).
usage: tools/make_dbl_table.py OUTFILE"""
import sys
out = bytearray()
for b in range(256):
    hi = lo = 0
    for i in range(8):
        if b & (0x80 >> i):
            v = 3 << (6 - 2 * (i & 3))
            if i < 4:
                hi |= v
            else:
                lo |= v
    out += bytes([hi, lo])
open(sys.argv[1], 'wb').write(out)
