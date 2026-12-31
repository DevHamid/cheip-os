// SPDX-License-Identifier: GPL-3.0-or-later
/* Lumia 830 camera service: rear photos with every pixel of the sensor.
 * The sensor gives eight such pictures a second. By itself each pixel is noisy, so in dimmer light
 * several pictures are added up. The hand moves in between: every square of a new picture is looked
 * for in the first one and moved there by whole pairs of pixels, so that colours fall on colours.
 * What does not fit (something moved) is left out. */
#define FULL
#include <stdio.h>
#include <stdlib.h>
#include "core.h"
#include "full.h"
_Static_assert(FULL_W == W && FULL_H == H && FULL_STRIDE == STRIDE && FULL_PW == FW && FULL_PH == FH, "sizes");

enum { SW = W / 4, SH = H / 4,		/* small picture: one dot from 4x4 pixels */
       TW = W / 16, TH = H / 16,	/* tiny: from 16x16 */
       TILE = 32, TX = SW / TILE, TY = SH / TILE,	/* squares of 32 dots, 128 pixels */
       FAR = 12, NEAR = 5 };

static struct {
	sum_state *sum;
	uint16_t (*small)[SH][SW];	/* of the first picture and of the newest */
	uint16_t (*tiny)[TH][TW];
	struct rows *rows;
	struct look *look;
	int8_t (*dx)[TX], (*dy)[TX];	/* per square, in pairs of pixels */
	int all_x, all_y, fits[8];
	float trust;
} f;

int full_colours(const char *file) { return colours_read(file, "rear"); }

void full_close(void)
{
	struct look *l = f.look;

	free(f.sum); free(f.small); free(f.tiny); free(f.rows); free(f.dx); free(f.dy);
	memset(&f, 0, sizeof f);
	f.look = l;		/* takes a while to work out, and is small */
}

int full_open(float gain, float trust)
{
	full_close();
	f.sum = malloc(sizeof *f.sum); f.small = malloc(2 * sizeof *f.small); f.tiny = malloc(2 * sizeof *f.tiny);
	f.rows = calloc(1, sizeof *f.rows); f.dx = malloc(TX * TY); f.dy = malloc(TX * TY);
	if (!f.look && (f.look = calloc(1, sizeof *f.look))) shade_init(f.look);
	if (!f.sum || !f.small || !f.tiny || !f.rows || !f.look || !f.dx || !f.dy) { full_close(); return -1; }
	f.look->gain = gain;
	f.look->merged = 0;
	f.trust = trust;
	return 0;
}

/* ---- where did it go? ---- */
static void small_rows(const uint8_t *raw, uint16_t (*o)[SW], int y0, int y1)
{
	for (int y = y0; y < y1; y++) {
		const uint8_t *a = raw + (size_t)y * 4 * STRIDE;

		for (int x = 0; x < SW; x++, a += 5) {
			uint32_t s = 0, v;

			for (int k = 0; k < 4; k++) { memcpy(&v, a + (size_t)k * STRIDE, 4); s += (v & 0x00ff00ff) + (v >> 8 & 0x00ff00ff); }
			o[y][x] = (uint16_t)((s >> 16) + (s & 0xffff));
		}
	}
}

static void tiny_rows(uint16_t (*s)[SW], uint16_t (*o)[TW], int y0, int y1)
{
	for (int y = y0; y < y1; y++) for (int x = 0; x < TW; x++) {
		unsigned v = 0;

		for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++) v += s[4 * y + j][4 * x + i];
		o[y][x] = (uint16_t)(v >> 4);
	}
}

static inline uint32_t sum32(uint32x4_t v) { uint64x2_t t = vpaddlq_u32(v); return (uint32_t)(vgetq_lane_u64(t, 0) + vgetq_lane_u64(t, 1)); }

/* sum of differences of w x h dots, w a multiple of 8 */
static uint32_t apart(const uint16_t *a, const uint16_t *b, int line, int w, int h)
{
	uint32x4_t s = vdupq_n_u32(0);

	for (int y = 0; y < h; y++, a += line, b += line)
		for (int x = 0; x < w; x += 8) s = vpadalq_u16(s, vabdq_u16(vld1q_u16(a + x), vld1q_u16(b + x)));
	return sum32(s);
}

static void find_all(void)	/* the whole picture, by tiny dots; the new one lies that far away */
{
	uint32_t best = ~0u;

	f.all_x = f.all_y = 0;
	for (int dy = -FAR; dy <= FAR; dy++) for (int dx = -FAR; dx <= FAR; dx++) {
		uint32_t v = apart(&f.tiny[0][FAR][FAR], &f.tiny[1][FAR + dy][FAR + dx], TW, (TW - 2 * FAR) & ~7, TH - 2 * FAR);

		v += (v / 800 + (TW * TH / 64)) * (abs(dx) + abs(dy));	/* no reason to move, no move */
		if (v < best) { best = v; f.all_x = dx * 4; f.all_y = dy * 4; }	/* in small dots */
	}
}

