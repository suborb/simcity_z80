; Sony SMC-777 platform (z88dk +smc777: a boot disc, the program at $0100): the game draws pictures and text itself.
;
; The screen is the 320x200 graphics mode: a nibble a pixel (the left pixel in the high nibble), 160 bytes a pixel row, so a game cell is 8x8
; pixels, four bytes wide.  The 32 KB of graphics RAM is not in the Z80's memory but behind I/O ports: OUT (C),A with C = $80 | the address's
; high byte (bits 8-14) and B its low byte.  A pixel row y of the text row r is at (y mod 8) * $1000 + r * 160 + the byte in the row, so the
; cell at row r, column c has its first line at r * 160 + c * 4 and the next lines $1000 on.  z88dk's tile backend (libsrc/target/smc777/tile/)
; draws the cells (a picture is eight lines of four bytes, the left byte first); the platform's own code reads and writes single bytes.
; The colours are the machine's digital ones, a nibble of blue 1, green 2 and red 4 (the pictures' colour numbers have red 2, green 4:
; tools/smc777_tiles.py, the planar cells and the library's glyph turn them about).
;
; The keyboard is an 8041's: port $1B has the status (bit 0: a key went down or repeats, bit 6: shift), port $1A the ASCII code.  The 60 Hz
; interrupt (port $21 bit 0 enables it) counts frames for plat_idle.
;
; Arguments are the game's C calling convention (smallc).  A cell's attribute is the Spectrum's: ink in bits 0-2, paper in 3-5.

        SECTION code_user
        EXTERN  _view_tile_art          ; picture n is at 8 * n from it

        defc    TEXT_ATTR = 7           ; white on black
        defc    MAP_ROW = 6             ; the map's cell rows: the only ones with a cache entry
        defc    MAP_ROWS = 19
        defc    PICS = 345              ; the map's pictures (tools/smc777_tiles.py)

; The baked map pictures: 32 bytes each
        SECTION rodata_user
mp_tiles:
        BINARY  "build/smc777/tiles4.bin"

; The font (96 glyphs from the space) and the 14 tool icons of the Amstrad CPC game (four cells each, see tools/extract_cpc_icons.py): plat_init
; copies them to the character generator's RAM (PCG, from $108: the glyph of the space, $100, stays blank), where the text is drawn from and
; mp_icon_fetch reads the icons, and the room they were in is the cache of what each map cell shows (40 x 19 words), which takes the first 1520
; bytes of the 1664.
mp_cache:
mp_store:
        BINARY  "assets/font_8x8_bbc_system.bin"
        BINARY  "assets/cpc_icons.bin"
        defc    STORE_SIZE = 768 + 896
        defc    STORE_END = $0108 + STORE_SIZE

; the mini map's two lines of a tile, from its colour (bit 3: dimmed to a checker)
mm_tab:
        defb    $00,$00, $11,$11, $44,$44, $55,$55, $22,$22, $33,$33, $66,$66, $77,$77
        defb    $00,$00, $10,$01, $40,$04, $50,$05, $20,$02, $30,$03, $60,$06, $70,$07

        SECTION code_user

; z88dk's tile engine (include/tile.h) draws the map's pictures: its 16 bit front end keeps the shadow of what each cell of the map shows (mp_cache, a word a cell:
; the picture's number, with bit 15 for the cursor's, or $FFFF), and its SMC-777 backend (libsrc/target/smc777/tile/) draws a cell that has changed from the
; pictures in mp_tiles (tile_art_table: 32 bytes each, eight lines of four, the left byte first).  What is made up as it is drawn (the cursor, the icons,
; text in colours) is a tile of 32 bytes in mp_cellbuf, which tile_draw_art draws (and forgets in the shadow), or a glyph the backend makes up.
        EXTERN  asm_tile16_put, asm_tile16_draw_art, asm_tile_glyph, __tile_vec
        EXTERN  __smc777_tile_draw, __smc777_tile_draw_art
        EXTERN  __tile16_shadow, __tile16_cols, __tile16_rows, __tile_ox, __tile_oy, __tile_wide, asm_tile_backend_install, __smc777_tile_backend

