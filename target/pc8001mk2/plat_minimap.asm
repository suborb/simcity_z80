; PC-8001mkII mini map: a row of tiles (2x2 pixels each) into the 320x200 screen.
;
; void plat_put_minirow(uint8_t ty, const uint8_t *colours, const uint8_t *base, uint8_t view) __smallc
; Tile row ty (0..95) from 96 colours (0..7, the builder's: ui/minimap.c), pixel lines 2 ty and 2 ty + 1 from the left of the screen, 48 bytes of each (a tile is a nibble).  Four pens
; only, so a colour is a pair of pens that a tile shows as a checker (a pen on one diagonal, the other on the other): tables by colour, one for the city, power and transport
; views, one for the density ramps.  The pens are the logical ones (0 green, 1 yellow, 2 blue, 3 red: pixel values 2, 3, 0, 1).
; A density view has base too, the city's colours of the row: where the density is 0 and the city has something (its colour is not 0), the tile is a speck (green/blue, the ninth
; entry of the density table) so the city shows through; elsewhere base is 0 and the colours are looked up as they are.
; (target/pc8001mk2/plat_minimap.c has the same pairs for the key.)
        SECTION code_user
        PUBLIC  _plat_put_minirow
        EXTERN  _gv_rowbuf
        EXTERN  _gv_write
        defc    P_G = 2
        defc    P_Y = 3
        defc    P_B = 0
        defc    P_R = 1
; the tile's nibble on the even line (pa pb) and on the odd line (pb pa)
        MACRO   TILE pa, pb
        defb    (pa << 2) | pb, (pb << 2) | pa
        ENDM

mm_tab_a:                               ; land green, water blue, civic red, industry yellow, trees green/blue, houses green/yellow, shops blue/yellow, road yellow/red
        TILE    P_G, P_G
        TILE    P_B, P_B
        TILE    P_R, P_R
        TILE    P_Y, P_Y
        TILE    P_G, P_B
        TILE    P_G, P_Y
        TILE    P_B, P_Y
        TILE    P_Y, P_R
mm_tab_b:                               ; the levels of a density, low to high (blue, green/yellow, blue/yellow, yellow, yellow/red, red/blue, red), and the speck of the city showing through
        TILE    P_G, P_G
        TILE    P_B, P_B
        TILE    P_G, P_Y
        TILE    P_B, P_Y
        TILE    P_Y, P_Y
        TILE    P_Y, P_R
        TILE    P_R, P_B
        TILE    P_R, P_R
        TILE    P_G, P_B

_plat_put_minirow:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)                  ; the view
        ld      de,mm_tab_a
        cp      1
        jr      z,mm_sel
        cp      6
        jr      z,mm_sel
        cp      7
        jr      z,mm_sel
        ld      de,mm_tab_b
mm_sel: ld      (mm_tabp),de
        ld      hl,4
        add     hl,sp
        ld      c,(hl)
        inc     hl
        ld      b,(hl)                  ; base
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; the colours
        inc     hl
        ld      l,(hl)                  ; ty
        ld      h,0
        push    bc
        push    de
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,de                   ; ty * 5
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; * 32: ty * 160, two lines of 80 bytes
        ld      de,$8000
        add     hl,de
        ld      (mm_dst),hl
        pop     de
        pop     bc
        ld      a,b
        or      c
        jr      nz,mm_hb
        ld      b,d                     ; no base: the colours stand for it (the speck is only where they are 0 and the base is not)
        ld      c,e
mm_hb:  push    ix
        push    iy
        push    de
        pop     ix                      ; ix = the colours
        push    bc
        pop     iy                      ; iy = base
        ld      hl,_gv_rowbuf
        ld      b,48                    ; two tiles a byte pair: 48 of them
mm_g:   push    bc
        ld      c,0                     ; c = the even line's byte, d = the odd line's, built from two tiles (the left tile in the high nibble)
        ld      d,0
        ld      e,2
mm_t:   ld      a,(ix+0)
        and     7
        jr      nz,mm_c
        ld      a,(iy+0)                ; (the density is 0: the city shows through if there is something there)
        and     7
        jr      z,mm_c
        ld      a,8
mm_c:   inc     ix
        inc     iy
        add     a,a
        push    hl
        ld      hl,(mm_tabp)
        add     a,l
        ld      l,a
        jr      nc,mm_n
        inc     h
mm_n:   ld      a,c
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        or      (hl)
        ld      c,a
        inc     hl
        ld      a,d
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        or      (hl)
        ld      d,a
        pop     hl
        dec     e
        jr      nz,mm_t
        ld      (hl),c                  ; the even line's bytes are rowbuf 0-47, the odd line's 48-95
        push    hl
        ld      bc,48
        add     hl,bc
        ld      (hl),d
        pop     hl
        inc     hl
        pop     bc
        djnz    mm_g
        pop     iy
        pop     ix
        ld      hl,(mm_dst)             ; the even line
        push    hl
        ld      hl,_gv_rowbuf
        push    hl
        ld      hl,48
        push    hl
        call    _gv_write
        pop     hl
        pop     hl
        pop     hl
        ld      hl,(mm_dst)             ; the odd line, 80 bytes on
        ld      de,80
        add     hl,de
        push    hl
        ld      hl,_gv_rowbuf + 48
        push    hl
        ld      hl,48
        push    hl
        call    _gv_write
        pop     hl
        pop     hl
        pop     hl
        ret

        SECTION bss_user
mm_tabp: defw   0
mm_dst: defw    0
