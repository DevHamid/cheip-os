/* The live view while things move: what is left behind of an edge, and how much noise stays when all is still.
 * An edge moves with the whole picture (the phone turns) or alone in front of a still wall. */
#include <stdio.h>
#include <stdlib.h>
#include "core.h"
#define NAME "now"
static struct look l; static view_state vs, vp; static struct view_rows vr; static float z[1 << 16];
static uint8_t *raw, *o, *p;
static void scene(float gain, float lo, float hi, int at, int whole)	/* 10-bit light above black; upright stripes in the picture run along raw rows */
{
	for (int y = 0; y < H; y++) for (int x = 0; x < W; x += 4) {
		float v = whole ? ((y - at + 4096) / 96 & 1 ? hi : lo) : y >= at && y < at + 160 && x > 700 && x < 1300 ? hi : lo, s = sqrtf(0.01f * gain * gain + 0.034f * gain * v); uint8_t *q = raw + (size_t)y * STRIDE + x / 4 * 5; unsigned r = rand();
		q[4] = 0; for (int i = 0; i < 4; i++) { int k = (int)lrintf(BLACK + v + s * z[(r >> (i * 5)) & 65535]); k = k < 0 ? 0 : k > 1023 ? 1023 : k; q[i] = k >> 2; q[4] |= (k & 3) << 2 * i; } }
}
static double level(const uint8_t *b, int col, int r0, int r1) { double s = 0; for (int r = r0; r < r1; r++) s += b[((size_t)r * PW + PX + col) * 4 + 1]; return s / (r1 - r0); }
int main(void)
{
	int fails = 0; raw = malloc(RAW_SIZE); o = calloc(1, RGBA_VIEW); p = calloc(1, RGBA_VIEW);
	for (int i = 0; i < 1 << 16; i++) { double u = (rand() + 1.) / (RAND_MAX + 2.), w = (rand() + 1.) / (RAND_MAX + 2.); z[i] = (float)(sqrt(-2 * log(u)) * cos(2 * M_PI * w)); }
	luts_fill(&l.t, 1.3f, 2.2f, 3.5f, 0); look_colour(&l, 1, 0.3f); shade_init(&l); l.sharp = 34; l.gain = 8; float all = 28; l.noise = (uint8_t)(3 + 0.25f * all);
	for (int whole = 1; whole >= 0; whole--) for (int c = 0; c < 3; c++) for (int step = whole ? 4 : 8; step <= 32; step *= 4) {
		static const float hi[] = { 50, 60, 90 }; double worst = 0, bright = 0; int n = 0, kept = 0; memset(vs, 0, sizeof vs);
		static struct moves m; m.seen = 0;
		int f; for (f = 0; f < 14; f++) {
			int at = 400 + f * step; scene(l.gain, 40, hi[c], at, whole);
			keep_where(&l, &m, all, moved(&m, raw, l.gain));
			convert_view(raw, o, &l, vs, &vr, 0, CH); if (f > 5) kept += l.keep;
			uint8_t k = l.keep; l.keep = 0; convert_view(raw, p, &l, vp, &vr, 0, CH); l.keep = k;	/* the same picture without the past */
			if (f > 5) { double b = 0; for (int q = 60; q < 660; q++) { double a = level(o, q, 350, 600), d = level(p, q, 350, 600); (void)b; worst = fmax(worst, fabs(a - d)); } double lo = 999, up = 0; for (int q = 60; q < 660; q++) { double d = level(p, q, 350, 600); lo = fmin(lo, d); up = fmax(up, d); } bright += up - lo; n++; } }
		bright /= n; double share = 100 * worst / bright;
		int ok = share < (whole ? 12 : 25); fails += !ok; printf("%s ", ok ? "ok  " : "FAIL");
		printf(NAME ": %s, edge of %3.0f levels, %2d pixels a picture: left behind %.0f%% of it (share of the last picture %d%%)\n", whole ? "phone moves" : "one thing moves", bright, step / 2, share, kept * 100 / 128 / 8);
	}
	/* still, in fair light */
	luts_fill(&l.t, 1.3f, 2.2f, 1.3f, 0);
	double first = 0, last = 0; memset(vs, 0, sizeof vs);
	static struct moves m;
	for (int f = 0; f < 14; f++) { l.gain = 3; l.noise = 4; all = 4; scene(l.gain, 40, 90, 400, 1);
		keep_where(&l, &m, all, moved(&m, raw, l.gain));
		convert_view(raw, o, &l, vs, &vr, 0, CH); if (f == 0 || f == 13) { double s = 0, q = 0; int n = 0; for (int r = 400; r < 500; r++) for (int col = 252; col < 276; col++) { double v = o[((size_t)r * PW + PX + col) * 4 + 1]; s += v; q += v * v; n++; } *(f ? &last : &first) = sqrt(q / n - s / n * s / n); } }
	int calm = last < 0.9 * first; fails += !calm; printf(NAME ": still: noise %.1f alone, %.1f evened out (share %d%%)\n", first, last, l.keep * 100 / 128); return fails;
}