; a = row, b = col, de = 32 bytes (eight lines of four, the left byte first) drawn in the cell.  Uses all but IX.
mp_draw:
        ld      c,b
        sub     MAP_ROW                 ; from the engine's origin: a row above the map is a large one
        ld      b,a
        ex      de,hl
        jp      asm_tile16_draw_art

; The engine's draw: de = id (bit 15: the picture complemented, the cursor), c = x, b = y: the screen's
mp_tile_draw:
        bit     7,d
        jp      z,__smc777_tile_draw
        res     7,d
        push    bc
        ld      h,d
        ld      l,e
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 32 * n
        ld      de,mp_tiles
        add     hl,de
        ex      de,hl
        call    mp_cpl
        pop     bc
        ld      hl,mp_cellbuf
        jp      __smc777_tile_draw_art  ; (not tile_draw_art: the shadow says what it shows)

; a = row, b = col: hl and mp_scr = the cell's offset, row * 160 + col * 4.  Uses a, hl.
mp_scraddr:
        push    de
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; row * 32
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl                   ; row * 128
        add     hl,de                   ; row * 160
        ld      a,b
        add     a,a
        add     a,a                     ; col * 4 (under 160)
        ld      e,a
        ld      d,0
        add     hl,de
        ld      (mp_scr),hl
        pop     de
        ret

; void plat_put_tile(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr, uint8_t inverse) __smallc
; A map picture: art is _view_tile_art + 8 * n, drawn from mp_tiles (32 bytes a picture).  The attribute is not used; `inverse` draws the
; complement (the cursor).
        PUBLIC  _plat_put_tile
_plat_put_tile:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)                  ; inverse (0 or 1)
        inc     hl
        inc     hl
        inc     hl
        inc     hl                      ; (past the attribute)
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      b,(hl)                  ; row
        inc     hl
        inc     hl
        ld      c,(hl)                  ; col
        push    af
        ex      de,hl
        ld      de,_view_tile_art
        or      a
        sbc     hl,de                   ; 8 * n
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l                       ; n
        pop     af
        or      a
        ld      d,h
        ld      e,l
        jr      z,mp_t_id
        set     7,d                     ; the cursor: the same picture complemented, which is another id
mp_t_id:
        ld      a,b
        sub     MAP_ROW                 ; (the engine adds its origin back)
        jp      c,mp_tile_draw          ; not in the map's rows (the engine does not clip): drawn as it is
        cp      MAP_ROWS
        jp      nc,mp_tile_draw
        ld      b,a
        jp      asm_tile16_put          ; de = id, c = x, b = y

; mp_cellbuf = the complement of the 32 bytes at de.  Uses a, b, de, hl.
mp_cpl:
        ld      hl,mp_cellbuf
        ld      b,32
mp_cpl_lp:
        ld      a,(de)
        xor     $77
        ld      (hl),a
        inc     de
        inc     hl
        djnz    mp_cpl_lp
        ret

; a = row, b = col, c = inverse, de = 32 bytes (eight lines of four): drawn in the cell, or its complement.
mp_pl_go:
        bit     0,c
        jp      z,mp_draw
        push    af
        push    bc
        call    mp_cpl
        pop     bc
        pop     af
        ld      de,mp_cellbuf
        jp      mp_draw

; void mp_planar(uint8_t col, uint8_t row, const uint8_t *planes, uint8_t inverse) __smallc
; A cell from 24 bytes: a plane (blue, red, green) of eight lines after another (the complement if `inverse`).  Not cached: the icons are
; not in the map.
        PUBLIC  _mp_planar
_mp_planar:
        ld      hl,2
        add     hl,sp
        ld      c,(hl)                  ; inverse (0 or 1)
        inc     hl
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = the planes
        inc     hl
        ld      a,(hl)                  ; row
        inc     hl
        inc     hl
        ld      b,(hl)                  ; col
        push    af
        push    bc
        call    mp_expand
        pop     bc
        pop     af
        ld      de,mp_cellbuf2
        jr      mp_pl_go

; de = 24 bytes, a plane (blue, red, green) of eight lines after another: mp_cellbuf2 = the cell as drawn.  Uses all but IX.
mp_expand:
        push    ix
        push    de
        pop     ix
        ld      hl,mp_cellbuf2
        ld      a,8
        ex      af,af'
