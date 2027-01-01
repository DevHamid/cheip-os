/* the live view and the photo against plain, slow versions written from the description; split in parts;
 * and what evening out over time does to still and to moving things */
#include <stdio.h>
#include <stdlib.h>
#include "core.h"
static double cl(double v) { return v < 0 ? 0 : v > 255 ? 255 : v; }
static int in(int v, int n) { return v < 0 ? 0 : v >= n ? n - 1 : v; }
static struct look l; static uint8_t *raw; static view_state vs, vs2; static struct view_rows vr; static sum_state sum;
static int photo;	/* where light and colour come from */
static uint8_t at(int x, int y)	/* x, y in the cut raw area, after the curve; edges run on outside */
{
	const uint8_t *t = y & 1 ? (x & 1 ? l.t.b : l.t.g) : (x & 1 ? l.t.g : l.t.r);
	int X = x + CX * 2, Y = y + R0;

	if (photo) return t[MARGIN + (((px10(raw + (size_t)Y * STRIDE, X) + BLACK) * 16 - 4 * l.off[Y][X & 1]) >> 2)];
	return t[MARGIN + 4 * (px10(raw + (size_t)Y * STRIDE, X) + BLACK) - l.off[Y][X & 1]];
}
static double shade(int cx, int cy) { return l.shade[cy / 4][cx] / 128.0; }
static double quad(int c, int cx, int cy)
{
	cx = in(cx, CW); cy = in(cy, CH); double k = shade(cx, cy); int x = 2 * cx, y = 2 * cy;
	if (!photo && c == 1) { const uint8_t *r = raw + (size_t)(R0 + y) * STRIDE; return cl(l.t.g[MARGIN + 2 * (px10(r, CX * 2 + x + 1) + px10(r + STRIDE, CX * 2 + x) + 2 * BLACK) - ((l.off[R0 + y][1] + l.off[R0 + y + 1][0]) >> 1)] * k); }
	return c == 0 ? cl(at(x, y) * k) : c == 2 ? cl(at(x + 1, y + 1) * k) : cl((at(x + 1, y) + at(x, y + 1)) / 2.0 * k);
}
static double soft(int c, int cx, int cy)	/* colour minus green, evened out over 5 x 3 */
{
	static const int w[5] = { 1, 2, 2, 2, 1 }, v[3] = { 1, 2, 1 }; double s = 0;
	for (int j = -1; j <= 1; j++) for (int i = -2; i <= 2; i++) s += w[i + 2] * v[j + 1] * (quad(c, cx + i, cy + j) - quad(1, cx + i, cy + j));
	return s / 32;
}
static double light(int x, int y)	/* photo: green at a raw pixel */
{
	int q = in(y >> 1, CH); if (y < 0) y = y & 1; if (y >= ROWS) y = ROWS - 2 + (y & 1); x = in(x, CW * 2); double k = shade(x / 2, q);
	if ((x ^ y) & 1) return cl(at(x, y) * k);
	double a = at(x - 1, y), b = at(x + 1, y), c = at(x, y - 1), d = at(x, y + 1), h = fabs(a - b), v = fabs(c - d), g = v > h + 6 ? (a + b) / 2 : h > v + 6 ? (c + d) / 2 : (a + b + c + d) / 4;
	return cl(g * k);
}
static double four(int c, int hx, int hy) { double s = 0; hx = in(hx, CW / 2); hy = in(hy, CH / 2); for (int k = 0; k < 4; k++) s += quad(c, 2 * hx + (k & 1), 2 * hy + (k >> 1)) - quad(1, 2 * hx + (k & 1), 2 * hy + (k >> 1)); return s / 4; }
static double soft4(int c, int hx, int hy) { double s = 0; for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) s += four(c, hx + i, hy + j) * (i ? 1 : 2) * (j ? 1 : 2); return s / 16; }	/* live view: colour per 2x2 pixels, evened out over 3x3 of them */
static double lum(int x, int y) { return photo ? light(x, y) : quad(1, x, y); }
static void want(int x, int y, double *o)	/* x, y along the raw picture: colours in the live view, pixels in the photo */
{
	double g = lum(x, y), e = 4 * g - lum(x - 1, y) - lum(x + 1, y) - lum(x, y - 1) - lum(x, y + 1);
	int core = photo ? l.noise / 3 : l.noise / 2, k = photo ? l.sharp * 3 / 2 : l.sharp; double a = fmin(fmax(fabs(e) - 4 * core, 0), 140) * k / 256; g += e < 0 ? -a : a;
	int cx = photo ? x / 2 : x, cy = photo ? y / 2 : y; double r = photo ? soft(0, cx, cy) : soft4(0, cx / 2, cy / 2), b = photo ? soft(2, cx, cy) : soft4(2, cx / 2, cy / 2);
	int gx = x & ~1, gy = y & ~1; double n = l.noise, seen = lum(gx, gy) + lum(gx + 1, gy) + lum(gx, gy + 1) + lum(gx + 1, gy + 1) + fmax(fmax(4 * r, 2 * b), 0), f = fmin(fmax(seen - 2 * n, 0), 8 * n) / (8 * n);	/* shadows: colour fades out */
	double R = (l.rr * r + l.rb * b) / 4096, B = (l.br * r + l.bb * b) / 4096, G = (l.gr * r + l.gb * b) / 4096;
	o[0] = cl(g + R * f); o[1] = cl(g + G * f); o[2] = cl(g + B * f);
}
int main(void)
{
	raw = calloc(1, RAW_SIZE); uint8_t *o = calloc(1, RGBA_FULL), *o2 = calloc(1, RGBA_FULL); int fails = 0;
	luts_fill(&l.t, 1.3f, 2.2f, 1.2f, 2); look_colour(&l, 1, 0.3f); shade_init(&l); l.sharp = 48; l.noise = 8; l.gain = 4;
	for (int y = 0; y < H; y++) for (int i = 0; i < 2; i++) l.off[y][i] = y < R0 || y >= R0 + ROWS ? 0 : rand() % 25 - 12;
	for (int kind = 0; kind < 3; kind++) {
		for (size_t i = 0; i < RAW_SIZE; i++) raw[i] = kind == 0 ? rand() : kind == 1 ? (i / 5 % 512) / 3 + (rand() & 7) : (uint8_t)((i / STRIDE) / 8 + 10);
		for (photo = 0; photo < 2; photo++) {
			int w = photo ? FW : PW, off = photo ? 0 : PX, cols = photo ? ROWS : CH, rows = photo ? CW * 2 : CW, n = 0; double worst = 0, total = 0;
			memset(o, 0, RGBA_FULL); memset(o2, 0, RGBA_FULL); l.keep = 0; l.merged = 0;
			if (photo) { photo_add(raw, &l, sum, 0, ROWS + 4); photo_develop(sum, o, FW * 4, &l, 0, CH); for (int i = 0; i < 3; i++) photo_develop(sum, o2, FW * 4, &l, CH / 8 * i / 3 * 8, CH / 8 * (i + 1) / 3 * 8); }
			else { convert_view(raw, o, &l, vs, &vr, 0, CH); for (int i = 0; i < 3; i++) convert_view(raw, o2, &l, vs2, &vr, CH / 16 * i / 3 * 16, CH / 16 * (i + 1) / 3 * 16); }
			int same = !memcmp(o, o2, RGBA_FULL) && (photo || !memcmp(vs, vs2, sizeof vs)), beside = 0;
			if (!photo) for (int i = 0; i < PW * PH; i++) if ((i % PW < PX || i % PW >= PX + CH) && (o[i * 4] | o[i * 4 + 1] | o[i * 4 + 2] | o[i * 4 + 3])) beside++;
			for (int t = 0; t < 60000; t++) {
				int x = t % 7 ? rand() % rows : t & 1 ? rows - 1 : 0, y = t % 11 ? rand() % cols : t & 1 ? cols - 1 : 0; double d[3]; want(x, y, d);
				const uint8_t *p = o + ((size_t)(rows - 1 - x) * w + off + y) * 4;	/* upright: right is down the raw picture, down is back along it */
				for (int c = 0; c < 3; c++) { double e = fabs(d[c] - p[c]); worst = fmax(worst, e); total += e; n++; } if (p[3] != 255) worst = 999;
			}
			/* rounding can tip green_at the other way on pure noise: the average tells, and only there is the worst case free */
			int ok = same && !beside && total / n < 1.3 && (worst <= 7 || (photo && kind == 0)); fails += !ok;
			printf("%s %s, pattern %d: worst %.1f, average %.2f; parts %s\n", ok ? "ok  " : "FAIL", photo ? "photo" : "live view", kind, worst, total / n, same ? "identical" : "DIFFERENT");
		}
	}
	/* still scene with noise: calmer; then a bright bar jumps: at its new place at once, nothing left at the old one */
	memset(l.off, 0, sizeof l.off); l.keep = 84; memset(l.mix, 84, sizeof l.mix); l.gain = 8;
	for (photo = 0; photo < 2; photo++) {
		double before = 0, after = 0, ghost = 0, first = 0;
		for (int f = 0; f < 9; f++) {
			for (int y = 0; y < H; y++) for (int x = 0; x < W; x += 4) { int bar = y >= 700 && y < 800 && (f < 8 ? x >= 600 && x < 700 : x >= 1000 && x < 1100); uint8_t *p = raw + (size_t)y * STRIDE + x / 4 * 5; for (int i = 0; i < 4; i++) p[i] = (bar ? 110 : 45) + rand() % 5 - 2; p[4] = rand(); }
			l.merged = f; if (photo) { photo_add(raw, &l, sum, 0, ROWS + 4); if (f == 0 || f >= 7) photo_develop(sum, o, FW * 4, &l, 0, CH); } else convert_view(raw, o, &l, vs, &vr, 0, CH);
			if (f == 0 || f == 7) { double s = 0, q = 0; int n = 0; for (int y = 200; y < 400; y++) for (int x = 300; x < 440; x++) { double v = o[((size_t)y * (photo ? FW : PW) + (photo ? 0 : PX) + x) * 4 + 1]; s += v; q += v * v; n++; } *(f ? &after : &before) = sqrt(q / n - s / n * s / n); }
			if (f == 8) { int k = photo ? 2 : 1, w = photo ? FW : PW, x0 = photo ? 0 : PX; double a = 0, b = 0, c = 0; int n = 0; for (int i = -10; i < 10; i++) for (int j = -10; j < 10; j++) { int col = (375 - CY + i) * k, was = CW - 1 - (325 - CX + j), is = CW - 1 - (525 - CX + j); a += o[((size_t)(was * k) * w + x0 + col) * 4 + 1]; b += o[((size_t)(is * k) * w + x0 + col) * 4 + 1]; c += o[((size_t)(200 * k) * w + x0 + col) * 4 + 1]; n++; } ghost = (a - c) / n; first = (b - c) / n; }
		}
		int ok = after < 0.62 * before && fabs(ghost) < 6 && first > 50; fails += !ok; printf("%s %s over time: noise %.2f to %.2f; bar moved: %.0f brighter at the new place, %.1f left at the old\n", ok ? "ok  " : "FAIL", photo ? "photo" : "live view", before, after, first, ghost);
	}
	/* row steps: made up anew for every picture, and an upright edge that stays: the steps go, the edge does not count */
	for (int share = 0; share < 2; share++) {	/* the phone still, and moving all the time */
	photo = 0; static struct rows st; static double made[H][2]; double left = 0, had = 0, edge = 0; memset(&st, 0, sizeof st);
	for (int f = 0; f < 12; f++) {
		for (int y = 0; y < H; y++) { for (int i = 0; i < 2; i++) made[y][i] = (rand() % 2001 - 1000) / 1000.; for (int x = 0; x < W; x += 4) { uint8_t *p = raw + (size_t)y * STRIDE + x / 4 * 5; p[4] = 0; for (int i = 0; i < 4; i++) { int v = (int)lrint(150 + 60 * sin(x / 150.) * cos(y / 90.) + (y > 700 && x < 900 ? 9 : 0) + made[y][i & 1] + (rand() % 1601 - 800) / 100.); p[i] = v >> 2; p[4] |= (v & 3) << 2 * i; } } }
		row_pieces(raw, &st, 0, 500); row_pieces(raw, &st, 500, ROWS); for (int part = 0; part < 3; part++) row_offsets(&st, &l, 0.95f, 8, share, CH * part / 3, CH * (part + 1) / 3); rows_done(&st, share);
	}
	for (int y = R0 + 30; y < R0 + ROWS - 30; y++) for (int i = 0; i < 2; i++) { had += made[y][i] * made[y][i]; double e = made[y][i] - l.off[y][i] / 4.; left += e * e; if (abs(y - 700) < 8) edge += e / 30; }
	int ok = left < 0.25 * had && fabs(edge) < (share ? 0.6 : 0.3); fails += !ok; printf("%s row steps, %s: %.2f before, %.2f after; %.2f wrong at an edge\n", ok ? "ok  " : "FAIL", share ? "moving" : "still", sqrt(had / 2 / (ROWS - 60)), sqrt(left / 2 / (ROWS - 60)), edge);
	}
	printf("%s\n", fails ? "FAILED" : "PASS"); return fails;
}
