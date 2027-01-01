// SPDX-License-Identifier: GPL-3.0-or-later
/* Lumia 830 camera service: picture processing, brightness, colour and focus.
 * Nothing here touches hardware, so all of it can be tested on made-up frames.
 *
 * The sensor lies on its side in the phone. Pictures are turned upright here, while they are
 * made: the interface would do it one pixel at a time and could not keep up. */
#ifndef CORE_H
#define CORE_H
#include <arm_neon.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

enum { BLACK = 64, WHITE = 1023, PAD = 16, MARGIN = 64, LUT = 4096 + 2 * MARGIN,
       /* live view: the interface shows the middle 720 columns of 1280 */
       PW = 1280, PH = 960, VW = 720, PX = (PW - VW) / 2, RGBA_VIEW = PW * PH * 4,
#ifdef FRONT
       /* the small camera above the screen: every raw pixel becomes one of the picture */
       W = 1296, H = 736, STRIDE = 1624, CX = 84, CY = 4, CW = 480, CH = 360,
#elif defined(FULL)
       /* the rear sensor with every pixel by itself, for photos in good light */
       W = 4096, H = 3072, STRIDE = W * 5 / 4, CX = 64, CY = 48, CW = 1920, CH = 1440,
#else
       /* one colour comes from 2x2 raw pixels. The lens does not light the very corners, so
	* the picture is the middle 960x720 of the 1024x768 colours */
       W = 2048, H = 1536, STRIDE = W * 5 / 4, CX = 32, CY = 24, CW = 960, CH = 720,
#endif
       RAW_SIZE = STRIDE * H, FW = CH * 2, FH = CW * 2, RGBA_FULL = FW * FH * 4,	/* photo */
       RGBA_MOST = (int)RGBA_FULL > (int)RGBA_VIEW ? (int)RGBA_FULL : (int)RGBA_VIEW,
       R0 = CY * 2, ROWS = CH * 2 };	/* raw rows used: R0 .. R0 + ROWS */

static inline float clampf(float v, float lo, float hi) { return v < lo ? lo : v > hi ? hi : v; }

/* ---- brightness curve: raw in quarter steps to 8-bit picture, one table per colour ---- */
struct luts { uint8_t r[LUT], g[LUT], b[LUT]; };

static inline float curve(float v)
{
	v = v < 0 ? 0 : v > 1 ? 1 : v;
	/* the brightest part bends instead of breaking off */
	v = v > 0.7f ? 0.7f + 0.3f * (1 - powf(1 - (v - 0.7f) / 0.3f, 1.35f)) : v;
	v = v <= 0.0031308f ? 12.92f * v : 1.055f * powf(v, 1 / 2.4f) - 0.055f;
	return v + 0.62f * v * (1 - v) * (2 * v - 1) * (v < 0.5f ? 1.25f : 1);	/* contrast */
}

static inline void lut_fill(uint8_t *t, float gain, float dark)
{
	static uint8_t c[4097];
	static int have;

	if (!have) { for (int i = 0; i <= 4096; i++) c[i] = (uint8_t)(255 * curve(i / 4096.0f) + 0.5f); have = 1; }
	int k = (int)(gain * 4096 * 4096 / (4 * (WHITE - BLACK)) + 0.5f), z = MARGIN + 4 * BLACK + (int)(4 * dark + 0.5f);

	for (int i = 0; i < LUT; i++) {
		int64_t v = (int64_t)(i - z) * k >> 12;

		t[i] = c[v < 0 ? 0 : v > 4096 ? 4096 : v];
	}
}

/* white balance and digital gain; no colour goes below 1, or bright white would turn coloured */
static inline void luts_fill(struct luts *t, float r, float b, float digital, float dark)
{
	float k = digital / fminf(1, fminf(r, b));

	/* stray light is as grey as the picture: less of it in the colours the sensor sees less of */
	lut_fill(t->r, r * k, dark / r);
	lut_fill(t->g, k, dark);
	lut_fill(t->b, b * k, dark / b);
}

/* ---- what the converting threads are told ---- */
struct look {
	struct luts t;
	uint8_t shade[CH / 4][CW];	/* 128 = 1, after the curve: the lens darkens the corners; one for four rows */
	int16_t rr, rb, gr, gb, br, bb;	/* colour matrix: what red-green and blue-green add to each colour, 4096 = 1 */
	int8_t off[H][2];		/* what the even and odd pixels of each raw row read too high, in quarter steps */
	uint8_t noise, keep, sharp;	/* live view: noise in 8-bit steps; share of the last picture kept (128 = 1); 64 = 1 */
	uint8_t mix[CH / 16][CW / 16];	/* the share kept, square by square: nothing where something moves */
	float gain;			/* sensor gain, for the noise of a photo */
	int merged;			/* photo: pictures already added up */
	uint8_t peak;			/* live view: mark what is sharp; how much an edge must stand out, 0 = off */
#ifdef FRONT
	int ox, oy;			/* the first red pixel: the sensor's order changes when it turns the picture over */
	float share;			/* live view: of the new picture; 0 = photo, all count the same */
	uint8_t fresh[H / 32 + 1][W / 32 + 1];	/* and square by square: 128 = only the new picture, something moves there */
#endif
};

static inline void shade_init(struct look *l)
{
	for (int y = 0; y < CH / 4; y++) for (int x = 0; x < CW; x++) {
#ifdef FRONT
		const float corner = 373;
#elif defined(FULL)
		const float corner = 1280;
#else
		const float corner = 640;
#endif
		float u = (x - CW / 2 + 0.5f) / corner, v = (4 * y + 1.5f - CH / 2 + 0.5f) / corner, q = u * u + v * v;	/* 1 = corner of the sensor */

		l->shade[y][x] = (uint8_t)(128 * powf(1 + 0.35f * q + 0.75f * q * q, 1 / 2.2f) + 0.5f);
	}
}

/* The sensor's red, green and blue overlap: a matrix pulls them apart, grey stays as it is. These
 * numbers say what red minus green and blue minus green add to red, green and blue, in lamp light
 * and in daylight (between 5000 and 6500 K). The table here is not measured: it takes OVERLAP of
 * each of the other two colours out of every colour, the same for any camera and light. The one
 * made for this phone is read from its own Windows, see lumia-cam-import. */
#define OVERLAP 0.35f
#define PLAIN { { 1 + 2 * OVERLAP, -OVERLAP }, { -OVERLAP, -OVERLAP }, { -OVERLAP, 1 + 2 * OVERLAP } }
static float colour_lamp[3][2] = PLAIN, colour_day[3][2] = PLAIN;

/* lines "rear lamp a b c d e f"; both tables of a camera, or none; returns 1 when they were taken */
static inline int colours_read(const char *path, const char *camera)
{
	float got[2][3][2];
	int have = 0;
	char line[200], name[8], light[8];
	FILE *f = fopen(path, "re");

	if (!f) return 0;
	while (fgets(line, sizeof line, f)) {
		float v[6];
		int k, ok = 1;

		if (sscanf(line, "%7s %7s %f %f %f %f %f %f", name, light, v, v + 1, v + 2, v + 3, v + 4, v + 5) != 8 || strcmp(name, camera)) continue;
		k = !strcmp(light, "day") ? 1 : !strcmp(light, "lamp") ? 0 : -1;
		for (int i = 0; i < 6; i++) ok &= v[i] > -4 && v[i] < 4;	/* false for a nan, too */
		if (k < 0 || !ok) continue;
		memcpy(got[k], v, sizeof v);
		have |= 1 << k;
	}
	fclose(f);
	if (have != 3) return 0;
	memcpy(colour_lamp, got[0], sizeof colour_lamp);
	memcpy(colour_day, got[1], sizeof colour_day);
	return 1;
}

static inline void look_colour(struct look *l, float sat, float day)	/* sat: 1 = full colour; day: 0 lamps .. 1 daylight */
{
	int16_t *to[3][2] = { { &l->rr, &l->rb }, { &l->gr, &l->gb }, { &l->br, &l->bb } };

	for (int i = 0; i < 2; i++) {
		float m[3], y;

		for (int k = 0; k < 3; k++) m[k] = colour_lamp[k][i] + (colour_day[k][i] - colour_lamp[k][i]) * day;
		y = 0.299f * m[0] + 0.587f * m[1] + 0.114f * m[2];	/* brightness stays, colour is added around it */
		for (int k = 0; k < 3; k++) *to[k][i] = (int16_t)lrintf(4096 * (y + sat * (m[k] - y)));
	}
}

/* ---- row noise ----
 * The sensor adds a small random step to every row, a new one for each picture, and separate
 * ones for the even and the odd pixels; upright these are thin vertical lines. A step is the
 * same all along its row, and what the scene does is not: so every row is measured in 15 pieces
 * against its neighbours, and the pieces where nothing goes on have the say. */
enum { PIECES = CW * 2 / 128, PIECES4 = (PIECES + 3) & ~3 };
typedef float piece_state[ROWS][2][PIECES4];
struct rows { piece_state sum; float scene[ROWS][2]; int seen; };

