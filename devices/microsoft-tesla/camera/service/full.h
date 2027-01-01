/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Lumia 830 camera service: rear photos with every pixel of the sensor, see full.c */
#ifndef LUMIA_FULL_H
#define LUMIA_FULL_H
#include <stddef.h>
#include <stdint.h>

enum { FULL_W = 4096, FULL_H = 3072, FULL_STRIDE = FULL_W * 5 / 4, FULL_RAW = FULL_STRIDE * FULL_H,
       FULL_PW = 2880, FULL_PH = 3840, FULL_STEPS = 7 };

/* how to develop: gains of red and blue, the rest of the gain, stray light, gain of the sensor, daylight 0..1 */
struct full_look { float r, b, digital, dark, gain, day; };

int full_colours(const char *file);
int full_open(float gain, float trust);		/* memory for one photo; 0 = there is enough */
void full_step(int step, const uint8_t *raw, int part, int parts);	/* every picture: steps 0 to FULL_STEPS - 1, each in parts */
void full_added(void);				/* after the last step */
int full_shift(int *x, int *y);			/* how far the last picture had moved; share of it that fitted, in percent */
void full_look(const struct full_look *l);	/* before developing */
void full_develop(uint8_t *rgba, size_t line, int part, int parts);
const int16_t *full_raw(int *w, int *h, int *stride);	/* the sum itself: 16 = one step of the sensor */
void full_close(void);
#endif
