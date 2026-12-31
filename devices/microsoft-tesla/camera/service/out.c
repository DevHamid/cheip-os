// SPDX-License-Identifier: GPL-3.0-or-later
/* Lumia 830 camera service: finished photos as files. JPEG with what is known about the photo
 * (EXIF), and DNG, the sensor's own data for editing on a computer. */
#include <fcntl.h>
#include <math.h>
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <jpeglib.h>
#include "out.h"

void (*out_rest)(void);

/* ---- lists of facts, as in TIFF files: the same in EXIF and DNG ---- */
enum { BYTE = 1, ASCII, SHORT, LONG, RATIO, UNDEF = 7, SRATIO = 10 };
struct tag { uint16_t tag, type; uint32_t count; const void *data; };

static void put16(uint8_t *b, unsigned v) { b[0] = (uint8_t)v; b[1] = (uint8_t)(v >> 8); }
static void put32(uint8_t *b, uint32_t v) { put16(b, v & 0xffff); put16(b + 2, v >> 16); }

/* a directory at b + at, what does not fit into it right behind; returns where that ends */
static size_t list(uint8_t *b, size_t at, const struct tag *t, int n)
{
	static const uint8_t size[] = { 0, 1, 1, 2, 4, 8, 1, 1, 2, 4, 8 };
	size_t more = at + 2 + 12 * (size_t)n + 4;

	put16(b + at, (unsigned)n);
	for (int i = 0; i < n; i++) {
		uint8_t *o = b + at + 2 + 12 * i;
		size_t k = size[t[i].type] * (size_t)t[i].count;

		put16(o, t[i].tag); put16(o + 2, t[i].type); put32(o + 4, t[i].count); put32(o + 8, 0);
		if (k <= 4) { memcpy(o + 8, t[i].data, k); continue; }
		memcpy(b + more, t[i].data, k);
		put32(o + 8, (uint32_t)more);
		more += k + (k & 1);
	}
	put32(b + at + 2 + 12 * (size_t)n, 0);	/* no second directory */
	return more;
}

#define TEXT(s) (uint32_t)strlen(s) + 1, s
static const char maker[] = "Nokia", model[] = "Lumia 830", software[] = "Cheip OS";
struct numbers { uint32_t time[2], stop[2], length[2]; int32_t bias[2]; uint16_t iso, flash, program, mode, white, colour, same, meter; uint32_t w, h; };

static size_t facts_list(uint8_t *b, size_t at, const struct facts *f, struct numbers *u, uint32_t w, uint32_t h)
{
	const float s = f->seconds > 0 ? f->seconds : 1;
	const uint32_t whole = (uint32_t)lrintf(1 / s);

	if (s < 0.3f) { u->time[0] = 1; u->time[1] = whole ? whole : 1; } else { u->time[0] = (uint32_t)lrintf(s * 10); u->time[1] = 10; }
	u->stop[0] = 22; u->stop[1] = 10;
	u->bias[0] = (int32_t)lrintf(f->bias * 3); u->bias[1] = 3;
	u->iso = (uint16_t)f->iso; u->flash = f->flash ? 1 : 0; u->program = f->own_light ? 1 : 2; u->mode = f->own_light ? 1 : 0;
	u->white = f->own_white ? 1 : 0; u->colour = 1; u->same = 26; u->meter = 2; u->w = w; u->h = h;
	struct tag t[] = {	/* in rising order */
		{ 0x829a, RATIO, 1, u->time }, { 0x829d, RATIO, 1, u->stop }, { 0x8822, SHORT, 1, &u->program }, { 0x8827, SHORT, 1, &u->iso },
		{ 0x9000, UNDEF, 4, "0230" }, { 0x9003, ASCII, TEXT(f->when) }, { 0x9004, ASCII, TEXT(f->when) }, { 0x9204, SRATIO, 1, u->bias },
		{ 0x9207, SHORT, 1, &u->meter }, { 0x9209, SHORT, 1, &u->flash }, { 0xa001, SHORT, 1, &u->colour }, { 0xa002, LONG, 1, &u->w }, { 0xa003, LONG, 1, &u->h },
		{ 0xa402, SHORT, 1, &u->mode }, { 0xa403, SHORT, 1, &u->white }, { 0xa405, SHORT, 1, &u->same } };
	struct tag k[16];
	int n = 0;

	for (int i = 0; i < 16; i++) {
		if (!f->when[0] && (t[i].tag == 0x9003 || t[i].tag == 0x9004)) continue;
		if (f->front && (t[i].tag == 0x829d || t[i].tag == 0xa405)) continue;	/* these two are the rear lens */
		k[n++] = t[i];
	}
	return list(b, at, k, n);
}

