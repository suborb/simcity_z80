; NEC PC-8001mkII: the 320x200 mode of one plane, 4 pixels a byte (2 bits a pixel), used as 40 x 25 cells of 8x8 pixels.
; The plane is at $8000 ($5C selects it, $5F gives main memory back), 80 bytes a pixel row, 640 a cell row, a cell 2 bytes wide.  The screen is only ever paged in by the few routines of
; code_driver (below $8000, with the cell buffer gv_buf): everything else works in main memory and hands them 16 bytes (a cell) or a run to copy.  Interrupts stay off.
; The pixel value is the pen: the set at $31 bit 2 = 1 is blue, magenta, cyan (pens 0 to 2) and pen 3 is the colour of $31 bits 7-5, here yellow.  The game's art is the PC-6001mkII's, four
; logical pens (0 green, 1 yellow, 2 blue, 3 red) that a cell has an ink and a paper of, one byte, ink in bits 0-1 and paper in bits 2-3 (tools/make_mk2_assets.py).  The physical pen is
; (logical + 2) & 3: green to cyan, yellow to yellow, blue to blue, red to magenta.
; A cell is expanded from the art's bit a pixel to two bits by a table (dbl: each bit doubled) and (m & X) ^ P, X = (ink ^ paper) in all four pixel positions, P = paper.
; A map cell that already shows the picture asked for is left alone: `cache` has a byte for each cell, the picture's number in the art table (its offset from _view_tile_art / 8,
; 0 to 254), or $FF if it shows something else (text, a bar, a cleared screen).  A picture that has no number (the cursor's inverse, the icons', the zone pieces from 255 on) is always drawn.
; The icons keep $F0 + their state in the cache entry of their first cell (plat_pc8001mk2.c).
        SECTION code_driver
        PUBLIC  _gv_buf
        PUBLIC  _gv_cell_write
        PUBLIC  _gv_cell_read
        PUBLIC  _gv_cell_or
        PUBLIC  _gv_write
        PUBLIC  _gv_fill
        PUBLIC  gv_cell_write
        PUBLIC  gv_cell_or

; The cell buffer: 8 rows of 2 bytes.  (It is the largest thing the placers hand over: the mini map's rows use gv_rowbuf.)
_gv_buf:
        defs    16
gv_rowbuf:
        PUBLIC  _gv_rowbuf
_gv_rowbuf:
        defs    96

; hl = the cell's address on the screen: gv_buf to the cell
gv_cell_write:
_gv_cell_write:
        ld      de,_gv_buf
        ld      bc,79
        out     ($5c),a
        REPT    7
        ld      a,(de)
        ld      (hl),a
        inc     de
        inc     hl
        ld      a,(de)
        ld      (hl),a
        inc     de
        add     hl,bc
        ENDR
        ld      a,(de)
        ld      (hl),a
        inc     de
        inc     hl
        ld      a,(de)
        ld      (hl),a
        out     ($5f),a
        ret

; hl = the cell's address on the screen: the cell to gv_buf
_gv_cell_read:
        ld      de,_gv_buf
        ld      bc,79
        out     ($5c),a
        REPT    7
        ld      a,(hl)
        ld      (de),a
        inc     hl
        inc     de
        ld      a,(hl)
        ld      (de),a
        inc     de
        add     hl,bc
        ENDR
        ld      a,(hl)
        ld      (de),a
        inc     hl
        inc     de
        ld      a,(hl)
        ld      (de),a
        out     ($5f),a
        ret

; hl = the cell's address on the screen: gv_buf ORed into the cell
gv_cell_or:
_gv_cell_or:
        ld      de,_gv_buf
        ld      bc,79
        out     ($5c),a
        REPT    7
        ld      a,(de)
        or      (hl)
        ld      (hl),a
        inc     de
        inc     hl
        ld      a,(de)
        or      (hl)
        ld      (hl),a
        inc     de
        add     hl,bc
        ENDR
        ld      a,(de)
        or      (hl)
        ld      (hl),a
        inc     de
        inc     hl
        ld      a,(de)
        or      (hl)
        ld      (hl),a
        out     ($5f),a
        ret

; hl = the cell's address on the screen: the pixels set in gv_buf (pairs of 11) become pen 1 (01), the others stay
gv_cell_sprite:
        PUBLIC  gv_cell_sprite
        ld      de,_gv_buf
        ld      bc,79
        out     ($5c),a
        REPT    7
        call    gv_sprite_byte
        call    gv_sprite_byte
        add     hl,bc
        ENDR
        call    gv_sprite_byte
        call    gv_sprite_byte
        out     ($5f),a
        ret

gv_sprite_byte:
        ld      a,(de)
        inc     de
        push    af
        cpl
        and     (hl)
        ld      (hl),a
        pop     af
        and     $55
        or      (hl)
        ld      (hl),a
        inc     hl
        ret

; void gv_write(uint8_t *screen, const uint8_t *src, uint16_t n) __smallc: n bytes to the screen (src is below $8000 or the stack: not under the plane)
_gv_write:
        ld      hl,2
        add     hl,sp
        ld      c,(hl)
        inc     hl
        ld      b,(hl)                  ; n
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)                  ; src
        inc     hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a                     ; screen
        ex      de,hl                   ; hl = src, de = screen
        out     ($5c),a
        ldir
        out     ($5f),a
        ret

