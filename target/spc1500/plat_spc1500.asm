; Samsung SPC-1500 platform (z88dk +spc1500, all RAM: the program is at $0000):
; the game draws pictures and text itself.  Derived from the Sharp X1's
; (target/x1/plat_x1.asm):
; the SPC-1500's video is the X1's.
;
; The screen is the 40 column mode's graphics: three planes (blue, red, green: a
; Spectrum attribute's bit order) of 40 bytes a pixel row,
; 200 rows, 8 pixels a byte, so a game cell is 8x8 pixels, a byte wide.  The
; planes are not in the Z80's memory but behind I/O ports: OUT (C),A
; and IN A,(C) with B the high byte of the address.  Blue is at $4000, red at
; $8000 and green at $C000 (a plane is 16 KB); a pixel row y of
; the text row r is at (y mod 8) * $800 + r * 40 + column.  So the cell at
; offset o = row * 40 + col has its first line at $4000 + o and the
; next lines 8 on in the high byte; eight lines on is the next plane's first
; line, which lets 24 bytes (a baked picture: blue, red,
; green, eight lines each) go out in a row with B only ever incremented by 8.
;
; The keyboard is z88dk's (in_Inkey, which scans the matrix at I/O port
; $1900 + row), polled by plat_key, which makes the keys repeat itself.  There
; is no interrupt: the frames are the vertical blank bit (port $1A01 bit 7).
;
; Arguments are the game's C calling convention (smallc).  A cell's attribute is
; the Spectrum's: ink in bits 0-2, paper in 3-5.  A plane's
; byte for a line, from the picture g, is (g AND (ink XOR paper)) XOR paper,
; each of those a bit of the attribute made into a mask.

        SECTION code_user
        EXTERN  _font_8x8_bbc_system
        EXTERN  _view_tile_art          ; picture n is at 8 * n from it
        IFDEF   HAVE_SOUND
        EXTERN  ay_poll, ay_sync, ay_tick, snd_init
        ENDIF

        defc    TEXT_ATTR = 7           ; white on black
        defc    MAP_ROW = 6             ; the map's cell rows: the only ones with a cache entry
        defc    MAP_ROWS = 19

; The baked map pictures
        SECTION data_fcntl
mp_tiles:
        IFDEF   FINE_ZONE_LEVELS
        BINARY  "build/common/fine_tiles_640x200_3bpp.bin"
        ELSE
        BINARY  "build/common/tiles_640x200_3bpp.bin"
        ENDIF

; The 14 tool icons of the Amstrad CPC game: four cells each, see
; tools/extract_cpc_icons.py
        SECTION rodata_user
        PUBLIC  _mp_icons
_mp_icons:
        BINARY  "assets/cpc_icons.bin"

        SECTION code_user

; z88dk's tile engine (include/tile.h) draws the map's pictures: its 16 bit
; front end keeps the shadow of what each cell of the map shows (mp_cache, a
; word a cell: the picture's number, with bit 15 for the cursor's, or $FFFF),
; and its SPC-1500 backend (libsrc/target/spc1500/tile/) draws a cell that has
; changed from the pictures in mp_tiles (tile_art_table: 24 bytes each, blue,
; red and green planes of eight lines).  What is made up as it is drawn (the
; cursor, the icons, text in colours) is a tile of 24 bytes in mp_cellbuf, which
; tile_draw_art draws (and forgets in the shadow), or a glyph the backend makes
; up.
        EXTERN  asm_tile16_put, asm_tile16_draw_art, asm_tile_glyph, __tile_vec
        EXTERN  __spc1500_tile_draw, __spc1500_tile_draw_art
        EXTERN  __tile16_shadow, __tile16_cols, __tile16_rows, __tile_ox
        EXTERN  __tile_oy, __tile_wide, asm_tile_backend_install
        EXTERN  __spc1500_tile_backend
        IFDEF   FINE_ZONE_LEVELS
        defc    PICS = 471
        ELSE
        defc    PICS = 345
        ENDIF