static inline void row_pieces(const uint8_t *raw, struct rows *r, int y0, int y1)	/* rows R0 + y0 .. R0 + y1 */
{
	/* four pixels, then a byte of low bits: which bytes hold even pixels, which odd ones */
	static const uint8_t is[2][5][16] = {
		{ { 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255 },
		  { 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0 },
		  { 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255 },
		  { 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0 },
		  { 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0 } },
		{ { 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0 },
		  { 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255 },
		  { 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0 },
		  { 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255 },
		  { 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0, 0, 255, 0, 255, 0 } } };

	for (int y = y0; y < y1; y++) {
		const uint8_t *a = raw + (size_t)(R0 + y) * STRIDE + CX * 2 * 5 / 4;

		for (int p = 0; p < PIECES; p++, a += 160) {
			uint16x8_t n[2] = { vdupq_n_u16(0), vdupq_n_u16(0) };

			__builtin_prefetch(a + 320);
			for (int k = 0; k < 10; k++) {
				uint8x16_t v = vld1q_u8(a + 16 * k);

				for (int h = 0; h < 2; h++) n[h] = vpadalq_u8(n[h], vandq_u8(v, vld1q_u8(is[h][k % 5])));
			}
			for (int h = 0; h < 2; h++) {
				uint64x2_t t = vpaddlq_u32(vpaddlq_u16(n[h]));

				r->sum[y][h][p] = (float)(vgetq_lane_u32(vreinterpretq_u32_u64(t), 0) + vgetq_lane_u32(vreinterpretq_u32_u64(t), 2)) * (4 / 64.0f);	/* mean, in raw steps */
			}
		}
	}
}

/* An upright edge from top to bottom of the picture still looks like a step, but it is there again
 * in the next picture: while the phone is still, what stays the same is the scene's.
 * gain: of the sensor; share: how much of the picture moved. Colour rows y0 .. y1; when all are
 * done, rows_done() */
static inline void row_offsets(struct rows *r, struct look *l, float strength, float gain, float share, int y0, int y1)
{
	enum { REACH = 8, AROUND = 3 };
	const float lost = share < 0.02f ? 0 : share > 0.06f ? 1 : (share - 0.02f) / 0.04f;	/* how much of what was learnt is of no use now */
	const float learn = r->seen < 14 ? 1.0f / (r->seen + 2) : 0.0625f;
#ifdef FRONT
	const float size = 0.05f + 0.012f * gain;	/* of the steps to expect: measured in the dark */
#else
	const float size = 0.1f + 0.055f * gain;
#endif
	const float var = size * size, most = 3.5f * size;
	const float sure = 2 * size / sqrtf((float)(r->seen < 30 ? r->seen + 1 : 31));
	const int first = y0 < AROUND ? 0 : y0 - AROUND, last = y1 > CH - AROUND ? CH : y1 + AROUND;

	for (int odd = 0; odd < 2; odd++) {
		static __thread float d[CH][2][PIECES4], act[CH][PIECES4];
		float around[2][PIECES4], calm[PIECES4] = { 0 };
		int have = -1;		/* the reach `around` holds */

		for (int i = first; i < last; i++) {
			/* the same reach on both sides, or a slope would look like a step */
			int k = i < REACH ? i : REACH;

			if (CH - 1 - i < k) k = CH - 1 - i;
			for (int p = 0; p < PIECES4; p++) act[i][p] = 0;
			for (int h = 0; h < 2; h++) {
				const float part = k ? 0.5f / k : 0, *me = r->sum[2 * i + odd][h];

				if (have == REACH && k == REACH) {	/* one row further: only the ends change */
					const float *in = r->sum[2 * (i + k) + odd][h], *out = r->sum[2 * (i - k - 1) + odd][h], *was = r->sum[2 * (i - 1) + odd][h];

					for (int p = 0; p < PIECES4; p++) around[h][p] += in[p] - out[p] + was[p] - me[p];
				} else {
					for (int p = 0; p < PIECES4; p++) around[h][p] = 0;
					for (int q = 1; q <= k; q++) for (int p = 0; p < PIECES4; p++) around[h][p] += r->sum[2 * (i - q) + odd][h][p] + r->sum[2 * (i + q) + odd][h][p];
				}
				for (int p = 0; p < PIECES4; p++) { float e = k ? me[p] - around[h][p] * part : 0; d[i][h][p] = e; act[i][p] += e * e; }
			}
			have = i % 64 ? k : -1;	/* sums anew now and then: no errors pile up */
		}
		for (int i = y0; i < y1; i++) {
			float w[PIECES4], all = 0, off[2] = { 0, 0 }, n = 0;
			int a = i < AROUND ? 0 : i - AROUND, b = i > CH - 1 - AROUND ? CH - 1 : i + AROUND;

			if (i == y0 || a == 0 || b == CH - 1) {
				for (int p = 0; p < PIECES4; p++) calm[p] = 0;
				for (int q = a; q <= b; q++) for (int p = 0; p < PIECES4; p++) calm[p] += act[q][p];
			} else {
				for (int p = 0; p < PIECES4; p++) calm[p] += act[b][p] - act[a - 1][p];
			}
			for (int p = 0; p < PIECES; p++) {
				float v = calm[p] / (2 * (b - a + 1)) - 1.1f * var;	/* how much goes on here, without the steps themselves */

				v = v < 0.2f ? 0.2f : v;
				w[p] = 1 / (v * v); n += v * w[p] * w[p]; all += w[p];
				off[0] += w[p] * d[i][0][p]; off[1] += w[p] * d[i][1][p];
			}
			n /= all * all;		/* the error to expect; the more, the less is done */
			for (int h = 0; h < 2; h++) {
				float o = clampf(off[h] / all, -most, most), *mean = &r->scene[2 * i + odd][h];
				/* what stays the same counts only as far as chance cannot explain it */
				float stays = *mean > sure ? *mean - sure : *mean < -sure ? *mean + sure : 0;
				int e = (int)lrintf(4 * strength * (o - stays * (1 - lost)) * (stays != 0 && lost < 1 ? 1 : var / (var + n)));

				if (lost >= 1) *mean = 0; else *mean += (o - *mean) * learn;
				l->off[R0 + 2 * i + odd][h] = (int8_t)(e > 12 ? 12 : e < -12 ? -12 : e);
			}
		}
	}
}

static inline void rows_done(struct rows *r, float share) { r->seen = share > 0.06f ? 0 : r->seen + 1; }

/* ---- colour ---- */
struct dif { int16x8_t r, g, b; };	/* what to add to green */

static inline uint8x16_t scale(uint8x16_t v, uint8x16_t k)
{
	return vcombine_u8(vqrshrn_n_u16(vmull_u8(vget_low_u8(v), vget_low_u8(k)), 7), vqrshrn_n_u16(vmull_u8(vget_high_u8(v), vget_high_u8(k)), 7));
}

/* dr, db: red and blue minus green, times 8 (the products keep the top half, and 8 * 4096 = 1) */
static inline struct dif matrix(int16x8_t dr, int16x8_t db, const struct look *l)
{
	struct dif d;

	d.r = vaddq_s16(vqrdmulhq_n_s16(dr, l->rr), vqrdmulhq_n_s16(db, l->rb));
	d.g = vaddq_s16(vqrdmulhq_n_s16(dr, l->gr), vqrdmulhq_n_s16(db, l->gb));
	d.b = vaddq_s16(vqrdmulhq_n_s16(dr, l->br), vqrdmulhq_n_s16(db, l->bb));
	return d;
}

static inline uint8x8_t plus(int16x8_t g, int16x8_t d) { return vqmovun_s16(vaddq_s16(g, d)); }

/* minus green, times 8, and evened out along the row: colour needs less detail than light */
static inline void colour_row(const uint8_t *c, const uint8_t *g, int16_t *d)	/* CW each, d with PAD at both ends */
{
	int16_t t[CW + 2 * PAD], *p = t + PAD;

	for (int x = 0; x < CW; x += 8) vst1q_s16(p + x, vreinterpretq_s16_u16(vsubl_u8(vld1_u8(c + x), vld1_u8(g + x))));
	for (int i = 1; i <= 2; i++) { p[-i] = p[0]; p[CW - 1 + i] = p[CW - 1]; }
	for (int x = 0; x < CW; x += 8) {
		int16x8_t m = vaddq_s16(vld1q_s16(p + x), vaddq_s16(vld1q_s16(p + x - 1), vld1q_s16(p + x + 1)));

		vst1q_s16(d + x, vaddq_s16(vaddq_s16(m, m), vaddq_s16(vld1q_s16(p + x - 2), vld1q_s16(p + x + 2))));
	}
}

/* the same once more, over five places two apart: against colour noise in dim light */
static inline void wider(int16_t *d)
{
	int16_t t[CW + 2 * PAD], *p = t + PAD;

	memcpy(p, d, CW * 2);
	for (int i = 1; i <= 4; i++) { p[-i] = p[0]; p[CW - 1 + i] = p[CW - 1]; }
	for (int x = 0; x < CW; x += 8) {
		int16x8_t a = vhaddq_s16(vld1q_s16(p + x - 4), vld1q_s16(p + x + 4)), b = vhaddq_s16(vld1q_s16(p + x - 2), vld1q_s16(p + x + 2));

		vst1q_s16(d + x, vrhaddq_s16(vhaddq_s16(a, b), vhaddq_s16(b, vld1q_s16(p + x))));	/* 1 3 (4) 3 1 */
	}
}

static inline int16x8_t three(const int16_t *a, const int16_t *b, const int16_t *c)	/* 1 2 1 across rows */
{
	return vrhaddq_s16(vld1q_s16(b), vhaddq_s16(vld1q_s16(a), vld1q_s16(c)));
}

/* In the shadows, no brighter than the noise, colour is only noise, and most of it blue: there it
 * fades out. g: eight places, green of four pixels each added up; dr, db: red and blue minus green,
 * times 8 (something deep red has light, but hardly any green); n: noise in 8-bit steps */
