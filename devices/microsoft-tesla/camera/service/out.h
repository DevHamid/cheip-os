/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Lumia 830 camera service: finished photos as files, see out.c */
#ifndef LUMIA_OUT_H
#define LUMIA_OUT_H
#include <stddef.h>
#include <stdint.h>

/* what the files say about a photo */
struct facts {
	char when[20];		/* "2026:12:30 18:05:01", empty = unknown */
	float seconds, bias;	/* bias in stops */
	int iso, flash, own_light, own_white;	/* own: set by the user */
	int front;
};

/* which part of the picture (x, y, w, h), then turned clockwise by 0, 90, 180 or 270, then as in a mirror */
struct cut { int x, y, w, h, turn, mirror; };

/* rgba: pw wide, line bytes per row; most_w, most_h: made smaller to fit, 0 = as it is. 0 = written */
int jpeg_write(const char *path, const uint8_t *rgba, size_t line, const struct cut *c, int most_w, int most_h, int quality, const struct facts *f);

extern void (*out_rest)(void);	/* called every few rows: the place to wait while others need the memory */

/* raw: rows of the sensor, 16 = one step, black 1024, white 16368; red, blue: gains that make white; matrix: what
 * red-green and blue-green add to each colour; more: gain still to come */
int dng_write(const char *path, const int16_t *raw, int w, int h, int stride, int turn, int mirror, float red, float blue,
	      const float matrix[3][2], float more, const struct facts *f);
#endif
