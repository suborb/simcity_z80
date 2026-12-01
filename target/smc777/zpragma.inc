// z88dk pragmas for the Sony SMC-777 disc build (make smc777): the program is at $0100, loaded by z88dk's IPL.
#pragma output CRT_ENABLE_STDIO = 0
#pragma output CLIB_EXIT_STACK_SIZE = 0
// the game draws everything itself, so none of z88dk's console is wanted
#pragma redirect fputc_cons = l_ret
#pragma redirect fputc_cons_generic = l_ret
// the art is registered (tile_art_table), never defined: the generic tile_define is not wanted
#pragma redirect __tile_nat_define = l_ret
// (and no runs of ids are drawn: the map goes by tile16_put, a cell at a time)
#pragma redirect __tile_run_draw = l_ret
