/* NEC PC-8001mkII platform: the 320x200 bitmap (plat_pc8001mk2.asm draws the cells and the text), the keyboard matrix and the frame count, both polled (no interrupts are used). */
#include <stdint.h>
#include "platform.h"
#include <tile.h>

extern void pc_mode_bitmap(void);
extern void mp_tile_init(void);                 /* the engine and the pictures (the tile glue, plat_pc8001mk2.asm) */
extern uint8_t mp_istate[];                     /* how each tool icon was drawn, 0 if not known (plat_pc8001mk2.asm; plat_map_forget clears them) */
extern uint8_t pc_vsync(void);                  /* 1 once for each time the display's vertical retrace has begun since the last call (plat_input.asm) */
extern uint16_t in_Inkey(void);                 /* z88dk: the ASCII code of a key held down, with the shift state, or 0 and carry (the cursor keys are 11 up, 9 right, 10 down, 8 left) */

void plat_init(void)
{
    pc_mode_bitmap();
    mp_tile_init();
    plat_clear();
}

void plat_exit(void) { }
void plat_flush(void) { }


/* The tool icons: 16x16 pictures of four cells of 16 bytes (z88dk's CHUNKY2), then each icon's face as a byte of four pixels; the one selected is complemented (every pen xor 3),
   a tool there is no money for is thinned to a checkerboard of its face. */
#define NUM_ICONS 14
extern const uint8_t mk_icons[];
#define MAP_ROW 6                              /* the engine's origin (plat_pc8001mk2.asm): a row above the map is a large y */
static uint16_t afford = 0xFFFF;

void plat_afford(uint16_t mask) { afford = mask; }

void plat_icons(uint8_t selected)
{
    uint8_t i, r, c, k, state, face;
    const uint8_t *art;
    uint8_t thin[16];

    for (i = 0; i < NUM_ICONS; ++i) {
        state = (uint8_t)(0xF0 | (i == selected) | (((afford >> i) & 1) << 1));
        if (mp_istate[i] == state)
            continue;
        face = mk_icons[NUM_ICONS * 64 + i];
        for (r = 0; r < 2; ++r)
            for (c = 0; c < 2; ++c) {
                art = mk_icons + (i * 4 + r * 2 + c) * 16;
                if (i == selected || !((afford >> i) & 1)) {
                    for (k = 0; k < 16; ++k) {
                        uint8_t m = ((k >> 1) & 1) ? 0x33 : 0xCC;       /* every other pixel */
                        uint8_t b = art[k];
                        if (!((afford >> i) & 1))
                            b = (uint8_t)((b & m) | (face & ~m));
                        thin[k] = (i == selected) ? (uint8_t)~b : b;
                    }
                    art = thin;
                }
                tile16_draw_art((uint8_t)(i * 2 + c), (uint8_t)(1 + r - MAP_ROW), art);
            }
        mp_istate[i] = state;
    }
}

/* The demand: a letter and seven cells of bar, 56 pixels, the zero mark at pixel 27, `level` pixels to the right in yellow (demand) or to the left in red (a shortfall) over blue.
   (The bars' cells are not in the map: the engine's shadow does not hold them.) */
#define COL_BAR_UP   (1 | (2 << 2))     /* pen 1 (yellow) on pen 2 (blue) */
#define COL_BAR_DOWN (3 | (2 << 2))     /* pen 3 (red) on blue */

void plat_demand(uint8_t col, uint8_t row, char name, int8_t level)
{
    uint8_t k, b, x, fill;
    uint8_t art[8];

    plat_put(col, row, (uint8_t)name);
    for (k = 0; k < 7; ++k) {
        fill = 0;
        for (b = 0; b < 8; ++b) {
            x = (uint8_t)(8 * k + b);
            if (x == 27 || (level > 0 ? x > 27 && x <= 27 + level : level < 0 && x < 27 && x >= 27 + level))
                fill |= (uint8_t)(0x80 >> b);
        }
        art[0] = art[7] = 0;
        art[1] = art[2] = art[3] = art[4] = art[5] = art[6] = fill;
        plat_put_tile((uint8_t)(col + 1 + k), row, art, level < 0 ? COL_BAR_DOWN : COL_BAR_UP, 0);
    }
}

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

    do count(); while (ticks == t);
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

/* The line editor: ENTER ends, ESC cancels, backspace takes a letter back. */
uint8_t plat_text_input(uint8_t col, uint8_t row, char *buf, uint8_t max, uint8_t spaces)
{
    uint8_t n = 0, k;

    buf[0] = 0;
    for (;;) {
        k = plat_key();
        if (!k) {
            plat_idle();
            continue;
        }
        if (k == KEY_ENTER)
            return n != 0;
        if (k == KEY_ESC)
            return 0;
        if ((k == KEY_LEFT || k == 8) && n) {
            buf[--n] = 0;
            plat_put((uint8_t)(col + n), row, ' ');
        } else if (k >= (spaces ? ' ' : '!') && k < 127 && n < max) {
            buf[n++] = (char)k;
            buf[n] = 0;
            plat_put((uint8_t)(col + n - 1), row, k);
        }
    }
}