; a = row, b = col, de = 24 bytes (blue, red, green: eight lines each) drawn in
; the cell.  Uses all but IX.
mp_draw:
        ld      c,b
        sub     MAP_ROW                 ; from the engine's origin: a row above the map is a large one
        ld      b,a
        ex      de,hl
        call    asm_tile16_draw_art
mp_snd:
        IFDEF   HAVE_SOUND
        jp      ay_poll                 ; (the sound's ticks go on while the screen is drawn)
        ELSE
        ret
        ENDIF

; The engine's draw: de = id (bit 15: the picture complemented, the cursor),
; c = x, b = y: the screen's
mp_tile_draw:
        bit     7,d
        jp      z,__spc1500_tile_draw
        res     7,d
        ld      h,d
        ld      l,e
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 8 * n
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,de                   ; 24 * n
        ld      de,mp_tiles
        add     hl,de
        ex      de,hl
        push    bc
        call    mp_cpl
        pop     bc
        ld      hl,mp_cellbuf
        jp      __spc1500_tile_draw_art ; (not tile_draw_art: the shadow says what it shows)

; a = row, b = col: hl and mp_scr = the cell's offset, row * 40 + col.  Uses a,
; hl.
mp_scraddr:
        push    de
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,de
        ld      e,b
        ld      d,0
        add     hl,de
        ld      (mp_scr),hl
        pop     de
        ret

; void plat_put_tile(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr,
; uint8_t inverse) __smallc
; A map picture: art is _view_tile_art + 8 * n, drawn from mp_tiles (24 bytes a
; picture).  The attribute is not used; `inverse` draws the complement (the
; cursor).
        PUBLIC  _plat_put_tile
_plat_put_tile:
        call    mp_snd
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

; a = row, b = col, c = inverse, de = 24 bytes: drawn in the cell, or its
; complement.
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

; mp_cellbuf = the complement of the 24 bytes at de.  Uses a, b, de, hl.
mp_cpl:
        ld      hl,mp_cellbuf
        ld      b,24
mp_cpl_lp:
        ld      a,(de)
        cpl
        ld      (hl),a
        inc     de
        inc     hl
        djnz    mp_cpl_lp
        ret

; void mp_planar(uint8_t col, uint8_t row, const uint8_t *planes, uint8_t
; inverse) __smallc
; A cell from 24 bytes: a plane (blue, red, green) of eight lines after another,
; as plat_put_tile draws the map's pictures (the complement if
; `inverse`).  Not cached: the icons are not in the map.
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
        jr      mp_pl_go

; void mp_tile1(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr,
; uint8_t inverse) __smallc
; 8 bytes of art in the colours of attr (swapped if `inverse`): the icons, the
; bars.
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

; hl = the cache entry of cell a = row, b = column; carry if the cell is not in
; the map.  Keeps a, b, c, de.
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

; The cell shows something the cache does not know: forget it.  Keeps a, b, c,
; de.
mp_forget:
        call    mp_entry
        ret     c
        ld      (hl),$FF
        inc     hl
        ld      (hl),$FF
        ret

; A glyph in a cell by the library's glyph slot (the screen's cells: the shadow
; is not touched, plat_map_forget says what a popup has covered).
; a = row, b = col, c = attribute, de = 8 bytes of art.
mp_cell:
mp_cell_nc:
        ex      de,hl                   ; hl = the art
        ld      e,a                     ; row
        ld      a,c                     ; the attribute
        ld      c,b                     ; col
        ld      b,e                     ; row
        call    asm_tile_glyph
        jp      mp_snd

; void plat_text_attr(uint8_t col, uint8_t row, uint8_t n, uint8_t attr)
; __smallc
; Recolours n cells of text already drawn: the glyph is read back from the blue
; plane (where it was drawn white) and drawn again in the
; attribute's ink and paper.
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
        ld      a,h
        or      $40
        ld      b,a
        ld      c,l
        ld      de,mp_g8
        REPT    8
        in      a,(c)
        ld      (de),a
        inc     de
        ld      a,b
        add     a,8
        ld      b,a
        ENDR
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
        ld      a,h
        or      $40
        ld      b,a
        ld      c,l
        call    mp_or8
        call    mp_or8
