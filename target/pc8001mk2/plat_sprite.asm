; The sprite placer (HAVE_SPRITE_OVERLAY), with ui/sprites.c: the sprites are only drawn while the city is shown.  mp_forget (the tile glue's) and daddr are the placer's (plat_pc8001mk2.asm).
        SECTION code_user
        PUBLIC  _plat_put_overlay
        EXTERN  mp_forget
        EXTERN  daddr
        EXTERN  _gv_buf
        EXTERN  dbl
        EXTERN  gv_cell_sprite
; void plat_put_overlay(uint8_t col, uint8_t row, const uint8_t *art) __smallc: the pixels set in the art (a sprite) go magenta (pen 1 here: 01 for a pixel) over what the cell shows (gv_cell_sprite: a pixel set in the mask becomes 01), which the
; shadow then forgets
_plat_put_overlay:
        ld      hl,2
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; the art
        inc     hl
        ld      c,(hl)                  ; the row
        inc     hl
        inc     hl
        ld      b,(hl)                  ; the column
        push    de
        ld      a,c
        call    mp_forget               ; the engine's shadow no longer says what the cell shows
        call    daddr
        pop     de
        push    hl
        ex      de,hl                   ; hl = the art
        ld      de,_gv_buf
        ld      b,8
po_l:   ld      a,(hl)
        inc     hl
        push    hl
        ld      l,a
        ld      h,0
        add     hl,hl
        push    de
        ld      de,dbl
        add     hl,de
        pop     de
        ld      a,(hl)                  ; each set pixel is 11, the mask
        ld      (de),a
        inc     de
        inc     hl
        ld      a,(hl)
        ld      (de),a
        inc     de
        pop     hl
        djnz    po_l
        pop     hl
        jp      gv_cell_sprite