static inline struct dif faded(struct dif d, uint16x8_t g, int16x8_t dr, int16x8_t db, unsigned n)
{
	const unsigned span = 8 * n;	/* full colour from 2.5 n on */
	int16x8_t more = vmaxq_s16(vmaxq_s16(dr, vshrq_n_s16(db, 1)), vdupq_n_s16(0));
	uint16x8_t l = vaddq_u16(g, vshrq_n_u16(vreinterpretq_u16_s16(more), 1)), t = vminq_u16(vqsubq_u16(l, vdupq_n_u16((uint16_t)(2 * n))), vdupq_n_u16((uint16_t)span));
	int16x8_t f = vreinterpretq_s16_u16(vmulq_n_u16(t, (uint16_t)(32767 / span)));

	d.r = vqdmulhq_s16(d.r, f); d.g = vqdmulhq_s16(d.g, f); d.b = vqdmulhq_s16(d.b, f);
	return d;
}

static inline uint16x8_t light4(const uint8_t *a, const uint8_t *b) { return vaddq_u16(vpaddlq_u8(vld1q_u8(a)), vpaddlq_u8(vld1q_u8(b))); }

#ifdef FRONT
enum { SOFT = 3 };
#elif defined(FULL)
static int16_t SOFT;	/* quarters: none in good light */
#endif

/* light with more bite: what stands out from the four neighbours, except noise */
static inline int16x8_t sharper(const uint8_t *u, const uint8_t *m, const uint8_t *d, uint8x8_t core, int16x8_t k)
{
	uint8x8_t v = vld1_u8(m);
	int16x8_t g = vreinterpretq_s16_u16(vmovl_u8(v));
	uint16x8_t around = vaddq_u16(vaddl_u8(vld1_u8(u), vld1_u8(d)), vaddl_u8(vld1_u8(m - 1), vld1_u8(m + 1)));
	int16x8_t e = vsubq_s16(vshlq_n_s16(g, 2), vreinterpretq_s16_u16(around));	/* times 4 */
	int16x8_t c = vreinterpretq_s16_u16(vshll_n_u8(core, 2)), a = vqsubq_s16(vabsq_s16(e), c);

	a = vminq_s16(vmaxq_s16(a, vdupq_n_s16(0)), vdupq_n_s16(140));
	a = vshrq_n_s16(vmulq_s16(a, k), 8);
#if defined(FRONT) || defined(FULL)
	/* and what stands out no more than noise does is mostly noise here: towards the neighbours with it */
	int16x8_t s = vminq_s16(vmaxq_s16(e, vnegq_s16(c)), c);

	g = vsubq_s16(g, vrshrq_n_s16(vmulq_n_s16(s, SOFT), 4));
#endif
	return vaddq_s16(g, vbslq_s16(vcltq_s16(e, vdupq_n_s16(0)), vnegq_s16(a), a));
}

/* sixteen finished rows of red, green, blue become sixteen upright columns */
static inline void turn16(uint8x16_t *v)
{
	uint8x16_t a[16];

	for (int i = 0; i < 8; i++) { uint8x16x2_t z = vzipq_u8(v[i], v[i + 8]); a[2 * i] = z.val[0]; a[2 * i + 1] = z.val[1]; }
	for (int i = 0; i < 8; i++) { uint8x16x2_t z = vzipq_u8(a[i], a[i + 8]); v[2 * i] = z.val[0]; v[2 * i + 1] = z.val[1]; }
	for (int i = 0; i < 8; i++) { uint8x16x2_t z = vzipq_u8(v[i], v[i + 8]); a[2 * i] = z.val[0]; a[2 * i + 1] = z.val[1]; }
	for (int i = 0; i < 8; i++) { uint8x16x2_t z = vzipq_u8(a[i], a[i + 8]); v[2 * i] = z.val[0]; v[2 * i + 1] = z.val[1]; }
}

/* rgb[colour][row][x], w wide; to the 16 columns starting at o, whose rows are `line` bytes apart */
static inline void put_columns(uint8_t *rgb, int w, uint8_t *o, size_t line)
{
	for (int x = 0; x < w; x += 16) {
		uint8x16_t c[3][16];

		for (int k = 0; k < 3; k++) { for (int i = 0; i < 16; i++) c[k][i] = vld1q_u8(rgb + (size_t)(k * 16 + i) * w + x); turn16(c[k]); }
		for (int i = 0; i < 16; i++) {
			uint8x16x4_t q = { { c[0][i], c[1][i], c[2][i], vdupq_n_u8(255) } };

			vst4q_u8(o + (size_t)(w - 1 - x - i) * line, q);
		}
	}
}

static inline void ends(uint8_t *p, int w) { p[-1] = p[0]; p[w] = p[w - 1]; }

static inline void unpack8(const uint8_t *s, uint16x8_t *o)	/* 10 bytes to 8 pixels */
{
	static const uint8_t hi[8] = { 0, 1, 2, 3, 5, 6, 7, 8 }, lo[8] = { 4, 4, 4, 4, 9, 9, 9, 9 };
	static const int8_t sh[8] = { 0, -2, -4, -6, 0, -2, -4, -6 };
	uint8x8x2_t t = { { vld1_u8(s), vreinterpret_u8_u16(vld1_dup_u16((const uint16_t *)(const void *)(s + 8))) } };

	*o = vorrq_u16(vshll_n_u8(vtbl2_u8(t, vld1_u8(hi)), 2), vmovl_u8(vand_u8(vshl_u8(vtbl2_u8(t, vld1_u8(lo)), vld1_s8(sh)), vdup_n_u8(3))));
}

/* ---- live view ----
 * Light at every pixel of the screen, colour for every 2x2 of them: the eye does not see the
 * difference, and it halves the work. */
typedef uint8_t view_state[CH][3][CW];	/* the last picture, before the colour matrix */
enum { HW = CW / 2 };

static inline void look_up(const uint16_t *i, const uint8_t *t, uint8_t *o)
{
	for (int x = 0; x < CW; x += 4) {
		unsigned a = i[x], b = i[x + 1], c = i[x + 2], d = i[x + 3];

		a = t[a]; b = t[b]; c = t[c]; d = t[d];
		o[x] = (uint8_t)a; o[x + 1] = (uint8_t)b; o[x + 2] = (uint8_t)c; o[x + 3] = (uint8_t)d;
	}
}

/* row y of the colours: light to g, and red and blue minus green added to dr, db, two pixels together */
static inline void view_row(const uint8_t *raw, const struct look *l, int y, uint8_t *g, int16_t *dr, int16_t *db, uint8_t (*old)[CW])
{
	const uint8_t *a = raw + (size_t)(R0 + 2 * y) * STRIDE + CX * 2 * 5 / 4, *b = a + STRIDE, *shade = l->shade[y / 4];
	const int8_t *oa = l->off[R0 + 2 * y], *ob = l->off[R0 + 2 * y + 1];
	const uint16x8_t zr = vdupq_n_u16((uint16_t)(MARGIN - oa[0])), zg = vdupq_n_u16((uint16_t)(MARGIN - ((oa[1] + ob[0]) >> 1))), zb = vdupq_n_u16((uint16_t)(MARGIN - ob[1]));
	uint16_t idx[3][CW] __attribute__((aligned(16)));
	uint8_t c[3][CW] __attribute__((aligned(16))), n[2][CW] __attribute__((aligned(16)));

	for (int x = 0; x < CW; x += 8, a += 20, b += 20) {
		uint16x8_t p, q, r, s;

		__builtin_prefetch(a + 192); __builtin_prefetch(b + 192);
		unpack8(a, &p); unpack8(a + 10, &q); unpack8(b, &r); unpack8(b + 10, &s);
		uint16x8x2_t A = vuzpq_u16(p, q), B = vuzpq_u16(r, s);

		vst1q_u16(idx[0] + x, vaddq_u16(vshlq_n_u16(A.val[0], 2), zr));
		vst1q_u16(idx[1] + x, vaddq_u16(vshlq_n_u16(vaddq_u16(A.val[1], B.val[0]), 1), zg));
		vst1q_u16(idx[2] + x, vaddq_u16(vshlq_n_u16(B.val[1], 2), zb));
	}
	look_up(idx[0], l->t.r, c[0]); look_up(idx[1], l->t.g, c[1]); look_up(idx[2], l->t.b, c[2]);

	uint8_t *R = old ? old[0] : n[0], *B = old ? old[2] : n[1];
	const uint8_t *mix = l->mix[y / 16];

	if (old && l->keep) {
		/* where nothing moved, keep a part of the last picture: noise goes, detail stays */
		const uint8x16_t still = vdupq_n_u8((l->noise + 1) / 3), whole = vdupq_n_u8(128);
		int8_t t[CW + 2 * PAD], *e = t + PAD;

		__builtin_prefetch(old[3]); __builtin_prefetch(old[4]); __builtin_prefetch(old[5]);
		for (int x = 0; x < CW; x += 16) {
			uint8x16_t k = vld1q_u8(shade + x), v = scale(vld1q_u8(c[1] + x), k), w = scale(vld1q_u8(c[0] + x), k);

			vst1q_u8(c[1] + x, v); vst1q_u8(c[0] + x, w); vst1q_u8(c[2] + x, scale(vld1q_u8(c[2] + x), k));
			/* half of the change: green counts more than red, blue is too noisy to ask */
			int8x16_t dg = vreinterpretq_s8_u8(vhsubq_u8(v, vld1q_u8(old[1] + x))), dr_ = vreinterpretq_s8_u8(vhsubq_u8(w, vld1q_u8(old[0] + x)));

			vst1q_s8(e + x, vrhaddq_s8(dg, vrhaddq_s8(dg, dr_)));
		}
		for (int i = 1; i <= 2; i++) { e[-i] = e[0]; e[CW - 1 + i] = e[CW - 1]; }
		for (int x = 0; x < CW; x += 16) {
			/* seen over five pixels, so that noise does not pass for movement */
			int8x16_t s = vrhaddq_s8(vrhaddq_s8(vld1q_s8(e + x - 2), vld1q_s8(e + x + 2)), vhaddq_s8(vld1q_s8(e + x - 1), vld1q_s8(e + x + 1)));
			uint8x16_t m = vqsubq_u8(vreinterpretq_u8_s8(vqabsq_s8(vhaddq_s8(s, vld1q_s8(e + x)))), still);
			uint8x16_t k = vqsubq_u8(vdupq_n_u8(mix[x / 16]), vqshlq_n_u8(m, 4)), w = vsubq_u8(whole, k);

			for (int q = 0; q < 3; q++) {
				uint8x16_t v = vld1q_u8(c[q] + x), o = vld1q_u8(old[q] + x);

				vst1q_u8(old[q] + x, vcombine_u8(vrshrn_n_u16(vmlal_u8(vmull_u8(vget_low_u8(v), vget_low_u8(w)), vget_low_u8(o), vget_low_u8(k)), 7),
								 vrshrn_n_u16(vmlal_u8(vmull_u8(vget_high_u8(v), vget_high_u8(w)), vget_high_u8(o), vget_high_u8(k)), 7)));
			}
		}
		memcpy(g, old[1], CW);
	} else {
		for (int x = 0; x < CW; x += 16) {
			uint8x16_t k = vld1q_u8(shade + x);

			vst1q_u8(R + x, scale(vld1q_u8(c[0] + x), k)); vst1q_u8(g + x, scale(vld1q_u8(c[1] + x), k)); vst1q_u8(B + x, scale(vld1q_u8(c[2] + x), k));
		}
		if (old) memcpy(old[1], g, CW);
	}
	ends(g, CW);
	for (int x = 0; x < HW; x += 8) {
		uint16x8_t v = vpaddlq_u8(vld1q_u8(g + 2 * x));

		vst1q_s16(dr + x, vaddq_s16(vld1q_s16(dr + x), vreinterpretq_s16_u16(vsubq_u16(vpaddlq_u8(vld1q_u8(R + 2 * x)), v))));
		vst1q_s16(db + x, vaddq_s16(vld1q_s16(db + x), vreinterpretq_s16_u16(vsubq_u16(vpaddlq_u8(vld1q_u8(B + 2 * x)), v))));
	}
}