mp_or8:
        ld      de,(mp_src)
        REPT    8
        ld      a,(de)
        inc     de
        ld      l,a
        in      a,(c)
        or      l
        out     (c),a
        ld      a,b
        add     a,8
        ld      b,a
        ENDR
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
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; ch * 8
        ld      de,_font_8x8_bbc_system - 32 * 8
        add     hl,de
        ex      de,hl                   ; de = its glyph
        ld      a,c
        ld      c,TEXT_ATTR
        jp      mp_cell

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

; void plat_init(void): the screen mode, palette and blank text layer are the
; start-up code's (z88dk's crt0 calls spc1500_gfx_init before main); the sound's
; start-up, once, and the screen cleared
        PUBLIC  _plat_init
_plat_init:
        di                              ; (nothing here uses the interrupt)
        ld      a,(mp_up)
        or      a
        jr      nz,_plat_clear
        inc     a
        ld      (mp_up),a
        ld      hl,mp_cache             ; the tile engine, as tile16_init sets it: the map's rows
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
        ld      hl,__spc1500_tile_backend
        call    asm_tile_backend_install
        ld      hl,mp_tile_draw         ; the draw is ours, which calls the library's
        ld      (__tile_vec + 1),hl
        ld      hl,mp_tiles             ; tile_art_table(mp_tiles, 0, PICS): the pictures
        ld      de,0
        ld      bc,PICS
        call    __tile_vec + 3
        IFDEF   HAVE_SOUND
        call    snd_init
        ENDIF
        ; fall into plat_clear

; void plat_clear(void): the three planes to 0 (the whole of each 16 KB, whether
; or not the screen shows it)
        PUBLIC  _plat_clear
        PUBLIC  _plat_text_clear
_plat_text_clear:
_plat_clear:
        ld      bc,$4000
        xor     a
mp_clear_lp:
        REPT    16
        out     (c),a
        inc     c
        ENDR
        jr      nz,mp_clear_lp
        inc     b
        jr      nz,mp_clear_lp
        ; fall into plat_map_forget

; void plat_map_forget(void): no cell of the map shows what the cache says (text
; was drawn over it)
        PUBLIC  _plat_map_forget
_plat_map_forget:
        ld      hl,mp_cache
        ld      de,mp_cache + 1
        ld      bc,40 * MAP_ROWS * 2 - 1
        ld      (hl),$FF
        ldir
        ret

; uint8_t plat_key(void): the key pressed since the last call, or 0.  The
; library's in_Inkey gives the first key down (ASCII: shifted letters are
; capitals, the cursor keys 8 to 11, Return 13, Esc 27; Backspace, 12, is made
; the 8 of the line editor), and the codes from 128 (the function keys) are
; ignored.  Shift and a cursor key are the far cursor codes.  A key just
; pressed is returned at once and, if it stays down, again after 20 frames
; and every 3 on (frames counted by plat_idle).
        PUBLIC  _plat_key
        EXTERN  in_Inkey
        EXTERN  in_KeyPressed
_plat_key:
        call    in_Inkey                ; carry: no key, else hl = its code
        jr      c,mp_knone
        ld      a,l
        cp      $80
        jr      nc,mp_knone
        cp      12
        jr      nz,mp_k_bs
        ld      a,8
mp_k_bs:
        cp      8
        jr      c,mp_k_ns
        cp      12
        jr      nc,mp_k_ns
        push    af                      ; a cursor key: with shift, far
        ld      hl,$0200                ; IN_KEY_SCANCODE_SHIFT
        call    in_KeyPressed
        pop     de
        ld      a,d
        jr      nc,mp_k_ns
        add     a,20                    ; 8 -> 28 left, 9 -> 29 right, 10 -> 30 down, 11 -> 31 up
        jr      mp_k_ns
mp_knone:
        xor     a                       ; no key down
        ld      (mp_last),a
        ld      l,a
        ld      h,a
        ret
