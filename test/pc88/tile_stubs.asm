; What the tile engine's doubled PC-8801 backend needs that the game's crt gives it, for run.py: the doubling table where the Makefile puts it
; (-pragma-export:__tile_double_table; the test has the table at DBL_AT) and the interrupt stubs (interrupts are not modelled).
        SECTION code_user
        PUBLIC  __tile_double_table
        PUBLIC  l_push_di, l_pop_ei
        defc    __tile_double_table = DBL_AT
l_push_di:
l_pop_ei:       ret