static inline float top3(float l, float m, float r) { float q = l + r - 2 * m; return q > 0 ? clampf((l - r) / (2 * q), -0.5f, 0.5f) : 0; }

static void find_tiles(int y0, int y1)
{
	for (int ty = y0; ty < y1; ty++) for (int tx = 0; tx < TX; tx++) {
		uint32_t v[2 * NEAR + 1][2 * NEAR + 1], best = ~0u;
		int bx = 0, by = 0;
		float fx = 0, fy = 0;

		for (int j = -NEAR; j <= NEAR; j++) for (int i = -NEAR; i <= NEAR; i++) {
			int x = tx * TILE + f.all_x + i, y = ty * TILE + f.all_y + j;
			uint32_t c = ~0u;

			if (x >= 0 && y >= 0 && x + TILE <= SW && y + TILE <= SH) {
				c = apart(&f.small[0][ty * TILE][tx * TILE], &f.small[1][y][x], SW, TILE, TILE);
				c += (c / 400 + TILE) * (i * i + j * j);	/* a plain wall goes with the rest */
			}
			v[j + NEAR][i + NEAR] = c;
			if (c < best) { best = c; bx = i; by = j; }
		}
		if (best != ~0u) {
			const int i = bx + NEAR, j = by + NEAR;

			if (i > 0 && i < 2 * NEAR && v[j][i - 1] != ~0u && v[j][i + 1] != ~0u) fx = top3(v[j][i - 1], v[j][i], v[j][i + 1]);
			if (j > 0 && j < 2 * NEAR && v[j - 1][i] != ~0u && v[j + 1][i] != ~0u) fy = top3(v[j - 1][i], v[j][i], v[j + 1][i]);
		}
		f.dx[ty][tx] = (int8_t)lrintf(2 * (f.all_x + bx + fx));	/* one small dot is two pairs */
		f.dy[ty][tx] = (int8_t)lrintf(2 * (f.all_y + by + fy));
	}
}

/* ---- adding up ---- */
enum { KEEP = 64 };
struct ring { int16_t v[KEEP][W + 32]; int y[KEEP]; };

/* one row of the sensor without its row noise; 16 = one step; 16 more at both ends */
static const int16_t *one_row(const uint8_t *raw, struct ring *r, int y)
{
	int16_t *t = r->v[y % KEEP] + 16;

	if (r->y[y % KEEP] != y) {
		const uint8_t *s = raw + (size_t)y * STRIDE;
		int16x8_t off = both_offs(f.look->off[y]);

		for (int x = 0; x < W; x += 8, s += 10) {
			uint16x8_t v;

			unpack8(s, &v);
			vst1q_s16(t + x, vsubq_s16(vreinterpretq_s16_u16(vshlq_n_u16(v, 4)), off));
		}
		for (int i = 0; i < 16; i++) { t[i - 16] = t[i & 1]; t[W + i] = t[W - 2 + (i & 1)]; }
		r->y[y % KEEP] = y;
	}
	return t;
}