mp_k_ns:
        ld      hl,mp_last
        cp      (hl)
        jr      z,mp_krep
        ld      (hl),a                  ; a new key: reported now
        push    af
        ld      hl,(mp_clock)
        ld      de,20
        add     hl,de
        ld      (mp_rep),hl
        pop     af
        ld      l,a
        ld      h,0
        ret
mp_krep:                                ; still down: again when the deadline has passed
        ld      hl,(mp_clock)
        ld      de,(mp_rep)
        or      a
        sbc     hl,de
        jr      c,mp_kzero
        ld      hl,(mp_clock)
        ld      de,3
        add     hl,de
        ld      (mp_rep),hl
        ld      a,(mp_last)
        ld      l,a
        ld      h,0
        ret
mp_kzero:
        ld      hl,0
        ret

; uint16_t plat_clock(void), void plat_idle(void): a count of the frames the
; game has waited for, and a wait for the next one (the
; display's vertical blank bit, port $1A01 bit 7, each half bounded in case it
; is not what it seems)
        PUBLIC  _plat_clock
_plat_clock:
        ld      hl,(mp_clock)
        ret
        PUBLIC  _plat_idle
_plat_idle:
        ld      hl,(mp_clock)
        inc     hl
        ld      (mp_clock),hl
        IFDEF   HAVE_SOUND
        ld      de,3000                 ; the next frame: the sound's tick (bounded)
mp_vs0:
        push    de
        call    ay_sync
        pop     de
        jr      z,mp_vs_tick
        dec     de
        ld      a,d
        or      e
        jr      nz,mp_vs0
        ret
mp_vs_tick:
        jp      ay_tick
        ELSE
        ld      bc,$1A01
        ld      de,3000
mp_vs0:
        in      a,(c)
        rla
        jr      nc,mp_vs1
        dec     de
        ld      a,d
        or      e
        jr      nz,mp_vs0
mp_vs1:
        ld      de,3000
mp_vs2:
        in      a,(c)
        rla
        ret     c
        dec     de
        ld      a,d
        or      e
        jr      nz,mp_vs2
        ret
        ENDIF

        PUBLIC  _plat_flush
        PUBLIC  _plat_exit
_plat_flush:
_plat_exit:
        ret

; void plat_put_minirow(uint8_t ty, const uint8_t *colours, const uint8_t *base,
; uint8_t view) __smallc
; Draws tile row ty (0..95) of the mini map from its 96 colours (bit 0 blue, 1
; red, 2 green), one a tile column.  A tile is 2 pixels wide and
; 2 lines high, so a row is 192 pixels (24 bytes a plane) by two lines, lines 2
; ty and 2 ty + 1, from the left of the screen.  base and view
; are not used: a tile of the city shown dim where a view has none comes in the
; colours as colour bit 3 (ui/game.c, HAVE_MINIMAP_FLAT_BASE),
; drawn as a checker.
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
        add     a,a
        add     a,a
        add     a,a
        add     a,a                     ; (ty mod 4) * 16: its two lines are 2 * (ty mod 4) lines down the text row, $800 each
        ld      h,a
        ld      a,l
        srl     a
        srl     a                       ; the text row
        ld      l,a
        ld      a,h
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; row * 8
        ld      b,h
        ld      c,l
        add     hl,hl
        add     hl,hl                   ; row * 32
        add     hl,bc                   ; row * 40
        ld      b,a
        ld      c,0
        add     hl,bc                   ; + the line's $800s
        ld      (mm_dst),hl
        push    de
        ld      a,$AA                   ; the checker a tile of the base map (colour bit 3) is drawn in
        ld      (mm_pat),a
        ld      hl,mm_buf
        call    mm_pack3
        pop     de
        ld      a,$55                   ; the second line has the other half of it
        ld      (mm_pat),a
        call    mm_pack3
        ld      hl,mm_buf
        ld      (mm_src),hl
        ld      hl,(mm_dst)
        ld      a,h
        or      $40                     ; blue
        ld      h,a
        ld      (mm_dst),hl
        ld      a,3