mp_x_ln:
        ld      b,(ix+0)                ; blue,
        ld      d,(ix+8)                ; red
        ld      e,(ix+16)               ; and green of the line
        inc     ix
        call    mp_x_byte
        call    mp_x_byte
        call    mp_x_byte
        call    mp_x_byte
        ex      af,af'
        dec     a
        jr      z,mp_x_done
        ex      af,af'
        jp      mp_x_ln
mp_x_done:
        pop     ix
        ret

; a byte of the line (two pixels, the left one in the high nibble) from the planes in b, d and e
mp_x_byte:
        xor     a
        sla     d
        rla
        sla     e
        rla
        sla     b
        rla                             ; red 4, green 2, blue 1
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        ld      c,a
        xor     a
        sla     d
        rla
        sla     e
        rla
        sla     b
        rla
        or      c
        ld      (hl),a
        inc     hl
        ret

; void mp_tile1(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr, uint8_t inverse) __smallc
; 8 bytes of art in the colours of attr (swapped if `inverse`): the icons, the bars.
        PUBLIC  _mp_tile1
_mp_tile1:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)
        inc     hl
        inc     hl
        ld      c,(hl)
        or      a
        call    nz,mp_swap
        ld      a,c
        and     $3F                     ; the colours
        ld      c,a
        inc     hl
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      a,(hl)
        inc     hl
        inc     hl
        ld      b,(hl)
        jr      mp_cell_nc

; hl = the cache entry of cell a = row, b = column; carry if the cell is not in the map.  Keeps a, b, c, de.
mp_entry:
        push    af
        push    de
        sub     MAP_ROW
        jr      c,mp_outside
        cp      MAP_ROWS
        jr      nc,mp_outside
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
mp_outside:
        pop     de
        pop     af
        scf
        ret

; The cell shows something the cache does not know: forget it.  Keeps a, b, c, de.
mp_forget:
        push    af
        dec     a
        cp      2
        jr      nc,mp_fg_no             ; rows 1 and 2, columns 0 to 27: the tool icons, which are no longer as they were drawn
        ld      a,b
        cp      28
        jr      nc,mp_fg_no
        push    hl
        srl     a
        ld      l,a
        ld      h,0
        ld      a,mp_istate % 256
        add     a,l
        ld      l,a
        ld      a,mp_istate / 256
        adc     a,h
        ld      h,a
        ld      (hl),0
        pop     hl
mp_fg_no:
        pop     af
        call    mp_entry
        ret     c
        ld      (hl),$FF
        inc     hl
        ld      (hl),$FF
        ret

; A glyph in a cell by the library's glyph slot (the screen's cells: the shadow is not touched, plat_map_forget says what a popup has covered).
; a = row, b = col, c = attribute, de = 8 bytes of art.
mp_cell:
mp_cell_nc:
        ex      de,hl                   ; hl = the art
        ld      e,a                     ; row
        ld      a,c                     ; the attribute
        ld      c,b                     ; col
        ld      b,e                     ; row
        jp      asm_tile_glyph

; void plat_text_attr(uint8_t col, uint8_t row, uint8_t n, uint8_t attr) __smallc
; Recolours n cells of text already drawn: the glyph is read back from the screen (where it was drawn white on black: a pixel is set if its
; nibble is) and drawn again in the attribute's ink and paper.
        PUBLIC  _plat_text_attr
_plat_text_attr:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)
        ld      (mp_ta + 3),a           ; attr
        inc     hl
        inc     hl
        ld      a,(hl)
        ld      (mp_ta),a               ; n
        inc     hl
        inc     hl
        ld      a,(hl)
        ld      (mp_ta + 1),a           ; row
        inc     hl
        inc     hl
        ld      a,(hl)
        ld      (mp_ta + 2),a           ; col
ta_cell:
        ld      a,(mp_ta + 2)
        ld      b,a
        ld      a,(mp_ta + 1)
        call    mp_scraddr
        ld      e,l                     ; the first line's B
        ld      a,h
        or      $80
        ld      c,a
        ld      hl,mp_g8
        ld      a,8
        ex      af,af'
ta_ln:
        ld      b,e
        ld      d,0
        call    ta_byte
        call    ta_byte
        call    ta_byte
        call    ta_byte
        ld      (hl),d
        inc     hl
        ld      a,c
        add     a,$10
        ld      c,a
        ex      af,af'
        dec     a
        jr      z,ta_read
        ex      af,af'
        jp      ta_ln
