; Sharp MZ-800: 320x200 in two bit planes, used as 40 x 25 cells of 8x8 pixels.
; The video RAM is paged in at $8000-$9FFF (IN ($E0); IN ($E1) takes it out) only while drawing, so this code is below $8000 and reads nothing above it meanwhile: the art and
; font are copied to abuf first, bit reversed (a byte's leftmost pixel is its bit 0; the art has it in bit 7).  Both planes are at the same addresses: the write format ($CC)
; picks one.  A pixel is a pen (plane I bit + 2 * plane II bit); pens 0-3 are green, yellow, blue, red, as on the PC-6001mkII, whose art this uses.
; A cell is an ink pen (bits 0-1) and a paper pen (bits 2-3) over a 1 bit picture, so in each plane its 8 bytes are all 0, all $FF, the picture or its complement: pl_zero,
; pl_ones, pl_copy, pl_comp.
; z88dk's tile engine (include/tile.h) keeps the shadow of what each cell of the map shows (mp_cache, a word a cell: the picture's number, with bit 15 for the cursor's, or $FFFF) and its
; MZ-800 backend for art of one bit a pixel and a pen byte a tile (TILE_FMT_1BPP_ATTRS) draws a cell that changed: the pictures are the engine's own table (8 * 345 bytes of art, then 345 pens),
; registered as it is.  The icons and the bars give their own art and pens: tile_draw_art_attr.  Text and the sprites are drawn straight into the planes and forget the cell in the shadow.
;
; The routines that make a cell are as thin as the engine allows: of those plat_multi8.asm, plat_pasopia7.asm and plat_pc88.asm share, this machine has
;   mp_entry            a = row, b = col: hl = the shadow's entry; carry if it is not in the map
;   mp_forget           a = row, b = col: the cell shows something the engine did not draw
;   mp_swap             a = the pen byte (ink in bits 0-1, paper in bits 2-3): the same with ink and paper swapped (the cursor of a cell the game makes up)
        SECTION code_driver
        PUBLIC  _mz_mode_bitmap
        PUBLIC  _plat_clear
        PUBLIC  _plat_text_clear
        PUBLIC  _plat_put
        PUBLIC  _plat_puts
        PUBLIC  _plat_text_puts
        PUBLIC  _plat_put_tile
        PUBLIC  mp_forget
        PUBLIC  _mz_icon_state
        PUBLIC  daddr
        PUBLIC  abuf
        PUBLIC  copy8rev
        EXTERN  _view_tile_art

        defc    PLANE0 = $8000
        defc    MAP_ROW = 6             ; the map's cell rows: the only ones with an entry in the engine's shadow
        defc    MAP_ROWS = 19

; void mz_mode_bitmap(void): RAM in at $0000 and $E000, the 320x200 4 colour mode with the video RAM paged in, the palette (pens 0 to 3: green, yellow, blue, red; the bright
; ones of the IGRB colours: 1 blue, 2 red, 4 green, 8 bright)
_mz_mode_bitmap:
        call    mp_engine_init
        out     ($e0),a                 ; RAM at $0000-$0FFF
        out     ($e1),a                 ; RAM at $E000-$FFFF
        xor     a
        out     ($ce),a                 ; 320x200 4 colours, planes I and II
        ld      hl,pens
        ld      b,4
mb1:    ld      a,(hl)
        out     ($f0),a
        inc     hl
        djnz    mb1
        in      a,($e1)                 ; (the video RAM is out of the map between draws)
        IFDEF   HAVE_SOUND
        EXTERN  mz_time_init
        jp      mz_time_init            ; (the sound's clock)
        ELSE
        ret
        ENDIF
; The tile engine, as tile16_init sets it (that would select the console's backend as well): the map's rows of 40 cells; the backend; the art
        EXTERN  __tile16_shadow, __tile16_cols, __tile16_rows, __tile_ox, __tile_oy, __tile_wide, asm_tile_backend_install, __mz800_tile_backend_1bpp
        EXTERN  asm_tile16_put, asm_tile_draw_art_attr, __tile_vec, __mz800_tile_draw_1bpp
mp_engine_init:
        ld      hl,mp_cache
        ld      (__tile16_shadow),hl
        ld      a,40
        ld      (__tile16_cols),a
        ld      a,MAP_ROWS
        ld      (__tile16_rows),a
        xor     a
        ld      (__tile_ox),a
        ld      a,MAP_ROW
        ld      (__tile_oy),a
        ld      a,1
        ld      (__tile_wide),a
        ld      hl,__mz800_tile_backend_1bpp
        call    asm_tile_backend_install
        ld      hl,_view_tile_art       ; tile_art_table(_view_tile_art, 0, 345): the engine's art and its pens (+2760), as they are
        ld      de,0
        ld      bc,345
        jp      __tile_vec + 3

; copy8rev: hl = 8 bytes of art -> abuf, each bit reversed (the planes have the left pixel in bit 0, the art in bit 7).  Clobbers a, bc, de, hl.
copy8rev:
        ld      de,abuf
        ld      b,8
cr1:    ld      a,(hl)
        inc     hl
        ld      c,a                     ; the byte mirrored: swap bits 1 and 0, 3 and 2, ... by xor, then the pairs and the nibbles
        rlca
        rlca
        xor     c
        and     $aa
        xor     c
        ld      c,a
        rlca
        rlca
        rlca
        rrc     c
        xor     c
        and     $66
        xor     c
        ld      (de),a
        inc     de
        djnz    cr1
        ret
pens:   defb    $0c, $1e, $29, $3a      ; (index << 4) | colour: green $0C, yellow $0E, blue $09, red $0A

; void plat_clear(void): both planes to the paper (blue, pen 2: plane I 0, plane II $FF: one replace write: the planes of the format get the data, the others 0), and nothing is
; remembered of the cells
_plat_clear:
_plat_text_clear:
        in      a,($e0)
        ld      a,$82
        out     ($cc),a
        ld      a,2
        out     ($cd),a                 ; (the LDIR reads plane II, which has the $FF it copies on)
        ld      hl,PLANE0
        ld      de,PLANE0+1
        ld      bc,7999
        ld      (hl),$ff
        ldir
        in      a,($e1)
        ld      hl,mp_cache             ; and nothing is remembered of the cells
        ld      de,mp_cache + 1
        ld      bc,40 * MAP_ROWS * 2 - 1
        ld      (hl),$ff
        ldir
        ld      hl,_mz_icon_state       ; the icons are to be drawn again
        ld      de,_mz_icon_state + 1
        ld      bc,13
        ld      (hl),0
        ldir
        ret

; mp_entry: a = row, b = column -> hl = the cell's entry in the shadow, or carry if it is not in the map.  Keeps a, b, c, de.
mp_entry:
        push    af
        push    de
        sub     MAP_ROW
        jr      c,me_out
        cp      MAP_ROWS
        jr      nc,me_out
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; row * 8
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl                   ; row * 32
        add     hl,de                   ; row * 40
        ld      e,b
        ld      d,0
        add     hl,de
        add     hl,hl                   ; * 2
        ld      de,mp_cache
        add     hl,de
        pop     de
        pop     af
        or      a
        ret
me_out: pop     de
        pop     af
        scf
        ret

; mp_forget: a = row, b = column: the cell shows something the engine did not draw.  Keeps a, b, c, de.
mp_forget:
        push    hl
        call    mp_entry
        jr      c,mf_out
        ld      (hl),$ff
        inc     hl
        ld      (hl),$ff
mf_out: pop     hl
        ret

; daddr: b = column, c = row -> hl = the cell's address in plane 0: PLANE0 + 320 * row + column.  Keeps b and c; clobbers a, de.
daddr:  ld      h,0
        ld      l,c
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 64 * row
        ld      a,h
        add     a,c                     ; + 256 * row
        ld      h,a
        ld      a,l
        add     a,b
        ld      l,a
        jr      nc,da1
        inc     h
da1:    ld      de,PLANE0
        add     hl,de
        ret

; The plane routines the text uses: hl = the cell's address in the plane, de = the art, bc = 40 (a pixel row)
pl_copy:
        REPT    7
        ld      a,(de)
        inc     de
        ld      (hl),a
        add     hl,bc
        ENDR
        ld      a,(de)
        ld      (hl),a
        ret
pl_comp:
        REPT    7
        ld      a,(de)
        inc     de
        cpl
        ld      (hl),a
        add     hl,bc
        ENDR
        ld      a,(de)
        cpl
        ld      (hl),a
        ret

; ---- the cells the engine draws

; plat_put_tile(col, row, art, attr, inverse) __smallc: the map's picture and its pen byte; inverse swaps ink and paper (the cursor).  A picture in the engine's art table goes through the engine
; (its shadow says whether it is drawn, and the cursor is the picture's id with bit 15); any other art (an icon's, a bar's) is drawn with its pens.
_plat_put_tile:
        IFDEF   MZ_COUNT
        ld      hl,(ctr_tile)
        inc     hl
        ld      (ctr_tile),hl
        ENDIF
        ld      hl,2
        add     hl,sp
        ld      a,(hl)
        ld      (mp_inv),a              ; inverse
        inc     hl
        inc     hl
        ld      a,(hl)
        ld      (mp_pen),a              ; the pen byte
        inc     hl
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = art
        inc     hl
        ld      b,(hl)                  ; row
        inc     hl
        inc     hl
        ld      c,(hl)                  ; col
        push    de
        ex      de,hl
        ld      de,_view_tile_art
        or      a
        sbc     hl,de                   ; 8 * n
        jr      c,mp_pt_other           ; below the table
        push    hl
        ld      de,8 * 345
        sbc     hl,de
        pop     hl
        jr      nc,mp_pt_other          ; past it
        pop     de                      ; (the art: not needed)
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l                       ; n
        ld      a,(mp_inv)
        or      a
        ld      d,h
        ld      e,l                     ; de = n
        jr      z,mp_t_id
        set     7,d                     ; the cursor: the pens swapped
mp_t_id:
        ld      a,b
        sub     MAP_ROW                 ; (the engine adds its origin back)
        jr      c,mp_pt_direct          ; not in the map's rows (the engine does not clip): drawn as it is
        cp      MAP_ROWS
        jr      nc,mp_pt_direct
        ld      b,a
        call    asm_tile16_put          ; de = id, c = x, b = y
        jp      mp_poll
mp_pt_direct:
        call    __mz800_tile_draw_1bpp
        jp      mp_poll
mp_pt_other:                            ; art of the game's own: with its pens (swapped if inverse)
        pop     hl                      ; hl = the art
        ld      a,(mp_inv)
        or      a
        ld      a,(mp_pen)
        call    nz,mp_swap
        ld      d,a                     ; the pens
        ld      a,b
        sub     MAP_ROW                 ; from the engine's origin: a row above the map is a large one
        ld      b,a
        ld      a,d
        call    asm_tile_draw_art_attr  ; hl = art, c = x, b = y, a = the pens
        jp      mp_poll

; a = the pen byte with ink and paper swapped.  Uses d and e: the row and column are kept.
mp_swap:
        ld      d,a
        rlca
        rlca
        and     $0c                     ; the ink, as paper
        ld      e,a
        ld      a,d
        rrca
        rrca
        and     3                       ; the paper, as ink
        or      e
        ret

; keep the sound going while the map is drawn
mp_poll:
        IFDEF   HAVE_SOUND
        EXTERN  ay_poll
        jp      ay_poll                 ; (the sound's ticks go on while the map is drawn)
        ELSE
        ret
        ENDIF

; glyph: a = the character, b = column, c = row: draws it in the text colours (plane I the glyph, plane II its complement)
glyph:
        IFDEF   MZ_COUNT
        ld      hl,(ctr_glyph)
        inc     hl
        ld      (ctr_glyph),hl
        ENDIF
        cp      32
        jr      nc,gtext
        or      a                       ; a line piece of the boxes' frames: codes 1 to 6
        jr      z,gblank
        cp      7
        jr      nc,gblank
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,box - 8
        add     hl,de
        jr      gdraw
gtext:  sub     32
        cp      96
        jr      nc,gblank
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,font
        add     hl,de
        jr      gdraw
gblank: ld      hl,blank
gdraw:  push    hl                      ; the glyph
        ld      a,c
        call    mp_forget               ; the cell shows text now
        call    daddr
        pop     de
        push    hl
        ex      de,hl
        call    copy8rev                ; (the glyph copied, as for a cell)
        pop     hl
        in      a,($e0)
        push    hl
        ld      de,abuf
        ld      bc,40
        ld      a,$01
        out     ($cc),a
        call    pl_copy
        pop     hl
        ld      de,abuf
        ld      bc,40
        ld      a,$02
        out     ($cc),a
        call    pl_comp
        in      a,($e1)
        ret

; void plat_put(uint8_t col, uint8_t row, uint8_t ch) __smallc
_plat_put:
        push    ix
        ld      ix,0
        add     ix,sp
        ld      a,(ix+4)
        ld      b,(ix+8)
        ld      c,(ix+6)
        call    glyph
        pop     ix
        ret

; void plat_puts(uint8_t col, uint8_t row, const char *s) __smallc: (the row and column are kept in memory)
_plat_puts:
_plat_text_puts:
        push    ix
        ld      ix,0
        add     ix,sp
        ld      l,(ix+4)
        ld      h,(ix+5)
        ld      a,(ix+6)
        ld      (prow),a
        ld      a,(ix+8)
        ld      (pcol),a
puts1:  ld      a,(hl)
        or      a
        jr      z,putsx
        inc     hl
        push    hl
        ld      e,a
        ld      a,(pcol)
        ld      b,a
        inc     a
        ld      (pcol),a
        ld      a,(prow)
        ld      c,a
        ld      a,e
        call    glyph
        pop     hl
        jr      puts1
putsx:  pop     ix
        ret

        SECTION rodata_user
; The line pieces of the boxes' frames, pipes two pixels thick with rounded corners: 1 top left, 2 top right, 3 bottom left, 4 bottom right, 5 across, 6 down
; (the codes of BOX_TOP, BOX_BOTTOM and BOX_SIDE in plat_config.h)
box:    defb    $00,$00,$00,$0F,$1F,$18,$18,$18
        defb    $00,$00,$00,$F0,$F8,$18,$18,$18
        defb    $18,$18,$18,$1F,$0F,$00,$00,$00
        defb    $18,$18,$18,$F8,$F0,$00,$00,$00
        defb    $00,$00,$00,$FF,$FF,$00,$00,$00
        defb    $18,$18,$18,$18,$18,$18,$18,$18
font:   BINARY  "assets/font_8x8_bbc_system.bin"
        PUBLIC  _mz_icons
_mz_icons:                              ; the 14 tool icons: 4 cells of 8 bytes each, then the 56 colour bytes (tools/make_mk2_assets.py)
        BINARY  "assets/icons_mk2.bin"
blank:  defs    8

        SECTION code_driver
mp_inv: defb    0
mp_pen: defb    0

        SECTION bss_user
abuf:   defs    8
pcol:   defb    0
psb:    defw    0
psn:    defb    0
prow:   defb    0
mp_cache: defs  40 * MAP_ROWS * 2       ; what each map cell shows (40 x 19 words)
_mz_icon_state: defs 14                 ; how each icon was drawn (plat_mz800.c)
        IFDEF   MZ_COUNT
        PUBLIC  ctr_tile, ctr_glyph
ctr_tile:  defw 0
ctr_glyph: defw 0
        ENDIF