struct view_rows { uint8_t g[20][CW + 2 * PAD]; int16_t dr[10][HW + 2 * PAD], db[10][HW + 2 * PAD], add[3][HW]; uint8_t rgb[3][16][CW]; };

/* the pair of rows y, y + 1 into place i (light 2 i, 2 i + 1; colour i) */
static inline void view_pair(const uint8_t *raw, const struct look *l, int y, struct view_rows *v, int i, uint8_t (*old)[3][CW])
{
	int16_t *dr = v->dr[i] + PAD, *db = v->db[i] + PAD;

	memset(dr, 0, HW * 2); memset(db, 0, HW * 2);
	for (int k = 0; k < 2; k++) view_row(raw, l, y + k, v->g[2 * i + k] + PAD, dr, db, old ? old[y + k] : NULL);
	dr[-1] = dr[0]; dr[HW] = dr[HW - 1]; db[-1] = db[0]; db[HW] = db[HW - 1];
}

static inline void same_pair(struct view_rows *v, int to, int from, int edge)	/* past the edge the last row goes on */
{
	memcpy(v->g[2 * to], v->g[edge], sizeof v->g[0]); memcpy(v->g[2 * to + 1], v->g[edge], sizeof v->g[0]);
	memcpy(v->dr[to], v->dr[from], sizeof v->dr[0]); memcpy(v->db[to], v->db[from], sizeof v->db[0]);
}

/* sum of 4 pixels, evened out over 3x3 of these; comes out times 8 */
static inline int16x8_t even9(const int16_t *a, const int16_t *b, const int16_t *c)
{
	int16x8_t m = vaddq_s16(vld1q_s16(b), vhaddq_s16(vld1q_s16(a), vld1q_s16(c)));
	int16x8_t s = vaddq_s16(vhaddq_s16(vld1q_s16(a - 1), vld1q_s16(c - 1)), vhaddq_s16(vld1q_s16(a + 1), vld1q_s16(c + 1)));

	return vhaddq_s16(m, vhaddq_s16(s, vaddq_s16(vld1q_s16(b - 1), vld1q_s16(b + 1))));
}

/* An aid for focusing by hand: whatever is sharp gets orange edges. An edge is at least two pixels
 * long, noise is not. */
static inline void mark_sharp(const uint8_t *u, const uint8_t *m, const uint8_t *d, uint8_t least, uint8_t *r, uint8_t *g, uint8_t *b)
{
	uint8_t t[CW + 2 * PAD], *e = t + PAD;
	const uint8x16_t least_ = vdupq_n_u8(least), full = vdupq_n_u8(255), some = vdupq_n_u8(110), none = vdupq_n_u8(0);

	for (int x = 0; x < CW; x += 16)
		vst1q_u8(e + x, vabdq_u8(vld1q_u8(m + x), vrhaddq_u8(vhaddq_u8(vld1q_u8(u + x), vld1q_u8(d + x)), vrhaddq_u8(vld1q_u8(m + x - 1), vld1q_u8(m + x + 1)))));
	ends(e, CW);
	for (int x = 0; x < CW; x += 16) {
		uint8x16_t k = vcgtq_u8(vminq_u8(vld1q_u8(e + x), vmaxq_u8(vld1q_u8(e + x - 1), vld1q_u8(e + x + 1))), least_);

		vst1q_u8(r + x, vbslq_u8(k, full, vld1q_u8(r + x))); vst1q_u8(g + x, vbslq_u8(k, some, vld1q_u8(g + x))); vst1q_u8(b + x, vbslq_u8(k, none, vld1q_u8(b + x)));
	}
}

/* columns y0..y1 of the upright picture (multiples of 16); several threads may each do a part */
static inline void convert_view(const uint8_t *raw, uint8_t *out, const struct look *l, view_state old, struct view_rows *v, int y0, int y1)
{
	const uint8x8_t core = vdup_n_u8(l->noise / 2);
	const int16x8_t k = vdupq_n_s16(l->sharp);

	for (int y = y0; y < y1; y += 16) {
		/* place 0 is the pair before, places 1 to 8 are this strip, 9 the pair after */
		if (y == y0) {
			view_pair(raw, l, y, v, 1, old);
			if (y) view_pair(raw, l, y - 2, v, 0, NULL);	/* another thread's: only looked at */
			else same_pair(v, 0, 1, 2);
		} else {
			memcpy(v->g, v->g[16], 4 * sizeof v->g[0]); memcpy(v->dr, v->dr[8], 2 * sizeof v->dr[0]); memcpy(v->db, v->db[8], 2 * sizeof v->db[0]);
		}
		for (int i = 1; i <= 8; i++) {
			if (y + 2 * i < CH) view_pair(raw, l, y + 2 * i, v, i + 1, y + 2 * i < y1 ? old : NULL);
			else same_pair(v, i + 1, i, 2 * i + 1);
		}
		for (int i = 0; i < 16; i++) {
			const uint8_t *g = v->g[i + 2] + PAD;

			if (!(i & 1))
				for (int x = 0, p = PAD, c = i / 2; x < HW; x += 8, p += 8) {
					int16x8_t r = even9(v->dr[c] + p, v->dr[c + 1] + p, v->dr[c + 2] + p), b = even9(v->db[c] + p, v->db[c + 1] + p, v->db[c + 2] + p);
					struct dif d = faded(matrix(r, b, l), light4(g + 2 * x, v->g[i + 3] + PAD + 2 * x), r, b, l->noise);


					vst1q_s16(v->add[0] + x, d.r); vst1q_s16(v->add[1] + x, d.g); vst1q_s16(v->add[2] + x, d.b);
				}
			for (int x = 0; x < CW; x += 16) {
				int16x8_t a = sharper(v->g[i + 1] + PAD + x, g + x, v->g[i + 3] + PAD + x, core, k), b = sharper(v->g[i + 1] + PAD + x + 8, g + x + 8, v->g[i + 3] + PAD + x + 8, core, k);

				for (int c = 0; c < 3; c++) {
					int16x8_t d = vld1q_s16(v->add[c] + x / 2);
					int16x8x2_t z = vzipq_s16(d, d);

					vst1q_u8(v->rgb[c][i] + x, vcombine_u8(plus(a, z.val[0]), plus(b, z.val[1])));
				}
			}
		}
		if (l->peak) for (int i = 0; i < 16; i++) mark_sharp(v->g[i + 1] + PAD, v->g[i + 2] + PAD, v->g[i + 3] + PAD, l->peak, v->rgb[0][i], v->rgb[1][i], v->rgb[2][i]);
		put_columns(v->rgb[0][0], CW, out + (PX + y) * 4, PW * 4);
	}
}

/* ---- photo: several raw pictures added up, then every pixel developed ---- */
typedef int16_t sum_state[ROWS + 4][CW * 2 + 2 * PAD];	/* two spare rows at each end; 16 = one raw step */

