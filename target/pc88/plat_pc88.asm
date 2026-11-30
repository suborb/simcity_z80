; NEC PC-8801 platform (all-RAM mode, +pc88 -subtype=disk): the game draws pictures and text itself.
;
; The screen is three planes (blue, red, green: a Spectrum attribute's bit order) of 80 bytes a pixel row, 200 rows, with
; pixels twice as tall as wide.  A game cell is 8x8 with every pixel doubled across: two bytes by eight rows, 40 columns.
; A cell's first byte is $C000 + row * 640 + col * 2, and its rows are 80 bytes apart.  The planes are paged in over
; $C000-$FFFF, so nothing there can be used while one is: the placer's variables are in the low RAM (end of this file).
; Interrupts are off.
;
; Every PC-8801 pages the planes in one at a time (ports $5C-$5E, $5F for the RAM).  The V2 machines also have an ALU:
; with port $32 bit 6 and port $35 bit 7 one store reaches all three planes, and port $34 says what it does to each (set the
; stored byte's pixels, clear them, or nothing).  Text, solid cells, sprites and clearing use it; the map's pictures, which
; have a colour a pixel, are written a plane at a time on both.  pc88_v2mode() (z88dk: the DIP switch) says whether there is an ALU, once, in plat_init.
;
; Each drawing routine looks at the keyboard now and then (mp_poll).  Arguments are the game's C calling convention (smallc).
; A cell's attribute is the Spectrum's: ink in bits 0-2, paper in 3-5.  A plane's byte for a pixel row:
;     ink  paper     byte
;      1     0       the picture
;      0     1       its inverse
;      1     1       $FF
;      0     0       0
; The picture is doubled across with a table (mp_dbl_init) first.

        SECTION code_user
        EXTERN  _font_8x8_bbc_system
        EXTERN  _view_tile_art          ; picture n is at 8 * n from it
        EXTERN  _pc88_v2mode

        defc    PLANE0 = $5C            ; blue; red is $5D and green $5E
        defc    PLANE_OFF = $5F         ; the RAM again
        defc    PORT_MODE = $32         ; bit 6: the ALU
        defc    PORT_ALU = $34          ; what a store does to each plane
        defc    PORT_GAM = $35          ; bit 7: the screen is paged in
        defc    SCREEN = $C000
        IFDEF   DBL_AT                  ; (the test has the screen in flat memory)
        defc    DBL = DBL_AT
        ELSE
        defc    DBL = $B100             ; 512 bytes, low RAM: pictures are drawn with a plane paged in
        ENDIF
        defc    DBL_HI = DBL / 256
        defc    TEXT_ATTR = 7           ; white on black
        defc    MAP_ROW = 6             ; the map's cell rows: the only ones with a cache entry
        defc    MAP_ROWS = 19

; The baked map pictures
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

; ALU and screen on and off (mp_mode is port $32 with the ALU off).  Uses a.
mp_alu_on:
        ld      a,(mp_mode)
        or      $40
        out     (PORT_MODE),a
        ld      a,$80
        out     (PORT_GAM),a
        ret
mp_alu_off:
        xor     a
        out     (PORT_GAM),a
        ld      a,(mp_mode)
        out     (PORT_MODE),a
        ret

; z88dk's tile engine (include/tile.h) draws the map's pictures: its 16 bit front end keeps the shadow of what each cell of the map shows (mp_cache, a word a
; cell: the picture's number, with bit 15 for the cursor's, or $FFFF), and its doubled PC-8801 backend (40 columns of two bytes, the pixels doubled across by the
; table at DBL) draws a cell that has changed, from mp_tiles.  The cursor and the icons are cells of 24 bytes made in mp_cellbuf and drawn with tile_draw_art, which
; forgets the cell in the shadow.  Text, solids, the clear and the sprites stay as they were: they use the ALU on a V2 and go a plane at a time on a V1.
;
; The routines that make a cell have the same names and registers in plat_multi8.asm and plat_pasopia7.asm:
;   mp_cellbuf          the cell being made: three planes (blue, red, green) of 8 bytes
;   mp_fetch            hl = a picture's number: its three planes in mp_cellbuf
;   mp_load             hl = 24 bytes: mp_cellbuf gets them
;   mp_cpl              mp_cellbuf = its complement
;   mp_draw             a = row, b = col: mp_cellbuf drawn in the cell
;   mp_cell             a = row, b = col, c = attribute, de = art: drawn in the colours
;   mp_entry            a = row, b = col: hl = the shadow's entry; carry if it is not in the map
;   mp_tile_draw        the tile engine's draw slot: de = id (bit 15: the complement), c = x, b = y
; (mp_cellx2 is the 8 bytes of art doubled across, 16 bytes, for the ALU.)
        EXTERN  asm_tile16_put, asm_tile_draw_art, __tile_vec
        EXTERN  __pc88_tile_draw_x2, __pc88_tile_draw_art_x2
        defc    MP_NTILES = (mp_tiles_end - mp_tiles) / 24      ; the pictures

; void plat_put_tile(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr, uint8_t inverse) __smallc
; A map picture: art is _view_tile_art + 8 * n, drawn from mp_tiles (24 bytes: a plane of eight rows after another).  The
; attribute is not used; `inverse` draws the complement (the cursor).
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

; The engine's draws, in front of the library's: the keyboard is looked at after each cell
mp_tile_draw:                           ; de = id (bit 15: the picture complemented, the cursor), c = x, b = y: the screen's
        bit     7,d
        jr      nz,mp_td_inv
        call    __pc88_tile_draw_x2
        jp      mp_poll
mp_td_inv:
        res     7,d
        ld      h,d
        ld      l,e
        push    bc
        call    mp_fetch
        call    mp_cpl
        pop     bc
        ld      hl,mp_cellbuf
        call    __pc88_tile_draw_art_x2 ; (not tile_draw_art: the shadow says what it shows)
        jp      mp_poll
mp_art_draw:
        call    __pc88_tile_draw_art_x2
        jp      mp_poll

; void mp_planar(uint8_t col, uint8_t row, const uint8_t *planes, uint8_t inverse) __smallc
; A cell from 24 bytes: a plane (blue, red, green) of eight rows after another, as plat_put_tile draws the map's pictures
; (the complement if `inverse`).  Not cached: the icons are not in the map.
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

; a = row, b = col: mp_cellbuf drawn in the cell, now (and its shadow forgotten, as the map's rows are the engine's)
mp_draw:
        ld      c,b
        sub     MAP_ROW                 ; from the engine's origin: a row above the map is a large one
        ld      b,a
        ld      hl,mp_cellbuf
        jp      asm_tile_draw_art

; Page in plane a.  Uses a, c.
mp_plane:
        add     a,PLANE0
        ld      c,a
        out     (c),a
        ret

; void mp_tile1(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr, uint8_t inverse) __smallc
; 8 bytes of art in the colours of attr (swapped if `inverse`): the icons.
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
        call    mp_forget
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
        call    mp_entry
        ret     c
        ld      (hl),$FF
        inc     hl
        ld      (hl),$FF
        ret

; Other drawing in a cell: the cache no longer applies
mp_cell:
        call    mp_forget
mp_cell_nc:
        call    mp_scraddr
        ld      a,c
        ld      (mp_attr),a
        rrca                            ; ink == paper: a plain fill, with no picture to draw
        rrca
        rrca
        xor     c
        and     7
        jr      z,mp_solid
        call    mp_double               ; the picture doubled across, into mp_cellx2
mp_draw_pix:
        ld      a,(mp_v2)
        or      a
        jr      z,mp_planes
        ; with the ALU: the picture's pixels set to the ink, then the others cleared to the paper
        call    mp_alu_on
        ld      a,(mp_attr)
        and     7
        out     (PORT_ALU),a
        ld      hl,(mp_scr)
        ld      de,mp_cellx2
        ld      bc,79
        call    mp_rows_copy
        ld      a,(mp_attr)
        rrca
        rrca
        rrca
        and     7
        out     (PORT_ALU),a
        ld      hl,(mp_scr)
        ld      de,mp_cellx2
        ld      bc,79
        call    mp_rows_cpl
mp_alu_end:
        call    mp_alu_off
        jp      mp_poll

; A cell of one colour: one ALU store; without it mp_planes (each plane is all ones or zeros)
mp_solid:
        ld      a,(mp_v2)
        or      a
        jr      z,mp_planes
        call    mp_alu_on
        ld      a,(mp_attr)
        and     7
        out     (PORT_ALU),a
        ld      hl,(mp_scr)
        ld      bc,79
        call    mp_rows_ones
        jr      mp_alu_end

; Each plane is drawn one of four ways by its ink and paper bits: mp_k[plane] = ink | paper << 1
mp_planes:
        ld      hl,mp_k
        ld      a,(mp_attr)
        ld      c,a
        ld      b,3
mp_pl_k:
        ld      a,c
        and     1
        ld      d,a                     ; the ink bit
        ld      a,c
        rrca
        rrca
        and     2                       ; the paper bit (bit 3 of the attribute)
        or      d
        ld      (hl),a
        inc     hl
        srl     c                       ; the next plane's bits
        djnz    mp_pl_k
        xor     a
mp_pl_d:
        ld      (mp_pn),a
        ld      e,a
        ld      d,0
        ld      hl,mp_k
        add     hl,de
        ld      a,(hl)                  ; how this plane is drawn
        add     a,a
        ld      e,a
        ld      hl,mp_ways
        add     hl,de
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; de = the routine
        ld      hl,mp_pl_next
        push    hl                      ; where it returns to
        push    de
        ld      a,(mp_pn)
        call    mp_plane
        ld      hl,(mp_scr)
        ld      de,mp_cellx2
        ld      bc,79
        ret                             ; into the routine
mp_pl_next:
        ld      a,(mp_pn)
        inc     a
        cp      3
        jr      nz,mp_pl_d
        xor     a
        out     (PLANE_OFF),a
        ; fall into mp_poll

; Every 16th call scans the keyboard (a scan costs 11 port reads).  Uses a, and bc, de, hl when it scans.
mp_poll:
        ld      a,(mp_tick)
        inc     a
        ld      (mp_tick),a
        and     15
        ret     nz

; Scan the keyboard matrix (ports 1-10, a bit a key, 0 = down; only the keys in mp_kmask): the lowest key of the first row
; with one down.  A key coming down is kept as the event for plat_key.  Uses a, bc, de, hl.
mp_keyscan:
        ld      hl,mp_kmask
        ld      c,1
mp_ks_row:
        in      a,(c)
        cpl
        and     (hl)
        jr      nz,mp_ks_down
        inc     hl
        inc     c
        ld      a,c
        cp      11
        jr      c,mp_ks_row
        xor     a
        ld      (mp_held),a             ; none down
        ret
mp_ks_down:
        ld      b,0                     ; its bit
mp_ks_bit:
        rrca
        jr      c,mp_ks_found
        inc     b
        jr      mp_ks_bit
mp_ks_found:
        ld      a,c
        add     a,a
        add     a,a
        add     a,a
        add     a,b                     ; row * 8 + bit
        ld      e,a
        ld      d,0
        ld      hl,mp_ktab
        add     hl,de
        ld      a,(hl)
        ld      hl,mp_held
        cp      (hl)
        ret     z                       ; the same key, still down
        ld      (hl),a
        ld      b,a
        in      a,(8)                   ; row 8, bit 6: shift
        and     $40
        jr      nz,mp_ks_ev
        ld      a,b                     ; shift: cursor keys go eight cells (28-31), ; is +
        cp      ';'
        jr      nz,mp_ks_cur
        ld      b,'+'
        jr      mp_ks_ev
mp_ks_cur:
        sub     8
        cp      4
        jr      nc,mp_ks_ev
        ld      a,b
        add     a,20
        ld      b,a
mp_ks_ev:
        ld      a,b
        ld      (mp_event),a
        ret

; uint8_t plat_key(void): the key pressed since the last call, or 0, in the game's codes (letters lower case).
        PUBLIC  _plat_key
_plat_key:
        call    mp_keyscan
        ld      a,(mp_event)
        ld      l,a
        ld      h,0
        xor     a
        ld      (mp_event),a
        ret

; The keys looked at, rows 1 to 10
mp_kmask:
        defb    $88                     ; row 1: keypad + and RETURN
        defb    $FF,$FF,$FF,$FF,$FF,$FF ; rows 2 to 7: @ A-Z [ \ ] ^ - 0-9 : ; , . / _
        defb    $06                     ; row 8: cursor up and right
        defb    $C0                     ; row 9: space and escape
        defb    $26                     ; row 10: cursor down and left, keypad -
; and what they are (row * 8 + bit)
mp_ktab:
        defs    8
        defb    0,0,0,'+',0,0,0,13
        defb    '@','a','b','c','d','e','f','g'
        defb    'h','i','j','k','l','m','n','o'
        defb    'p','q','r','s','t','u','v','w'
        defb    'x','y','z','[',92,']','^','-'
        defb    '0','1','2','3','4','5','6','7'
        defb    '8','9',':',';',',','.','/','_'
        defb    0,11,9,0,0,0,0,0
        defb    0,0,0,0,0,0,' ',27
        defb    0,10,8,0,0,'-',0,0

; Draw the cell one way: hl = the cell, de = mp_cellx2, bc = 79 (80 less the byte stepped over)
mp_rows_zero:
        REPT    8
        ld      (hl),0
        inc     hl
        ld      (hl),0
        add     hl,bc
        ENDR
        ret
mp_rows_ones:
        REPT    8
        ld      (hl),$FF
        inc     hl
        ld      (hl),$FF
        add     hl,bc
        ENDR
        ret
mp_rows_copy:
        REPT    8
        ld      a,(de)
        ld      (hl),a
        inc     de
        inc     hl
        ld      a,(de)
        ld      (hl),a
        inc     de
        add     hl,bc
        ENDR
        ret
mp_rows_cpl:
        REPT    8
        ld      a,(de)
        cpl
        ld      (hl),a
        inc     de
        inc     hl
        ld      a,(de)
        cpl
        ld      (hl),a
        inc     de
        add     hl,bc
        ENDR
        ret
mp_ways:
        defw    mp_rows_zero, mp_rows_copy, mp_rows_cpl, mp_rows_ones

; mp_scr = the address of cell a = row, b = column: row * 640 is (row * 5) << 7.  Uses a, hl.
mp_scraddr:
        ld      h,a
        add     a,a
        add     a,a
        add     a,h                     ; row * 5
        rrca                            ; bit 7 = its low bit
        ld      l,a
        and     $7F
        or      SCREEN / 256            ; (the rest is below $40)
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

; The 8 bytes at de doubled across into mp_cellx2.  Uses a, bc, de, hl.
mp_double:
        ld      hl,mp_cellx2
        REPT    8
        ld      a,(de)
        inc     de
        ld      c,a
        ld      b,DBL_HI
        ld      a,(bc)                  ; the high nibble, doubled: the left byte
        ld      (hl),a
        inc     hl
        inc     b
        ld      a,(bc)                  ; the low nibble: the right byte
        ld      (hl),a
        inc     hl
        ENDR
        ret

; void plat_text_attr(uint8_t col, uint8_t row, uint8_t n, uint8_t attr) __smallc
; Recolours n cells of text already drawn (white on black): the cell's blue plane has the glyph (all three have), so it is read back
; and drawn again in the attribute's ink and paper.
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
        ld      hl,mp_ta + 3
        ld      c,(hl)
        call    mp_forget
        call    mp_scraddr              ; (a = row, b = col)
        xor     a
        call    mp_plane                ; the blue plane
        ld      hl,(mp_scr)
        ld      de,mp_cellx2
        ld      b,8
ta_rd:
        ld      a,(hl)
        ld      (de),a
        inc     hl
        inc     de
        ld      a,(hl)
        ld      (de),a
        inc     de
        ld      a,79
        add     a,l
        ld      l,a
        jr      nc,ta_nc
        inc     h
ta_nc:
        djnz    ta_rd
        xor     a
        out     (PLANE_OFF),a
        ld      a,(mp_ta + 3)
        ld      (mp_attr),a
        call    mp_draw_pix             ; (it ends in mp_poll, which returns)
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
        push    af
        push    bc
        call    mp_double
        pop     bc
        pop     af
        push    af
        push    bc
        call    mp_forget
        pop     bc
        pop     af
        call    mp_scraddr
        ld      a,(mp_v2)
        or      a
        jr      z,mp_ov_planes
        call    mp_alu_on               ; white: set the pixels in every plane with one store
        ld      a,7
        out     (PORT_ALU),a
        ld      hl,(mp_scr)
        ld      de,mp_cellx2
        ld      bc,79
        call    mp_rows_copy
        jp      mp_alu_end
mp_ov_planes:
        xor     a                       ; the pixels into each plane in turn: or them in
        call    mp_or
        ld      a,1
        call    mp_or
        ld      a,2
        call    mp_or
        xor     a
        out     (PLANE_OFF),a
        jp      mp_poll

; mp_cellx2 ORed into plane a
mp_or:
        call    mp_plane
        ld      hl,(mp_scr)
        ld      de,mp_cellx2
        ld      bc,79
        REPT    8
        ld      a,(de)
        or      (hl)
        ld      (hl),a
        inc     hl
        inc     de
        ld      a,(de)
        or      (hl)
        ld      (hl),a
        inc     de
        add     hl,bc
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


; void plat_init(void)
;
; Port $32 bit 4 picks which of two 4 KB RAMs is at $F000-$FFFF, and the startup code cleared the uninitialised data (which
; reaches into it) in whichever was there: so the port is set first, and that 4 KB cleared, before anything is kept there.
; Once only: the game calls this again for a new city.
        PUBLIC  _plat_init
_plat_init:
        di
        ld      a,(mp_up)
        or      a
        jr      nz,mp_up_done
        inc     a
        ld      (mp_up),a
        call    _pc88_v2mode            ; the DIP switch: V2 mode has the ALU
        ld      a,l
        ld      (mp_v2),a
        or      a
        jr      z,mp_ram
        ld      a,$98                   ; the machine's start state: analog RGB, main RAM at $F000, digital palette
        ld      (mp_mode),a
        out     (PORT_MODE),a
mp_ram:
        ld      hl,$F000
        ld      de,$F001
        ld      bc,$0FFF
        ld      (hl),0
        ldir
        EXTERN  __tile16_shadow, __tile16_cols, __tile16_rows, __tile_ox, __tile_oy, __tile_wide, asm_tile_backend_install, __pc88_tile_backend_x2
        ld      hl,mp_cache             ; the tile engine, as tile16_init sets it (that would select the console's backend as well): the map's rows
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
        ld      hl,__pc88_tile_backend_x2
        call    asm_tile_backend_install
        ld      hl,mp_tile_draw         ; the draws are ours, which call the library's
        ld      (__tile_vec + 1),hl
        ld      hl,mp_art_draw
        ld      (__tile_vec + 22),hl
        ld      hl,mp_tiles             ; tile_art_table(mp_tiles, 0, pictures)
        ld      de,0
        ld      bc,MP_NTILES
        call    __tile_vec + 3
mp_up_done:
        EXTERN  __pc88_tile_dbl_init
        call    __pc88_tile_dbl_init    ; the doubling table (at DBL: -pragma-export:__tile_double_table in the Makefile)
        ld      a,$10                   ; port $40 bit 4: no waits on the screen RAM (the original PC-8801 has them)
        out     ($40),a
        ld      a,1                     ; text screen off
        out     ($53),a
        xor     a
        out     ($52),a                 ; a black background
mp_pal:
        xor     a                       ; palette entry n is colour n
        ld      c,$54
mp_pal_lp:
        out     (c),a
        inc     c
        inc     a
        cp      8
        jr      nz,mp_pal_lp

; void plat_clear(void): the three planes to 0
        PUBLIC  _plat_clear
        PUBLIC  _plat_text_clear
_plat_text_clear:
_plat_clear:
        ld      a,(mp_v2)
        or      a
        jr      z,mp_clear_planes
        call    mp_alu_on
        xor     a
        out     (PORT_ALU),a            ; clear the pixels a store has set, in every plane
        ld      hl,SCREEN
        ld      bc,80 * 200 / 16        ; (not an ldir: that reads through the ALU)
        ld      e,$FF
mp_clear_lp:
        REPT    16
        ld      (hl),e
        inc     hl
        ENDR
        dec     bc
        ld      a,b
        or      c
        jr      nz,mp_clear_lp
        call    mp_alu_off
        jr      mp_clear_cache
mp_clear_planes:
        xor     a
mp_clear_pl:
        push    af
        call    mp_plane
        ld      hl,SCREEN
        ld      de,SCREEN + 1
        ld      bc,80 * 200 - 1
        ld      (hl),0
        ldir
        pop     af
        inc     a
        cp      3
        jr      nz,mp_clear_pl
        xor     a
        out     (PLANE_OFF),a
mp_clear_cache:
        ld      hl,mp_cache             ; and no cell shows what the cache says
        ld      de,mp_cache + 1
        ld      bc,40 * MAP_ROWS * 2 - 1
        ld      (hl),$FF
        ldir
        ret

        IFDEF   HAVE_MINIMAP_ART
; void plat_put_minirow(uint8_t sy) __smallc
; Draws row sy (0..47) of the mini map from mm_row (minimap_640x200_3bpp.asm): each plane's three lines of 48 bytes go to lines
; MM_LINE0 + 3 sy to + 2.
        EXTERN  _mm_row
        defc    MM_LINE0 = 52           ; 144 lines, centred below the status panel
        defc    MM_BYTE = 16            ; (80 - 48) / 2: centred
        PUBLIC  _plat_put_minirow
_plat_put_minirow:
        ld      hl,2
        add     hl,sp
        ld      l,(hl)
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
        call    mp_plane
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
        xor     a
        out     (PLANE_OFF),a
        ld      hl,(mm_src)
        ld      de,144
        add     hl,de
        ld      (mm_src),hl
        ld      a,(mm_msk)
        inc     a
        cp      3
        jr      nz,mm_art_pl
        jp      mp_poll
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
        xor     a
mm_plane:
        ld      (mm_msk),a              ; the plane: 0 blue, 1 red, 2 green
        call    mp_plane
        ld      de,(mm_dst)             ; the plane's 48 bytes to the first line, the other half of the checker to the second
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
        xor     a
        out     (PLANE_OFF),a
        ld      hl,(mm_src)
        ld      de,48
        add     hl,de
        ld      (mm_src),hl
        ld      a,(mm_msk)
        inc     a
        cp      3
        jr      nz,mm_plane
        jp      mp_poll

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

; 48 bytes at hl from the 96 colours at de: for the plane of mask c, a byte is a nibble of ones for a tile that has the plane in its
; colour, then one for the next tile.  de goes on 96.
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

        IFDEF   HAVE_SCROLL             ; (not in the shipping build: the Makefile does not define it, ui/game.c redraws the map instead)
; void plat_scroll(uint8_t row, uint8_t rows, int8_t dx, int8_t dy) __smallc
; The view's origin moved by (dx, dy) cells: cell (x, y) is now at (x - dx, y - dy).  The map is one linear block of pixels,
; so this is one block move; what wraps round lands in the exposed cells, which the game draws.  With the ALU the move is
; an ldir through its latches (port $35 bit 4), all three planes at once; else one ldir a plane.  The cache moves the same
; way and the exposed cells are marked.
        PUBLIC  _plat_scroll
_plat_scroll:
        ld      hl,2
        add     hl,sp
        ld      a,(hl)
        ld      (mp_sdy),a
        inc     hl
        inc     hl
        ld      a,(hl)
        ld      (mp_sdx),a
        inc     hl
        inc     hl
        ld      a,(hl)
        ld      (mp_srows),a
        inc     hl
        inc     hl
        ld      a,(hl)
        ld      (mp_srow),a
        ; the pixels: delta = dy * 640 + dx * 2 bytes
        ld      a,(mp_sdy)
        call    mp_sext                 ; hl = dy
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,de                   ; 5 dy
        REPT    7
        add     hl,hl
        ENDR                            ; * 128
        push    hl
        ld      a,(mp_sdx)
        call    mp_sext
        add     hl,hl
        pop     de
        add     hl,de
        ld      (mp_sdelta),hl
        ; the cache: delta = (dy * 40 + dx) * 2 bytes
        ld      a,(mp_sdy)
        call    mp_sext
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 8 dy
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl                   ; 32 dy
        add     hl,de                   ; 40 dy
        push    hl
        ld      a,(mp_sdx)
        call    mp_sext
        pop     de
        add     hl,de
        add     hl,hl                   ; * 2
        ld      (mp_sdelta_c),hl
        ; the screen block: SCREEN + row * 640, rows * 640 bytes
        ld      a,(mp_srow)
        ld      b,0
        call    mp_scraddr
        ld      (mp_sstart),hl
        ld      a,(mp_srows)
        ld      c,a
        add     a,a
        add     a,a
        add     a,c                     ; rows * 5 (below 128)
        ld      l,0
        srl     a
        ld      h,a
        jr      nc,mp_sc_len
        ld      l,$80
mp_sc_len:
        ld      (mp_slen),hl
        ld      a,(mp_v2)
        or      a
        jr      z,mp_sc_planes
        ld      a,(mp_mode)
        or      $40
        out     (PORT_MODE),a
        ld      a,$90                   ; screen in, stores write the latches
        out     (PORT_GAM),a
        call    mp_sc_block
        call    mp_alu_off
        jr      mp_sc_cache
mp_sc_planes:
        xor     a
mp_sc_pl:
        ld      (mp_pn),a
        call    mp_plane
        call    mp_sc_block
        ld      a,(mp_pn)
        inc     a
        cp      3
        jr      nz,mp_sc_pl
        xor     a
        out     (PLANE_OFF),a
mp_sc_cache:
        ; the cache: rows * 80 bytes from mp_cache + (row - MAP_ROW) * 80
        ld      a,(mp_srow)
        sub     MAP_ROW
        call    mp_x80
        ld      de,mp_cache
        add     hl,de
        ld      (mp_sstart),hl
        ld      a,(mp_srows)
        call    mp_x80
        ld      (mp_slen),hl
        ld      hl,(mp_sdelta_c)
        ld      (mp_sdelta),hl
        call    mp_sc_block
        ; the cells that are exposed: rows at the bottom (dy > 0) or the top, and columns at the right (dx > 0) or the left
        ld      a,(mp_sdy)
        or      a
        jr      z,mp_sc_cols
        ld      b,a
        jp      m,mp_sc_top
        ld      a,(mp_srows)            ; the bottom dy rows
        sub     b
        jr      mp_sc_rows
mp_sc_top:
        ld      a,b                     ; the top -dy rows
        neg
        ld      b,a
        xor     a
mp_sc_rows:
        ; a = the first row (of the map), b = how many
        ld      c,a
        ld      a,(mp_srow)
        add     a,c
        sub     MAP_ROW
        call    mp_x80                  ; (keeps b)
        ld      de,mp_cache
        add     hl,de
        push    hl
        ld      l,b
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 8 n
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl                   ; 32 n
        add     hl,de                   ; 40 n cells
        ld      b,h
        ld      c,l
        pop     hl
        call    mp_inv
mp_sc_cols:
        ld      a,(mp_sdx)
        or      a
        ret     z
        jp      m,mp_sc_left
        ld      c,a                     ; the last dx columns
        ld      a,40
        sub     c
        jr      mp_sc_col
mp_sc_left:
        neg
        ld      c,a
        xor     a
mp_sc_col:
        ; a = the first column, c = how many: in each row of the map
        ld      (mp_scol),a
        ld      a,c
        ld      (mp_scnt),a
        ld      a,(mp_srows)
        ld      b,a
        ld      a,(mp_srow)
        ld      (mp_sy),a
mp_sc_row:
        push    bc
        ld      a,(mp_sy)
        sub     MAP_ROW
        call    mp_x80
        ld      de,mp_cache
        add     hl,de
        ld      a,(mp_scol)
        ld      e,a
        ld      d,0
        ld      b,h
        ld      c,l
        ld      h,d
        ld      l,e
        add     hl,hl                   ; col * 2
        add     hl,bc
        ld      a,(mp_scnt)
        ld      c,a
        ld      b,0
        call    mp_inv
        ld      hl,mp_sy
        inc     (hl)
        pop     bc
        djnz    mp_sc_row
        ret

; Move the block (mp_sstart, mp_slen) by mp_sdelta: the byte at start + delta goes to start.  Uses everything.
mp_sc_block:
        ld      hl,(mp_sstart)
        ld      bc,(mp_slen)
        ld      de,(mp_sdelta)
        bit     7,d
        jr      nz,mp_mv_back
        push    hl                      ; the destination
        ld      a,c
        sub     e
        ld      c,a
        ld      a,b
        sbc     a,d
        ld      b,a                     ; the length less the delta
        add     hl,de                   ; the source
        pop     de
        ld      a,b
        or      c
        ret     z
        ldir
        ret
mp_mv_back:
        add     hl,bc
        dec     hl                      ; the last byte: the destination
        push    hl
        add     hl,de                   ; the source, the delta below it
        ld      a,c
        add     a,e
        ld      c,a
        ld      a,b
        adc     a,d
        ld      b,a                     ; the length less the delta's size
        pop     de
        ld      a,b
        or      c
        ret     z
        lddr
        ret

; hl = the signed byte in a
mp_sext:
        ld      l,a
        add     a,a
        sbc     a,a
        ld      h,a
        ret

; hl = a * 80 (a below 19)
mp_x80:
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 16 a
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl                   ; 64 a
        add     hl,de                   ; 80 a
        ret

; Mark bc cache entries from hl as unknown
mp_inv:
        ld      (hl),$FF
        inc     hl
        ld      (hl),$FF
        inc     hl
        dec     bc
        ld      a,b
        or      c
        jr      nz,mp_inv
        ret

        ENDIF

; void plat_exit(void)
        PUBLIC  _plat_exit
_plat_exit:
        ret

; What each map cell shows (40 x 19 words); under the screen, so used only with the RAM paged in
        SECTION bss_user
mp_cache: defs  40 * MAP_ROWS * 2

; The placer's variables: in the code section so that they stay in the low RAM
        SECTION code_user
        IFDEF   HAVE_SCROLL
mp_srow: defb   0                       ; plat_scroll's arguments and work
mp_srows: defb  0
mp_sdx:  defb   0
mp_sdy:  defb   0
mp_sdelta: defw 0
mp_sdelta_c: defw 0
mp_sstart: defw 0
mp_slen: defw   0
mp_scol: defb   0
mp_scnt: defb   0
mp_sy:   defb   0
        ENDIF
mp_v2:   defb   0                       ; 1: the V2 mode, with the ALU (plat_init)
mp_up:   defb   0                       ; plat_init has been called
mp_mode: defb   $98                     ; port $32 with the ALU off (the V2 machines)
mp_attr: defb   0                       ; the cell's attribute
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
mp_k:    defs   4                       ; how each plane is drawn
mp_pn:   defb   0                       ; the plane being drawn
mp_cellx2: defs  16                      ; the 8 bytes of art doubled across, for the ALU: two bytes a row
mp_cellbuf: defs 24                     ; the cell being made: three planes of eight bytes
mp_scr:  defw   0
mp_tick: defb   0                       ; draws since the keyboard was looked at
mp_held: defb   0                       ; the code of the key that is down, or 0
mp_event: defb  0                       ; the key pressed since plat_key last looked, or 0
mm_buf:  defs   288                     ; the flat-colour mini map row's three planes, 48 bytes each (the art mode has mm_row)
mm_pat:  defb   0                       ; the checker a tile of the base map is drawn in on this line: $AA, or $55 on the middle one
mm_dst:  defw   0                       ; where the row's first line starts in a plane
mm_msk:  defb   0                       ; the plane being written
mm_src:  defw   0                       ; its 48 bytes
