; The placer routines the targets that draw through z88dk's tile engine share
; (include/tile.h): its 16 bit front end keeps the shadow of what each cell of
; the map shows (mp_cache, a word a cell: the picture's number, with bit 15 for
; the cursor's, or $FFFF), and the target's backend draws a cell that has
; changed from the pictures in mp_tiles (tile_art_table).  What is made up as it
; is drawn (the cursor, the icons, text in colours) is a cell in mp_cellbuf,
; which tile_draw_art draws (and forgets in the shadow), or a glyph the backend
; makes up.
;
; The including file defines, before the include:
;   MAP_ROW, MAP_ROWS  the map's cell rows: the only ones with a shadow entry
;   PICS               the number of pictures in mp_tiles
;   TG_BYTES           the bytes of a cell: 24 (three planes of eight lines),
;                      32 (eight lines of four bytes) or 16 (eight lines of two)
;   TG_MASK            what complements a byte of a cell ($FF; $77 for nibbles)
;   TG_XTABLE          (optional) 1 if the cursor's cell is the picture with each
;                      byte xor a byte of the table mp_xor (a byte a picture) and
;                      not with TG_MASK: the PC-8001mkII swaps a picture's two pens
;   TG_PLANAR          (optional, default 1) 0 if the target has no cells made up
;                      of 24 bytes of planes (no mp_draw, mp_pl_go, _mp_planar)
;   TG_PENS            (optional) 1 if an attribute is two pens, ink in bits 0-1
;                      and paper in bits 2-3, and the library's pens are those
;                      xor TG_PENXOR (mp_tile1)
;   TG_ANYART          (optional) 1 if _plat_put_tile is given art that is not one
;                      of the PICS pictures too: it is drawn as mp_tile1 does
;   TG_PLANES          how mp_planar gets a cell from 24 bytes of planes: 0 they
;                      are drawn where they are, 1 mp_expand makes the cell (in
;                      mp_cellbuf2), 2 they are copied to mp_cellbuf first (the
;                      art must not be in the video window: Multi 8, PC-88)
;   TG_ICONS           1 if the icons are cached (mp_istate, 14 bytes)
;   TG_POLL            1 if mp_poll is called after a cell is made up and drawn
;   TG_PRE             1 if it is called when a map picture is put, too
;   TG_POST            1 if it is called after the engine's draws as well
;   TG_LAST            1 to note the cell mp_draw is of in mp_last (a word)
;   TG_FORGET          1 if the target has mp_forget
;   TG_BACKEND         the backend's table of jps, TG_DRAW and TG_DRAW_ART its
;                      slots
; and provides mp_poll if any of the three polls is on (keeps the sound going: the keys too, if the
; target looks at them while it draws), mp_tiles and mp_cache, and mp_cellbuf
; (TG_BYTES bytes; with TG_EXPAND also mp_cellbuf2).
        IFNDEF  TG_PLANAR
        defc    TG_PLANAR = 1
        ENDIF
        IFNDEF  TG_XTABLE
        defc    TG_XTABLE = 0
        ENDIF
        IFNDEF  TG_PENS
        defc    TG_PENS = 0
        ENDIF
        IFNDEF  TG_ANYART
        defc    TG_ANYART = 0
        ENDIF
        EXTERN  asm_tile16_put, asm_tile16_draw_art, asm_tile_glyph, __tile_vec
        EXTERN  __tile16_shadow, __tile16_cols, __tile16_rows, __tile_ox
        EXTERN  __tile_oy, __tile_wide, asm_tile_backend_install

; void mp_tile_init(void): the engine as tile16_init sets it (the map's rows),
; the backend, our draw slot and the pictures.  Once.
mp_tile_init:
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
        ld      hl,TG_BACKEND
        call    asm_tile_backend_install
        ld      hl,mp_tile_draw         ; the draw is ours, which calls the library's
        ld      (__tile_vec + 1),hl
        ld      hl,mp_tiles             ; tile_art_table(mp_tiles, 0, PICS)
        ld      de,0
        ld      bc,PICS
        jp      __tile_vec + 3

        IF      TG_PLANAR
; a = row, b = col, de = a cell (TG_BYTES bytes) drawn in that cell of the
; screen.  Uses all but IX.  (mp_draw_buf: the cell is mp_cellbuf.)
        IF      TG_PLANES == 2
mp_draw_buf:
        ld      de,mp_cellbuf
        ENDIF
mp_draw:
        ld      c,b
        IF      TG_LAST
        ld      b,a
        ld      (mp_last),bc            ; (the cell mp_cellbuf is of, if it is)
        ENDIF
        sub     MAP_ROW                 ; from the engine's origin: a row above the map is a large one
        ld      b,a
        ex      de,hl
        IF      TG_POLL
        call    asm_tile16_draw_art
        jp      mp_poll
        ELSE
        jp      asm_tile16_draw_art
        ENDIF
        ENDIF

; The engine's draw: de = id (bit 15: the picture complemented, the cursor),
; c = x, b = y: the screen's
mp_tile_draw:
        bit     7,d
        IF      TG_POST
        jr      nz,mp_td_inv
        call    TG_DRAW
        jp      mp_poll
mp_td_inv:
        ELSE
        jp      z,TG_DRAW
        ENDIF
        res     7,d
        ld      h,d
        ld      l,e
        IF      TG_XTABLE
        push    hl
        ld      de,mp_xor
        add     hl,de
        ld      a,(hl)
        ld      (mp_cpl_x + 1),a        ; this picture's swap
        pop     hl
        ENDIF
        IF      TG_BYTES == 24
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 8 * n
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,de                   ; 24 * n
        ELSE
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl                   ; 16 * n
        IF      TG_BYTES == 32
        add     hl,hl                   ; 32 * n
        ENDIF
        ENDIF
        ld      de,mp_tiles
        add     hl,de
        ex      de,hl
        push    bc
        call    mp_cpl
        pop     bc
        ld      hl,mp_cellbuf
        IF      TG_POST
        call    TG_DRAW_ART             ; (not tile_draw_art: the shadow says what it shows)
        jp      mp_poll
        ELSE
        jp      TG_DRAW_ART             ; (not tile_draw_art: the shadow says what it shows)
        ENDIF

; void plat_put_tile(uint8_t col, uint8_t row, const uint8_t *art, uint8_t attr,
; uint8_t inverse) __smallc
; A map picture: art is _view_tile_art + 8 * n, drawn from mp_tiles.  The
; attribute is not used; `inverse` draws the complement (the cursor).
        PUBLIC  _plat_put_tile
        EXTERN  _view_tile_art
_plat_put_tile:
        IF      TG_PRE
        call    mp_poll
        ENDIF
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
        IF      TG_ANYART
        jr      c,mp_t_other
        push    hl
        ld      de,PICS * 8
        sbc     hl,de
        pop     hl
        jr      nc,mp_t_other           ; not one of the pictures
        ENDIF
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
        IF      TG_ANYART
mp_t_other:
        pop     af
        jp      _mp_tile1               ; (the same arguments)
        ENDIF

        IF      TG_PLANAR
; a = row, b = col, c = inverse, de = a cell: drawn in the cell, or its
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
        ENDIF

; mp_cellbuf = the complement of the TG_BYTES bytes at de (mp_cpl_buf: of
; mp_cellbuf itself).  Uses a, b, de, hl.
        IF      TG_PLANES == 2
mp_cpl_buf:
        ld      de,mp_cellbuf
        ENDIF
mp_cpl:
        ld      hl,mp_cellbuf
        ld      b,TG_BYTES
mp_cpl_lp:
        ld      a,(de)
        IF      TG_XTABLE
mp_cpl_x:
        xor     0
        ELSE
        xor     TG_MASK
        ENDIF
        ld      (hl),a
        inc     de
        inc     hl
        djnz    mp_cpl_lp
        ret

        IF      TG_PLANAR
; void mp_planar(uint8_t col, uint8_t row, const uint8_t *planes, uint8_t
; inverse) __smallc
; A cell from 24 bytes: a plane (blue, red, green) of eight lines after another,
; as plat_put_tile draws the map's pictures (the complement if `inverse`).  Not
; cached: the icons are not in the map.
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
        IF      TG_PLANES == 1
        push    af
        push    bc
        call    mp_expand               ; mp_cellbuf2 = the cell as drawn
        pop     bc
        pop     af
        ld      de,mp_cellbuf2
        ENDIF
        IF      TG_PLANES == 2
        push    af
        push    bc
        ex      de,hl
        ld      de,mp_cellbuf
        ld      bc,24
        ldir
        pop     bc
        pop     af
        ld      de,mp_cellbuf
        ENDIF
        jp      mp_pl_go
        ENDIF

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
        IF      TG_PENS
        and     $0F                     ; the pens
        xor     TG_PENXOR               ; as the library has them
        ELSE
        and     $3F                     ; the colours
        ENDIF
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

; c = the attribute with ink and paper swapped.  Uses a, b.
mp_swap:
        IF      TG_PENS
        ld      a,c
        rlca
        rlca
        and     $0C
        ld      b,a                     ; the ink, as paper
        ld      a,c
        rrca
        rrca
        and     3                       ; the paper, as ink
        or      b
        ld      c,a
        ret
        ELSE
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
        ENDIF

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
        IF      TG_POLL
        call    asm_tile_glyph
        jp      mp_poll
        ELSE
        jp      asm_tile_glyph
        ENDIF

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

; The cell shows something the engine did not draw: forget it (and with an icon
; cache, if it is under the tool icons, they are no longer as they were drawn).
; Keeps a, b, c, de.
        IF      TG_FORGET
mp_forget:
        IF      TG_ICONS
        push    af
        dec     a
        cp      2
        jr      nc,mp_fg_no             ; rows 1 and 2, columns 0 to 27: the tool icons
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
        ENDIF
        call    mp_entry
        ret     c
        ld      (hl),$FF
        inc     hl
        ld      (hl),$FF
        ret
        ENDIF

; void plat_map_forget(void): no cell of the map shows what the shadow says
; (text was drawn over it), and with an icon cache no icon is on the screen.
        PUBLIC  _plat_map_forget
_plat_map_forget:
        IF      TG_ICONS
        ld      hl,mp_istate
        ld      de,mp_istate + 1
        ld      bc,13
        ld      (hl),0
        ldir
        ENDIF
        ld      hl,mp_cache
        ld      de,mp_cache + 1
        ld      bc,40 * MAP_ROWS * 2 - 1
        ld      (hl),$FF
        ldir
        ret