/* measured, in 10-bit steps for each gain: noise with the camera in the dark, and with light */
#ifdef FRONT
#ifndef NOISY
#define NOISY 759		/* seen on the one phone this was made with; -1: none */
#endif
#define PHOTO_FADE(noise) ((noise) > 3 ? (noise) / 2u : 1u)
#define READ_NOISE 0.13f
#define LIGHT_NOISE 0.2f
#else
#define PHOTO_FADE(noise) (noise)
#define READ_NOISE 0.1f
#define LIGHT_NOISE 0.034f
#endif

static inline int16x8_t both_offs(const int8_t *o)	/* even, odd, even, ... */
{
	return vreinterpretq_s16_s32(vdupq_n_s32((int32_t)((uint32_t)(o[1] * 4) << 16 | (uint16_t)(o[0] * 4))));
}

#ifdef FRONT
/* One raw row without row noise, and without the few pixels that shine by themselves: nothing may
 * stand out by more than noise from the four next pixels of its colour. */
enum { RING_X = CX * 2 - PAD - 8, RING_W = CW * 2 + 2 * PAD + 16 };
struct raw_rows { int16_t v[5][RING_W + 8]; int y[5]; };

static inline const int16_t *raw_row(const uint8_t *raw, const struct look *l, struct raw_rows *q, int y)
{
	int16_t *t = q->v[y % 5];

	if (q->y[y % 5] != y) {
		const uint8_t *s = raw + (size_t)y * STRIDE + RING_X * 5 / 4;
		int16x8_t off = both_offs(l->off[y]);

		for (int x = 0; x < RING_W; x += 8, s += 10) {
			uint16x8_t v;

			unpack8(s, &v);
			vst1q_s16(t + x, vsubq_s16(vreinterpretq_s16_u16(vshlq_n_u16(v, 4)), off));
		}
		q->y[y % 5] = y;
	}
	return t;
}

static inline void clean_row(const uint8_t *raw, const struct look *l, struct raw_rows *q, int y, int16_t *c)	/* CW * 2 + 2 * PAD */
{
	const int16_t *u = raw_row(raw, l, q, y - 2) + 8 + l->ox, *d = raw_row(raw, l, q, y + 2) + 8 + l->ox, *m;
	const int16x8_t t = vdupq_n_s16((int16_t)(16 + 3 * READ_NOISE * l->gain * 16));

	m = raw_row(raw, l, q, y) + 8 + l->ox;
	for (int x = 0; x < CW * 2 + 2 * PAD; x += 8) {
		int16x8_t v = vld1q_s16(m + x), a = vld1q_s16(m + x - 2), b = vld1q_s16(m + x + 2), e = vld1q_s16(u + x), f = vld1q_s16(d + x);
		int16x8_t hi = vmaxq_s16(vmaxq_s16(a, b), vmaxq_s16(e, f)), lo = vminq_s16(vminq_s16(a, b), vminq_s16(e, f));

		v = vbslq_s16(vcgtq_s16(vsubq_s16(v, hi), t), hi, v);
		vst1q_s16(c + x, vbslq_s16(vcgtq_s16(vsubq_s16(lo, v), t), lo, v));
	}
	/* one column of this sensor is twice as noisy as the others: a thin line in the dark */
	if (NOISY >= 0 && l->gain > 3) {
		int x = (l->ox ? NOISY : W - 1 - NOISY) - (CX * 2 - PAD + l->ox);

		c[x] = (int16_t)((2 * c[x] + 3 * (c[x - 2] + c[x + 2])) / 8);
	}
}
#endif

/* adds rows y0..y1 (of ROWS + 4); a place that moved starts again from the new picture */
static inline void photo_add(const uint8_t *raw, const struct look *l, sum_state sum, int y0, int y1)
{
	const float rn = READ_NOISE * l->gain * 16, pn = LIGHT_NOISE * l->gain * 16;
#ifdef FRONT
	const float share = l->share > 0 && l->merged ? l->share : 1.0f / (l->merged + 1);
	struct raw_rows ring = { .y = { -9, -9, -9, -9, -9 } };
#else
	const float share = 1.0f / (l->merged + 1);
#endif
	const float32x4_t one = vdupq_n_f32(1), rest = vdupq_n_f32(1 - share), base = vdupq_n_f32(rn * rn + 1);

	for (int y = y0; y < y1; y++) {
		int16_t *a = sum[y], c[CW * 2 + 2 * PAD], df[CW * 2 + 2 * PAD];
#ifdef FRONT
		const uint8_t *fresh = l->fresh[(R0 - 2 + y + l->oy) / 32];

		clean_row(raw, l, &ring, R0 - 2 + y + l->oy, c);
		for (int x = 0; x < CW * 2 + 2 * PAD; x += 8) vst1q_s16(df + x, vsubq_s16(vld1q_s16(c + x), vld1q_s16(a + x)));
#else
		const uint8_t *s = raw + (size_t)(R0 - 2 + y) * STRIDE + (CX * 2 - PAD) * 5 / 4;
		int16x8_t off = both_offs(l->off[R0 - 2 + y]);

		for (int x = 0; x < CW * 2 + 2 * PAD; x += 8, s += 10) {
			uint16x8_t v;

			unpack8(s, &v);
			int16x8_t n = vsubq_s16(vreinterpretq_s16_u16(vshlq_n_u16(v, 4)), off);

			vst1q_s16(c + x, n);
			vst1q_s16(df + x, vsubq_s16(n, vld1q_s16(a + x)));
		}
#endif
		if (!l->merged) { memcpy(a, c, sizeof c); continue; }
		for (int x = 8; x < CW * 2 + 2 * PAD - 8; x += 8) {
			int32x4_t e[2];
			int16x8_t d = vld1q_s16(df + x);
			/* the same colour within four pixels */
			int16x8_t p = vld1q_s16(df + x - 4), q = vld1q_s16(df + x - 2), r = vld1q_s16(df + x + 2), t = vld1q_s16(df + x + 4), av = vld1q_s16(a + x);

			e[0] = vaddw_s16(vaddw_s16(vaddw_s16(vaddl_s16(vget_low_s16(p), vget_low_s16(q)), vget_low_s16(r)), vget_low_s16(t)), vget_low_s16(d));
			e[1] = vaddw_s16(vaddw_s16(vaddw_s16(vaddl_s16(vget_high_s16(p), vget_high_s16(q)), vget_high_s16(r)), vget_high_s16(t)), vget_high_s16(d));
			int16x4_t res[2];
#ifdef FRONT
			const float32x4_t moves = vdupq_n_f32(l->share > 0 ? fresh[(CX * 2 - PAD + x) / 32] / 128.0f : 0);
#endif
			for (int i = 0; i < 2; i++) {
				float32x4_t v = vsubq_f32(vcvtq_f32_s32(vmovl_s16(i ? vget_high_s16(av) : vget_low_s16(av))), vdupq_n_f32(BLACK * 16));
				float32x4_t var = vmlaq_n_f32(base, vmaxq_f32(v, vdupq_n_f32(0)), pn);
				/* mean of five pixels against the noise of one: chance alone seldom gets past 1.1 */
				float32x4_t z = vmulq_n_f32(vabsq_f32(vcvtq_f32_s32(e[i])), 0.2f), inv = vrsqrteq_f32(var);
				float32x4_t mv = vsubq_f32(vmulq_f32(z, inv), vdupq_n_f32(1.1f));

				mv = vminq_f32(vmaxq_f32(vaddq_f32(mv, mv), vdupq_n_f32(0)), one);
#ifdef FRONT
				mv = vmaxq_f32(mv, moves);
#endif
				float32x4_t k = vaddq_f32(vdupq_n_f32(share), vmulq_f32(rest, mv));

				res[i] = vmovn_s32(vcvtq_s32_f32(vmulq_f32(k, vcvtq_f32_s32(vmovl_s16(i ? vget_high_s16(d) : vget_low_s16(d))))));
			}
			vst1q_s16(a + x, vaddq_s16(av, vcombine_s16(res[0], res[1])));
		}
	}
}

/* green where the sensor has none: along the direction that changes least */
static inline uint8x16_t green_at(uint8x16_t l, uint8x16_t r, uint8x16_t u, uint8x16_t d)
{
	const uint8x16_t t = vdupq_n_u8(6);
	uint8x16_t dh = vabdq_u8(l, r), dv = vabdq_u8(u, d);
	uint8x16_t ah = vrhaddq_u8(l, r), av = vrhaddq_u8(u, d);
	uint8x16_t use_h = vcgtq_u8(dv, vqaddq_u8(dh, t)), use_v = vcgtq_u8(dh, vqaddq_u8(dv, t));

	return vbslq_u8(use_h, ah, vbslq_u8(use_v, av, vrhaddq_u8(ah, av)));
}

static inline void curve_row(const int16_t *a, uint8_t *o, const uint8_t *even, const uint8_t *odd)	/* with 4 more at both ends */
{
	even += MARGIN; odd += MARGIN;
	for (int x = -4; x < CW * 2 + 4; x += 2) { o[x] = even[a[x] >> 2]; o[x + 1] = odd[a[x + 1] >> 2]; }
}

