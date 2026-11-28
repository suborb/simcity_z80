// z88dk pragmas for the PC-8001mkIISR boot-disc build (make pc8001sr: zcc +pc8001 -subtype=disk): a flat RAM image at $0000, loaded by the boot sector z88dk's crt carries (the ROM is out).
// The planes are paged in at $8000-$BFFF by the placer (plat_pc8001sr.asm, all in code_driver at the start of the image); the uninitialised data follows the image and runs under that window
// (it is used only with RAM paged in), the doubling table is at $FC00 and the stack (512 bytes: the deepest use measured elsewhere is 164) is the top of memory.  The text screen is off, so its RAM ($F300) is the game's.
#pragma output CRT_ENABLE_STDIO = 0
#pragma output CLIB_EXIT_STACK_SIZE = 0
#pragma output CRT_TRIM_BSS = 1
#pragma output CRT_INITIALIZE_BSS = 1
#pragma output REGISTER_SP = 0
// the game draws everything itself, so none of z88dk's console is wanted
#pragma redirect fputc_cons = l_ret
#pragma redirect fputc_cons_generic = l_ret
#pragma redirect fputc_cons_native = l_ret