ta_read:
        ld      a,(mp_ta + 2)
        ld      b,a
        ld      a,(mp_ta + 1)
        ld      de,mp_g8
        ld      hl,mp_ta + 3
        ld      c,(hl)
        call    mp_cell_nc
        ld      hl,mp_ta + 2
        inc     (hl)
        ld      hl,mp_ta
        dec     (hl)
        jr      nz,ta_cell
        ret

; a byte of the screen line read back: two pixels of the glyph into d (the left byte first)
ta_byte:
        in      a,(c)
        cp      $10
        ccf
        rl      d                       ; the left pixel
        and     $0F
        cp      1
        ccf
        rl      d
        inc     b
        ret

; void plat_put_overlay(uint8_t col, uint8_t row, const uint8_t *art) __smallc
; The pixels set in 8 bytes of art, white, over the cell: a sprite.
        PUBLIC  _plat_put_overlay
_plat_put_overlay:
        ld      hl,2
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      a,(hl)
        inc     hl
        inc     hl
        ld      b,(hl)
        ld      (mp_src),de
        call    mp_forget
        call    mp_scraddr
        push    ix
        ld      ix,(mp_src)
        ld      a,l
        add     a,3
        ld      e,a                     ; the line's B: its last byte (IN and OUT use B as it is)
        ld      a,h
        or      $80
        ld      c,a
        ld      b,e
        ld      a,8
        ex      af,af'
mp_ov_ln:
        ld      d,(ix+0)
        inc     ix
        call    mp_ov_byte
        call    mp_ov_byte
        call    mp_ov_byte
        call    mp_ov_byte
        ld      b,e
        ld      a,c
        add     a,$10
        ld      c,a
        ex      af,af'
        dec     a
        jr      z,mp_ov_done
        ex      af,af'
        jp      mp_ov_ln
mp_ov_done:
        pop     ix
        ret

; a byte of the art line in d (two pixels, the right one first) ORed white into the screen byte at b
mp_ov_byte:
        rrc     d
        sbc     a,a
        and     $07
        ld      l,a
        rrc     d
        sbc     a,a
        and     $70
        or      l
        ld      l,a
        in      a,(c)
        or      l
        out     (c),a
        dec     b
        ret

; c = the attribute with ink and paper swapped.  Uses a, b.
mp_swap:
        ld      a,c
        and     7
        add     a,a
        add     a,a
        add     a,a
        ld      b,a                     ; the ink, as paper
        ld      a,c
        rrca
        rrca
        rrca
        and     7                       ; the paper, as ink
        or      b
        ld      c,a
        ret

; void plat_put_bitmap(uint8_t col, uint8_t row, const uint8_t *art) __smallc
; The 8 bytes of art, white on black.
        PUBLIC  _plat_put_bitmap
_plat_put_bitmap:
        ld      hl,2
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      a,(hl)
        inc     hl
        inc     hl
        ld      b,(hl)
        ld      c,TEXT_ATTR
        jp      mp_cell

; void plat_put(uint8_t col, uint8_t row, uint8_t ch) __smallc
; The character's glyph, white on black.
        PUBLIC  _plat_put
_plat_put:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)
        inc     hl
        inc     hl
        ld      c,(hl)
        inc     hl
        inc     hl
        ld      b,(hl)
        ; a = ch, b = col, c = row
mp_char:
        cp      32
        jr      nc,mp_ch_font
        ld      l,a                     ; a line piece for the boxes' frames: codes 1 to 6
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      de,mp_box - 8
        add     hl,de
        ex      de,hl
        ld      a,c
        ld      c,TEXT_ATTR
        jp      mp_cell
mp_ch_font:
        cp      ' '
        jp      z,mp_space
        push    bc                      ; the column and row
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; ch * 8
        ld      de,8                    ; the glyph is at $108 + (ch - 32) * 8
        add     hl,de
        ld      a,h
        or      $10
        ld      c,a
        ld      b,l
        ld      hl,mp_g8
        REPT    8
        in      a,(c)
        ld      (hl),a
        inc     hl
        inc     b
        ENDR
        pop     bc
        ld      de,mp_g8
        ld      a,c
        ld      c,TEXT_ATTR
        jp      mp_cell