static size_t exif(uint8_t *b, const struct facts *f, uint32_t w, uint32_t h)	/* below 1000 bytes */
{
	static const uint16_t upright = 1, inch = 2;
	static const uint32_t dpi[2] = { 72, 1 };
	struct numbers u;
	uint32_t next = 0;
	struct tag t[] = { { 0x010f, ASCII, TEXT(maker) }, { 0x0110, ASCII, TEXT(model) }, { 0x0112, SHORT, 1, &upright }, { 0x011a, RATIO, 1, dpi }, { 0x011b, RATIO, 1, dpi },
		{ 0x0128, SHORT, 1, &inch }, { 0x0131, ASCII, TEXT(software) }, { 0x0132, ASCII, TEXT(f->when) }, { 0x8769, LONG, 1, &next } };
	uint8_t *o = b + 6;

	memcpy(b, "Exif\0", 6);
	memcpy(o, "II*\0\10\0\0", 8);
	next = (uint32_t)list(o, 8, t, 9);	/* twice: the second time it knows where the other list is */
	list(o, 8, t, 9);
	return 6 + facts_list(o, next, f, &u, w, h);
}

/* ---- JPEG ---- */
struct trouble { struct jpeg_error_mgr m; jmp_buf out; };
static void trouble(j_common_ptr c) { longjmp(((struct trouble *)c->err)->out, 1); }

/* rows y .. y + n of the finished picture, w wide: turned in small squares, whole lines would miss the cache */
static void take(const uint8_t *rgba, size_t line, const struct cut *c, int w, int y, int n, uint8_t *out)
{
	const int side = c->turn == 90 || c->turn == 270;
	const ptrdiff_t L = (ptrdiff_t)line;
	const uint8_t *first = rgba + c->y * L + c->x * 4;
	ptrdiff_t right, down;

	switch (c->turn) {
	case 90: first += (c->h - 1) * L; right = -L; down = 4; break;
	case 180: first += (c->h - 1) * L + (c->w - 1) * 4; right = -4; down = -L; break;
	case 270: first += (c->w - 1) * 4; right = L; down = -4; break;
	default: right = 4; down = L;
	}
	if (c->mirror) { first += right * (w - 1); right = -right; }
	if (!side && right == 4) { for (int i = 0; i < n; i++) memcpy(out + (size_t)i * w * 4, first + down * (y + i), (size_t)w * 4); return; }
	for (int x0 = 0; x0 < w; x0 += 16) for (int i = 0; i < n; i++) {
		const uint8_t *s = first + down * (y + i) + right * x0;
		uint8_t *o = out + ((size_t)i * w + x0) * 4;

		for (int x = x0; x < x0 + 16 && x < w; x++, s += right, o += 4) memcpy(o, s, 4);
	}
}

