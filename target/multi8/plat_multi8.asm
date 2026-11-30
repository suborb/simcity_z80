; Mitsubishi Multi 8 platform (all-RAM mode, see -subtype=64k): the game draws pictures and text itself.
;
; The screen is three planes (blue, red, green: the bit order of a Spectrum attribute) of 80 bytes to a pixel row,
; 200 rows, 640 pixels across, and its pixels are twice as tall as they are wide.  The game's 8x8 cells are drawn
; with every pixel doubled across, so a cell is 16x8 hardware pixels, two bytes by eight rows, and the 40 columns
; fill the width.  A cell's first byte is
;     $8000 + row * 640 + col * 2          and the rest of its pixel rows are 80 bytes apart in each plane.
; The planes are paged in over $8000-$BFFF by port $2A (bits 0-3 are active low, one for each plane; bit 4 is set
; to see the planes and clear for the RAM underneath, where the uninitialised data lives), so nothing in
; $8000-$BFFF can be read or written while a plane is paged in: the routines' own variables are in the code section
; (at the end of this file), which is in the low RAM.  Interrupts are off (the startup code does that).
;
; Besides attribute cells it draws the map's pictures (plat_put_tile: baked in the machine's colours, no attributes), the
; sprites over them (plat_put_overlay) and the mini map's rows (plat_put_minirow: native pixels, written to the planes
; directly).  Each routine reads the keyboard when it is done (mp_keyscan).
;
; The routines take their arguments the way the game's C code passes them (smallc: first argument pushed first,
; the caller cleans up).  A cell is the Spectrum's: ink in attribute bits 0-2 and paper in 3-5.  A plane's byte
; for a pixel is its ink or paper state:
;     ink  paper     byte
;      1     0       the picture
;      0     1       its inverse
;      1     1       $FF
;      0     0       0
; (an inverted picture is the same with ink and paper swapped), so each of the three planes is drawn one of four
; ways, and planes drawn the same way are stored together: a store with several planes paged in goes to each.
; The picture is first doubled across into mp_pix with a table of the doubled halves of a byte (DBL, built by the tile library).

        SECTION code_user
        EXTERN  _font_8x8_bbc_system
        EXTERN  __port29_copy
        EXTERN  _view_tile_art          ; the engine's art table: picture n is at 8 * n from it

        defc    PORT_MEM = $2A
        defc    MEM_IDLE = $2F          ; the RAM under the screen (what z88dk's console calls vram_out)
        defc    MEM_ALL = $38           ; all three planes together (a store goes to each)
        defc    MEM_TEXT = $37          ; the text page
        defc    SCREEN = $8000
        defc    DBL = $F800             ; 512 bytes above the data: the doubled high nibble of a byte, then the low
        defc    DBL_HI = DBL / 256
        defc    MAP_ROW = 6             ; the map's cell rows: the only ones with an entry in the engine's shadow, mp_cache
        defc    MAP_ROWS = 19
        defc    TEXT_ATTR = 7           ; white on black

; The baked map pictures, in the image after the variables (so that those stay in the low RAM, which the code and the
; variables must while a plane is paged over $8000-$BFFF): the pictures are read only with the RAM under the planes paged in
        SECTION data_fcntl
        PUBLIC  mp_tiles                ; (the tests)
mp_tiles:
        IFDEF   FINE_ZONE_LEVELS
        BINARY  "build/common/fine_tiles_640x200_3bpp.bin"
        ELSE
        BINARY  "build/common/tiles_640x200_3bpp.bin"
        ENDIF
mp_tiles_end:

; The 14 tool icons of the Amstrad CPC game: four cells each, a cell 8 rows of two bytes (the pens' low and high bits), see
; tools/extract_cpc_icons.py
        SECTION rodata_user
        PUBLIC  _mp_icons
_mp_icons:
        BINARY  "assets/cpc_icons.bin"

        SECTION code_user

; z88dk's tile engine (include/tile.h) draws the cells of the map and everything else that is a picture: its 16 bit front end keeps the
; shadow of what each cell of the map shows (mp_cache, a word a cell: the picture's number, with bit 15 for the cursor's, or $FFFF), and its Multi 8 backend (the
; library's, which draws from the baked mp_tiles through the planes) draws a cell that has changed.  A picture's id is its number (the
; art is 8 * n from the engine's table).  The rest (the icons, text, bitmaps, sprites over a tile) is made up in mp_cellbuf, 24
; bytes like the others, and drawn with tile_draw_art, which draws it now and forgets the cell in the shadow.
;
; The routines that make a cell have the same names and registers in plat_pasopia7.asm and plat_pc88.asm:
;   mp_cellbuf          the cell being made: three planes (blue, red, green) of 8 bytes
;   mp_compose          de = 8 bytes of 1bpp art, c = attribute (ink bits 0-2, paper 3-5): the cell in mp_cellbuf
;   mp_fetch            hl = a picture's number: its three planes in mp_cellbuf
;   mp_load             hl = 24 bytes: mp_cellbuf gets them
;   mp_cpl              mp_cellbuf = its complement
;   mp_orsprite         hl = 8 bytes of sprite art: or'ed into each plane of mp_cellbuf
;   mp_draw             a = row, b = col: mp_cellbuf drawn in the cell
;   mp_cell             a = row, b = col, c = attribute, de = art: composed and drawn
;   mp_entry            a = row, b = col: hl = the shadow's entry; carry if it is not in the map
;   mp_tile_draw        the tile engine's draw slot: de = id (bit 15: the complement), c = x, b = y
        IFDEF   HAVE_SOUND
        EXTERN  snd_init, ay_poll
        ENDIF
        EXTERN  asm_tile16_put, asm_tile_draw_art, __tile_vec
        defc    MP_NTILES = (mp_tiles_end - mp_tiles) / 24      ; the pictures

; void plat_put_tile(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr, uint8_t inverse) __smallc
; One of the map's pictures: art points into the engine's art table, which says which (picture n is at _view_tile_art + 8 * n).  The
; attribute is not used.  `inverse` draws the complement, which is the cursor.
        PUBLIC  _plat_put_tile
_plat_put_tile:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)                  ; inverse
        inc     hl
        inc     hl
        inc     hl
        inc     hl                      ; (past the attribute)
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = art
        inc     hl
        ld      b,(hl)                  ; row
        inc     hl
        inc     hl
        ld      c,(hl)                  ; col
        push    af                      ; (the inverse flag)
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
        ld      e,l                     ; de = n
        jr      z,mp_t_id
        set     7,d                     ; the cursor: the same picture complemented, which is another id (mp_tile_draw)
mp_t_id:
        ld      a,b
        sub     MAP_ROW                 ; (the engine adds its origin back)
        jp      c,mp_tile_draw          ; not in the map's rows (the engine does not clip): drawn as it is
        cp      MAP_ROWS
        jp      nc,mp_tile_draw
        ld      b,a
        jp      asm_tile16_put          ; de = id, c = x, b = y

; void mp_planar(uint8_t col, uint8_t row, const uint8_t *planes, uint8_t inverse) __smallc
; A cell from 24 bytes: a plane (blue, red, green) of eight rows after another, as the map's pictures are (the complement if
; `inverse`): the icons.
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
        ex      de,hl
        call    mp_load
        pop     bc
        pop     af
        bit     0,c
        jr      z,mp_pl_draw
        push    af
        push    bc
        call    mp_cpl
        pop     bc
        pop     af
mp_pl_draw:
        jp      mp_draw

; hl = picture n: its three planes in mp_cellbuf.  Uses all but IX.
mp_fetch:
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,de                   ; 3 n
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 24 n
        ld      de,mp_tiles
        add     hl,de

; hl = 24 bytes: mp_cellbuf gets them.  Uses all but IX.
mp_load:
        ld      de,mp_cellbuf
        ld      bc,24
        ldir
        ret

; mp_cellbuf = its complement
mp_cpl:
        ld      hl,mp_cellbuf
        ld      b,24
mp_cpl_lp:
        ld      a,(hl)
        cpl
        ld      (hl),a
        inc     hl
        djnz    mp_cpl_lp
        ret

; hl = 8 bytes of sprite art: mp_cellbuf gets its pixels ORed in, in all three planes (white).  Uses all but IX.
mp_orsprite:
        ld      c,3
        ld      de,mp_cellbuf
mp_ov_pl:
        push    hl
        ld      b,8
mp_ov_b:
        ld      a,(de)
        or      (hl)
        ld      (de),a
        inc     hl
        inc     de
        djnz    mp_ov_b
        pop     hl
        dec     c
        jr      nz,mp_ov_pl
        ret

; a = row, b = col: mp_cellbuf drawn in the cell, now (and its shadow forgotten, as the map's rows are the engine's)
mp_draw:
        ld      c,b
        ld      b,a
        ld      (mp_last),bc            ; (the cell mp_cellbuf is of, if it is: see plat_put_overlay)
        ld      a,b
        sub     MAP_ROW                 ; from the engine's origin: a row above the map is a large one
        ld      b,a
        ld      hl,mp_cellbuf
        jp      asm_tile_draw_art

; The backend's draws, in front of the library's: the keyboard and the sound are looked at after each cell it draws (a redraw takes long
; enough for a short press to come and go between the game's own polls, and the sound's ticks go on while the screen is drawn)
        EXTERN  __multi8_tile_draw, __multi8_tile_draw_art
mp_tile_draw:                           ; de = id (bit 15: the picture complemented, the cursor), c = x, b = y: the screen's
        bit     7,d
        jr      nz,mp_td_inv
        call    __multi8_tile_draw
        jr      mp_after
mp_td_inv:
        res     7,d
        ld      h,d
        ld      l,e
        push    bc
        call    mp_fetch
        call    mp_cpl
        pop     bc
        ld      hl,mp_cellbuf
        call    __multi8_tile_draw_art  ; (not tile_draw_art: the shadow says what it shows)
        jr      mp_after
mp_art_draw:
        call    __multi8_tile_draw_art
mp_after:
        IFDEF   HAVE_SOUND
        call    ay_poll
        ENDIF
        jp      mp_keyscan

; void mp_tile1(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr, uint8_t inverse) __smallc
; The 8 bytes of art, in the colours of attr (ink and paper swapped if `inverse`): the icons.
        PUBLIC  _mp_tile1
_mp_tile1:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)                  ; inverse
        inc     hl
        inc     hl
        ld      c,(hl)                  ; attr
        or      a
        call    nz,mp_swap
        ld      a,c
        and     $3F
        ld      c,a
        inc     hl
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = art
        inc     hl
        ld      a,(hl)                  ; row
        inc     hl
        inc     hl
        ld      b,(hl)                  ; col

; The 8 bytes of art at de in the attribute c (ink in bits 0-2, paper in 3-5), drawn in the cell a = row, b = col
mp_cell:
        push    af
        push    bc
        call    mp_compose
        pop     bc
        pop     af
        jp      mp_draw

; The 8 bytes at de as three planes (the attribute c) in mp_cellbuf.  A plane is its art with ink or paper or both or
; neither set there: ((art xor x) and m) or o, with x = paper and not ink, m = ink xor paper, o = both.
mp_compose:
        push    ix                      ; (the C code's frame pointer: kept)
        ld      ix,mp_cx
        ld      hl,mp_cellbuf
        ld      b,3
mp_cm_pl:
        push    bc
        push    de
        ld      a,c
        and     1
        neg
        ld      b,a                     ; the ink: all ones if it is set in this plane
        ld      a,c
        rrca
        rrca
        rrca
        and     1
        neg
        ld      c,a                     ; the paper
        ld      a,b
        cpl
        and     c
        ld      (ix+0),a
        ld      a,b
        xor     c
        ld      (ix+1),a
        ld      a,b
        and     c
        ld      (ix+2),a
        ld      b,8
mp_cm_r:
        ld      a,(de)
        inc     de
        xor     (ix+0)
        and     (ix+1)
        or      (ix+2)
        ld      (hl),a
        inc     hl
        djnz    mp_cm_r
        pop     de
        pop     bc
        srl     c                       ; the next plane's ink and paper
        djnz    mp_cm_pl
        pop     ix
        ret

; hl = the shadow's entry for cell a = row, b = column; carry if it is not in the map.  Keeps a, b, c, de.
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

; Sample the keyboard: port 1 has bit 3 clear while a key is down and bit 7 set for shift, port 0 is the key's code.
; A key going down (or another coming down) is kept as the event for plat_key; nothing else is kept.  Uses a, c, hl.
mp_keyscan:
        in      a,(1)
        ld      c,a
        and     8
        jr      nz,mp_keyup
        in      a,(0)
        ld      hl,mp_held
        cp      (hl)
        ret     z                       ; the same key, still down
        ld      (hl),a
        ld      (mp_event),a
        ld      a,c
        ld      (mp_flags),a
        ret
mp_keyup:
        xor     a
        ld      (mp_held),a             ; no key is down: the next press is a new one
        ret

; uint16_t mp_key(void): the key pressed since the last call (its code in l, the flags in h), or 0 in l
        PUBLIC  _mp_key
_mp_key:
        call    mp_keyscan
        ld      hl,(mp_event)
        xor     a
        ld      (mp_event),a
        ret

; The address of the cell a = row, b = column in the planes, into mp_scr: row * 640 is (row * 5) << 7.  Uses a and hl.
mp_scraddr:
        ld      h,a
        add     a,a
        add     a,a
        add     a,h                     ; row * 5, which fits a byte, and row * 640 is that << 7
        rrca                            ; bit 7 = its low bit; bits 0-6 = the rest
        ld      l,a
        and     $7F
        or      $80                     ; SCREEN is $8000
        ld      h,a
        ld      a,l
        and     $80
        ld      l,a
        ld      a,b
        add     a,a                     ; col * 2, below $80
        or      l
        ld      l,a
        ld      (mp_scr),hl
        ret

; void plat_text_attr(uint8_t col, uint8_t row, uint8_t n, uint8_t attr) __smallc
; Recolours n cells of text already drawn (white on black): the cell's blue plane has the glyph, so it is read back (and the doubled
; pixels made single again) and drawn again in the attribute's ink and paper.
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
        call    mp_scraddr              ; (a = row, b = col)
        ld      a,$3E
        out     (PORT_MEM),a            ; the blue plane
        ld      hl,(mp_scr)
        ld      de,mp_art8
        ld      b,8
ta_rd:
        push    bc
        push    de
        ld      a,(hl)                  ; the left byte
        inc     hl
        ld      d,(hl)                  ; the right
        ld      c,0
        ld      b,4
ta_l:
        rla                             ; one pixel of each pair, the high nibble
        rl      c
        rla
        djnz    ta_l
        ld      a,d
        ld      b,4
ta_r:
        rla
        rl      c
        rla
        djnz    ta_r
        pop     de
        ld      a,c
        ld      (de),a
        inc     de
        ld      a,79
        add     a,l
        ld      l,a
        jr      nc,ta_nc
        inc     h
ta_nc:
        pop     bc
        djnz    ta_rd
        ld      a,MEM_IDLE
        out     (PORT_MEM),a
        ld      a,(mp_ta + 3)
        ld      c,a
        ld      a,(mp_ta + 2)
        ld      b,a
        ld      a,(mp_ta + 1)
        ld      de,mp_art8
        call    mp_cell
        ld      hl,mp_ta + 2
        inc     (hl)
        ld      hl,mp_ta
        dec     (hl)
        jr      nz,ta_cell
        ret

; void plat_put_overlay(uint8_t col, uint8_t row, const uint8_t *art) __smallc
; The pixels set in the 8 bytes of art, white, over what the cell shows: a sprite over its tile.  What the cell shows is the picture
; the shadow says (the cursor's is that picture complemented), or what was drawn last if that is this cell, or nothing.
        PUBLIC  _plat_put_overlay
_plat_put_overlay:
        ld      hl,2
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        ld      (mp_ov_art),de
        inc     hl
        ld      a,(hl)                  ; row
        inc     hl
        inc     hl
        ld      b,(hl)                  ; col
        ld      c,b
        ld      b,a
        ld      (mp_ov),bc              ; (c = col, b = row, as mp_last)
        ld      b,c                     ; mp_entry: a = row, b = col
        call    mp_entry
        jr      c,mp_ov_blank
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        ld      a,d
        and     e
        inc     a
        jr      z,mp_ov_blank           ; $FFFF
        ld      a,d
        and     $80                     ; the cursor: the picture complemented
        push    af
        res     7,d
        ex      de,hl                   ; hl = the picture's number
        call    mp_fetch
        pop     af
        or      a
        call    nz,mp_cpl
        jr      mp_ov_or
mp_ov_blank:
        ld      hl,(mp_ov)
        ld      de,(mp_last)
        or      a
        sbc     hl,de
        jr      z,mp_ov_or              ; it is what mp_cellbuf has
        ld      hl,mp_cellbuf
        ld      de,mp_cellbuf + 1
        ld      bc,23
        ld      (hl),0
        ldir
mp_ov_or:
        ld      hl,(mp_ov_art)
        call    mp_orsprite
        ld      bc,(mp_ov)              ; c = col, b = row
        ld      a,b
        ld      b,c
        jp      mp_draw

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
        ld      d,(hl)                  ; de = art
        inc     hl
        ld      a,(hl)                  ; row
        inc     hl
        inc     hl
        ld      b,(hl)                  ; col
        ld      c,TEXT_ATTR
        jp      mp_cell

; void plat_put(uint8_t col, uint8_t row, uint8_t ch) __smallc
; The character's 8x8 glyph from the console's font, white on black.
        PUBLIC  _plat_put
_plat_put:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)                  ; ch
        inc     hl
        inc     hl
        ld      c,(hl)                  ; row
        inc     hl
        inc     hl
        ld      b,(hl)                  ; col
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
        ld      a,c                     ; row
        ld      c,TEXT_ATTR
        jp      mp_cell

; void plat_puts(uint8_t col, uint8_t row, const char *s) __smallc
; Not past the right edge (column 39): it would wrap.
        PUBLIC  _plat_puts
        PUBLIC  _plat_text_puts
_plat_text_puts:
_plat_puts:
        ld      hl,2
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = s
        inc     hl
        ld      c,(hl)                  ; row
        inc     hl
        inc     hl
        ld      b,(hl)                  ; col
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


; void plat_init(void): the doubling table, the colour screen at 80 columns, the text page blank, then the pixels cleared
        PUBLIC  _plat_init
_plat_init:
        di
        EXTERN  __tile16_shadow, __tile16_cols, __tile16_rows, __tile_ox, __tile_oy, __tile_wide, __vram_in
        EXTERN  asm_tile_backend_install, __multi8_tile_backend, __multi8_tile_dbl_init
        ld      a,MEM_ALL               ; the planes paged in, as the library's mode 2 sets it (it is the console's variable, which we do not use)
        ld      (__vram_in),a
        call    __multi8_tile_dbl_init  ; the doubling table (at DBL: -pragma-export:__tile_double_table in the Makefile)
        ld      hl,mp_cache             ; the engine's state, as tile16_init sets it (that would select the console's backend as well):
        ld      (__tile16_shadow),hl    ; the map's rows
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
        ld      hl,__multi8_tile_backend
        call    asm_tile_backend_install
        ld      hl,mp_tile_draw         ; the draws are ours, which call the library's
        ld      (__tile_vec + 1),hl
        ld      hl,mp_art_draw
        ld      (__tile_vec + 22),hl
        ld      hl,mp_tiles             ; tile_art_table(mp_tiles, 0, pictures + the slot)
        ld      de,0
        ld      bc,MP_NTILES
        call    __tile_vec + 3
        IFDEF   HAVE_SOUND
        call    snd_init                ; (the sound's frame clock)
        ENDIF
        ld      a,(__port29_copy)
        and     $3F                     ; bit 7 clear: colour; bit 6 set: 80 columns
        or      $40
        ld      (__port29_copy),a
        out     ($29),a
        ld      a,6                     ; the CRT controller: 25 rows of 8 scan lines
        out     ($1C),a
        ld      a,25
        out     ($1D),a
        ld      a,9
        out     ($1C),a
        ld      a,7
        out     ($1D),a
        ld      a,MEM_TEXT
        out     (PORT_MEM),a
        ld      hl,SCREEN
        ld      de,SCREEN + 1
        ld      bc,80 * 25 - 1
        ld      (hl),32                 ; spaces, so no text shows over the pixels
        ldir
        ld      hl,SCREEN + $800
        ld      de,SCREEN + $801
        ld      bc,80 * 25 - 1
        ld      (hl),7
        ldir
        ; and clear the pixels

; void plat_clear(void): the three planes to 0 (a store with all three paged in goes to each)
        PUBLIC  _plat_clear
        PUBLIC  _plat_text_clear
_plat_text_clear:
_plat_clear:
        ld      a,MEM_ALL
        out     (PORT_MEM),a
        ld      hl,SCREEN
        ld      de,SCREEN + 1
        ld      bc,80 * 200 - 1
        ld      (hl),0
        ldir
        ld      a,MEM_IDLE
        out     (PORT_MEM),a
        ld      hl,mp_cache             ; and no cell shows what the shadow says
        ld      de,mp_cache + 1
        ld      bc,40 * MAP_ROWS * 2 - 1
        ld      (hl),$FF
        ldir
        ret

        IFDEF   HAVE_MINIMAP_ART
; void plat_put_minirow(uint8_t sy) __smallc
; Draws row sy (0..47) of the mini map from mm_row, which target/common/minimap_640x200_3bpp.asm has filled in: for each plane, its three
; lines of 48 bytes go to lines MM_LINE0 + 3 sy to + 2 of that plane, MM_BYTE bytes in from the left.  A tile is 4 pixels by
; 3 lines.
        EXTERN  _mm_row
        defc    MM_LINE0 = 52           ; the map is 144 lines, centred in the 152 below the status panel
        defc    MM_BYTE = 16            ; (80 - 48) / 2: centred
        PUBLIC  _plat_put_minirow
_plat_put_minirow:
        ld      hl,2
        add     hl,sp
        ld      l,(hl)                  ; sy
        ld      h,0
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 16 sy
        or      a
        sbc     hl,de                   ; 15 sy
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 240 sy: three lines of 80 bytes
        ld      de,SCREEN + MM_LINE0 * 80 + MM_BYTE
        add     hl,de
        ld      (mm_dst),hl
        ld      hl,_mm_row
        ld      (mm_src),hl
        xor     a
mm_art_pl:
        ld      (mm_msk),a              ; the plane: 0 blue, 1 red, 2 green
        ld      e,a
        ld      d,0
        ld      hl,mm_sel
        add     hl,de
        ld      a,(hl)
        out     (PORT_MEM),a            ; only this plane paged in
        ld      hl,(mm_src)
        ld      de,(mm_dst)
        ld      bc,48
        ldir
        ld      hl,(mm_dst)
        ld      de,80
        add     hl,de
        ex      de,hl
        ld      hl,(mm_src)
        ld      bc,48
        add     hl,bc
        ld      bc,48
        ldir
        ld      hl,(mm_dst)
        ld      de,160
        add     hl,de
        ex      de,hl
        ld      hl,(mm_src)
        ld      bc,96
        add     hl,bc
        ld      bc,48
        ldir
        ld      a,MEM_IDLE
        out     (PORT_MEM),a
        ld      hl,(mm_src)
        ld      de,144
        add     hl,de
        ld      (mm_src),hl
        ld      a,(mm_msk)
        inc     a
        cp      3
        jr      nz,mm_art_pl
        jp      mp_keyscan
mm_sel: defb    $3E, $3D, $3B           ; only the blue, red or green plane

        ELSE
; void plat_put_minirow(uint8_t ty, const uint8_t *colours, const uint8_t *base, uint8_t view) __smallc
; Draws tile row ty (0..95) of the mini map from its 96 colours (bit 0 blue, 1 red, 2 green), one a tile column.  A tile is a block
; 4 pixels wide and 2 lines high, so a row is 384 pixels (48 bytes a plane) by 2 lines, from line 2 ty, 8 bytes in (the picture's 24 cells
; start at column 4).  Each plane's 48 bytes are made from the colours (two tiles to a byte), then written to the row's two lines.
; base and view are not used: a tile of the city shown dim where a view has none comes in the colours as colour bit 3 (ui/game.c, HAVE_MINIMAP_FLAT_BASE).
        defc    MM_LINE0 = 0            ; 192 lines from the top of the screen
        defc    MM_BYTE = 8             ; column 4 of the 40, two bytes a cell: the picture and the sidebar are centred
        PUBLIC  _plat_put_minirow
_plat_put_minirow:
        ld      hl,6
        add     hl,sp
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = the colours
        inc     hl                      ; (the colours are at sp+6, the row at sp+8)
        ld      l,(hl)                  ; ty
        ld      h,0
        push    de
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,de                   ; 5 ty
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 160 ty: two lines of 80 bytes
        ld      de,SCREEN + MM_LINE0 * 80 + MM_BYTE
        add     hl,de
        ld      (mm_dst),hl
        ld      a,$AA                   ; the checker a tile of the base map (colour bit 3) is drawn in
        ld      (mm_pat),a
        pop     de
        ld      hl,mm_buf
        call    mm_pack3
        ld      a,$55                   ; the second line has the other half of it
        ld      (mm_pat),a
        call    mm_pack3
        ld      hl,mm_buf
        ld      (mm_src),hl
        ld      a,1
mm_plane:
        ld      (mm_msk),a
        cpl
        and     7
        or      $38
        out     (PORT_MEM),a            ; only this plane paged in
        ld      de,(mm_dst)             ; the plane's 48 bytes to the first line, the other half of the checker to the second (nothing is read back)
        ld      hl,(mm_src)
        ld      bc,48
        ldir
        ld      hl,80
        ld      de,(mm_dst)
        add     hl,de
        ex      de,hl
        ld      hl,(mm_src)
        ld      bc,144
        add     hl,bc
        ld      bc,48
        ldir
        ld      hl,(mm_src)
        ld      de,48
        add     hl,de
        ld      (mm_src),hl
        ld      a,(mm_msk)
        add     a,a
        cp      8
        jr      nz,mm_plane
        ld      a,MEM_IDLE
        out     (PORT_MEM),a
        jp      mp_keyscan

; The three planes' 48 bytes each, from hl on, from the colours at de (kept)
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

; 48 bytes at hl from the 96 colours at de: for the plane of mask c, a byte is a nibble of ones for a tile that has
; the plane in its colour, then one for the next tile.  de goes on 96.
mm_pack:
        ld      b,48
mm_pk:
        ld      a,(de)
        inc     de
        call    mm_nib
        and     $F0
        ld      (hl),a
        ld      a,(de)
        inc     de
        call    mm_nib
        and     $0F
        or      (hl)
        ld      (hl),a
        inc     hl
        djnz    mm_pk
        ret

; a = $FF if the colour in a has the plane of mask c, else 0; a tile of the base map (bit 3 of the colour) gets the checker mm_pat of it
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

        ENDIF

; void plat_exit(void)
        PUBLIC  _plat_exit
_plat_exit:
        ret

; The doubled four pixels of each nibble
        SECTION rodata_user

; What each cell shows (40 x 25 of three bytes), in the RAM under the screen: only looked at with that RAM paged in
        SECTION bss_user
mp_cache: defs  40 * MAP_ROWS * 2

; The cell in hand, in the low RAM (see the top).  These are in the code section, not data_user: the program's initialised
; data is placed after the code and the strings, and grows over $8000 as the program does; the planes page over that.
        SECTION code_user
; The line pieces of the boxes' frames, pipes two pixels thick with rounded corners: 1 top left, 2 top right, 3 bottom left, 4 bottom
; right, 5 across, 6 down (codes the frames' strings in plat_config.h have, below the space: mp_char takes them for these)
mp_box:
        defb    $00,$00,$00,$0F,$1F,$18,$18,$18
        defb    $00,$00,$00,$F0,$F8,$18,$18,$18
        defb    $18,$18,$18,$1F,$0F,$00,$00,$00
        defb    $18,$18,$18,$F8,$F0,$00,$00,$00
        defb    $00,$00,$00,$FF,$FF,$00,$00,$00
        defb    $18,$18,$18,$18,$18,$18,$18,$18
mp_ta:   defs   4                       ; plat_text_attr: the count, the row, the column and the attribute
mp_cellbuf: defs   24                      ; a cell made up as it is drawn (the cursor, the icons, text, a sprite over a tile): three planes
mp_art8: defs   8                       ; the art read back by plat_text_attr
mp_cx:   defs   3                       ; mp_compose's masks
mp_last: defw   0                       ; the cell mp_cellbuf was last drawn in (c = col, b = row)
mp_ov:   defw   0                       ; plat_put_overlay's cell and art
mp_ov_art: defw 0
mp_scr:  defw   0
mp_held: defb   0                       ; the code of the key that is down, or 0
mp_event: defb  0                       ; the key pressed since plat_key last looked, or 0 ...
mp_flags: defb  0                       ; ... and the flags (bit 7: shift) when it was
mm_buf:  defs   288                     ; the flat-colour mini map row's three planes, 48 bytes each (the art mode has mm_row)
mm_pat:  defb   0                       ; the checker a tile of the base map is drawn in on this line: $AA, or $55 on the middle one
mm_dst:  defw   0                       ; where the row's first line starts in a plane
mm_msk:  defb   0                       ; the plane being written: 1, 2 or 4
mm_src:  defw   0                       ; its 48 bytes
