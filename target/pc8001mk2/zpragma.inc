// z88dk pragmas for the PC-8001mkII boot-disc build (make pc8001mk2: zcc +pc8001 -subtype=disk): a flat RAM image at $0000, loaded by the boot sector z88dk's crt carries (the ROM is out).
// The 320x200 plane is paged in at $8000-$BFFF by the few routines of code_driver only (below $8000); the uninitialised data follows the image and may cross it.  The text screen's DMA
// buffer is at $F300, and the stack is just under it.
#pragma output CRT_ENABLE_STDIO = 0
#pragma output CLIB_EXIT_STACK_SIZE = 0
#pragma output CRT_TRIM_BSS = 1
#pragma output CRT_INITIALIZE_BSS = 1
// the game draws everything itself, so none of z88dk's console is wanted
#pragma redirect fputc_cons = l_ret
#pragma redirect fputc_cons_generic = l_ret
#pragma redirect fputc_cons_native = l_ret
// the art is registered (tile_art_table), never defined: the generic tile_define is not wanted
#pragma redirect __tile_nat_define = l_ret