/* one pair of raw rows: green at every pixel, colour per 2x2 */
static inline void photo_pair(sum_state sum, const struct look *l, int y, uint8_t *ga, uint8_t *gb, int16_t *dr, int16_t *db)
{
	uint8_t line[4][CW * 2 + 2 * PAD], *p = line[0] + PAD, *a = line[1] + PAD, *b = line[2] + PAD, *n = line[3] + PAD;
	uint8_t r[CW] __attribute__((aligned(16))), g[CW] __attribute__((aligned(16))), bl[CW] __attribute__((aligned(16)));

	curve_row(sum[2 + 2 * y - 1] + PAD, p, l->t.g, l->t.b);
	curve_row(sum[2 + 2 * y] + PAD, a, l->t.r, l->t.g);
	curve_row(sum[2 + 2 * y + 1] + PAD, b, l->t.g, l->t.b);
	curve_row(sum[2 + 2 * y + 2] + PAD, n, l->t.r, l->t.g);
	for (int x = 0; x < CW * 2; x += 32) {
		uint8x16x2_t A = vld2q_u8(a + x), B = vld2q_u8(b + x), up, dn;
		uint8x16_t gr = A.val[1], gu = B.val[0], k = vld1q_u8(l->shade[y / 4] + x / 2);
		uint8x16_t g0 = green_at(vld2q_u8(a + x - 2).val[1], gr, vld2q_u8(p + x).val[0], gu), g3 = green_at(gu, vld2q_u8(b + x + 2).val[0], gr, vld2q_u8(n + x).val[1]);

		up.val[0] = scale(g0, k); up.val[1] = scale(gr, k); dn.val[0] = scale(gu, k); dn.val[1] = scale(g3, k);
		vst2q_u8(ga + x, up); vst2q_u8(gb + x, dn);
		vst1q_u8(r + x / 2, scale(A.val[0], k)); vst1q_u8(g + x / 2, scale(vrhaddq_u8(gr, gu), k)); vst1q_u8(bl + x / 2, scale(B.val[1], k));
	}
	ends(ga, CW * 2); ends(gb, CW * 2);
	colour_row(r, g, dr); colour_row(bl, g, db);
#ifdef FRONT
	if (l->noise >= 5) { wider(dr); wider(db); }
#endif
}

/* columns 2 * y0 .. 2 * y1 of the upright photo (y in multiples of 8) */
static inline void photo_develop(sum_state sum, uint8_t *out, size_t line, const struct look *l, int y0, int y1)	/* line: bytes from one row to the next */
{
	static __thread uint8_t g[20][CW * 2 + 2 * PAD], rgb[3][16][CW * 2] __attribute__((aligned(16)));
	static __thread int16_t dr[10][CW + 2 * PAD], db[10][CW + 2 * PAD];
#ifdef FRONT
	const uint8x8_t core = vdup_n_u8((uint8_t)(l->noise * 3 / 4));
#else
	const uint8x8_t core = vdup_n_u8(l->noise / 3);
#endif
	const int16x8_t k = vdupq_n_s16((int16_t)(l->sharp + l->sharp / 2));

	for (int y = y0; y < y1; y += 8) {
		/* pair i is colour row i + 1 and light rows 2 i + 2, 2 i + 3 */
		for (int i = -1; i <= 8; i++) {
			int q = y + i < 0 ? 0 : y + i > CH - 1 ? CH - 1 : y + i;

			photo_pair(sum, l, q, g[2 * i + 2] + PAD, g[2 * i + 3] + PAD, dr[i + 1] + PAD, db[i + 1] + PAD);
		}
		for (int i = 0; i < 16; i++)
			for (int x = 0; x < CW; x += 8) {
				int p = PAD + x, q = PAD + 2 * x, c = i / 2;
				int16x8_t red = three(dr[c] + p, dr[c + 1] + p, dr[c + 2] + p), blue = three(db[c] + p, db[c + 1] + p, db[c + 2] + p);
				/* several pictures: less noise */
				struct dif d = faded(matrix(red, blue, l), light4(g[2 * c + 2] + q, g[2 * c + 3] + q), red, blue, PHOTO_FADE(l->noise));
				int16x8x2_t R = vzipq_s16(d.r, d.r), G = vzipq_s16(d.g, d.g), B = vzipq_s16(d.b, d.b);

				for (int h = 0; h < 2; h++) {
					int16x8_t v = sharper(g[i + 1] + q + 8 * h, g[i + 2] + q + 8 * h, g[i + 3] + q + 8 * h, core, k);

					vst1_u8(rgb[0][i] + 2 * x + 8 * h, plus(v, R.val[h])); vst1_u8(rgb[1][i] + 2 * x + 8 * h, plus(v, G.val[h])); vst1_u8(rgb[2][i] + 2 * x + 8 * h, plus(v, B.val[h]));
				}
			}
		put_columns(rgb[0][0], CW * 2, out + (size_t)y * 2 * 4, line);
	}
}

/* where to look: the middle, or a spot the user tapped; raw pixels */
struct spot { int x, y, w, h; };
#ifdef FRONT
static const struct spot middle = { 264, 80, 768, 576 };
#else
static const struct spot middle = { 640, 480, 768, 576 };
#endif

/* a place in the upright picture, 0 to 1 from its left and top */
static inline struct spot spot_at(float x, float y)
{
	struct spot s = { .w = 384, .h = 288 };
	int cx = (int)((CX + CW - 1 - y * CW) * 2) - s.w / 2, cy = (int)((CY + x * CH) * 2) - s.h / 2;

	s.x = (cx < 0 ? 0 : cx > W - s.w ? W - s.w : cx) & ~7;
	s.y = (cy < 0 ? 0 : cy > H - s.h ? H - s.h : cy) & ~1;
	return s;
}

/* ---- measurements ---- */
struct stats { float mean, r, g, b, high, low, sure, all; };	/* mean: what counts for the brightness; all: every place the same; high, low: 99 of 100 places are darker, brighter; sure: share of places that tell the light's colour */

static inline int px10(const uint8_t *row, int x)
{
	const uint8_t *q = row + (x >> 2) * 5;

	return (q[x & 3] << 2 | (q[4] >> (2 * (x & 3)) & 3)) - BLACK;
}

/* Brightness (the middle counts three times; after a tap the spot counts for most), and the colour of the light: lamps and daylight
 * lie on a line between yellowish and bluish. Places near that line are likely white or grey
 * things and count, the brighter the more; coloured things lie off it. */
#ifdef FRONT
enum { BX = 32, BY = 24, SPREAD = 4 };
#else
enum { BX = 32, BY = 24, SPREAD = 6 };
#endif

static inline void measure_at(const uint8_t *raw, const struct look *l, const struct spot *at, struct stats *s)	/* at: NULL without a tap */
{
	float sum = 0, wsum = 0, all = 0, r = 0, b = 0, cw = 0;
	int count[256] = { 0 }, dark[256] = { 0 }, n = BX * BY, near = 0, k;
#ifdef FRONT
	const int fx = l->ox, fy = l->oy;
#else
	const int fx = 0, fy = 0;

	(void)l;
#endif

	for (int j = 0; j < BY; j++) for (int i = 0; i < BX; i++) {
		int pr = 0, pg = 0, pb = 0, x0 = CX * 2 + i * (CW * 2 / BX) + fx, y0 = R0 + j * (ROWS / BY) + fy;

		for (int q = 0; q < 8; q++) {	/* eight colours spread over the block */
			const uint8_t *a = raw + (size_t)(y0 + q * SPREAD) * STRIDE, *c = a + STRIDE;
			int x = x0 + (q * 5 % 8) * SPREAD;

			pr += px10(a, x); pg += px10(a, x + 1) + px10(c, x); pb += px10(c, x + 1);
		}
		pg /= 2;
		int top = pr > pg ? pr : pg, mx = x0 + CW / BX, my = y0 + ROWS / BY / 2;
		float w = at ? mx >= at->x && mx < at->x + at->w && my >= at->y && my < at->y + at->h ? 8 : 0.02f :
			i >= BX / 4 && i < 3 * BX / 4 && j >= BY / 4 && j < 3 * BY / 4 ? 3 : 1;

		sum += w * (pg > 0 ? pg / 8.0f : 0);
		all += pg > 0 ? pg / 8.0f : 0;
		wsum += w;
		top = pb > top ? pb : top;
		count[top < 0 ? 0 : top / 8 >> 2 > 255 ? 255 : top / 8 >> 2]++;
		dark[pg < 0 ? 0 : pg / 8 > 255 ? 255 : pg / 8]++;
		if (top > 900 * 8 || pg < 10 * 8 || pr <= 0 || pb <= 0) continue;	/* burnt out or black: says nothing about colour */
		float lr = log2f((float)pg / pr), lb = log2f((float)pg / pb), d = lb + 0.83f * lr - 1.40f;

		if (lr < -0.45f || lr > 1.4f || d > 0.2f || d < -0.2f) continue;
		float v = 1 - d * d / 0.04f, wt = v * v * v * pg * pg;

		if (v > 0.5f) near++;
		r += wt * lr; b += wt * lb; cw += wt;
	}
	s->mean = sum / wsum;
	s->all = all / n;
	k = 255;
	for (int left = n / 100; k > 0 && (left -= count[k]) >= 0; k--) ;
	s->high = k * 4 + 2;
	k = 0;
	for (int left = n / 100; k < 255 && (left -= dark[k]) >= 0; k++) ;
	s->low = k;
	s->sure = (float)near / n;
	s->g = cw > 0; s->r = cw > 0 ? exp2f(r / cw) : 1; s->b = cw > 0 ? exp2f(b / cw) : 1;	/* gains that make it grey */
}

static inline void measure(const uint8_t *raw, const struct look *l, struct stats *s) { measure_at(raw, l, NULL, s); }

/* Did the picture as a whole move? The share of places, 32 raw pixels wide, that changed by more
 * than noise can. A faint edge changes a pixel by less than its noise, but not such a place. */
