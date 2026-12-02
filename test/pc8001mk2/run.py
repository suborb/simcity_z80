#!/usr/bin/env python3
"""Test the PC-8001mkII placer (target/pc8001mk2/plat_pc8001mk2.asm, with z88dk's tile engine and its PC-8001 backend) on z88dk's ticks model of the machine.

The model at z88dk/lib/ticks/memory/pc8001.lua pages the 320x200 plane over $8000-$BFFF with ports $5C and $5F.  A harness calls the placer's routines with the game's calling
convention (plat_put_tile, plat_put, plat_puts, plat_put_overlay, plat_clear, plat_map_forget) and the plane is compared with a model of what each cell must show: a picture of
one bit a pixel with an ink and a paper pen (the PC-6001mkII's logical pens, 0 green, 1 yellow, 2 blue, 3 red; the machine's pen is the logical one xor 2), four pixels a byte, the
left pixel in the top bits.

  usage: test/pc8001mk2/run.py
"""
import os, random, re, subprocess, sys, tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
Z88DK = os.environ.get('Z88DK', os.path.expanduser('~/z88dk'))
os.environ.setdefault('ZCCCFG', os.path.join(Z88DK, 'lib', 'config'))
MODEL = os.path.join(Z88DK, 'lib', 'ticks', 'memory', 'pc8001.lua')
_T = os.path.join(Z88DK, 'libsrc', 'classic', 'tile')
_P = os.path.join(Z88DK, 'libsrc', 'target', 'pc8001', 'tile')
TILE_LIB = [os.path.join(_T, f) for f in ('tile16_put_callee.asm', 'tile_backend_install.asm', 'tile_vars.asm', 'nat_art_table.asm', 'nat_define.asm', 'nat_flush.asm',
                                          'nat_forget.asm', 'tile_run_draw.asm', 'tile16_draw_art.asm', 'tile16_draw_art_callee.asm', 'tile_glyph_callee.asm', 'tile_glyph_font_callee.asm',
                                          'tile_compose_chunky2.asm')] + \
           [os.path.join(_P, f) for f in ('pc8001_tile_draw.asm', 'pc8001_tile_backend.asm')] + [os.path.join(ROOT, 'test/pc8001mk2/tile_stubs.asm')]
COLS, ROWS, MAP_ROW = 40, 25, 6
PICS = 345
M = 1000000
PUT_TILE, PUT, PUTS, OVERLAY, FORGET, CLEAR, PLANAR = range(7)

HARNESS = '''        SECTION code_user
        org     $0100
        PUBLIC  _view_tile_art
        defc    _view_tile_art = view_art       ; picture n is at 8 * n from it (the placer only subtracts)
        EXTERN  _pc_mode_bitmap, _mp_tile_init, _plat_put_tile, _plat_put, _plat_puts, _plat_clear, _plat_map_forget, _plat_put_overlay, _tile16_draw_art_callee
start:  ld      sp,$7000
        call    _pc_mode_bitmap
        call    _mp_tile_init
        call    _plat_clear
        ld      ix,script
next:   ld      a,(ix+0)
        cp      255
        jp      z,done
        cp      6
        jp      z,planar
        or      a
        jr      z,tile
        dec     a
        jr      z,three
        dec     a
        jr      z,three
        dec     a
        jr      z,three
        dec     a
        jr      z,forget
        call    _plat_clear
        jr      step
forget: call    _plat_map_forget
        jr      step
three:  ld      a,(ix+0)                ; 1 put, 2 puts, 3 overlay: col, row, the word
        ld      h,0
        ld      l,(ix+1)
        push    hl
        ld      l,(ix+2)
        push    hl
        ld      l,(ix+3)
        ld      h,(ix+4)
        push    hl
        cp      1
        jr      nz,not_put
        call    _plat_put
        jr      pop3
not_put:
        cp      2
        jr      nz,not_puts
        call    _plat_puts
        jr      pop3
not_puts:
        call    _plat_put_overlay
pop3:   ld      hl,6
        add     hl,sp
        ld      sp,hl
        jr      step
planar: ld      h,0                     ; a cell of 16 bytes by the library's direct put: col, y from the origin (row 6), the cell
        ld      l,(ix+1)
        push    hl
        ld      l,(ix+2)
        push    hl
        ld      l,(ix+3)
        ld      h,(ix+4)
        push    hl
        call    _tile16_draw_art_callee
        jp      step
tile:   ld      h,0
        ld      l,(ix+1)
        push    hl                      ; col
        ld      l,(ix+2)
        push    hl                      ; row
        ld      l,(ix+3)
        ld      h,(ix+4)
        push    hl                      ; art
        ld      l,(ix+5)
        ld      h,0
        push    hl                      ; attr
        ld      l,(ix+6)
        push    hl                      ; inverse
        call    _plat_put_tile
        ld      hl,10
        add     hl,sp
        ld      sp,hl
step:   ld      de,7
        add     ix,de
        jp      next
done:   ld      a,1
        ld      (finished),a
fin:    jr      fin
finished: defb  0
view_art:
        BINARY  "assets/map_art_mk2.bin"
extra:
EXTRA
STRINGS
script:
SCRIPT
'''