static void add_moved(const uint8_t *raw, int y0, int y1, int part)
{
	struct ring *ring = malloc(sizeof *ring);
	const struct look *l = f.look;
	const float rn = READ_NOISE * l->gain * 16, pn = LIGHT_NOISE * l->gain * 16, share = 1.0f / (l->merged + 1);
	const float32x4_t one = vdupq_n_f32(1), share_ = vdupq_n_f32(share), base = vdupq_n_f32(rn * rn + 1);
	float32x4_t fit = vdupq_n_f32(0);
	int count = 0;

	if (!ring) return;
	for (int i = 0; i < KEEP; i++) ring->y[i] = -1;
	for (int y = y0; y < y1; y++) {
		const int ry = R0 - 2 + y;
		int16_t *a = (*f.sum)[y];

		/* pixel x of the sum is pixel CX * 2 - PAD + x of the sensor; go square by square */
		for (int x = 0; x < CW * 2 + 2 * PAD; ) {
			const int rx = CX * 2 - PAD + x, tx = rx / (4 * TILE), end0 = (tx + 1) * 4 * TILE - (CX * 2 - PAD), end = end0 < CW * 2 + 2 * PAD ? end0 : CW * 2 + 2 * PAD;
			int sy = ry + 2 * f.dy[ry / (4 * TILE)][tx], sx = rx + 2 * f.dx[ry / (4 * TILE)][tx];

			sy = sy < 0 ? sy & 1 : sy >= H ? H - 2 + (sy & 1) : sy;
			sx = sx < -8 ? -8 : sx > W + 8 - (end - x) ? W + 8 - (end - x) : sx;
			const int16_t *n = one_row(raw, ring, sy) + sx;

			for (; x < end; x += 8, n += 8) {
				int16x8_t av = vld1q_s16(a + x), d = vsubq_s16(vld1q_s16(n), av);
				const int in = x >= 8 && x < CW * 2 + 2 * PAD - 8;	/* what lies beside it is only there inside */
				int16x8_t p = in ? vsubq_s16(vld1q_s16(n - 4), vld1q_s16(a + x - 4)) : d, q = in ? vsubq_s16(vld1q_s16(n - 2), vld1q_s16(a + x - 2)) : d;
				int16x8_t r = in ? vsubq_s16(vld1q_s16(n + 2), vld1q_s16(a + x + 2)) : d, t = in ? vsubq_s16(vld1q_s16(n + 4), vld1q_s16(a + x + 4)) : d;
				int16x4_t res[2];

				for (int i = 0; i < 2; i++) {
#define HALF(v) (i ? vget_high_s16(v) : vget_low_s16(v))
					int32x4_t e = vaddw_s16(vaddw_s16(vaddw_s16(vaddl_s16(HALF(p), HALF(q)), HALF(r)), HALF(t)), HALF(d));
					float32x4_t v = vsubq_f32(vcvtq_f32_s32(vmovl_s16(HALF(av))), vdupq_n_f32(BLACK * 16));
					float32x4_t var = vmlaq_n_f32(base, vmaxq_f32(v, vdupq_n_f32(0)), pn);
					float32x4_t mv = vsubq_f32(vmulq_f32(vmulq_n_f32(vabsq_f32(vcvtq_f32_s32(e)), 0.2f), vrsqrteq_f32(var)), vdupq_n_f32(1.0f));

					mv = vsubq_f32(one, vminq_f32(vmaxq_f32(mv, vdupq_n_f32(0)), one));	/* 1 = fits */
					if (!(x & 56)) fit = vaddq_f32(fit, mv);
					res[i] = vmovn_s32(vcvtq_s32_f32(vmulq_f32(vmulq_f32(share_, mv), vcvtq_f32_s32(vmovl_s16(HALF(d))))));
				}
				if (!(x & 56)) count += 8;
				vst1q_s16(a + x, vaddq_s16(av, vcombine_s16(res[0], res[1])));
			}
		}
	}
	free(ring);
	f.fits[part & 7] = count ? (int)(100 * (vgetq_lane_f32(fit, 0) + vgetq_lane_f32(fit, 1) + vgetq_lane_f32(fit, 2) + vgetq_lane_f32(fit, 3)) / count) : 100;
}

/* every step needs all parts of the one before */
void full_step(int step, const uint8_t *raw, int i, int n)
{
#define CUT(all, unit) (all) / (unit) * i / n * (unit), (all) / (unit) * (i + 1) / n * (unit)
	const int next = f.look->merged > 0;

	switch (step) {
	case 0: row_pieces(raw, f.rows, CUT(ROWS, 2)); break;
	case 1: row_offsets(f.rows, f.look, f.trust, f.look->gain, next ? 0 : 1, CUT(CH, 1)); break;
	case 2: small_rows(raw, f.small[next], CUT(SH, 4)); break;
	case 3: tiny_rows(f.small[next], f.tiny[next], CUT(TH, 1)); break;
	case 4: if (next && !i) find_all(); break;
	case 5: if (next) find_tiles(CUT(TY, 1)); break;
	case 6: if (next) add_moved(raw, CUT(ROWS + 4, 1), i); else photo_add(raw, f.look, *f.sum, CUT(ROWS + 4, 1)); break;
	}
}

void full_added(void) { rows_done(f.rows, f.look->merged ? 0 : 1); f.look->merged++; }

int full_shift(int *x, int *y)
{
	int s = 0, n = 0;

	*x = f.all_x * 4; *y = f.all_y * 4;
	for (int i = 0; i < 8; i++) if (f.fits[i]) { s += f.fits[i]; n++; }
	return n ? s / n : 0;
}

/* ---- developing ---- */
void full_look(const struct full_look *w)
{
	struct look *l = f.look;
	const float all = w->gain * w->digital, n = (3 + 0.5f * all) / sqrtf((float)l->merged);	/* noise of one pixel in 8-bit steps */

	luts_fill(&l->t, w->r, w->b, w->digital, w->dark);
	look_colour(l, clampf(1.12f - 0.006f * all, 0.85f, 1), w->day);
	l->noise = (uint8_t)clampf(n, 2, 14);
	l->sharp = (uint8_t)clampf(60 - 1.5f * all, 24, 56);
	SOFT = (int16_t)clampf(n - 3, 0, 3);
}

void full_develop(uint8_t *rgba, size_t line, int i, int n) { photo_develop(*f.sum, rgba, line, f.look, CUT(CH, 8)); }

const int16_t *full_raw(int *w, int *h, int *stride)
{
	*w = CW * 2; *h = ROWS; *stride = CW * 2 + 2 * PAD;
	return &(*f.sum)[2][PAD];
}
