/* NEC PC-8001mkIISR platform: the drawing and the screen set-up are in plat_pc8001sr.asm; this has the frame count (the retrace bit of port $40, polled: no interrupts are used) and the keyboard
   (z88dk's in_Inkey on the matrix: the machine is the mkII's) (the line editor is target/common/line_editor.asm).  The tool icons, bars and the mini map's key are the PC-8801's (target/common). */
#include <stdint.h>
#include "platform.h"

extern uint8_t pc_vsync(void);                  /* 1 once for each time the display's vertical retrace has begun since the last call (target/pc8001mk2/plat_input.asm) */
extern uint16_t in_Inkey(void);                 /* z88dk: the ASCII code of a key held down, with the shift state, or 0 and carry (the cursor keys are 11 up, 9 right, 10 down, 8 left) */

#ifdef HAVE_SOUND
extern void ay_poll(void);                      /* a tick of the sound if one is due (target/common/ay_hooks.asm) */
#endif

void plat_flush(void) { }

/* Frames: the retrace bit of port $40 is polled, so a frame is only counted when something asks (plat_clock, plat_idle): the game loop does both at least once a frame. */
static uint16_t ticks;

static void count(void)
{
    ticks += pc_vsync();
}

uint16_t plat_clock(void)
{
    count();
    return ticks;
}

void plat_idle(void)
{
    uint16_t t = ticks;

    do {
        count();
#ifdef HAVE_SOUND
        ay_poll();
#endif
    } while (ticks == t);
}

/* Keys: the matrix is read as a held key (z88dk's in_Inkey: the cursor keys come out as the game's own codes, shift + up is down, shift + right is left).  A key is reported when it goes
   down, and again after a delay and then at a rate, counted in frames. */
#define REPEAT_FIRST 14
#define REPEAT_NEXT 3
uint8_t plat_key(void)
{
    static uint8_t last;
    static uint16_t when;
    uint8_t k;

    count();
    k = (uint8_t)in_Inkey();
    if (k >= 0x80)
        k = 0;                                  /* (the function keys are not used) */
    if (!k) {
        last = 0;
        return 0;
    }
    if (k != last) {
        last = k;
        when = (uint16_t)(ticks + REPEAT_FIRST);
        return k;
    }
    if ((int16_t)(ticks - when) >= 0) {
        when = (uint16_t)(ticks + REPEAT_NEXT);
        return k;
    }
    return 0;
}