; A space: b = col, c = row, a black cell (nothing to work out)
mp_space:
        ld      a,c
        call    mp_scraddr
        ld      e,l                     ; the first line's B
        ld      a,h
        or      $80
        ld      c,a
        ld      a,8
        ex      af,af'
mp_bk_ln:
        ld      b,e
        xor     a
        out     (c),a
        inc     b
        out     (c),a
        inc     b
        out     (c),a
        inc     b
        out     (c),a
        ld      a,c
        add     a,$10
        ld      c,a
        ex      af,af'
        dec     a
        ret     z
        ex      af,af'
        jr      mp_bk_ln

; void mp_icon_fetch(uint8_t *dest, uint8_t n) __smallc
; The 16 bytes of the icon cell n (0 to 55) from the PCG RAM.
        PUBLIC  _mp_icon_fetch
_mp_icon_fetch:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)
        inc     hl
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = dest
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      bc,$0108 + 96 * 8       ; the icons follow the font
        add     hl,bc
        ld      a,h
        or      $10
        ld      c,a
        ld      b,l
        ex      de,hl
        ld      d,16
mp_if:
        in      a,(c)
        ld      (hl),a
        inc     hl
        inc     b
        jr      nz,mp_if_nc
        inc     c
mp_if_nc:
        dec     d
        jr      nz,mp_if
        ret

; void plat_puts(uint8_t col, uint8_t row, const char *s) __smallc
; Stops at the right edge.
        PUBLIC  _plat_puts
        PUBLIC  _plat_text_puts
_plat_text_puts:
_plat_puts:
        ld      hl,2
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      c,(hl)
        inc     hl
        inc     hl
        ld      b,(hl)
mp_puts_next:
        ld      a,b
        cp      40
        ret     nc
        ld      a,(de)
        or      a
        ret     z
        inc     de
        push    de
        push    bc
        call    mp_char
        pop     bc
        pop     de
        inc     b
        jr      mp_puts_next

; void plat_init(void): the mode, the text layer blank, the frame interrupt
        PUBLIC  _plat_init
_plat_init:
        di
        xor     a
        out     ($20),a                 ; 80 column text over the 320x200 graphics
        out     ($23),a                 ; the border black
        ld      c,$08                   ; the text layer: attributes (no ink, a transparent paper),
        call    mp_fill_text
        ld      c,$00
        ld      a,' '                   ; and spaces
        call    mp_fill_text
        ld      a,(mp_up)
        or      a
        jr      nz,mp_up_done
        inc     a
        ld      (mp_up),a
        xor     a                       ; the blank glyph of the space
        ld      c,$11
        ld      b,8
mp_blank:
        dec     b
        out     (c),a
        jr      nz,mp_blank
        ld      hl,mp_store             ; the font and the icons to the PCG RAM
        ld      de,$0108