; void gv_fill(uint8_t v): the whole screen (16000 bytes) to v
_gv_fill:
        ld      a,l
        ld      hl,$8000
        out     ($5c),a                 ; (a is the value: the port takes it too and does not mind)
        ld      (hl),a
        ld      de,$8001
        ld      bc,15999
        ldir
        out     ($5f),a
        ret

        SECTION code_user
        PUBLIC  _pc_mode_bitmap
        PUBLIC  _plat_clear
        PUBLIC  _plat_text_clear
        PUBLIC  _plat_put
        PUBLIC  _plat_puts
        PUBLIC  _plat_text_puts
        PUBLIC  _plat_put_tile
        PUBLIC  _mk_cache
        PUBLIC  cptr
        PUBLIC  daddr
        PUBLIC  cell
        EXTERN  _view_tile_art

        defc    TEXT_COLOUR = 1 | (2 << 2)      ; yellow on blue: the logical pens
        defc    CELLS = 40 * 25

; void pc_mode_bitmap(void): the 320x200 mode with the second colour set (blue, magenta, cyan), graphics on, the RAM kept as it is.  Port $31: bits 7-5 the colour of pen 3 (green, red, blue:
; 110 is yellow), bit 4 320x200, bit 3 graphics on, bit 2 the other set (1), bits 1-0 as they are ($E6C6 is the ROM's copy: 3 here, the ROM is out).
_pc_mode_bitmap:
        di
        ld      hl,$f300                ; the text screen (BASIC's key line is on it) blank: 25 rows of 80 NULs (a space is a block in a semigraphic cell) and 20 attribute pairs: secret (attribute bit 0: hides the characters, in the mono and the colour form alike) then the terminator
        ld      c,25
pm_row: ld      b,80
        xor     a
pm_col: ld      (hl),a
        inc     hl
        djnz    pm_col
        ld      (hl),0
        inc     hl
        ld      (hl),$01
        inc     hl
        ld      b,19
pm_att: ld      (hl),$80
        inc     hl
        ld      (hl),0
        inc     hl
        djnz    pm_att
        dec     c
        jr      nz,pm_row
        ld      a,%00000001             ; port $30: colour attributes (bit 1 clear), 80 columns, the cassette off
        out     ($30),a
        ld      a,$e4                   ; the DMA: channel 2 with the extended write (the mkII's)
        out     ($68),a
        ld      a,%11011111             ; yellow, 320x200, graphics on, set 2, RAM
        out     ($31),a
        ret

; void plat_clear(void): the screen to the paper (pen 0), and nothing is remembered of the cells
_plat_clear:
_plat_text_clear:
        ld      hl,0
        call    _gv_fill
        ld      hl,cache
        ld      de,cache+1
        ld      bc,CELLS - 1
        ld      (hl),$ff
        ldir
        ret

; cptr: b = column, c = row -> hl = the cell's entry in cache.  Keeps b and c; clobbers a, de.
cptr:   ld      h,0
        ld      l,c
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 8 * row
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl                   ; 32 * row
        add     hl,de                   ; 40 * row
        ld      e,b
        ld      d,0
        add     hl,de
        ld      de,cache
        add     hl,de
        ret

; daddr: b = column, c = row -> hl = the cell's address on the screen: $8000 + 640 * row + 2 * column.  Keeps b and c; clobbers a, de.
daddr:  ld      h,0
        ld      l,c
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 128 * row
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl                   ; 512 * row
        add     hl,de                   ; 640 * row
        ld      a,b
        add     a,a
        add     a,l
        ld      l,a
        jr      nc,da1
        inc     h
da1:    ld      de,$8000
        add     hl,de
        ret

; a = a pen 0 to 3 -> a = it in all four pixels of a byte (0, $55, $AA, $FF); clobbers b
        MACRO   PENS
        ld      b,a
        add     a,a
        add     a,a
        or      b
        ld      b,a
        rlca
        rlca
        rlca
        rlca
        or      b
        ENDM

; the art byte at (hl) (hl goes on) as two bytes of the cell, row n.  The alternate registers hold de = dbl, b = P, c = X
        MACRO   ROW n
        ld      a,(hl)
        inc     hl
        exx
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,de
        ld      a,(hl)
        inc     hl
        and     c
        xor     b
        ld      (_gv_buf + 2 * n),a
        ld      a,(hl)
        and     c
        xor     b
        ld      (_gv_buf + 2 * n + 1),a
        exx
        ENDM

; cell: a = colour (ink | paper << 2), b = column, c = row, hl = the art (8 bytes).  Draws the cell.
cell:   push    af
        push    hl
        call    daddr
        pop     de                      ; the art
        pop     af                      ; the colour
        push    hl                      ; the cell's address
        ex      de,hl                   ; hl = the art
        ld      e,a
        and     3
        add     a,2
        and     3
        ld      d,a                     ; the ink pen
        ld      a,e
        rrca
        rrca
        and     3
        add     a,2
        and     3
        ld      e,a                     ; the paper pen
        xor     d
        PENS
        ld      c,a                     ; X
        ld      a,e
        PENS
        ld      b,a                     ; P
        push    bc
        exx
        pop     bc
        ld      de,dbl
        exx
        ROW     0
        ROW     1
        ROW     2
        ROW     3
        ROW     4
        ROW     5
        ROW     6
        ROW     7
        pop     hl
        jp      gv_cell_write

; void plat_put_tile(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr, uint8_t inverse) __smallc: the map's picture and its colour byte; inverse swaps ink and paper (the cursor)
_plat_put_tile:
        IFDEF   MK2_COUNT
        ld      hl,(ctr_tile)
        inc     hl
        ld      (ctr_tile),hl
        ENDIF
        push    ix
        ld      ix,0
        add     ix,sp
        ld      a,$ff                   ; the picture's number: $FF for none
        ld      l,(ix+4)                ; inverse
        inc     l
        dec     l
        jr      nz,pt_key
        ld      l,(ix+8)
        ld      h,(ix+9)                ; the art
        ld      de,_view_tile_art
        or      a
        sbc     hl,de
        jr      c,pt_key
        ld      a,h
        cp      8
        ld      a,$ff
        jr      nc,pt_key
        srl     h
        rr      l
        srl     h
        rr      l
        srl     h
        rr      l
        ld      a,l                     ; (255 is the no-picture value too)
pt_key: push    af
        ld      b,(ix+12)
        ld      c,(ix+10)
        call    cptr                    ; hl = the cell's entry
        pop     af
        inc     a
        jr      z,pt3                   ; no number: draw it
        dec     a
        cp      (hl)
        jr      z,pthit                 ; already there
        ld      (hl),a
        jr      pt4
pt3:    ld      (hl),$ff
pt4:        ld      a,(ix+4)
        or      a
        ld      a,(ix+6)                ; the colour byte
        jr      z,noinv
        ld      c,a                     ; swap ink and paper
        rlca
        rlca
        and     $0c
        ld      d,a
        ld      a,c
        rrca
        rrca
        and     $03
        or      d
noinv:  ld      l,(ix+8)
        ld      h,(ix+9)
        ld      b,(ix+12)
        ld      c,(ix+10)
        call    cell
pthit:  pop     ix
        ret

; glyph: a = the character, b = column, c = row: draws it in the text colours
glyph:
        IFDEF   MK2_COUNT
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
        call    cptr
        ld      (hl),$ff                ; the cell shows text now
        pop     hl
        ld      a,TEXT_COLOUR
        jp      cell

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
        PUBLIC  _mk_icons
_mk_icons:                              ; the 14 tool icons: 4 cells of 8 bytes each, then the 56 colour bytes (tools/make_mk2_assets.py)
        BINARY  "assets/icons_mk2.bin"
blank:  defs    8
; each bit of a byte doubled: byte -> two bytes, the pixels of the left four bits then the right four (11 for a set bit)
        PUBLIC  dbl
dbl:    BINARY  "build/pc8001mk2/dbl.bin"

        SECTION bss_user
pcol:   defb    0
psb:    defw    0
psn:    defb    0
prow:   defb    0
_mk_cache:
cache:  defs    CELLS
        IFDEF   MK2_COUNT
        PUBLIC  ctr_tile, ctr_glyph
ctr_tile:  defw 0
ctr_glyph: defw 0
        ENDIF
