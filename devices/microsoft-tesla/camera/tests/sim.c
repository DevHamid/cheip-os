/* Runs the real service (camd.c, unchanged) on a pretend camera and a pretend video device. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <linux/videodev2.h>
#define TAP_DIR "run"
#ifdef FRONT
#define SIDE "front"
#else
#define SIDE "rear"
#endif
#define LAMP "lamp"
static int sim_ioctl(int, unsigned long, void *);
static int sim_open(const char *, int);
static int sim_close(int);
static ssize_t sim_write(int, const void *, size_t);
static int sim_poll(struct pollfd *, int, int);
static void *sim_mmap(size_t, off_t);
#define ioctl(a, b, c) sim_ioctl(a, b, c)
#define open(a, b, ...) sim_open(a, b)
#define close(a) sim_close(a)
#define write(a, b, c) sim_write(a, b, c)
#define poll(a, b, c) sim_poll(a, b, c)
#define mmap(a, b, c, d, e, f) sim_mmap(b, f)
#define munmap(a, b) sim_munmap(a, b)
static void sim_munmap(void *, size_t);
#define SLOW "slow"
#define main service_main
static int mapped;
#define HIGH(w) ((w) == FW ? FH : PH)
#define BYTES(w) ((size_t)(w) * HIGH(w) * 4)
static ssize_t sim_pread(int, void *, size_t);
#define pread(a, b, c, d) sim_pread(a, b, c)
static int sim_flock(int, int), sim_kill(int, int);
#define flock(a, b) sim_flock(a, b)
#define kill(a, b) sim_kill(a, b)
#define pwrite(a, b, c, d) ((ssize_t)(c))
#define mkdir(a, b) 0
#define fchmod(a, b) 0
#define fchown(a, b, c) 0
static volatile int slow_disk;	/* milliseconds for every file of a photo */
static int sim_chown(void) { if (slow_disk) usleep(slow_disk * 1000); return 0; }
#define chown(a, b, c) sim_chown()
#include "camd.c"
#undef mkdir
#undef flock
#undef kill
#undef pwrite
#undef fchmod
#undef fchown
#undef chown
#undef main
#undef pread
#undef ioctl
#undef open
#undef close
#undef write
#undef poll
#undef mmap
#undef munmap

