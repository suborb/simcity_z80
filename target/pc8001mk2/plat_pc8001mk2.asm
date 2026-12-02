; NEC PC-8001mkII: the 320x200 mode of one plane, 4 pixels a byte (2 bits a pixel), used as 40 x 25 cells of 8x8 pixels.
; The plane is at $8000 ($5C selects it, $5F gives main memory back), 80 bytes a pixel row, 640 a cell row, a cell 2 bytes wide.  z88dk's tile engine draws the map and the text
; (libsrc/target/pc8001/tile/: a tile is TILE_FMT_CHUNKY2, 8 rows of 2 bytes, the pen in two bits, the left pixel in the top bits); its code and the cell buffer are in code_driver, below
; $8000, like the few routines here that page the plane in (gv_*): everything else works in main memory and hands them 16 bytes (a cell) or a run to copy.  Interrupts stay off.
; The pixel value is the pen: the set at $31 bit 2 = 1 is blue, magenta, cyan (pens 0 to 2) and pen 3 is the colour of $31 bits 7-5, here yellow.  The game's art is the PC-6001mkII's,
; four logical pens (0 green, 1 yellow, 2 blue, 3 red) that a cell has an ink and a paper of, one byte, ink in bits 0-1 and paper in bits 2-3 (tools/make_mk2_assets.py).  The physical
; pen is (logical + 2) & 3, which is logical xor 2: green to cyan, yellow to yellow, blue to blue, red to magenta.  The map's pictures are baked with their pens (tools/make_mk2_tiles.py,
; and the byte that swaps each one's ink and paper, the cursor's), what is made up as it is drawn (the icons, the bars, the text) is a glyph of the library with the pens as its attribute.
; The engine's shadow, mp_cache, remembers what each cell of the map shows; text and glyphs never touch it, plat_map_forget says that the map is no longer as drawn.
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
        ld      bc,78                   ; (gv_sprite_byte steps hl on after both bytes of a row)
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
        PUBLIC  daddr
        PUBLIC  _mp_istate
        PUBLIC  mp_forget
        PUBLIC  _mp_tile_init
        EXTERN  _view_tile_art

        defc    TEXT_ATTR = 3                   ; the library's pens (logical + 2) & 3: yellow on blue is 3 on 0
        defc    MAP_ROW = 6                     ; the map's cell rows: the only ones with an entry in the engine's shadow
        defc    MAP_ROWS = 19
        defc    PICS = 345                      ; the map's pictures (tools/make_mk2_tiles.py)

; The baked map pictures: 16 bytes each, then the byte that swaps the pens of each
        SECTION rodata_user
mp_tiles:
        BINARY  "build/pc8001mk2/tiles2.bin"
        defc    mp_xor = mp_tiles + PICS * 16

        SECTION code_user

; The placer routines for z88dk's tile engine are target/common/tile_glue.inc's.
        defc    TG_BYTES = 16
        defc    TG_MASK = $FF
        defc    TG_XTABLE = 1
        defc    TG_PLANAR = 0
        defc    TG_PENS = 1
        defc    TG_PENXOR = $0A
        defc    TG_ANYART = 1
        defc    TG_PLANES = 0
        defc    TG_ICONS = 1
        defc    TG_POLL = 0
        defc    TG_PRE = 0
        defc    TG_POST = 0
        defc    TG_LAST = 0
        defc    TG_FORGET = 1
        EXTERN  __pc8001_tile_backend, __pc8001_tile_draw, __pc8001_tile_draw_art
        defc    TG_BACKEND = __pc8001_tile_backend
        defc    TG_DRAW = __pc8001_tile_draw
        defc    TG_DRAW_ART = __pc8001_tile_draw_art
        INCLUDE "target/common/tile_glue.inc"
        defc    _mp_tile_init = mp_tile_init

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
        jp      _plat_map_forget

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

; glyph: a = the character, b = column, c = row: draws it in the text colours
glyph:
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
gdraw:  ex      de,hl                   ; de = the glyph
        ld      a,c                     ; the row
        ld      c,TEXT_ATTR
        jp      mp_cell_nc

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
prow:   defb    0
mp_cache:
        defs    40 * MAP_ROWS * 2
mp_cellbuf:                             ; (the glue's: nothing here makes a cell up in it, the cursor's is)
        defs    16
_mp_istate:
mp_istate:
        defs    14                      ; how each icon was drawn: $F0 + bit 0 selected, bit 1 affordable (0: not known)
