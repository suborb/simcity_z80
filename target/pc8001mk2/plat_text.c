/* The coloured budget and evaluation screens (HAVE_TEXT_COLOUR: ui/budget.c, ui/evaluation.c): recolouring text already drawn, and bar charts.
   The attributes are the Spectrum's (ink bits 0-2, paper bits 3-5: black, blue, red, magenta, green, cyan, yellow, white), and there are four pens (0 green, 1 yellow, 2 blue,
   3 red: the art's logical ones, see plat_pc8001mk2.asm), so: black is blue (the text's own paper: yellow on blue is the normal text), blue, red and magenta are red, green and cyan are green,
   yellow and white are yellow. */
#include <stdint.h>
#include "platform.h"

#ifdef HAVE_TEXT_COLOUR
extern uint8_t mp_buf[16];
extern uint8_t mp_rowbuf[];
extern void mp_cell_read(uint8_t *screen) __z88dk_fastcall;
extern void mp_cell_write(uint8_t *screen) __z88dk_fastcall;

static const uint8_t pen_of[8] = { 2, 3, 3, 3, 0, 0, 1, 1 };       /* (logical: the physical pen is (it + 2) & 3) */

/* n cells from (col, row): the glyph's pixels take the ink and the rest the paper.  Whatever pens a cell has, its background is the pen of its top left pixel (the font keeps the left
   column and the top row of a glyph clear), so the glyph is the pixels that differ from that. */
void plat_text_attr(uint8_t col, uint8_t row, uint8_t n, uint8_t attr)
{
    uint8_t ink = (uint8_t)((pen_of[attr & 7] + 2) & 3), paper = (uint8_t)((pen_of[(attr >> 3) & 7] + 2) & 3);
    uint8_t *a = (uint8_t *)(0x8000u + (uint16_t)row * 640 + (uint16_t)col * 2);
    uint8_t i, p, bg, v, x;

    for (; n; --n, a += 2) {
        mp_cell_read(a);
        bg = (uint8_t)(mp_buf[0] >> 6);
        for (i = 0; i < 16; ++i) {
            v = mp_buf[i];
            x = 0;
            for (p = 0; p < 4; ++p)
                x = (uint8_t)((x << 2) | (((v >> (6 - 2 * p)) & 3) != bg ? ink : paper));
            mp_buf[i] = x;
        }
        mp_cell_write(a);
    }
}

/* a bar `cells` wide (a cell: a picture of six lines of the fill with a blank line above and below): the first `fill` pixels in the ink, the rest in the paper */
void plat_bar(uint8_t col, uint8_t row, uint8_t cells, uint8_t fill, uint8_t attr)
{
    uint8_t i, k, f, art[8];
    int16_t px;
    uint8_t colour = (uint8_t)(pen_of[attr & 7] | (pen_of[(attr >> 3) & 7] << 2));

    art[0] = art[7] = 0;
    for (i = 0; i < cells; ++i) {
        px = (int16_t)fill - 8 * i;
        f = px >= 8 ? 0xFF : px <= 0 ? 0 : (uint8_t)(0xFF << (8 - px));
        for (k = 1; k < 7; ++k)
            art[k] = f;
        plat_put_tile((uint8_t)(col + i), row, art, colour, 0);     /* (the buffer is not in the art table: the placer always draws it) */
    }
}
#endif