ART = open(os.path.join(ROOT, 'assets', 'map_art_mk2.bin'), 'rb').read()
_TILES = os.path.join(ROOT, 'build', 'pc8001mk2', 'tiles2.bin')
if not os.path.exists(_TILES):
    os.makedirs(os.path.dirname(_TILES), exist_ok=True)
    subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'make_mk2_tiles.py'), _TILES], check=True, capture_output=True)
TILES = open(_TILES, 'rb').read()
FONT = open(os.path.join(ROOT, 'assets', 'font_8x8_bbc_system.bin'), 'rb').read()
BOX = [bytes(r) for r in ([0, 0, 0, 0x0F, 0x1F, 0x18, 0x18, 0x18], [0, 0, 0, 0xF0, 0xF8, 0x18, 0x18, 0x18], [0x18, 0x18, 0x18, 0x1F, 0x0F, 0, 0, 0],
                          [0x18, 0x18, 0x18, 0xF8, 0xF0, 0, 0, 0], [0, 0, 0, 0xFF, 0xFF, 0, 0, 0], [0x18] * 8)]


def attr_of(n):
    return ART[2760 + n] if n < 94 else ART[2854 + n - 94]


def picture(n, inverse):
    """the cell of picture n: its 16 bytes in build/pc8001mk2/tiles2.bin, each xor $FF (every pen xor 3) for the cursor"""
    t = bytearray(TILES[16 * n:16 * n + 16])
    return bytearray(b ^ 0xFF for b in t) if inverse else t


def expand(bits, attr, inverse=False):
    """16 bytes for 8 bytes of one bit a pixel: the ink pen (bits 0-1 of attr) and paper pen (bits 2-3), the machine's pen being the logical one xor 2"""
    ink, paper = (attr & 3) ^ 2, (attr >> 2 & 3) ^ 2
    if inverse:
        ink, paper = paper, ink
    out = bytearray()
    for r in range(8):
        for half in range(2):
            b = 0
            for p in range(4):
                b |= (ink if bits[r] & (0x80 >> (4 * half + p)) else paper) << (6 - 2 * p)
            out.append(b)
    return out