mp_pcg:
        ld      a,d
        or      $10
        ld      c,a
        ld      b,e
        ld      a,(hl)
        out     (c),a
        inc     hl
        inc     de
        ld      a,d
        cp      STORE_END / 256
        jr      nz,mp_pcg
        ld      a,e
        cp      STORE_END % 256
        jr      nz,mp_pcg
        ld      hl,mp_cache             ; the tile engine, as tile16_init sets it: the map's rows (the font and the icons have gone to the PCG RAM, and
        ld      (__tile16_shadow),hl    ; the room they were in is the shadow, which plat_clear fills)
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
        ld      hl,__smc777_tile_backend
        call    asm_tile_backend_install
        ld      hl,mp_tile_draw         ; the draw is ours, which calls the library's
        ld      (__tile_vec + 1),hl
        ld      hl,mp_tiles             ; tile_art_table(mp_tiles, 0, PICS): the pictures
        ld      de,0
        ld      bc,PICS
        call    __tile_vec + 3
        ld      a,195                   ; our frame interrupt (IM 1: the crt's jump to its own handler is replaced)
        ld      ($0038),a
        ld      hl,mp_isr
        ld      ($0039),hl
        ld      a,1
        out     ($21),a                 ; the frame interrupt on
mp_up_done:
        im      1
        ei
        ; fall into plat_clear

; void plat_clear(void): the 32 KB of graphics RAM to 0
        PUBLIC  _plat_clear
        PUBLIC  _plat_text_clear
_plat_text_clear:
_plat_clear:
        ld      c,$80
        xor     a
mp_clear_lp:
        ld      b,0
mp_cl:
        out     (c),a
        djnz    mp_cl
        inc     c
        jr      nz,mp_clear_lp
        ; fall into plat_map_forget

; void plat_map_forget(void): no cell of the map shows what the shadow says (text or pictures were drawn over it), and no icon is on the screen
        PUBLIC  _plat_map_forget
_plat_map_forget:
        ld      hl,mp_istate
        ld      de,mp_istate + 1
        ld      bc,13
        ld      (hl),0
        ldir
        ld      hl,mp_cache
        ld      de,mp_cache + 1
        ld      bc,40 * MAP_ROWS * 2 - 1
        ld      (hl),$FF
        ldir
        ret

; 2048 bytes of a to the text RAM: c = $00 for the characters, $08 for the attributes
mp_fill_text:
        ld      l,a
        ld      d,8
mp_ft_pg:
        ld      b,0
        ld      a,l
mp_ft:
        out     (c),a
        djnz    mp_ft
        inc     c
        dec     d
        jr      nz,mp_ft_pg
        ret

; The frame interrupt (the read of port $21 clears it)
mp_isr:
        push    af
        in      a,($21)
        push    hl
        ld      hl,(mp_vbl)
        inc     hl
        ld      (mp_vbl),hl
        pop     hl
        pop     af
        ei
        reti

; uint8_t plat_key(void): the key pressed since the last call, or 0.  The cursor keys are 8 left, 9 right, 10 down, 11 up (28 to 31 with
; shift: eight cells); letters are lower case.
        PUBLIC  _plat_key
_plat_key:
        in      a,($1B)
        ld      d,a                     ; the status
        ld      hl,0
        and     1
        ret     z
        in      a,($1A)
        cp      $80
        ret     nc                      ; (kana)
        ld      l,8
        cp      $16                     ; the cursor keys: $16 left, $19 right, $1C down, $17 up
        jr      z,mp_kc
        ld      l,9
        cp      $19
        jr      z,mp_kc
        ld      l,10
        cp      $1C
        jr      z,mp_kc
        ld      l,11
        cp      $17
        jr      z,mp_kc
        ld      l,a
        cp      'A'
        ret     c
        cp      'Z' + 1
        ret     nc
        or      $20                     ; letters in lower case
        ld      l,a
        ret
mp_kc:
        bit     6,d
        ret     z
        ld      a,l
        add     a,20                    ; 8 -> 28 left, 9 -> 29 right, 10 -> 30 down, 11 -> 31 up
        ld      l,a
        ret

; uint16_t plat_clock(void), void plat_idle(void): a count of the frames the game has waited for, and a wait for the next one (the frame
; interrupt's count changing, bounded in case it never comes)
        PUBLIC  _plat_clock
_plat_clock:
        ld      hl,(mp_clock)
        ret
        PUBLIC  _plat_idle
_plat_idle:
        ld      hl,(mp_clock)
        inc     hl
        ld      (mp_clock),hl
        ld      de,(mp_vbl)
        ld      bc,12000
mp_id:
        ld      hl,(mp_vbl)
        or      a
        sbc     hl,de
        ret     nz
        dec     bc
        ld      a,b
        or      c
        jr      nz,mp_id
        ret

        PUBLIC  _plat_flush
        PUBLIC  _plat_exit
_plat_flush:
_plat_exit:
        ret

; uint8_t plat_icon_same(uint8_t icon, uint8_t selected, uint8_t affordable) __smallc  (plat_icons.c, HAVE_ICON_CACHE)
; 1 if the icon was drawn like this and nothing has drawn over it since; else it is noted as drawn like this and the answer is 0.
        PUBLIC  _plat_icon_same
_plat_icon_same:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)                  ; affordable
        add     a,a
        ld      c,a
        inc     hl
        inc     hl
        ld      a,(hl)                  ; selected
        or      c
        or      4                       ; (on the screen)
        ld      c,a
        inc     hl
        inc     hl
        ld      e,(hl)                  ; the icon
        ld      d,0
        ld      hl,mp_istate
        add     hl,de
        ld      a,(hl)
        cp      c
        ld      (hl),c
        ld      hl,0
        ret     nz
        inc     l
        ret

; void plat_put_minirow(uint8_t ty, const uint8_t *colours, const uint8_t *base, uint8_t view) __smallc
; Draws tile row ty (0..95) of the mini map from its 96 colours (bit 0 blue, 1 red, 2 green), one a tile column.  A tile is 2 pixels wide and
; 2 lines high, so a row is 192 pixels (96 bytes) by two lines, lines 2 ty and 2 ty + 1, from the left of the screen.  base and view are not
; used: a tile of the city shown dim where a view has none comes in the colours as colour bit 3 (ui/game.c, HAVE_MINIMAP_FLAT_BASE), drawn
; as a checker.
        PUBLIC  _plat_put_minirow
_plat_put_minirow:
        ld      hl,6
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = the colours
        inc     hl
        ld      l,(hl)                  ; ty
        ld      a,l
        and     3
        rrca
        rrca
        rrca                            ; (ty mod 4) * 32: its two lines are 2 * (ty mod 4) pixel rows down the text row, $1000 each
        ld      b,a
        ld      a,l
        srl     a
        srl     a                       ; the text row
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; row * 32
        push    de
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,de                   ; row * 160
        pop     de
        ld      a,h
        or      $80
        add     a,b
        ld      c,a
        ld      b,l
        ld      (mm_dst),bc
        push    ix
        ld      ix,mm_buf
        ld      a,96
        ld      (mm_cnt),a
mm_t:
        ld      a,(de)
        inc     de
        and     15
        add     a,a
        ld      c,a
        ld      b,0
        ld      hl,mm_tab
        add     hl,bc
        ld      a,(hl)
        ld      (ix+0),a                ; the first line's byte,
        inc     hl
        ld      a,(hl)
        ld      (ix+96),a               ; and the second's
        inc     ix
        ld      hl,mm_cnt
        dec     (hl)
        jr      nz,mm_t
        pop     ix
        ld      bc,(mm_dst)
        ld      hl,mm_buf
        call    mm_wr96
        ld      bc,(mm_dst)
        ld      a,c
        add     a,$10
        ld      c,a
        ld      hl,mm_buf + 96
mm_wr96:
        ld      e,96
mm_w:
        ld      a,(hl)
        inc     hl
        out     (c),a
        inc     b
        jr      nz,mm_nc
        inc     c
mm_nc:
        dec     e
        jr      nz,mm_w
        ret

        SECTION bss_user
mm_buf:  defs   192                     ; the mini map row: two lines of 96 bytes, and (the two are never wanted at once) the cells being drawn:
        defc    mp_cellbuf = mm_buf         ; a cell as drawn
        defc    mp_cellbuf2 = mm_buf + 32   ; a cell expanded from its planes
mp_istate: defs 14                      ; how each icon was drawn: bit 0 selected, 1 affordable, 2 it is on the screen (0: not known)

        SECTION code_user
mp_up:   defb   0                       ; plat_init has run: our interrupt is in
mp_src:  defw   0                       ; the art being drawn
mp_scr:  defw   0                       ; the cell's offset
mp_clock: defw  0
mp_vbl:  defw   0                       ; the frames the interrupt has counted
mp_ta:   defs   4                       ; plat_text_attr: the count, the row, the column and the attribute
mp_g8:   defs   8                       ; plat_text_attr: the glyph read back
mm_dst:  defw   0                       ; the row's first line, as the port address
mm_cnt:  defb   0
; The line pieces of the boxes' frames, pipes two pixels thick with rounded corners: 1 top left, 2 top right, 3 bottom left, 4 bottom
; right, 5 across, 6 down (codes the frames' strings in plat_config.h have, below the space: mp_char takes them for these)
mp_box:
        defb    $00,$00,$00,$0F,$1F,$18,$18,$18
        defb    $00,$00,$00,$F0,$F8,$18,$18,$18
        defb    $18,$18,$18,$1F,$0F,$00,$00,$00
        defb    $18,$18,$18,$F8,$F0,$00,$00,$00
        defb    $00,$00,$00,$FF,$FF,$00,$00,$00
        defb    $18,$18,$18,$18,$18,$18,$18,$18