enum { MX = W / 32, MY = H / 32 };
struct moves { uint16_t place[MY][MX]; uint8_t much[MY][MX]; int seen; };	/* sums of 32 pixels; how sure a change is, 0 to 128 */

static inline float moved(struct moves *o, const uint8_t *raw, float gain)
{
	const float read = READ_NOISE * READ_NOISE * gain * gain, light = LIGHT_NOISE * gain;
	int n = 0;

	for (int y = 0; y < MY; y++) {
		const uint8_t *a = raw + (size_t)(y * 32 + 4) * STRIDE, *b = a + 16 * STRIDE;

		for (int x = 0; x < MX; x++) {
			int s = 0;

			for (int k = 0; k < 4; k++, a += 10, b += 10)
				s += a[1] + a[3] + a[6] + a[8] + b[1] + b[3] + b[6] + b[8];
			float d = (float)(s - o->place[y][x]), v = s / 8.0f - BLACK;	/* change of the sum; mean in 10-bit steps */
			/* 32 pixels, two pictures, 8 bits; and the row noise, which 16 of them share */
			float var = 32 * 2 / 16.0f * (read + light * (v > 0 ? v : 0)) + 40;

			d = d * d / var;
			n += d > 16;
			o->much[y][x] = (uint8_t)(128 * clampf((d - 6) / 10, 0, 1));
			o->place[y][x] = (uint16_t)s;
		}
	}
	if (!o->seen) { o->seen = 1; return 1; }
	return (float)n / (MX * MY);
}

/* sharpness there, on 8x8 averages so that noise does not count */
static inline float detail(const uint8_t *raw, const struct spot *at)
{
	const int BW = at->w / 8, BH = at->h / 8;
	float prev[96], row[96];
	double e = 0, m = 0;

	for (int by = 0; by < BH; by++) {
		int acc[96] = { 0 };

		for (int y = 0; y < 8; y += 2) {
			const uint8_t *q = raw + (size_t)(at->y + by * 8 + y) * STRIDE + at->x / 4 * 5;

			for (int k = 0; k < BW; k++, q += 10)
				acc[k] += q[1] + q[3] + q[6] + q[8];
		}
		for (int k = 0; k < BW; k++) {
			row[k] = acc[k] / 16.0f;
			m += row[k];
			if (k) e += (row[k] - row[k - 1]) * (row[k] - row[k - 1]);
			if (by) e += (row[k] - prev[k]) * (row[k] - prev[k]);
		}
		memcpy(prev, row, sizeof prev);
	}
	m = m / (BW * BH) - BLACK / 4;
	return (float)(100 * e / (BW * BH) / ((m > 1 ? m : 1) * (m > 1 ? m : 1)));
}

/* ---- brightness: automatic, or as the user wants it ---- */
struct ae {
	float exposure, digital;	/* exposure = lines x gain, all of it */
	int lines, gain, wait, steady, spot;	/* spot: the user tapped on what matters */
	float bias, time, iso;		/* the user's: 2 = twice as bright; lines and gain of a photo, 0 = automatic */
};
#ifdef FRONT
enum { GAIN_MIN = 32, GAIN_MAX = 512, FLICKER = 511, LONGEST = 5 };	/* 511 lines = 10 ms */

static inline float gain_of(int code) { return code / 32.0f; }
static inline int code_of(float g) { return (int)(32 * g + 0.5f); }
#else
enum { GAIN_MIN = 0, GAIN_MAX = 448, FLICKER = 409, LONGEST = 3 };	/* 409 lines = 10 ms at the sensor speed lumia-cam sets (mpy 80): 50 Hz lamps do not flicker */

static inline float gain_of(int code) { return 512.0f / (512 - code); }
static inline int code_of(float g) { return (int)(512 - 512 / g + 0.5f); }
#endif
enum { ISO_LONGEST = 25 };	/* x 10 ms: with a fixed sensitivity a photo may take this long */

static inline void ae_split(struct ae *a)
{
	const float most = gain_of(GAIN_MAX);
	float e = a->exposure, g, digital = 4;
	/* short pictures blur less: up to 20 ms first, then more gain, and 30 ms only in dim light;
	 * the front camera, which has no lamp to help, goes on to 50 ms */
	int top = 2, lines;

	if (a->time > 0 || a->iso > 0) {
		/* the live view is as bright as the photo will be, and as far as it can, as blurred and as noisy */
		float t = a->time > 0 ? a->time : e / a->iso;

		lines = t > LONGEST * FLICKER ? LONGEST * FLICKER : (int)(t + 0.5f);
		if (!a->time && lines >= FLICKER) lines -= lines % FLICKER;
		digital = 8;
	} else {
		while (top < LONGEST && e > top * FLICKER * most) top++;
		top *= FLICKER;
		lines = e < top ? (int)e : top;
		if (lines >= FLICKER) lines -= lines % FLICKER;
	}
	a->lines = lines < 4 ? 4 : lines;
	g = e / a->lines;
	a->digital = 1;
	if (g > most) { a->digital = g / most; g = most; }
	if (a->digital > digital) a->digital = digital;
	a->gain = code_of(g < 1 ? 1 : g);
}

/* the darkest and the brightest the user's choice allows */
static inline void ae_limits(const struct ae *a, float *lo, float *hi)
{
	const float most = gain_of(GAIN_MAX) * 4;

	*lo = 4; *hi = LONGEST * FLICKER * most;
	if (a->time > 0 && a->iso > 0) *lo = *hi = a->time * a->iso;
	else if (a->time > 0) { *lo = a->time; *hi = a->time * most; }
	else if (a->iso > 0) { *lo = 4 * a->iso; *hi = ISO_LONGEST * FLICKER * a->iso; }
}

/* a photo with the user's choice: lines of the live view's length, gain of the sensor, the rest */
struct expo { float lines, gain, digital; };

static inline struct expo ae_photo(const struct ae *a)
{
	const float most = gain_of(GAIN_MAX);
	struct expo p = { a->lines, gain_of(a->gain), a->digital };

	if (a->time > 0 || a->iso > 0) {
		float all;

		p.lines = a->time > 0 ? a->time : a->exposure / a->iso;
		if (!a->time && p.lines >= FLICKER) p.lines -= (int)p.lines % FLICKER;
		if (p.lines < 4) p.lines = 4;
		all = a->exposure / p.lines;
		p.gain = clampf(all, 1, most);
		p.digital = clampf(all / p.gain, 1, 8);
	}
	return p;
}

static inline void ae_init(struct ae *a) { memset(a, 0, sizeof *a); a->bias = 1; a->exposure = 2 * FLICKER * 4; ae_split(a); }

/* the user moved a slider; returns 1 when something is new and lines and gain must go to the sensor */
static inline int ae_wish(struct ae *a, float bias, float time, float iso)
{
	float lo, hi;

	if (bias == a->bias && time == a->time && iso == a->iso) return 0;
	a->exposure *= bias / a->bias;
	a->bias = bias; a->time = time; a->iso = iso;
	ae_limits(a, &lo, &hi);
	a->exposure = clampf(a->exposure, lo, hi);
	ae_split(a);
	a->steady = 0;
	a->wait = 3;
	return 1;
}

/* returns 1 when lines or gain changed and must go to the sensor */
static inline int ae_step(struct ae *a, const struct stats *s)
{
	float old = a->exposure, m = s->mean > 1 ? s->mean : 1, more, want, ratio, lo, hi;
	int l = a->lines, g = a->gain;

	if (a->wait > 0) { a->wait--; return 0; }	/* the last change is not in the picture yet */
	/* as bright as the highlights allow, but never leave the middle in the dark for them */
	more = 245 / m;
	if (more > 800 / s->high) more = 800 / s->high;
	if (more < (a->spot ? 210 : 125) / m) more = (a->spot ? 210 : 125) / m;
	/* the picture was measured before the digital part, so only lines and gain count here */
	ae_limits(a, &lo, &hi);
	want = clampf(a->lines * gain_of(a->gain) * more * a->bias, lo, hi);
	ratio = want / old;
	if (ratio > 0.88f && ratio < 1.14f) { a->steady++; return 0; }
	a->steady = 0;
	ratio = ratio > 4 ? 4 : ratio < 0.2f ? 0.2f : ratio;
	a->exposure = old * powf(ratio, 0.8f);
	if (a->exposure < 4) a->exposure = 4;
	ae_split(a);
	a->wait = 3;
	return l != a->lines || g != a->gain;
}

/* ---- white: automatic, or the colour of the light as the user says it is ---- */
struct awb { float r, b, dark; int started, kelvin; };	/* kelvin: 0 = automatic */

/* Along the line between lamps and daylight (see measure_at) the logarithm of red goes evenly with
 * one million / kelvin: about 1.1 at 2700 K and 2.0 at 6500 K for these sensors. */
#define PER_MIRED 0.0043f

static inline void white_gains(int kelvin, float *r, float *b)
{
	float lr = 1 - (1e6f / kelvin - 154) * PER_MIRED;

	*r = exp2f(lr); *b = exp2f(1.40f - 0.83f * lr);
}

static inline int white_kelvin(float r)
{
	float m = 154 + (1 - log2f(r)) / PER_MIRED;

	return (int)(1e6f / clampf(m, 90, 500) + 0.5f);
}