int jpeg_write(const char *path, const uint8_t *rgba, size_t line, const struct cut *c, int most_w, int most_h, int quality, const struct facts *f)
{
	const int side = c->turn == 90 || c->turn == 270, w = side ? c->h : c->w, h = side ? c->w : c->h;
	int k = 1, ow, oh;
	struct jpeg_compress_struct j;
	struct trouble e;
	uint8_t head[1200], *volatile rows = NULL, *volatile small = NULL;
	FILE *o;

	/* smaller by a whole number is enough for the screen's copy */
	if (most_w) while (w / k > most_w || h / k > most_h) k++;
	ow = w / k; oh = h / k;
	o = fopen(path, "we");
	if (!o) return -1;
	j.err = jpeg_std_error(&e.m);
	e.m.error_exit = trouble;
	if (setjmp(e.out)) { jpeg_destroy_compress(&j); fclose(o); free(rows); free(small); unlink(path); return -1; }
	jpeg_create_compress(&j);
	jpeg_stdio_dest(&j, o);
	j.image_width = (JDIMENSION)ow; j.image_height = (JDIMENSION)oh; j.input_components = 4; j.in_color_space = JCS_EXT_RGBX;
	jpeg_set_defaults(&j);
	jpeg_set_quality(&j, quality, TRUE);
	rows = malloc((size_t)w * 16 * 4);
	small = k > 1 ? malloc((size_t)ow * 4) : NULL;
	if (!rows || (k > 1 && !small)) trouble((j_common_ptr)&j);
	jpeg_start_compress(&j, TRUE);
	if (f) jpeg_write_marker(&j, JPEG_APP0 + 1, head, (unsigned)exif(head, f, (uint32_t)ow, (uint32_t)oh));
	for (int y = 0; y < oh * k; ) {
		const int n = k > 1 ? k : y + 16 <= oh ? 16 : oh - y;

		if (out_rest) out_rest();
		take(rgba, line, c, w, y, n, rows);
		if (k == 1) for (int i = 0; i < n; i++) { JSAMPROW r = rows + (size_t)i * w * 4; jpeg_write_scanlines(&j, &r, 1); }
		else {
			JSAMPROW r = small;

			for (int x = 0; x < ow; x++) for (int q = 0; q < 3; q++) {
				int s = k * k / 2;

				for (int b = 0; b < k; b++) for (int a = 0; a < k; a++) s += rows[((size_t)b * w + x * k + a) * 4 + q];
				small[x * 4 + q] = (uint8_t)(s / (k * k));
			}
			jpeg_write_scanlines(&j, &r, 1);
		}
		y += n;
	}
	jpeg_finish_compress(&j);
	jpeg_destroy_compress(&j);
	free(rows); free(small);
	if (fclose(o)) { unlink(path); return -1; }
	return 0;
}

/* ---- DNG ---- */
static void times3(double o[3][3], const double a[3][3], const double b[3][3])
{
	for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) { o[i][j] = 0; for (int k = 0; k < 3; k++) o[i][j] += a[i][k] * b[k][j]; }
}

static int turned_over(double o[3][3], const double m[3][3])	/* the inverse */
{
	double d = 0;

	for (int i = 0; i < 3; i++) d += m[0][i] * (m[1][(i + 1) % 3] * m[2][(i + 2) % 3] - m[1][(i + 2) % 3] * m[2][(i + 1) % 3]);
	if (fabs(d) < 1e-6) return -1;
	for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++)
		o[j][i] = (m[(i + 1) % 3][(j + 1) % 3] * m[(i + 2) % 3][(j + 2) % 3] - m[(i + 1) % 3][(j + 2) % 3] * m[(i + 2) % 3][(j + 1) % 3]) / d;
	return 0;
}