mm_plane:
        ld      (mm_pn),a
        ld      bc,(mm_dst)
        ld      hl,(mm_src)
        call    mm_wr24                 ; the plane's first line,
        ld      hl,(mm_dst)
        ld      bc,$800
        add     hl,bc
        ld      b,h
        ld      c,l
        ld      hl,(mm_src)
        ld      de,72
        add     hl,de
        call    mm_wr24                 ; and the second, the other half of the checker
        ld      hl,(mm_src)
        ld      de,24
        add     hl,de
        ld      (mm_src),hl
        ld      hl,(mm_dst)
        ld      de,$4000
        add     hl,de
        ld      (mm_dst),hl
        ld      a,(mm_pn)
        dec     a
        jr      nz,mm_plane
        ret

; 24 bytes from hl to the I/O addresses from bc on
mm_wr24:
        ld      e,24
mm_w:
        ld      a,(hl)
        inc     hl
        out     (c),a
        inc     bc
        dec     e
        jr      nz,mm_w
        ret

; The three planes' 24 bytes each, from hl on, from the colours at de (kept: it
; is re-read for each plane, and de goes back)
mm_pack3:
        ld      c,1
mm_p3:
        push    de
        call    mm_pack
        pop     de
        sla     c
        ld      a,c
        cp      8
        jr      nz,mm_p3
        ret

; 24 bytes at hl from the 96 colours at de, for the plane of mask c: four tiles
; a byte, two bits each, the first in the high bits
mm_pack:
        ld      b,24
mm_pk:
        push    bc
        ld      b,0
        REPT    4
        ld      a,(de)
        inc     de
        call    mm_nib
        and     3
        sla     b
        sla     b
        or      b
        ld      b,a
        ENDR
        ld      (hl),b
        inc     hl
        pop     bc
        djnz    mm_pk
        ret

; a = $FF if the colour in a has the plane of mask c, else 0; a tile of the base
; map (bit 3 of the colour) gets the checker mm_pat of it
mm_nib:
        bit     3,a
        jr      nz,mm_dim
        and     c
        add     a,$FF
        sbc     a,a
        ret
mm_dim:
        and     c
        add     a,$FF
        sbc     a,a
        push    hl
        ld      hl,mm_pat
        and     (hl)
        pop     hl
        ret

        SECTION rodata_user

; What each map cell shows (40 x 19 words)
        SECTION bss_user
mp_cache: defs  40 * MAP_ROWS * 2

        SECTION code_user
mp_up:   defb   0                       ; plat_init has run
mp_src:  defw   0                       ; the art being drawn
mp_scr:  defw   0                       ; the cell's offset
mp_clock: defw  0
mp_last: defb   0                       ; the key plat_key last returned and that is still down
mp_rep:  defw   0                       ; the frame it repeats at
mp_ta:   defs   4                       ; plat_text_attr: the count, the row, the column and the attribute
mp_g8:   defs   8                       ; plat_text_attr: the glyph read back
mp_cellbuf: defs   24                      ; a cell's three planes as drawn
; The line pieces of the boxes' frames, pipes two pixels thick with rounded
; corners: 1 top left, 2 top right, 3 bottom left, 4 bottom
; right, 5 across, 6 down (codes the frames' strings in plat_config.h have,
; below the space: mp_char takes them for these)
mp_box:
        defb    $00,$00,$00,$0F,$1F,$18,$18,$18
        defb    $00,$00,$00,$F0,$F8,$18,$18,$18
        defb    $18,$18,$18,$1F,$0F,$00,$00,$00
        defb    $18,$18,$18,$F8,$F0,$00,$00,$00
        defb    $00,$00,$00,$FF,$FF,$00,$00,$00
        defb    $18,$18,$18,$18,$18,$18,$18,$18
mm_buf:  defs   144                     ; the mini map row: two lines of three planes, 24 bytes each
mm_pat:  defb   0                       ; the checker a tile of the base map is drawn in on this line
mm_dst:  defw   0                       ; the row's first line in the blue plane, as an I/O address
mm_src:  defw   0
mm_pn:   defb   0
