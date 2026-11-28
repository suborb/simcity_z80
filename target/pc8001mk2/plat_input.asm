; PC-8001mkII: the frame counter.  Port $40 bit 5 is the display's vertical retrace; no interrupt is used, so a frame is counted when the bit is seen to go up.
        SECTION code_user
        PUBLIC  _pc_vsync

; uint8_t pc_vsync(void): 1 if the retrace has begun since the last call (0 if it had already, or has not)
_pc_vsync:
        in      a,($40)
        and     $20
        ld      c,a                     ; now
        ld      a,(vs_last)
        ld      b,a
        ld      a,c
        ld      (vs_last),a
        ld      hl,0
        or      a
        ret     z                       ; not in the retrace
        ld      a,b
        or      a
        ret     nz                      ; it was already
        inc     l
        ret

        SECTION bss_user
vs_last: defb   0