int dng_write(const char *path, const int16_t *raw, int w, int h, int stride, int turn, int mirror, float red, float blue,
	      const float matrix[3][2], float more, const struct facts *f)
{
	/* the sensor lies on its side: its picture has to be turned by 270 degrees, and then as the user held the phone */
	static const uint16_t how[2][4] = { { 1, 6, 3, 8 }, { 2, 5, 4, 7 } };
	static const double rgb[3][3] = { { 3.2404542, -1.5371385, -0.4985314 }, { -0.9692660, 1.8760108, 0.0415560 }, { 0.0556434, -0.2040259, 1.0572252 } };	/* XYZ to sRGB */
	const uint16_t bits = 12, plain = 1, mosaic = 32803, one = 1, two[2] = { 2, 2 }, day = 21, turned = how[!!mirror][(270 + turn) / 90 % 4];
	const uint8_t order[4] = { 0, 1, 1, 2 }, version[4] = { 1, 4, 0, 0 }, back[4] = { 1, 1, 0, 0 };
	const uint32_t zero = 0, W = (uint32_t)w, H = (uint32_t)h, line = (W * 12 + 7) / 8, bytes = line * H, black = 256, white = 4092;
	const uint32_t neutral[6] = { (uint32_t)lrintf(1e6f / (red > 1 ? red : 1)), 1000000, 1000000, 1000000, (uint32_t)lrintf(1e6f / (blue > 1 ? blue : 1)), 1000000 };
	const int32_t still[2] = { (int32_t)lrintf(100 * log2f(more > 0.01f ? more : 1)), 100 };
	double bal[3][3], inv[3][3], cam[3][3];
	int32_t colour[18];
	uint32_t next = 0, at = 4096;
	struct numbers u;
	uint8_t *b = calloc(1, 4096), *o = malloc(line);
	FILE *out;

	/* from what is known: sensor colours made white, pulled apart, are sRGB; D65 needs gains of about 2.0 and 1.48 */
	for (int i = 0; i < 3; i++) { bal[i][0] = matrix[i][0]; bal[i][2] = matrix[i][1]; bal[i][1] = 1 - matrix[i][0] - matrix[i][1]; }
	if (!b || !o || turned_over(inv, bal)) { free(b); free(o); return -1; }
	times3(cam, inv, rgb);
	for (int i = 0; i < 9; i++) { colour[2 * i] = (int32_t)lrint(10000 * cam[i / 3][i % 3] / (i / 3 == 0 ? 2.0 : i / 3 == 2 ? 1.48 : 1)); colour[2 * i + 1] = 10000; }
	struct tag t[] = {
		{ 0x00fe, LONG, 1, &zero }, { 0x0100, LONG, 1, &W }, { 0x0101, LONG, 1, &H }, { 0x0102, SHORT, 1, &bits }, { 0x0103, SHORT, 1, &plain }, { 0x0106, SHORT, 1, &mosaic },
		{ 0x010f, ASCII, TEXT(maker) }, { 0x0110, ASCII, TEXT(model) }, { 0x0111, LONG, 1, &at }, { 0x0112, SHORT, 1, &turned }, { 0x0115, SHORT, 1, &one }, { 0x0116, LONG, 1, &H },
		{ 0x0117, LONG, 1, &bytes }, { 0x011c, SHORT, 1, &one }, { 0x0131, ASCII, TEXT(software) }, { 0x0132, ASCII, TEXT(f->when) }, { 0x828d, SHORT, 2, two }, { 0x828e, BYTE, 4, order },
		{ 0x8769, LONG, 1, &next }, { 0xc612, BYTE, 4, version }, { 0xc613, BYTE, 4, back }, { 0xc614, ASCII, TEXT("Nokia Lumia 830") }, { 0xc61a, LONG, 1, &black }, { 0xc61d, LONG, 1, &white },
		{ 0xc621, SRATIO, 9, colour }, { 0xc628, RATIO, 3, neutral }, { 0xc62a, SRATIO, 1, still }, { 0xc65a, SHORT, 1, &day } };
	const int n = sizeof t / sizeof *t;

	memcpy(b, "II*\0\10\0\0", 8);
	next = (uint32_t)list(b, 8, t, n);
	list(b, 8, t, n);
	facts_list(b, next, f, &u, W, H);
	out = fopen(path, "we");
	if (!out) { free(b); free(o); return -1; }
	fwrite(b, 1, 4096, out);
	for (int y = 0; y < h; y++, raw += stride) {
		uint8_t *q = o;

		if (out_rest && !(y & 15)) out_rest();
		for (int x = 0; x < w; x += 2, q += 3) {
			int a = raw[x] >> 2, c = raw[x + 1] >> 2;

			a = a < 0 ? 0 : a > 4095 ? 4095 : a; c = c < 0 ? 0 : c > 4095 ? 4095 : c;
			q[0] = (uint8_t)(a >> 4); q[1] = (uint8_t)(a << 4 | c >> 8); q[2] = (uint8_t)c;
		}
		fwrite(o, 1, line, out);
	}
	free(b); free(o);
	if (ferror(out) | fclose(out)) { unlink(path); return -1; }
	return 0;
}