enum { CAP = 901, SEN, OUT, PWR, OVF, TAP, TURN, LAMPFD, PART, SLOWFD, SHW = W / 2, SHH = H / 2, LEVELS = 33 };
static pthread_mutex_t L = PTHREAD_MUTEX_INITIALIZER;
static int bad, powered, cap_open, on, reqd, inq[MOST_BUFS], order[MOST_BUFS], nq, frame_no, done_i = -1, done_flag;
static uint8_t *buf[MOST_BUFS]; static int slow_on, stale, low_mem; static int full_now, part_w = W, part_h = H, sets_size, lamp_lit, hand_x, hand_y, hand_n; static float lamp_adds = 6; static int c_vblank = 112, c_hblank = 2960; static size_t raw_now(void) { return full_now ? (size_t)FULL_RAW : (size_t)RAW_SIZE; }
static int c_lines = 1, c_gain, c_focus, d_lines[4], d_gain[4], lens_moves, big_move, max_queued;
static float light = 1, focus_at = 230, lens_real;
static int want_viewers, ev_pending, subscribed, lens_alive;
static int held, other, asks, flip;	/* the turn: ours, the other camera's, how often we asked for it */
static int fail_streamon, no_frames, err_frames, opens, streamons;
static int size_w = PW, writer, writer_w; static uint8_t *shown; static long writes; static int black_run; static float sm, su, sv;
static uint16_t *scene[LEVELS];
static long t0;
static double tnow(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
static double T0;
#define CHECK(c, ...) do { if (!(c)) { bad++; printf("  FAIL %.1fs ", tnow() - T0); printf(__VA_ARGS__); puts(""); } } while (0)
#define OK(c, ...) do { int c_ = (c); if (!c_) bad++; printf("  %s ", c_ ? "ok  " : "FAIL"); printf(__VA_ARGS__); puts(""); } while (0)

static void blur(uint16_t *d, const uint16_t *s, float r)	/* box blur, both ways, fractional radius */
{
	static float a[SHW * SHH], b[SHW * SHH]; int n = (int)r; float f = r - n, k = 1 / (2 * r + 1);
	for (int c = 0; c < 3; c++) {
		for (int y = 0; y < SHH; y++) for (int x = 0; x < SHW; x++) { float v = 0;
#define P(q) s[(y * SHW + ((q) < 0 ? 0 : (q) >= SHW ? SHW - 1 : (q))) * 3 + c]
			for (int i = -n; i <= n; i++) v += P(x + i);
			a[y * SHW + x] = (v + f * (P(x - n - 1) + P(x + n + 1))) * k; }
		for (int y = 0; y < SHH; y++) for (int x = 0; x < SHW; x++) { float v = 0;
#define Q(q) a[((q) < 0 ? 0 : (q) >= SHH ? SHH - 1 : (q)) * SHW + x]
			for (int i = -n; i <= n; i++) v += Q(y + i);
			b[y * SHW + x] = (v + f * (Q(y - n - 1) + Q(y + n + 1))) * k; }
		for (int i = 0; i < SHW * SHH; i++) d[i * 3 + c] = (uint16_t)b[i];
	}
}
static void *blur_one(void *p) { long i = (long)p; (void)i; return NULL; }
static void make_scene(int kind)
{
	unsigned r = 7; (void)blur_one;
	for (int i = 0; i < LEVELS; i++) scene[i] = malloc(SHW * SHH * 6);
	uint16_t *s = scene[0];
	for (int y = 0; y < SHH; y++) for (int x = 0; x < SHW; x++) {
		/* patches of different grey, some coloured; sum of colours is grey */
		unsigned h = (x / 24 * 73856093u) ^ (y / 24 * 19349663u); h = (h ^ h >> 13) * 1274126177u; h ^= h >> 16;
		float g = 0.06f + 0.5f * (h % 97) / 97, cr = 1, cg = 1, cb = 1;
		if (h % 5 == 0) { int k = h / 97 % 3; cr = k == 0 ? 1.6f : 0.7f; cg = k == 1 ? 1.6f : 0.7f; cb = k == 2 ? 1.6f : 0.7f; }
		if (kind == 1) g = 0.3f, cr = cg = cb = 1;		/* blank wall */
		if (kind == 2 && x > SHW / 5 * 3) g = 8, cr = cg = cb = 1;	/* bright window */
		s[(y * SHW + x) * 3] = (uint16_t)(g * cr * 0.55f * 4000); s[(y * SHW + x) * 3 + 1] = (uint16_t)(g * cg * 4000); s[(y * SHW + x) * 3 + 2] = (uint16_t)(g * cb * 0.6f * 4000);
	}
	(void)r;
	for (int i = 1; i < LEVELS; i++) { if (i % 1 == 0) blur(scene[i], s, i * 0.6f); }
}
static struct spot dark_box;	/* something in deep shade */
static float near_at = -1; static struct spot near_box;	/* something at another distance */
static void render(uint8_t *raw)	/* light -> electrons -> 10 bit packed, with noise */
{
	static unsigned rs = 12345; int k = (int)(fabsf(lens_real - focus_at) / 16 + 0.5f); const uint16_t *s = scene[k >= LEVELS ? LEVELS - 1 : k];
	int kn = near_at < 0 ? 0 : (int)(fabsf(lens_real - near_at) / 16 + 0.5f); const uint16_t *sn = scene[kn >= LEVELS ? LEVELS - 1 : kn];
	float e = light * d_lines[0] * gain_of(d_gain[0]) / 1149 * 959 / 4000 * 0.5f, ns = 1.5f * gain_of(d_gain[0]);
	int noise[256]; for (int i = 0; i < 256; i++) { rs = rs * 1664525u + 1013904223u; noise[i] = (int)(((int)(rs >> 16 & 1023) - 512) / 512.0f * ns * 256); }
	int ei = (int)(e * 65536);
	for (int y = 0; y < H; y++) { uint8_t *o = raw + y * STRIDE; 
#ifdef FRONT
		const int fx = flip & 1, fy = flip >> 1, py = (y ^ fy) & 1, step = fx ? -6 : 6; const uint16_t *q = s + ((fy ? SHH - 1 - y / 2 : y / 2) * SHW + (fx ? SHW - 2 : 0)) * 3;
		int c0 = py ? (fx ? 1 : 2) : (fx ? 0 : 1), c1 = py ? (fx ? 2 : 1) : (fx ? 1 : 0);	/* G R / B G, from either end */
#else
		const int step = 6; const uint16_t *q = s + y / 2 * SHW * 3; int c0 = y & 1 ? 1 : 0, c1 = y & 1 ? 2 : 1;
#endif
	 unsigned h = rs + y * 2654435761u; h = h * 1664525u + 1013904223u; int st[2] = { noise[h >> 9 & 255] / 6, noise[h >> 17 & 255] / 6 };	/* a step per row, even and odd apart */
		for (int x = 0; x < W; x += 4, o += 5, q += step) { int v[4]; h = h * 1664525u + 1013904223u;
			const uint16_t *q0 = q; if (near_at >= 0 && x >= near_box.x && x < near_box.x + near_box.w && y >= near_box.y && y < near_box.y + near_box.h) q = sn + (q - s);
			v[0] = q[c0]; v[1] = q[c1]; v[2] = q[3 + c0]; v[3] = q[3 + c1]; if (step < 0) { int t0_ = v[0], t1_ = v[1]; v[0] = v[2]; v[1] = v[3]; v[2] = t0_; v[3] = t1_; } q = q0;
			if (dark_box.w && x >= dark_box.x && x < dark_box.x + dark_box.w && y >= dark_box.y && y < dark_box.y + dark_box.h) for (int i = 0; i < 4; i++) v[i] /= 9;
			for (int i = 0; i < 4; i++) { long z = BLACK + ((long)v[i] * ei + (noise[h >> (8 * i) & 255] + st[i & 1]) * 256L) / 65536; v[i] = z < 0 ? 0 : z > 1023 ? 1023 : (int)z; o[i] = v[i] >> 2; }
			o[4] = (v[0] & 3) | (v[1] & 3) << 2 | (v[2] & 3) << 4 | (v[3] & 3) << 6; } }
	rs += 77;
}
#ifndef FRONT
static void render_full(uint8_t *raw)	/* every dot of the scene is 2x2 colours; the hand moves on with every picture */
{
	static unsigned rs = 99; const uint16_t *s = scene[(int)(fabsf(lens_real - focus_at) / 16 + 0.5f) >= LEVELS ? LEVELS - 1 : (int)(fabsf(lens_real - focus_at) / 16 + 0.5f)];
	float e = light * d_lines[0] * 8000 / 5008.0f * gain_of(d_gain[0]) / 1149 * 959 / 4000 * 0.5f, ns = 3 * gain_of(d_gain[0]); int ox = hand_x * hand_n, oy = hand_y * hand_n; hand_n++;
	int noise[256]; for (int i = 0; i < 256; i++) { rs = rs * 1664525u + 1013904223u; noise[i] = (int)(((int)(rs >> 16 & 1023) - 512) / 512.0f * ns * 256); } int ei = (int)(e * 65536);
	for (int y = 0; y < FULL_H; y++) { uint8_t *o = raw + (size_t)y * FULL_STRIDE; int sy = (y + oy) / 4; const uint16_t *q = s + (sy < 0 ? 0 : sy >= SHH ? SHH - 1 : sy) * SHW * 3; int c0 = y & 1 ? 1 : 0, c1 = y & 1 ? 2 : 1; unsigned h = rs + y * 2654435761u;
		for (int x = 0; x < FULL_W; x += 4, o += 5) { int v[4]; h = h * 1664525u + 1013904223u;
			for (int i = 0; i < 4; i++) { int sx = (x + i + ox) / 4; sx = sx < 0 ? 0 : sx >= SHW ? SHW - 1 : sx; long z = BLACK + ((long)q[sx * 3 + (i & 1 ? c1 : c0)] * ei + noise[h >> (8 * i) & 255] * 256L) / 65536; v[i] = z < 0 ? 0 : z > 1023 ? 1023 : (int)z; o[i] = v[i] >> 2; }
			o[4] = (v[0] & 3) | (v[1] & 3) << 2 | (v[2] & 3) << 4 | (v[3] & 3) << 6; } }
	rs += 77;
}
#endif
static int over_n, over_now, over_always;	/* data lost: counted for every picture until the stream starts again */
static char tap_text[64] = "77 5000 5000\n";	/* an old tap: must not count */
static void *camera(void *a)	/* 30 pictures a second; settings show two pictures later, like the sensor */
{
	(void)a;
	for (;;) {
		usleep(full_now ? 125000 : 33000); pthread_mutex_lock(&L); if (on && c_lines > 1700) { int ms = (int)(c_lines * 10.0f / FLICKER * (full_now ? 1.6f : 1) * (c_hblank > 3904 ? 2.5f : 1)); pthread_mutex_unlock(&L); usleep(ms * 1000); pthread_mutex_lock(&L); }
		{ static int was; if (was != lamp_lit) { light = lamp_lit ? light + lamp_adds : light - lamp_adds; was = lamp_lit; } }
		if (on && !no_frames) {
			for (int i = 0; i < 2; i++) { d_lines[i] = d_lines[i + 1]; d_gain[i] = d_gain[i + 1]; } d_lines[2] = c_lines; d_gain[2] = c_gain;
			lens_real += lens_alive ? (c_focus - lens_real) * 0.9f : 0;
			if (nq && done_i < 0) { int i = order[0], run = streamons; memmove(order, order + 1, sizeof(int) * --nq); pthread_mutex_unlock(&L);
#ifndef FRONT
				if (full_now) render_full(buf[i]); else
#endif
				render(buf[i]);
				pthread_mutex_lock(&L);
				if (on && run == streamons) { over_now |= over_always; over_n += 2 * over_now; done_i = i; done_flag = err_frames > 0 ? (err_frames--, 1) : 0; frame_no++; } }
		}
		pthread_mutex_unlock(&L);
	}
}
static int sim_open(const char *p, int fl)
{
	if (!strncmp(p, "run/", 4) && strcmp(p, TAP_FILE)) return open(p, fl, 0644);
	if (!strcmp(p, "/proc/meminfo")) { if (!low_mem) return open(p, fl); FILE *f = fopen("run/mem", "w"); fputs("MemFree: 9 kB\nMemAvailable: 90000 kB\n", f); fclose(f); return open("run/mem", fl); }
	if (!strcmp(p, SLOW)) return SLOWFD;
	if (!strcmp(p, LAMP)) return LAMPFD; if (!strncmp(p, "part", 4)) return PART;
	if (!strcmp(p, "cap")) { CHECK(powered, "camera opened without power"); CHECK(!cap_open, "opened twice"); cap_open = 1; opens++; return CAP; }
	return !strcmp(p, "sen") ? SEN : !strcmp(p, "out") ? OUT : !strcmp(p, "pwr") ? PWR : strstr(p, "overflows") ? OVF : !strcmp(p, TAP_FILE) ? TAP : strstr(p, "/turn") ? TURN : (errno = ENOENT, -1);
}
static ssize_t sim_pread(int fd, void *b, size_t n) { if (fd < CAP) return pread(fd, b, n, 0); if (fd == LAMPFD) { *(char *)b = lamp_lit ? '1' : '0'; return 1; } if (fd == TAP) { pthread_mutex_lock(&L); int k = snprintf(b, n, "%s", tap_text); pthread_mutex_unlock(&L); return k; } if (fd == TURN) return snprintf(b, n, "%d\n", 4242); CHECK(fd == OVF, "odd pread"); return snprintf(b, n, "%d\n", over_n); }
static int sim_flock(int fd, int how)
{
	CHECK(fd == TURN, "odd lock"); if (how == LOCK_UN) { CHECK(!cap_open, "turn given away with the camera open"); held = 0; } else if (other) return errno = EWOULDBLOCK, -1; else held = 1;
#ifdef FRONT
	powered = held;
#endif
	return 0;
}
static int sim_kill(int pid, int s) { CHECK(pid == 4242 && s == SIGUSR1, "odd signal"); asks++; return 0; }
static int sim_close(int fd) { if (fd < CAP) return close(fd); if (fd == OUT) { writer = 0; subscribed = 0; } if (fd == CAP) { CHECK(!on, "closed while running"); CHECK(!mapped, "%d buffers still mapped", mapped); cap_open = 0; reqd = 0; } return 0; }
static void *sim_mmap(size_t n, off_t o) { CHECK(n >= raw_now() + SPARE, "short map"); mapped++; return buf[o / 4096] = malloc(n); }
static void sim_munmap(void *a, size_t n) { mapped--; memset(a, 0xee, n); /* never used again, so nobody gets it by mistake */ }
static ssize_t sim_write(int fd, const void *p, size_t n)
{
	if (fd < CAP) return write(fd, p, n);
	if (fd == SLOWFD) { slow_on = *(const char *)p == '1'; return n; }
	if (fd == LAMPFD) { CHECK(powered, "lamp without power"); lamp_lit = *(const char *)p == '1'; return n; }
	if (fd == PWR) { CHECK(held, "power without a turn"); powered = !memcmp(p, "on", 2); if (!powered) { CHECK(!cap_open, "power cut while camera open"); lens_alive = 0; } return n; }
	CHECK(fd == OUT && writer && n == BYTES(writer_w), "odd write %zu", n); const uint8_t *q = p; pthread_mutex_lock(&L); double R = 0, G = 0, B = 0; int nb = 0, m = 0;
	for (size_t i = 0; i < n; i += 4 * 97) { int col = (int)(i / 4 % writer_w); if (writer_w == PW && (col < PX || col >= PX + VW)) { CHECK(!q[i] && !q[i + 1] && !q[i + 2], "something beside the picture"); continue; } R += q[i]; G += q[i + 1]; B += q[i + 2]; nb += q[i] || q[i + 1] || q[i + 2]; m++; }
	R /= m; G /= m; B /= m; sm = .299 * R + .587 * G + .114 * B; su = 128 + (B - sm) * .564; sv = 128 + (R - sm) * .713; black_run = nb ? 0 : black_run + 1; writes++; memcpy(shown, p, n); pthread_mutex_unlock(&L); return n;
}
static int sim_poll(struct pollfd *p, int n, int ms)
{
	(void)n; double e = tnow() + ms / 1000.0; for (;;) { int r = 0; pthread_mutex_lock(&L); p[0].revents = ev_pending ? POLLPRI : 0; p[1].revents = p[1].fd == CAP && on && done_i >= 0 ? POLLIN : 0; r = !!p[0].revents + !!p[1].revents; pthread_mutex_unlock(&L);
		if (r) return r; if (quit) { errno = EINTR; return -1; } if (ms >= 0 && tnow() > e) return 0; usleep(1000); }
}
static int fail(int e) { errno = e; return -1; }
static int sim_ioctl(int fd, unsigned long rq, void *a)
{
	int r = 0; pthread_mutex_lock(&L);
	if (fd == OUT) { if (rq == VIDIOC_S_FMT || rq == VIDIOC_G_FMT) { struct v4l2_format *f = a; CHECK(f->type == V4L2_BUF_TYPE_VIDEO_OUTPUT, "virtual format"); f->fmt.pix.width = size_w; f->fmt.pix.height = HIGH(size_w); f->fmt.pix.pixelformat = V4L2_PIX_FMT_RGBA32; if (rq == VIDIOC_S_FMT) { writer = 1; writer_w = size_w; } }
		else if (rq == VIDIOC_SUBSCRIBE_EVENT) { subscribed = 1; ev_pending = 1; }
		else if (rq == VIDIOC_DQEVENT) { if (!ev_pending) r = fail(ENOENT); else { struct v4l2_event *e = a; ev_pending = 0; e->type = CLIENT_USAGE; memcpy(&e->u, &want_viewers, 4); } } else r = fail(ENOTTY); }
	else if (fd == PART) { struct v4l2_subdev_format *f = a; CHECK(rq == VIDIOC_SUBDEV_S_FMT && !cap_open && !on, "size changed while the camera is open"); sets_size++; part_w = f->format.width; part_h = f->format.height; full_now = part_w == 4096; c_hblank = full_now ? 3904 : 2960; }
	else if (fd == SEN && rq == VIDIOC_G_CTRL) { struct v4l2_control *c = a; c->value = c->id == V4L2_CID_VBLANK ? c_vblank : c_hblank; }
	else if (fd == SEN) { struct v4l2_control *c = a; CHECK(powered, "setting without power");
		if (c->id == V4L2_CID_VBLANK) { CHECK(!on && c->value >= 90 && !(c->value & 1) && c->value + part_h <= 65535, "vblank %d", c->value); c_vblank = c->value; }
		if (c->id == V4L2_CID_HBLANK) { CHECK(!on && !(c->value & 7), "hblank %d", c->value); c_hblank = c->value; }
		if (c->id == V4L2_CID_EXPOSURE) { 
#ifdef FRONT
			if (c->value < 1 || c->value > 6000) CHECK(0, "exposure %d", c->value);
#else
			if (c->value < 1 || c->value > part_h + c_vblank - 10) CHECK(0, "exposure %d, longer than a picture of %d", c->value, part_h + c_vblank);
#endif
			 c_lines = c->value; }
		else if (c->id == V4L2_CID_ANALOGUE_GAIN) { if (c->value < GAIN_MIN || c->value > GAIN_MAX) CHECK(0, "gain %d", c->value); c_gain = c->value; }
		else if (c->id == V4L2_CID_HFLIP || c->id == V4L2_CID_VFLIP) { CHECK(!on, "turned over while running"); flip = c->id == V4L2_CID_HFLIP ? (flip & 2) | c->value : (flip & 1) | c->value << 1; }
		else if (c->id == V4L2_CID_FOCUS_ABSOLUTE) { if (c->value < 0 || c->value > 1023) CHECK(0, "focus %d", c->value); int d = abs(c->value - c_focus); CHECK(lens_ready, "lens moved before its chip runs"); lens_alive = 1; if (d > big_move) big_move = d; lens_moves++; c_focus = c->value; } }
	else if (fd == CAP) switch (rq) {
		case VIDIOC_S_FMT: { struct v4l2_format *f = a; CHECK((int)f->fmt.pix_mp.width == part_w, "size %d, the sensor gives %d", f->fmt.pix_mp.width, part_w); f->fmt.pix_mp.plane_fmt[0].bytesperline = part_w == W ? STRIDE : part_w * 5 / 4; f->fmt.pix_mp.plane_fmt[0].sizeimage = raw_now(); break; }
		case VIDIOC_CREATE_BUFS: { struct v4l2_create_buffers *q = a; CHECK(full_now ? q->count >= 3 && q->count <= 5 : (int)q->count == (int)NBUF, "count"); stale = 0; CHECK(q->format.fmt.pix_mp.plane_fmt[0].sizeimage >= raw_now() + SPARE, "no spare room"); reqd = 1; nq = 0; memset(inq, 0, sizeof inq); break; }
		case VIDIOC_QUERYBUF: { struct v4l2_buffer *b = a; b->m.planes[0].length = raw_now() + SPARE; b->m.planes[0].m.mem_offset = b->index * 4096; break; }
		case VIDIOC_QBUF: { struct v4l2_buffer *b = a; memset(buf[b->index] + raw_now(), 0x10, 16); /* as the real one: a little too far */ if (!reqd || inq[b->index]) { CHECK(0, "buffer %d queued twice", b->index); r = fail(EINVAL); break; } inq[b->index] = 1; order[nq++] = b->index; break; }
		case VIDIOC_DQBUF: { struct v4l2_buffer *b = a; if (done_i < 0) { r = fail(EAGAIN); break; } b->index = done_i; b->flags = done_flag ? V4L2_BUF_FLAG_ERROR : 0; inq[done_i] = 0; done_i = -1; break; }
		case VIDIOC_STREAMON: streamons++; CHECK(!stale, "started without opening it again"); if (fail_streamon) { fail_streamon--; r = fail(EPIPE); break; } CHECK(nq >= 2, "started with %d buffers", nq); on = 1; over_now = 0; for (int i = 0; i < 3; i++) { d_lines[i] = c_lines; d_gain[i] = c_gain; } break;
		case VIDIOC_STREAMOFF: if (on) { CHECK(slow_on || c_lines * (full_now ? 39.1 : 24.45) < 400000, "stopped a long picture the quick way"); stale = slow_on; } on = 0; nq = 0; done_i = -1; memset(inq, 0, sizeof inq); break;
		default: r = fail(ENOTTY); }
	else r = fail(EBADF);
	int e = errno; pthread_mutex_unlock(&L); errno = e; return r;
}
static void viewer(int n) { pthread_mutex_lock(&L); want_viewers = n; ev_pending = 1; pthread_mutex_unlock(&L); }
static double until(int *flag_true(void), double lim) { double a = tnow(); while (!flag_true() && tnow() - a < lim) usleep(5000); return tnow() - a; }
#define UNTIL(c, lim) ({ double a_ = tnow(); while (!(c) && tnow() - a_ < (lim)) usleep(5000); tnow() - a_; })
static int count_lens(void) { FILE *f = fopen(getenv("LENSLOG"), "r"); int n = 0, c; if (!f) return 0; while ((c = fgetc(f)) != EOF) n += c == '\n'; fclose(f); return n; }
static int ret = -1; static volatile int ended;
static char *lens_sh;
static void *service(void *a) { (void)a; 
#ifdef FRONT
	char *v[] = { "camd", "cap", "sen", "out", "1", NULL }; ret = service_main(5, v);
#else
	char *v[] = { "camd", "cap", "sen", "out", "pwr", "sh", "-c", lens_sh, NULL }; ret = service_main(8, v);
#endif
	 ended = 1; return NULL; }
static void save(const char *n) { char p[200]; snprintf(p, sizeof p, "%s/%s.rgba", getenv("OUTDIR"), n); FILE *f = fopen(p, "w"); pthread_mutex_lock(&L); fwrite(shown, 1, BYTES(writer_w), f); pthread_mutex_unlock(&L); fclose(f); }
#ifdef FRONT
#define SETTLED (ae.steady >= 2)
#else
#define SETTLED (af.state == AF_WATCH && ae.steady >= 2)
#endif
static float spot_mean(float x, float y) { double t = 0; int n = 0; pthread_mutex_lock(&L); for (int j = -40; j < 40; j++) for (int i = -40; i < 40; i++, n++) t += shown[((int)(y * PH + j) * PW + PX + (int)(x * VW) + i) * 4 + 1]; pthread_mutex_unlock(&L); return (float)(t / n); }
static void tap_at(int n, float x, float y) { pthread_mutex_lock(&L); snprintf(tap_text, sizeof tap_text, "%d %d %d\n", n, (int)(10000 * (PX + x * VW) / PW), (int)(10000 * y)); pthread_mutex_unlock(&L); }
static void bright_test(void)
{
	double a, d; float m0, m1;
	dark_box = spot_at(0.25f, 0.3f); dark_box.x -= 32; dark_box.y -= 32; dark_box.w += 64; dark_box.h += 64; sleep(3); UNTIL(SETTLED, 20); m0 = spot_mean(0.25f, 0.3f);
	tap_at(201, 0.25f, 0.3f); usleep(300000); a = tnow(); UNTIL(SETTLED, 20); d = tnow() - a; usleep(400000); m1 = spot_mean(0.25f, 0.3f); OK(bright.on && m1 > 95 && m1 > 2 * m0, "tapped on something in the shade: %.0f before, %.0f after %.1f s", m0, m1, d); save("bright");
	sleep(4); OK(bright.on && fabsf(spot_mean(0.25f, 0.3f) - m1) < 12, "stays that bright: %.0f", spot_mean(0.25f, 0.3f));
	tap_at(202, 0.75f, 0.7f); usleep(300000); UNTIL(SETTLED, 20); usleep(400000); OK(spot_mean(0.25f, 0.3f) < 0.6f * m1, "tapped on the bright side: %.0f, and there %.0f", spot_mean(0.25f, 0.3f), spot_mean(0.75f, 0.7f));
	tap_at(203, 0.25f, 0.3f); usleep(300000); UNTIL(SETTLED, 20); usleep(400000); OK(bright.on && spot_mean(0.25f, 0.3f) > 95, "and back: %.0f", spot_mean(0.25f, 0.3f));
	light = 4; d = UNTIL(!bright.on, 8); UNTIL(SETTLED, 20); usleep(400000); OK(!bright.on && spot_mean(0.25f, 0.3f) < 0.7f * m1, "other light: normal again after %.1f s, %.0f", d, spot_mean(0.25f, 0.3f)); light = 1; dark_box.w = 0;
}
static char st_text[500];
static const char *state(void) { FILE *f = fopen("run/" SIDE ".state", "r"); size_t n = f ? fread(st_text, 1, sizeof st_text - 1, f) : 0; st_text[n] = 0; if (f) fclose(f); return st_text; }
static int said(const char *w) { return strstr(state(), w) != NULL; }
static int told_num(const char *w) { const char *p = strstr(state(), w); return p ? atoi(p + strlen(w)) : -99; }
static int now_num(const char *w) { const char *p = strstr(state(), "\nnow"); p = p ? strstr(p, w) : NULL; return p ? atoi(p + strlen(w)) : -99; }
static void wants(const char *t) { FILE *f = fopen("run/" SIDE ".control", "w"); fputs(t, f); fputs("\nend\n", f); fclose(f); }
static long size_of(const char *p) { struct stat q; return stat(p, &q) ? -1 : (long)q.st_size; }
static void neutral(const char *w) { OK(sm > 85 && sm < 185 && fabsf(su - 128) < 5 && fabsf(sv - 128) < 5, "%s: brightness %.0f, colour cast %.1f %.1f (lines %d gain %d digital %.2f)", w, sm, su - 128, sv - 128, ae.lines, ae.gain, ae.digital); }
int main(int c, char **v)
{
	(void)c; (void)until; (void)t0; (void)max_queued; char *s = v[1]; { char p[300]; static char od[300], ll[300]; snprintf(od, sizeof od, "OUTDIR=%s", realpath(getenv("OUTDIR"), p)); FILE *q = fopen(getenv("LENSLOG") ? getenv("LENSLOG") : "/dev/null", "a"); if (q) fclose(q); if (getenv("LENSLOG")) { snprintf(ll, sizeof ll, "LENSLOG=%s", realpath(getenv("LENSLOG"), p)); putenv(ll); } putenv(od); snprintf(p, sizeof p, "%s/%s.d", od + 7, s); mkdir(p, 0755); if (chdir(p)) return 9; mkdir("run", 0755); mkdir("run/out", 0755); setenv("LUMIA_CAM_PATH", "part0:0 part1:0 part1:1 part2:0", 1); if (!strcmp(s, "manual") || !strcmp(s, "shot") || !strcmp(s, "series") || !strcmp(s, "big")) unlink("run/" SIDE ".control"); } pthread_t t; setvbuf(stdout, NULL, _IOLBF, 0); shown = malloc(RGBA_MOST); for (int i = 0; i < NBUF; i++) buf[i] = malloc((FULL_RAW > (int)RAW_SIZE ? FULL_RAW : (int)RAW_SIZE) + SPARE);
	make_scene(!strcmp(s, "wall") ? 1 : !strcmp(s, "window") ? 2 : 0); T0 = tnow();
	lens_sh = !strcmp(s, "nolens") ? "sleep 1; exit 1" : "echo x >> $LENSLOG; sleep 1.3"; pthread_create(&t, NULL, camera, NULL); pthread_create(&t, NULL, service, NULL);
	UNTIL(subscribed, 3); usleep(300000); OK(subscribed && !powered && !cap_open && !writes && !writer, "idle: camera off, devices closed");
	if (!strcmp(s, "stuck")) { fail_streamon = 99; viewer(1); UNTIL(ended, 8); OK(ended && ret == 1 && !powered && !cap_open, "camera refuses to start: %d tries, gives up cleanly, power off", streamons); goto end; }
	if (!strcmp(s, "turns")) {
		other = 1; viewer(1); sleep(1); OK(asks > 10 && !powered && !cap_open && !writes, "the other camera is on: asked for it %d times, own power stays off", asks);
		viewer(0); usleep(200000); { int n = asks; sleep(1); OK(asks == n && !powered, "program gone: no more asking"); }
		viewer(1); usleep(200000); other = 0; double z = UNTIL(!black_run && writes, 5); OK(z < 1, "the other one is off: first picture after %.2f s", z); sleep(4);
		{ long w = writes; raise(SIGUSR1); sleep(1); OK(writes > w + 10 && powered, "asked for the turn while in use: pictures go on"); }
		viewer(0); z = UNTIL(!held, 4); OK(!held && !powered && z < 0.7 && black_run >= 4, "then let go %.2f s after the program left, picture erased", z);
		viewer(1); UNTIL(!black_run && powered, 5); sleep(1); viewer(0); sleep(1); OK(held, "nobody asks: kept for a moment"); goto stop; }
	if (!strcmp(s, "early")) { viewer(1); UNTIL(count_lens() == 1, 5); usleep(200000); kill(getpid(), SIGTERM); double d = UNTIL(ended, 6); OK(ended && !ret && !powered && !cap_open && d > 0.7 && black_run >= 4 && !writer, "stopped while the lens chip loads: waited %.1f s for it, then power off", d); goto end; }
	double a = tnow(); viewer(1); UNTIL(writes && black_run == 0, 5); OK(writes && !black_run, "first picture after %.2f s", tnow() - a);
	if (!strcmp(s, "nolens")) { UNTIL(ae.steady >= 2 && !lens_pid, 8); long w = writes; sleep(2); OK(writes - w > 15 && !lens_moves, "lens chip fails: pictures go on (%ld in 2 s), lens never moved", writes - w); neutral("picture"); viewer(0); UNTIL(!powered, 14); OK(!powered, "power off"); goto end; }
	UNTIL(SETTLED, 25); double d = tnow() - a;
#ifdef FRONT
	usleep(300000); neutral("room"); save("room");
	if (!strcmp(s, "bright")) { bright_test(); goto stop; }
	if (!strcmp(s, "life")) {
		OK(!lens_moves, "no lens here"); long w = writes; sleep(2); printf("  info  %.0f pictures a second here\n", (writes - w) / 2.0);
		viewer(0); d = UNTIL(!on, 4); OK(!on && !writer && d > 1 && d < 2.5, "app closed: camera stopped after %.1f s", d); usleep(200000); OK(black_run >= 4, "last pictures erased");
		viewer(1); d = UNTIL(!black_run, 3); OK(d < 1, "app back: picture after %.2f s", d); sleep(1); viewer(0); d = UNTIL(!powered, 6); OK(!powered && !cap_open && !writer, "off %.1f s after closing", d); goto stop; }
	if (!strcmp(s, "change")) {
		light = 25; a = tnow(); sleep(1); UNTIL(SETTLED, 25); OK(ae.steady >= 2, "daylight x25: steady after %.1f s", tnow() - a); neutral("daylight");
		light = 0.12; a = tnow(); sleep(1); UNTIL(SETTLED, 25); OK(ae.steady >= 2, "evening x0.12: steady after %.1f s", tnow() - a); neutral("evening"); OK(c_lines % FLICKER == 0, "exposure %d is a multiple of 10 ms", c_lines); save("evening");
		light = 0.002; sleep(5); OK(!ended && sm < 110, "nearly dark: still running, brightness %.0f", sm); light = 1; sleep(1); UNTIL(SETTLED, 25); neutral("light on again"); goto stop; }
	if (!strcmp(s, "photo")) {
		uint8_t *live = malloc(RGBA_VIEW); int k = opens; sleep(1);
		for (int i = 0; i < 5; i++) { pthread_mutex_lock(&L); memcpy(live, shown, RGBA_VIEW); pthread_mutex_unlock(&L); viewer(0); double z = UNTIL(!writer, 1); size_w = FW; viewer(1); long w = writes; double y = UNTIL(writer && writes >= w + 6 && !black_run, 5); OK(z < 0.2 && writer_w == FW && y < 2.5, "photo %d: size let go in %.2f s, full-size picture after %.2f s", i + 1, z, y);
			if (!i) { neutral("photo"); save("photo"); double same = 0, mirror = 0; for (int j = 0; j < FH; j += 3) for (int q = 0; q < FW; q += 3) { int f = shown[(j * FW + q) * 4 + 1]; same += abs(f - live[(j * PW + PX + q) * 4 + 1]); mirror += abs(f - live[(j * PW + PX + FW - 1 - q) * 4 + 1]); } OK(mirror < same / 3, "live view is the photo's mirror picture (difference %.1f, unmirrored %.1f)", mirror / (FW * FH / 9), same / (FW * FH / 9)); }
			viewer(0); UNTIL(!writer, 1); size_w = PW; viewer(1); w = writes; UNTIL(writer && writes > w + 2, 3); OK(writer_w == PW, "back to the live view"); }
		OK(opens == k, "camera stayed open"); goto stop; }
#endif
	if (!strcmp(s, "manual")) {
		OK(said("cheip-camera 1") && said("photo 0 none") && said("end"), "says what it does: %s", strtok(strdup(state()), "\n")); float m0 = sm; int l0 = c_lines, g0 = c_gain;
		wants("ev 6"); usleep(300000); UNTIL(ae.steady >= 2, 8); usleep(300000); { float up = sm; wants("ev -6"); usleep(300000); UNTIL(ae.steady >= 2, 8); usleep(300000); OK(up > m0 + 25 && sm < m0 - 25, "brighter and darker by two stops: %.0f, %.0f, %.0f", up, m0, sm); }
		wants("ev 0"); usleep(300000); UNTIL(ae.steady >= 2, 8); usleep(400000); OK(fabsf(sm - m0) < 12, "back to normal: %.0f (lines %d of %d, gain %d of %d)", sm, c_lines, l0, c_gain, g0);
		wants("iso 800"); usleep(300000); UNTIL(ae.steady >= 2, 8); usleep(400000); OK(abs(told_num("now iso ") - 800) < 90 && fabsf(sm - m0) < 14, "ISO 800: %d, time follows: %d us, brightness %.0f", told_num("now iso "), now_num(" time "), sm);
		wants("iso 200\ntime 5000"); usleep(700000); OK(abs(told_num("now iso ") - 200) < 20 && abs(told_num("now iso 200 time ") - 5000) < 120, "both by hand: ISO %d, %s", told_num("now iso "), strstr(state(), "now") ? strtok(strstr(st_text, "now"), "\n") : "");
		{ int l = c_lines, g = c_gain; light *= 3; sleep(1); OK(l == c_lines && g == c_gain, "more light changes nothing then"); light /= 3; }
		light /= 6; wants("time 200000"); usleep(300000); UNTIL(ae.steady >= 2, 8); usleep(300000); OK(c_lines <= LONGEST * FLICKER && fabsf(sm - m0) < 25, "0.2 s: the live view stays quick (%d lines), brightness %.0f", c_lines, sm); light *= 6;
		wants(""); usleep(300000); UNTIL(SETTLED, 8); usleep(400000); OK(fabsf(sm - m0) < 14 && !ae.time && !ae.iso, "automatic again: %.0f", sm);
		{ float v0 = sv; wants("white 3000"); usleep(500000); float cold = sv - v0, k = told_num(" white 2000 10000\nnow iso"); (void)k; wants("white 8000"); usleep(500000); OK(cold < -6 && sv - v0 > 4, "white by hand: 3000 K makes it bluer (%.1f), 8000 K redder (%.1f)", cold, sv - v0); wants(""); UNTIL(fabsf(sv - v0) < 4, 6); OK(fabsf(sv - v0) < 4, "automatic again: %.1f", sv - v0); }
		wants("nonsense\nev 99\niso -5\ntime abc\nphoto 1 9 9 9"); usleep(400000); OK(!ended && !ae.iso && !ae.time && ae.bias == 1, "nonsense: nothing");
		if (lens_cmd) { wants("lens 700\npeak 1"); usleep(500000); OK(abs(c_focus - 716) < 3 && af.state == AF_OFF, "lens by hand: at %d", c_focus); int m = lens_moves; focus_at = 716; tap_at(301, 0.5f, 0.5f); sleep(1); OK(lens_moves == m, "a tap leaves it there"); usleep(200000); save("peak"); wants("lens 100\npeak 1"); usleep(400000); OK(abs(c_focus - 102) < 3, "and at %d", c_focus); wants("lens 720"); usleep(300000); wants(""); usleep(300000); UNTIL(SETTLED, 12); OK(SETTLED && fabsf(c_focus - focus_at) <= 24, "by itself again: %d, true %d", c_focus, (int)focus_at); focus_at = 230; }
		goto stop; }
#define PHOTO(n, more, fmt, ...) do { char t_[300]; snprintf(t_, sizeof t_, more "\nphoto %d " fmt, n, ##__VA_ARGS__); wants(t_); } while (0)
#define ALL "0 0 10000 10000 2026:12:30 18:05:01"
	if (!strcmp(s, "shot")) {
		int k = streamons, m = lens_moves; long w = writes; double q; a = tnow(); PHOTO(1, "", "0 0 0 1 0 " ALL); q = UNTIL(said("photo 1 taken") || said("photo 1 done"), 5); d = UNTIL(said("photo 1 done"), 9); OK(said("photo 1 done") && q < 1.2, "photo taken after %.2f s, written %.2f s later", q, d);
		OK(size_of("run/out/1.jpg") > 20000 && size_of("run/out/1.small.jpg") > 5000 && size_of("run/out/1.dng") == 4096 + (long)CW * 2 * 12 / 8 * CH * 2, "files: %ld, %ld, %ld", size_of("run/out/1.jpg"), size_of("run/out/1.small.jpg"), size_of("run/out/1.dng")); usleep(200000); OK(streamons == k && lens_moves == m && writes > w, "the camera kept running");
		sleep(1); OK(size_of("run/out/2.jpg") < 0, "one wish, one photo"); PHOTO(2, "", "0 90 1 0 0 1250 1250 7500 7500 "); UNTIL(said("photo 2 done"), 9); OK(size_of("run/out/2.jpg") > 9000 && size_of("run/out/2.dng") < 0 && size_of("run/out/1.jpg") > 0, "turned and cut, no DNG; the photo before is still there to fetch");
		a = tnow(); PHOTO(3, "", "0 180 0 0 0 " ALL); UNTIL(said("photo 3 taken") || said("photo 3 done"), 5); PHOTO(4, "", "0 270 0 0 0 " ALL); UNTIL(said("photo 4 done"), 12); OK(said("photo 4 done") && size_of("run/out/4.jpg") > 20000, "two in a row: %.1f s", tnow() - a);
		PHOTO(40, "", "0 0 0 0 0 " ALL); UNTIL(said("photo 40 done"), 9); OK(size_of("run/out/1.jpg") < 0 && size_of("run/out/1.dng") < 0 && size_of("run/out/2.jpg") > 0, "nobody fetched them: only the last four stay");
#ifdef FRONT
		PHOTO(5, "time 100000", "0 0 0 0 0 " ALL); UNTIL(said("photo 5 done"), 9); OK(said("photo 5 done") && c_lines <= LONGEST * FLICKER, "a tenth of a second");
#else
		PHOTO(5, "time 200000\niso 64", "0 0 0 0 0 " ALL); UNTIL(said("photo 5 done"), 12); OK(said("photo 5 done") && c_vblank == 112, "a fifth of a second"); usleep(500000); w = writes; sleep(1); OK(writes > w + 8, "live view goes on");
		a = tnow(); PHOTO(6, "time 2000000\niso 64", "0 0 0 0 0 " ALL); UNTIL(said("photo 6 done"), 20); OK(said("photo 6 done") && c_hblank == 2960 && c_vblank == 112, "two seconds: %.1f s", tnow() - a);
		light = 0.01; wants(""); sleep(5); { int f = af.found; (void)f; } a = tnow(); PHOTO(7, "", "0 0 0 0 2 " ALL); d = UNTIL(lamp_lit, 3); OK(lamp_lit, "dark, flash by itself: lamp on after %.2f s", d); UNTIL(said("photo 7 taken") || said("photo 7 done"), 9); usleep(200000); OK(!lamp_lit, "taken after %.1f s, lamp off", tnow() - a); UNTIL(said("photo 7 done"), 9); OK(said("photo 7 done"), "written");
		sleep(3); wants("assist 1"); usleep(300000); focus_at = 400; tap_at(401, 0.5f, 0.5f); d = UNTIL(lamp_lit, 2); OK(lamp_lit, "tap in the dark: lamp on after %.2f s", d); d = UNTIL(!lamp_lit, 12); OK(!lamp_lit && fabsf(c_focus - focus_at) <= 40, "sharp by its light after %.1f s: lens %d, true %d; lamp off", d, c_focus, (int)focus_at); light = 1; focus_at = 230;
#endif
		wants(""); a = tnow(); viewer(0); usleep(500000); viewer(1); UNTIL(!black_run, 3); usleep(500000); OK(!shot.on && !fin.busy, "app back: no photo by itself"); goto stop; }
	if (!strcmp(s, "series")) {	/* while one photo is still being packed the next ones are taken */
#ifdef FRONT
		const int size = 0; const long least = 20000, dng = 4096 + (long)CW * 2 * 12 / 8 * CH * 2;
#else
		const int size = 2; const long least = 200000, dng = 4096 + 3840L * 12 / 8 * 2880; light = 0.6f; sleep(1);
#endif
		char name_[40], is_[40]; double took[4]; UNTIL(SETTLED, 9); slow_disk = 2500; a = tnow();
		for (int i = 0; i < 3; i++) { snprintf(is_, sizeof is_, "photo %d taken", 11 + i); PHOTO(11 + i, "", "%d 0 0 1 0 " ALL, size); took[i] = UNTIL(said(is_), 9); usleep(300000); }
		OK(took[0] < 3 && took[1] < 3 && took[2] < 3 && !said("photo 11 done"), "three taken after %.1f, %.1f and %.1f s, the first one still being packed", took[0], took[1], took[2]);
		OK(said("photo 13 taken\nphoto 12 taken\nphoto 11 taken\nend"), "it says so of each one"); PHOTO(14, "", "%d 0 0 1 0 " ALL, size); usleep(600000); OK(!said("photo 14"), "a fourth waits for a place"); long w = writes; usleep(700000); OK(writes > w + 4, "live view goes on");
		UNTIL(said("photo 14 taken"), 15); OK(said("photo 14 taken") && said("photo 11 done"), "and gets it"); slow_disk = 0; viewer(0); UNTIL(!writer, 1); UNTIL(!in_line && !fin.busy, 20); OK(!in_line && !fin.busy, "app closed: the others are finished all the same, %.1f s", tnow() - a);
		for (int i = 11; i < 15; i++) { snprintf(name_, sizeof name_, "run/out/%d.jpg", i); long j = size_of(name_); snprintf(name_, sizeof name_, "run/out/%d.small.jpg", i); long sm_ = size_of(name_); snprintf(name_, sizeof name_, "run/out/%d.dng", i); OK(j > least && sm_ > 5000 && size_of(name_) == dng, "photo %d: %ld, %ld, %ld", i, j, sm_, size_of(name_)); }
		usleep(300000); viewer(1); UNTIL(!black_run, 3); usleep(500000); OK(said("photo 0 none") && !shot.on, "app back: nothing by itself"); goto stop; }
#ifndef FRONT
	if (!strcmp(s, "big")) {
		int k = opens; hand_x = 6; hand_y = -10; hand_n = 0; light = 0.6f; sleep(2); UNTIL(SETTLED, 9); a = tnow(); PHOTO(1, "", "2 0 0 1 0 " ALL); d = UNTIL(said("photo 1 taken") || said("photo 1 done"), 9); OK(said("photo 1"), "taken after %.1f s", d); UNTIL(said("photo 1 done"), 30); OK(said("photo 1 done"), "written after %.1f s", tnow() - a);
		OK(size_of("run/out/1.jpg") > 200000 && size_of("run/out/1.dng") == 4096 + 3840L * 12 / 8 * 2880, "files: %ld, %ld, %ld", size_of("run/out/1.jpg"), size_of("run/out/1.small.jpg"), size_of("run/out/1.dng")); OK(opens == k + 2 && !full_now && sets_size == 8, "sensor back at its usual size"); long w = writes; sleep(1); OK(writes > w + 8, "live view goes on"); neutral("live view");
		{ char c_[600]; snprintf(c_, sizeof c_, "cp run/out/1.jpg run/out/1.dng run/out/1.small.jpg %s/", getenv("OUTDIR")); if (system(c_)) bad++; }
		light = 0.08; sleep(3); UNTIL(SETTLED, 9); k = opens; PHOTO(2, "", "1 0 0 0 0 " ALL); UNTIL(said("photo 2 done"), 15); OK(said("photo 2 done") && opens == k, "dim, size by itself: the usual one");
		a = tnow(); light = 0.01; PHOTO(7, "time 4000000\niso 64", "0 0 0 0 0 " ALL); UNTIL(full_now, 5); OK(full_now, "four seconds: at full size"); UNTIL(said("photo 7 done"), 20); OK(said("photo 7 done") && c_hblank == 2960 && size_of("run/out/7.jpg") > 20000 && size_of("run/out/7.jpg") < 1200000, "made smaller, %.1f s, %ld bytes", tnow() - a, size_of("run/out/7.jpg")); wants("");
		light = 1; sleep(3); UNTIL(SETTLED, 9); PHOTO(3, "", "1 0 0 0 0 " ALL); UNTIL(full_now, 5); viewer(0); UNTIL(!on && !writer, 6); OK(!on && !ended, "app closed in the middle: stops cleanly"); viewer(1); UNTIL(!black_run && !full_now, 6); sleep(1); OK(!black_run && !full_now && !ended, "and starts again");
		light = 0.6; sleep(2); low_mem = 1; PHOTO(5, "", "2 0 0 0 0 " ALL); UNTIL(said("photo 5 done"), 12); OK(said("photo 5 done") && !full_now && size_of("run/out/5.jpg") < 900000, "memory full: a photo of the usual size (%ld)", size_of("run/out/5.jpg")); low_mem = 0; sleep(1); over_always = 1; PHOTO(4, "", "2 0 0 0 0 " ALL); UNTIL(said("photo 4 done"), 20); UNTIL(said("photo 4 done"), 9); OK(said("photo 4 done") && !full_now && size_of("run/out/4.jpg") > 20000 && size_of("run/out/4.jpg") < 900000, "data lost all the time: a photo of the usual size (%ld)", size_of("run/out/4.jpg")); over_always = 0; sleep(2); w = writes; sleep(1); OK(writes > w + 8 && !full_now, "live view goes on"); goto stop; }
#endif
	if (!strcmp(s, "wall")) { OK(!lens_cmd || (af.state == AF_WATCH && c_focus == AF_REST), "blank wall: gave up searching after %.1f s, lens at %d", d, c_focus); int m = lens_moves; sleep(6); OK(lens_moves == m, "no hunting afterwards"); goto stop; }
	if (!strcmp(s, "window")) { long n = 0; int l = c_lines, g = c_gain; for (int i = 0; i < 100; i++) { usleep(50000); if (l != c_lines || g != c_gain) n++; l = c_lines; g = c_gain; } OK(n <= 1, "bright window: brightness changed %ld times in 5 s (steady)", n); goto stop; }
	if (lens_cmd) OK(SETTLED && fabsf(c_focus - focus_at) <= 24, "sharp after %.1f s: lens %d, true %d, %d moves", d, c_focus, (int)focus_at, lens_moves); neutral("room"); save("room");
	if (!strcmp(s, "life")) {
		int m = lens_moves; sleep(5); OK(lens_moves == m, "still scene: no lens moves in 5 s"); long w = writes; sleep(2); printf("  info  %.0f pictures a second here\n", (writes - w) / 2.0);
		viewer(0); d = UNTIL(!on, 4); OK(!on && !writer && d > 1 && d < 2.5, "app closed: camera stopped after %.1f s", d); usleep(300000); OK(black_run >= 4 && !writer && powered, "last pictures erased, power kept for a quick return");
		viewer(1); d = UNTIL(!black_run, 3); OK(d < 1 && count_lens() == 1, "app back: picture after %.2f s, lens chip not loaded again", d); sleep(1);
		big_move = 0; viewer(0); d = UNTIL(!powered, 15); OK(!powered && !cap_open && black_run >= 4 && !writer, "power off %.1f s after closing", d); OK(c_focus == 0 && big_move <= 60, "lens returned in steps of at most %d", big_move);
		viewer(1); UNTIL(SETTLED && count_lens() == 2, 25); OK(count_lens() == 2 && fabsf(c_focus - focus_at) <= 24, "opened again: lens chip loaded again, lens %d", c_focus); goto stop; }
	if (!strcmp(s, "change")) {
		focus_at = 560; d = UNTIL(af.state != AF_WATCH, 8); UNTIL(SETTLED, 25); OK(fabsf(c_focus - focus_at) <= 24, "subject moved: noticed after %.1f s, lens %d, true %d", d, c_focus, (int)focus_at);
		light = 25; a = tnow(); sleep(1); UNTIL(SETTLED, 25); OK(ae.steady >= 2, "daylight x25: steady after %.1f s", tnow() - a); neutral("daylight"); OK(fabsf(c_focus - focus_at) <= 24, "lens %d", c_focus);
		light = 0.12; a = tnow(); sleep(1); UNTIL(SETTLED, 25); OK(ae.steady >= 2, "evening x0.12: steady after %.1f s", tnow() - a); neutral("evening"); OK(c_lines % FLICKER == 0, "exposure %d is a multiple of 10 ms", c_lines); save("evening");
		{ int m = lens_moves; light = 0.004; sleep(5); OK(!ended && sm < 90 && lens_moves == m, "nearly dark: still running, brightness %.0f, lens left alone", sm); } light = 1; sleep(1); UNTIL(SETTLED, 25); neutral("light on again"); OK(fabsf(c_focus - focus_at) <= 24, "lens %d", c_focus); goto stop; }
	if (!strcmp(s, "photo")) {
		int k = streamons, m = lens_moves; for (int i = 0; i < 5; i++) { viewer(0); double z = UNTIL(!writer, 1); size_w = FW; viewer(1); long w = writes; double y = UNTIL(writer && writes >= w + 6 && !black_run, 5); OK(z < 0.2 && writer_w == FW && y < 2, "photo %d: size let go in %.2f s, full-size picture after %.2f s", i + 1, z, y); if (!i) { neutral("photo"); save("photo"); } viewer(0); UNTIL(!writer, 1); size_w = PW; viewer(1); w = writes; UNTIL(writer && writes > w + 2, 3); OK(writer_w == PW, "back to the live view"); }
		OK(streamons == k && lens_moves == m, "camera kept running, lens stayed put"); goto stop; }
	if (!strcmp(s, "bright")) { bright_test(); goto stop; }
	if (!strcmp(s, "tap")) {
#define TAPAT(n, x, y) do { pthread_mutex_lock(&L); snprintf(tap_text, sizeof tap_text, "%d %d %d\n", n, x, y); pthread_mutex_unlock(&L); } while (0)
		int m = lens_moves; near_box = spot_at(0.2f, 0.25f); near_box.x -= 64; near_box.y -= 64; near_box.w += 128; near_box.h += 128; near_at = 600; sleep(4); OK(lens_moves == m && !tapped, "something near at the side: left alone without a tap");
		TAPAT(101, 10000 * (PX + CH / 5) / PW, 2500); d = UNTIL(af.state != AF_WATCH, 2); a = tnow(); UNTIL(SETTLED, 20); OK(tapped && fabsf(c_focus - near_at) <= 24, "tapped on it: began after %.2f s, sharp after %.1f s, lens %d, true %d", d, tnow() - a, c_focus, (int)near_at); save("tap");
		m = lens_moves; sleep(3); OK(lens_moves == m, "stays there"); TAPAT(102, 50, 5000); usleep(200000); TAPAT(103, 5000, 20000); usleep(300000); OK(lens_moves == m, "beside the picture: nothing"); pthread_mutex_lock(&L); strcpy(tap_text, "garbage"); pthread_mutex_unlock(&L); usleep(200000); OK(lens_moves == m && !ended, "nonsense: nothing");
		viewer(0); UNTIL(!writer, 1); size_w = FW; viewer(1); long w = writes; UNTIL(writer && writes >= w + 3 && !black_run, 5); OK(fabsf(c_focus - near_at) <= 24, "photo keeps the spot, lens %d", c_focus); viewer(0); UNTIL(!writer, 1); size_w = PW; viewer(1); sleep(1);
		TAPAT(104, 10000 * (PX + CH * 4 / 5) / PW, 7500); UNTIL(af.state != AF_WATCH, 2); UNTIL(SETTLED, 20); OK(tapped && fabsf(c_focus - focus_at) <= 24, "tapped on the far side: lens %d, true %d", c_focus, (int)focus_at);
		focus_at = 500; UNTIL(af.state != AF_WATCH, 8); UNTIL(SETTLED, 20); OK(!tapped && fabsf(c_focus - focus_at) <= 24, "another scene: back to the middle, lens %d", c_focus); goto stop; }
	if (!strcmp(s, "busy")) {
		int k = streamons; long w; sleep(1); OK(streamons == k, "memory free: no fresh starts");
		for (int i = 0; i < 3; i++) { k = streamons; w = writes; over_now = 1; d = UNTIL(streamons > k, 3); OK(streamons == k + 1 && d < 0.2, "data lost: fresh start after %.2f s", d); d = UNTIL(writes > w + 3, 3); OK(d < 0.6 && !over_now, "pictures go on after %.2f s", d); sleep(1); OK(streamons == k + 1, "once is enough"); }
		neutral("afterwards"); w = writes; k = streamons; over_always = 1; sleep(4); OK(writes > w + 10 && !ended, "memory busy without end: still %ld pictures in 4 s, %d fresh starts", writes - w, streamons - k); over_always = 0; sleep(1);
		k = streamons; sleep(2); OK(streamons <= k + 1 && !over_now, "calm again: back to normal"); goto stop; }
	if (!strcmp(s, "faults")) {
		err_frames = 5; long w = writes; sleep(1); OK(writes > w + 5 && !ended, "5 broken pictures skipped"); no_frames = 1; int k = streamons; UNTIL(streamons > k, 8); no_frames = 0; w = writes; sleep(2); OK(streamons > k && writes > w + 10, "pictures stopped: restarted by itself");
		fail_streamon = 1; viewer(0); UNTIL(!on, 4); usleep(200000); viewer(1); w = writes; sleep(3); OK(writes > w + 10 && !ended, "one failed start: tried again and worked"); goto stop; }
stop:
	kill(getpid(), SIGTERM); d = UNTIL(ended, 4); OK(ended && !ret && !powered && !cap_open && black_run >= 4 && !writer, "told to stop: finished in %.1f s, power off, picture erased", d);
end:
	printf("%s: %s\n", s, bad ? "FAILED" : "PASS"); fflush(stdout); _exit(!!bad);
}
