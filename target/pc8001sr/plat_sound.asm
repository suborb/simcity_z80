; The PC-8001mkIISR's sound (target/common/ay_hooks.asm, target/common/ay_sfx.asm with -DAY_SCALE -DAY_DIV2 -DAY_OPN -DAY_ADDR_PORT=$44 -DAY_DATA_PORT=$45): the YM2203's SSG (a PSG that is
; an AY-3-8910 to the program) is at ports $44 (register) and $45 (data), as on the PC-8801.  The game runs with interrupts off, so the sound is ticked as the MZ-2500's is: ay_poll is called
; when the game is idle and as cells are drawn (mp_poll), and asks ay_sync whether a tick is due.  The clock is the YM2203's timer B, which sets a flag in the status port ($44 bit 1) each time
; it overflows: set to 69 steps of 288.5 us (3.9936 MHz), 19.9 ms, a little over 50 Hz.  The flag is one bit, so a pass of the game that takes several ticks makes up only one of them.
        MODULE  plat_sound

        PUBLIC  ay_sync, snd_init

        SECTION code_user

        defc    TIMER_B = 256 - 69

; Z if a tick of the sound is due (timer B has overflowed: its flag is cleared and the timer goes on), NZ if not.  Uses a.
ay_sync:
        in      a,($44)
        and     2
        jr      z,ay_not_yet
        ld      a,$27                   ; reset the flag (bit 5), the flag still enabled (bit 3) and the timer still loaded (bit 1: it only starts on a change from 0)
        out     ($44),a
        ld      a,$2A
        out     ($45),a
        xor     a                       ; Z
        ret
ay_not_yet:
        or      1                       ; NZ
        ret

; The three channels silent, every tone and noise off (ports A and B of register 7 are outputs the machine uses: ay_write keeps them set), and timer B running.  Uses a, bc.
snd_init:
        ld      b,3
        ld      c,8
snd_vol:
        ld      a,c
        out     ($44),a
        xor     a
        out     ($45),a
        inc     c
        djnz    snd_vol
        ld      a,7
        out     ($44),a
        ld      a,$ff
        out     ($45),a
        ld      a,$26                   ; timer B's period
        out     ($44),a
        ld      a,TIMER_B
        out     ($45),a
        ld      a,$27                   ; load it and start it, with its flag enabled and reset
        out     ($44),a
        ld      a,$2A
        out     ($45),a
        ret
