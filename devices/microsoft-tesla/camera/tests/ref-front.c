/* The front camera's processing on made-up pictures: right place, right colours, for all four ways to read the sensor. */
#include <stdio.h>
#include <stdlib.h>
#include "core.h"
static struct look l; static sum_state sum; static uint8_t *raw, *out; static int bad;
#define OK(c, ...) do { int c_ = (c); if (!c_) bad++; printf("%s ", c_ ? "ok  " : "FAIL"); printf(__VA_ARGS__); puts(""); } while (0)
static void put(int y, int x, int v) { uint8_t *q = raw + y * STRIDE + x / 4 * 5; q[x & 3] = v >> 2; q[4] = (q[4] & ~(3 << 2 * (x & 3))) | (v & 3) << 2 * (x & 3); }
static float gauss(void) { float a = 0; for (int i = 0; i < 12; i++) a += rand() / (float)RAND_MAX; return a - 6; }
/* light at the sensor's own place (x, y), without mirroring: grey steps, one red, one blue, one green square, a thin line */
static void light(float x, float y, float *c) { float g = 0.12f + 0.3f * (x / W); c[0] = c[1] = c[2] = g; if (y > 100 && y < 200) { int k = x > 300 && x < 420 ? 0 : x > 600 && x < 720 ? 1 : x > 900 && x < 1020 ? 2 : -1; if (k >= 0) { c[0] = c[1] = c[2] = 0.08f; c[k] = 0.35f; } } if (y > 400 && y < 600 && fabsf(x - 640.5f) < 1) c[0] = c[1] = c[2] = 0.6f; }
static void shoot(int t, float gain, float noise, int hot) { srand(5); for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { int sx = t & 1 ? W - 1 - x : x, sy = t & 2 ? H - 1 - y : y, k = sy & 1 ? (sx & 1 ? 1 : 2) : (sx & 1 ? 0 : 1); float c[3]; light(sx, sy, c); float v = c[k] * (k == 0 ? 1 / 1.6f : k == 2 ? 1 / 1.4f : 1) * 900; v += gauss() * noise * sqrtf(READ_NOISE * READ_NOISE * gain * gain + LIGHT_NOISE * gain * v); if (hot && (x * 7 + y * 131) % 9973 == 0) v += 500; int q = (int)(v + BLACK + 0.5f); put(y, x, q < 0 ? 0 : q > 1023 ? 1023 : q); } }
static uint8_t *at(int col, int row) { return out + (row * FW + col) * 4; }
int main(void)
{
	raw = calloc(1, RAW_SIZE); out = calloc(1, RGBA_MOST); memset(l.shade, 128, sizeof l.shade); l.gain = 1; l.noise = 0; l.sharp = 0; luts_fill(&l.t, 1.6f, 1.4f, 1, 0); look_colour(&l, 1, 1);
	l.rr = 4096; l.rb = l.gr = l.gb = l.br = 0; l.bb = 4096;	/* plain colours first */
	for (int t = 0; t < 4; t++) {
		shoot(t, 1, 0, 1); l.ox = !(t & 1); l.oy = t >> 1; l.merged = 0; photo_add(raw, &l, sum, 0, 300); l.merged = 0; photo_add(raw, &l, sum, 300, ROWS + 4); photo_develop(sum, out, FW * 4, &l, 0, 120); photo_develop(sum, out, FW * 4, &l, 120, CH);
		/* where a sensor place ends up: columns are raw rows, the first raw column is at the bottom */
#define COL(sy) ((t & 2 ? H - 1 - (sy) : (sy)) - R0 - l.oy)
#define ROW(sx) (FH - 1 - ((t & 1 ? W - 1 - (sx) : (sx)) - CX * 2 - l.ox))
		int good = 1, x[3] = { 360, 660, 960 }; for (int k = 0; k < 3; k++) { uint8_t *p = at(COL(150), ROW(x[k])); int o1 = (k + 1) % 3, o2 = (k + 2) % 3; good &= p[k] > 140 && p[o1] < 105 && p[o2] < 105; if (!good) printf("  %d: %d %d %d\n", k, p[0], p[1], p[2]); }
		OK(good, "turn %d: red, green and blue squares are where they belong", t);
		int worst = 0, n = 0; float grey = 0; for (int sy = 230; sy < 380; sy += 3) for (int sx = 200; sx < 1100; sx += 3) { uint8_t *p = at(COL(sy), ROW(sx)); float c[3]; light(sx, sy, c); int want = (int)(255 * curve(c[1] * 900 / 959) + .5f), d = abs(p[1] - want); if (d > worst) worst = d; grey += abs(p[0] - p[1]) + abs(p[2] - p[1]); n++; }
		OK(worst <= 3 && grey / n < 1.5f, "turn %d: grey steps right to %d levels, colour cast %.2f, and no hot pixels left", t, worst, grey / n);
		int peak = 0, where = 0; for (int r = 0; r < FH; r++) { int v = at(COL(500), r)[1]; if (v > peak) { peak = v; where = r; } }
		OK(abs(where - ROW(640)) <= 1 && peak > 170, "turn %d: thin line in row %d (%d), brightness %d", t, where, ROW(640), peak);
	}
	/* noise in dim light: one picture, the live view after a while, a photo */
	look_colour(&l, 1, 0.5f); l.ox = 1; l.oy = 0;
	for (int g = 2; g <= 16; g *= 2) {
		float e[3], cn[3], step[3]; float all = g; l.gain = g; l.noise = (uint8_t)clampf(3 + 0.4f * all, 3, 24); l.sharp = (uint8_t)clampf(48 - 0.8f * all, 16, 44); l.share = 0; l.merged = 0;
		for (int k = 0; k < 3; k++) {
			int N = k == 0 ? 1 : k == 1 ? 12 : 10; l.merged = 0; for (int i = 0; i < N; i++) { static int seed; srand(seed++); for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { int c = y & 1 ? (x & 1 ? 1 : 2) : (x & 1 ? 0 : 1); float v = (x + y > 1000 ? 200 : 100) * (c == 0 ? 1 / 1.6f : c == 2 ? 1 / 1.4f : 1); v += gauss() * sqrtf(READ_NOISE * READ_NOISE * g * g + LIGHT_NOISE * g * v); int q = (int)(v + BLACK + .5f); put(y, x, q < 0 ? 0 : q > 1023 ? 1023 : q); } l.share = k == 1 ? 1 - clampf(0.45f + 0.02f * all, 0.45f, 0.78f) : 0; photo_add(raw, &l, sum, 0, ROWS + 4); l.merged++; }
			photo_develop(sum, out, FW * 4, &l, 0, CH);
			double s = 0, q = 0, c = 0; int n = 0; for (int r = 600; r < 900; r++) for (int x = 40; x < 240; x++) { uint8_t *p = at(x, r); s += p[1]; q += p[1] * p[1]; c += (p[0] - p[2]) * (p[0] - p[2]); n++; } s /= n; e[k] = sqrt(q / n - s * s); cn[k] = sqrt(c / n);
			(void)step;
		}
		printf("     gain %2d: noise in light/colour, one picture %.1f/%.1f, live %.1f/%.1f, photo %.1f/%.1f\n", g, e[0], cn[0], e[1], cn[1], e[2], cn[2]);
	}
	puts(bad ? "FAILED" : "PASS"); return !!bad;
}