static inline void awb_step(struct awb *w, const struct stats *s)
{
	float k = w->started ? 0.1f : 1;

	w->dark += (clampf(0.8f * s->low, 0, 6) - w->dark) * k;	/* the darkest places become black */
	if (w->kelvin) { white_gains(w->kelvin, &w->r, &w->b); return; }
	if (!s->g || s->sure < 0.03f) return;	/* nothing grey in sight: stay */
	/* lamp light should still look like lamp light, daylight hardly tinted */
	float lamp = clampf((1.75f - s->r) / 0.6f, 0, 1);

	w->r += (clampf(s->r, 0.8f, 2.6f) * (1.02f + 0.07f * lamp) - w->r) * k;
	w->b += (clampf(s->b, 1, 3) * (0.98f - 0.05f * lamp) - w->b) * k;
	w->started = 1;
}

/* ---- autofocus ----
 * At the start: a sweep through all distances, then finer around the best. Later, and after a tap:
 * feel the way from where the lens is, which hardly shows; only if that finds no slope, a sweep.
 * Then watch. */
enum { AF_OFF, AF_SWEEP, AF_FINE, AF_CLIMB, AF_SETTLE, AF_WATCH };
enum { AF_STEP = 64, AF_FINE_STEP = 16, AF_CLIMB_STEP = 32, AF_CLIMBS = 24, AF_DELAY = 2, AF_REST = 60 };

/* noise alone measures below 0.05 in fair light, real things 1 and more */
#define AF_REAL 0.15f
#define AF_DARK 35	/* below this average, noise looks like detail: leave the lens alone */

struct af {
	int state, pos, wait, n, from, to, changed, calm, since, found;
	float best, low, ref, ref_mean, last;
	int best_pos;
	int dir, turned, dark, at[AF_CLIMBS];	/* climbing: which way, already tried the other one, and where it was how sharp */
	float was[AF_CLIMBS];
};

/* how much of the last picture to use again, 128 = all: none while the whole phone moves */
static inline uint8_t keep_for(float all, float share) { return (uint8_t)(clampf(48 + 1.5f * all, 48, 80) * clampf((0.4f - share) / 0.3f, 0, 1)); }

/* and square by square: none where something moves, nor right next to it */
static inline void keep_where(struct look *l, const struct moves *o, float all, float share)
{
	l->keep = keep_for(all, share);
	for (int y = 0; y < CH / 16; y++) for (int x = 0; x < CW / 16; x++) {
		/* 32 raw pixels are one square; the picture starts CX * 2, R0 pixels in */
		const int by = (R0 + y * 32) / 32, bx = CX * 2 / 32 + x;
		int most = 0;

		for (int j = by - 1; j <= by + 2; j++) for (int i = bx - 1; i <= bx + 1; i++) {
			int v = j < 0 || j >= MY || i < 0 || i >= MX ? 0 : o->much[j][i];

			if ((j < by || j > by + (R0 % 32 != 0) || i != bx) && v < 128) v = 0;	/* a neighbour counts only when it is sure */
			if (v > most) most = v;
		}
		l->mix[y][x] = (uint8_t)(l->keep * (128 - most) >> 7);
	}
}

#ifdef FRONT
/* a change in one place and none around it is a pixel that flickers, not something that moves */
static inline int alone(const struct moves *o, int y, int x)
{
	for (int j = y - 1; j <= y + 1; j++) for (int i = x - 1; i <= x + 1; i++)
		if (j >= 0 && j < MY && i >= 0 && i < MX && (j != y || i != x) && o->much[j][i]) return 0;
	return 1;
}

static inline void fresh_where(struct look *l, const struct moves *o, float all, float share)
{
	l->share = 1 - clampf(0.45f + 0.02f * all, 0.45f, 0.78f) * clampf((0.4f - share) / 0.3f, 0, 1);
	for (int y = 0; y < MY; y++) for (int x = 0; x < MX; x++) {
		int most = alone(o, y, x) ? 0 : o->much[y][x];

		for (int j = y - 1; j <= y + 1; j++) for (int i = x - 1; i <= x + 1; i++)
			if (j >= 0 && j < MY && i >= 0 && i < MX && o->much[j][i] == 128 && !alone(o, j, i)) most = 128;	/* right next to it, too, when it is sure */
		l->fresh[y][x] = (uint8_t)most;
	}
}
#endif

static inline int af_go(struct af *f, int pos) { f->pos = pos < 0 ? 0 : pos > WHITE ? WHITE : pos; f->wait = AF_DELAY; return f->pos; }

static inline int af_start(struct af *f)
{
	f->state = AF_SWEEP; f->best = -1; f->low = 1e9f; f->best_pos = AF_REST; f->n = f->dark = 0;
	return af_go(f, 0);
}

/* from here on, without a big move */
static inline int af_near(struct af *f)
{
	f->state = AF_CLIMB; f->best = -1; f->low = 1e9f; f->best_pos = f->pos; f->n = f->turned = f->dark = 0;
	f->dir = f->pos < 512 ? 1 : -1;
	return af_go(f, f->pos);
}

/* the top between the best place and the ones next to it: a parabola through the three */
static inline int af_top(const struct af *f)
{
	int b = 0, lo = -1, hi = -1;

	for (int i = 1; i < f->n; i++) if (f->was[i] > f->was[b]) b = i;
	for (int i = 0; i < f->n; i++) {
		if (f->at[i] < f->at[b] && (lo < 0 || f->at[i] > f->at[lo])) lo = i;
		if (f->at[i] > f->at[b] && (hi < 0 || f->at[i] < f->at[hi])) hi = i;
	}
	if (lo < 0 || hi < 0) return f->at[b];
	float l = (float)(f->at[b] - f->at[lo]), r = (float)(f->at[hi] - f->at[b]), dl = f->was[b] - f->was[lo], dr = f->was[b] - f->was[hi];
	float q = l * dr + r * dl;

	return q > 0 ? f->at[b] + (int)lrintf((r * r * dl - l * l * dr) / (2 * q)) : f->at[b];
}

/* one call per picture; returns a new lens position, or -1 to leave it */
static inline int af_step(struct af *f, float m, float mean, int light_ok)
{
	if (f->state == AF_OFF) return -1;
	if (f->wait > 0) { f->wait--; return -1; }
	const int steady = light_ok;

	light_ok = light_ok && mean > AF_DARK;
	if (f->state == AF_SWEEP && f->pos == 0 && !light_ok) {	/* wait for the brightness first */
		if (!steady || ++f->dark < 4) return -1;
		f->state = AF_SETTLE; f->found = 0;	/* it will not get any brighter: far away is the best guess */
		return af_go(f, AF_REST);
	}
	if (f->state == AF_SWEEP || f->state == AF_FINE) {
		if (m > f->best) { f->best = m; f->best_pos = f->pos; f->n = 0; } else f->n++;
		if (m < f->low) f->low = m;
	}
	switch (f->state) {
	case AF_SWEEP:
		/* past the peak for good: no need to run the lens to the far end */
		if (f->pos + AF_STEP <= WHITE && !(f->n >= 3 && m < 0.6f * f->best)) return af_go(f, f->pos + AF_STEP);
		if (f->best < AF_REAL || f->best < 1.4f * f->low) { f->state = AF_SETTLE; f->found = 0; return af_go(f, AF_REST); }	/* nothing to focus on */
		f->found = 1;
		f->state = AF_FINE;
		f->to = f->best_pos + AF_STEP - AF_FINE_STEP;
		f->from = f->best_pos - AF_STEP + AF_FINE_STEP;
		f->best = -1;
		return af_go(f, f->from);
	case AF_FINE:
		if (f->pos + AF_FINE_STEP <= f->to) return af_go(f, f->pos + AF_FINE_STEP);
		f->state = AF_SETTLE;
		return af_go(f, f->best_pos);
	case AF_CLIMB: {
		int next;

		if (m < f->low) f->low = m;
		f->at[f->n] = f->pos; f->was[f->n++] = m;
		if (m > f->best) { f->best = m; f->best_pos = f->pos; }
		next = f->pos + f->dir * (f->n > 4 ? 2 * AF_CLIMB_STEP : AF_CLIMB_STEP);
		if (f->n < AF_CLIMBS && next >= 0 && next <= WHITE && m > (f->n > 4 ? 0.85f : 0.95f) * f->best) return af_go(f, next);
		if (!f->turned && f->best_pos == f->at[0]) {	/* worse this way: try the other, from the start */
			f->turned = 1; f->dir = -f->dir;
			next = f->at[0] + f->dir * AF_CLIMB_STEP;
			if (f->n < AF_CLIMBS && next >= 0 && next <= WHITE) return af_go(f, next);
		}
		if (f->best < AF_REAL || f->best < 1.1f * f->low) return af_start(f);	/* no slope to follow */
		f->found = 1;
		f->state = AF_SETTLE;
		return af_go(f, af_top(f));
	}
	case AF_SETTLE:
		f->state = AF_WATCH; f->ref = f->last = m; f->ref_mean = mean; f->changed = f->calm = f->since = 0;
		return -1;
	case AF_WATCH: {
		int moved = ((m > AF_REAL || f->ref > AF_REAL) && (m < 0.6f * f->ref || m > 1.7f * f->ref)) || mean < 0.7f * f->ref_mean || mean > 1.4f * f->ref_mean;

		f->since++;
		f->changed = moved ? f->changed + 1 : 0;
		f->calm = fabsf(m - f->last) < 0.12f * (f->last > AF_REAL ? f->last : AF_REAL) ? f->calm + 1 : 0;
		f->last = m;
		/* a new scene, and the phone is still again */
		if (f->changed >= 10 && f->calm >= 4 && f->since >= 45 && light_ok) return f->found ? af_near(f) : af_start(f);
		return -1;
	}
	}
	return -1;
}
#endif