def main():
    rng = random.Random(8001)
    script = []                                                 # (kind, col, row, word expression, attr, inverse)
    model = bytearray(16000)
    extra = [bytes(rng.randrange(256) for _ in range(8)) for _ in range(40)]
    strings = []
    cells16 = [bytes(rng.randrange(256) for _ in range(16)) for _ in range(20)]

    def put_cell(col, row, cell):
        for r in range(8):
            model[row * 640 + r * 80 + col * 2:row * 640 + r * 80 + col * 2 + 2] = cell[r * 2:r * 2 + 2]

    def get_cell(col, row):
        return bytearray(b for r in range(8) for b in model[row * 640 + r * 80 + col * 2:row * 640 + r * 80 + col * 2 + 2])

    def tile(col, row, n, inverse):
        script.append((PUT_TILE, col, row, f'view_art+{8 * n}', attr_of(n), inverse))
        put_cell(col, row, picture(n, inverse))

    def made(col, row, k, attr, inverse):
        script.append((PUT_TILE, col, row, f'extra+{8 * k}', attr, inverse))
        put_cell(col, row, expand(extra[k], attr, inverse))

    def glyph(ch):
        return FONT[(ch - 32) * 8:(ch - 32) * 8 + 8] if 32 <= ch < 128 else BOX[ch - 1] if 1 <= ch <= 6 else bytes(8)

    def text(col, row, s):
        script.append((PUTS, col, row, f's{len(strings)}', 0, 0))
        strings.append(s)
        for ch in s:
            if col >= COLS:
                break
            put_cell(col, row, expand(glyph(ord(ch)), 1 | 2 << 2))
            col += 1

    def char(col, row, ch):
        script.append((PUT, col, row, str(ch), 0, 0))
        put_cell(col, row, expand(glyph(ch), 1 | 2 << 2))

    # some pictures and a character, the screen cleared, and the same picture again (the engine must not think it is still there)
    tile(7, 9, 50, 1), char(20, 20, 65), text(0, 1, 'GONE')
    script.append((CLEAR, 0, 0, '0', 0, 0))
    model[:] = bytes(16000)
    tile(7, 9, 50, 1)
    tile(7, 9, 51, 0)
    # every picture, once, in a cell of its own (rows 0 to 24: the map's rows from 6 and those above it), the cursor's and the plain one in turn
    cells = [(c, r) for r in range(ROWS) for c in range(COLS)]
    rng.shuffle(cells)
    for n in range(PICS):
        col, row = cells[n % len(cells)]
        tile(col, row, n, n & 1)
    for n in range(0, PICS, 7):                                 # again, in the other form
        col, row = cells[n % len(cells)]
        tile(col, row, n, 1 - (n & 1))
        tile(col, row, n, 1 - (n & 1))                          # (and again: nothing to draw)
    # art that is not one of the pictures, in every pen pair, plain and inverted
    for k in range(64):
        made(k % COLS, 3 + k // COLS, k % len(extra), k % 16, rng.randrange(2))
    # cells of 16 bytes anywhere (the icons: rows 1 and 2, above the map) by the library's direct put, which does not touch the engine's shadow
    for k in range(20):
        row = (1, 2, 16, 17)[k % 4]
        script.append((PLANAR, k, (row - 6) & 255, f'cells+{16 * k}', 0, 0))
        put_cell(k, row, cells16[k])
    # text, a character, the frame pieces and a blank code
    text(0, 0, 'SIMCITY'), text(0, 24, 'JAN 1902  FUNDS $20000  POP 12345'), text(30, 5, 'RIGHT EDGE'), text(10, 12, 'abcdefghijklmnopqrstuvwxyz{|}~')
    for i in range(1, 7):
        char(i, 14, i)
    char(8, 14, 0), char(9, 14, 7), char(10, 14, 127), char(11, 14, 32)
    # a popup closed: the map is not as the engine thinks it is, so the pictures are drawn again over the text
    script.append((FORGET, 0, 0, '0', 0, 0))
    for n in (5, 6, 7, 8):
        for col, row in ((0, 24), (3, 24), (10, 12), (31, 5)):
            tile(col + n % 3, row, n, n & 1)
    # sprites over a picture (the pixels of the art go pen 1), twice on one cell
    for col, row, k in ((12, 10, 0), (13, 10, 1), (14, 10, 2), (14, 10, 3), (15, 9, 4)):
        tile(col, row, 20 + k, 0)
        script.append((OVERLAY, col, row, f'extra+{8 * k}', 0, 0))
        cell = get_cell(col, row)
        mask = expand(extra[k], 3 | 0 << 2)                      # (any two pens: only the set pixels matter)
        for r in range(8):
            for half in range(2):
                m = 0
                for p in range(4):
                    if extra[k][r] & (0x80 >> (4 * half + p)):
                        m |= 3 << (6 - 2 * p)
                cell[r * 2 + half] = (cell[r * 2 + half] & ~m & 0xFF) | (m & 0x55)
        put_cell(col, row, cell)
    script.append((FORGET, 0, 0, '0', 0, 0))
    tile(12, 10, 21, 0)

    src = HARNESS.replace('EXTRA\n', ''.join('        defb ' + ','.join(map(str, a)) + '\n' for a in extra) + 'cells:\n' + ''.join('        defb ' + ','.join(map(str, a)) + '\n' for a in cells16))
    src = src.replace('STRINGS\n', ''.join(f's{i}:     defm "{s}"\n        defb 0\n' for i, s in enumerate(strings)))
    src = src.replace('SCRIPT\n', ''.join(f'        defb {k},{c},{r}\n        defw {w}\n        defb {a},{i}\n' for k, c, r, w, a, i in script) + '        defb 255\n')
    with tempfile.TemporaryDirectory() as tmp:
        open(os.path.join(tmp, 'h.asm'), 'w').write(src)
        tiles = os.path.join(ROOT, 'build', 'pc8001mk2', 'tiles2.bin')
        if not os.path.exists(tiles):
            subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'make_mk2_tiles.py'), tiles], check=True, capture_output=True)
        out = subprocess.run(['z88dk-z80asm', '-b', '-m', '-I' + ROOT, '-oh.bin', 'h.asm', os.path.join(ROOT, 'target/pc8001mk2/plat_pc8001mk2.asm'),
                              os.path.join(ROOT, 'target/pc8001mk2/plat_sprite.asm')] + TILE_LIB, cwd=tmp, capture_output=True, text=True)
        if out.returncode or out.stderr.strip():
            print(out.stdout + out.stderr)
            print('FAIL  the placer does not assemble')
            return 1
        syms = {}
        for line in open(os.path.join(tmp, 'h.map')):
            m = re.match(r'(\S+)\s+= \$([0-9A-F]+) ;', line)
            if m:
                syms[m.group(1)] = int(m.group(2), 16)
        img = bytearray(65536)
        for f in os.listdir(tmp):
            m = re.match(r'h_(\w+)\.bin$', f)
            b = open(os.path.join(tmp, f), 'rb').read() if m else b''
            if m and b:
                img[syms[f'__{m.group(1)}_head']:syms[f'__{m.group(1)}_head'] + len(b)] = b
        h = open(os.path.join(tmp, 'h.bin'), 'rb').read()
        if h:
            img[0x100:0x100 + len(h)] = h
        open(os.path.join(tmp, 'img.bin'), 'wb').write(img)
        env = dict(os.environ, PC8001_OUTDIR=tmp, PC8001_SNAP=str(150 * M), PC8001_PLANES='1')
        subprocess.run(['z88dk-ticks', '-b', 'lua', '-lua', MODEL, '-pc', '100', '-counter', str(152 * M), '-output', os.path.join(tmp, 'mem.out'), os.path.join(tmp, 'img.bin')],
                       cwd=tmp, capture_output=True, text=True, env=env)
        try:
            got = open(os.path.join(tmp, 'pc8001-snap-1.planes'), 'rb').read()[:16000]
            mem = open(os.path.join(tmp, 'mem.out'), 'rb').read()
        except OSError:
            print('FAIL  the harness did not finish (no snapshot)')
            return 1
        finished = mem[syms['finished']]
    bad = sorted({(i % 80 // 2, i // 640) for i in range(16000) if got[i] != model[i]})
    if bad and os.environ.get('DETAIL'):
        for c, r in bad[:6]:
            print(c, r, [got[r * 640 + l * 80 + c * 2:r * 640 + l * 80 + c * 2 + 2].hex() for l in range(8)], [bytes(model[r * 640 + l * 80 + c * 2:r * 640 + l * 80 + c * 2 + 2]).hex() for l in range(8)])
    ok = finished == 1 and not bad
    print(('PASS' if ok else 'FAIL') + f'  {len(script)} placer calls: the plane equals the model' + ('' if ok else f' (finished {finished}; {len(bad)} cells differ, first {bad[:8]})'))
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
