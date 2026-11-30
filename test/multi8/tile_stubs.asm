; What the tile engine's Multi 8 backend needs that the game's crt gives it, for run.py with MP_EXTRA (MULTI8_TILE): the paging
; values of the 64k subtype (graphics mode: __vram_in as the library's mode 2 sets it), and the doubling table where the Makefile
; puts it (-pragma-export:__tile_double_table).
        SECTION code_user
        PUBLIC  __vram_in, __vram_out
        PUBLIC  __tile_double_table
        defc    __tile_double_table = $F800
__vram_in:      defb    $38
__vram_out:     defb    $2F
; (interrupts are not modelled)
        PUBLIC  l_push_di, l_pop_ei
l_push_di:
l_pop_ei:       ret
