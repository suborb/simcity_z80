#!/usr/bin/env python3
"""The PC-8001mkIISR's sound wiring (target/pc8001sr/plat_sound.asm with target/common/ay_hooks.asm and ay_sfx.asm, assembled as the Makefile does) under z88dk-ticks.

The YM2203's status port ($44) is scripted: timer B's flag (bit 1) is up on every third read, and clears when register $27 is written with bit 5 (the reset).  Every write to $44 and $45 is
logged as a (register, value) pair.  The check: snd_init silences the channels and starts timer B; play_built_sound then ay_poll makes the effect's registers appear, one tick for each
flag, each led by the flag's reset.

  usage: test/pc8001sr/sound_test.py
"""
import os, re, subprocess, sys, tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))

LUA = """local log = assert(io.open("io.bin", "wb"))
local reads, flag = 0, false
function io_in(port, cycles)
    if (port & 0xff) == 0x44 then
        reads = reads + 1
        if reads % 3 == 0 then flag = true end
        return flag and 2 or 0
    end
    return 0xff
end
local reg = 0
function io_out(port, value, cycles)
    local low = port & 0xff
    if low == 0x44 then reg = value; log:write(string.char(0, value)); return 0 end
    if low == 0x45 then
        log:write(string.char(1, value))
        if reg == 0x27 and (value & 0x20) ~= 0 then flag = false end
        return 0
    end
    return -1
end
"""

HARNESS = '''        SECTION code_user
        org     $2000
        EXTERN  snd_init, play_built_sound, ay_poll
start:  ld      sp,$7000
        call    snd_init
        call    play_built_sound
        ld      b,30
loop:   push    bc
        call    ay_poll
        pop     bc
        djnz    loop
fin:    halt
'''

def main():
    with tempfile.TemporaryDirectory() as tmp:
        open(os.path.join(tmp, 'h.asm'), 'w').write(HARNESS)
        defs = ['-DHAVE_SOUND', '-DAY_SCALE', '-DAY_DIV2', '-DAY_OPN', '-DAY_ADDR_PORT=0x44', '-DAY_DATA_PORT=0x45', '-I' + ROOT]
        out = subprocess.run(['z88dk-z80asm', '-b', '-m'] + defs + ['-oh.bin', 'h.asm', os.path.join(ROOT, 'target/pc8001sr/plat_sound.asm'),
                             os.path.join(ROOT, 'target/common/ay_hooks.asm'), os.path.join(ROOT, 'target/common/ay_sfx.asm')], cwd=tmp, capture_output=True, text=True)
        if out.returncode or out.stderr.strip():
            print(out.stdout + out.stderr); return 1
        syms = {m.group(1): int(m.group(2), 16) for m in (re.match(r'(\S+)\s+= \$([0-9A-F]+) ;', l) for l in open(os.path.join(tmp, 'h.map'))) if m}
        code = open(os.path.join(tmp, 'h_code_user.bin'), 'rb').read()
        img = bytearray(65536); img[0x2000:0x2000 + len(code)] = code
        # the effects' data is a section of its own in ay_sfx.asm: the other binaries, if any
        for f in os.listdir(tmp):
            if f.startswith('h_') and f.endswith('.bin') and f != 'h_code_user.bin':
                print('other section file:', f)
        open(os.path.join(tmp, 'img.bin'), 'wb').write(img)
        open(os.path.join(tmp, 'device.lua'), 'w').write(LUA)
        r = subprocess.run(['z88dk-ticks', '-pc', '2000', '-end', f'{syms["fin"]:x}', '-counter', '100000000', '-lua', os.path.relpath(os.path.join(tmp, 'device.lua'), os.path.expanduser('~/z88dk/lib/ticks/memory')), '-output', 'mem.out', 'img.bin'],
                           cwd=tmp, capture_output=True, text=True)
        if r.returncode:
            print(r.stdout + r.stderr); return 1
        raw = open(os.path.join(tmp, 'io.bin'), 'rb').read()
        reg, writes = 0, []
        for i in range(0, len(raw), 2):
            if raw[i] == 0: reg = raw[i + 1]
            else: writes.append((reg, raw[i + 1]))
        ok = True
        def check(cond, what):
            nonlocal ok
            print('PASS' if cond else 'FAIL', what)
            ok = ok and cond
        check(writes[:6] == [(8, 0), (9, 0), (10, 0), (7, 0xFF), (0x26, 256 - 69), (0x27, 0x2A)], 'snd_init: channels silent, mixer all off, timer B set to 69 and started')
        check(writes[6:9] == [(8, 0), (9, 0), (7, 0xDB)], 'the effect starts: channels A and B silent, the mixer with tone and noise on C and the ports kept as outputs')
        rest = writes[9:]
        blocks = [rest[i:i + 5] for i in range(0, len(rest) - 4, 5)]
        check(len(blocks) >= 8, 'ticks follow: %d blocks' % len(blocks))
        check(all(b[0] == (0x27, 0x2A) and [r for r, _ in b[1:]] == [4, 5, 6, 10] for b in blocks), 'each tick: the timer flag reset, then channel C tone (2), noise, volume')
        vols = [b[4][1] for b in blocks]
        check(vols[0] == 15 and vols == sorted(vols, reverse=True), 'the volume falls from 15: %s' % vols[:6])
        if not ok:
            return 1
    return 0

if __name__ == '__main__':
    sys.exit(main())
