// SPDX-License-Identifier: GPL-3.0-or-later
/* Lumia 830 camera service.
 * Waits until a program looks at the virtual camera, then runs the real one:
 * raw pictures in, finished pictures out, with brightness, colour and focus.
 * When nobody looks any more the camera goes off and the last picture is erased.
 *
 * lumia-camd CAPTURE SENSOR VIRTUAL POWER LENS-COMMAND...	the camera at the back
 * lumia-camd-front CAPTURE SENSOR VIRTUAL [TURN]	the one above the screen (-DFRONT), which has no
 *	lens to move. TURN: 1 = the sensor reads its rows backwards, 2 = from the bottom up, 3 = both.
 * Both sensors answer at the same address, so the two services take turns.
 *
 * A camera app may simply read the virtual camera. One that wants more finds in /run/cheip-camera,
 * see APP.md: rear.state (the service says what it can do and does), rear.control (the app writes
 * what the user wants, and asks for photos), the same for front, out (finished photos), focus (taps).
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <linux/v4l2-subdev.h>
#include <linux/videodev2.h>
#include "core.h"
#include "out.h"
#ifndef FRONT
#include "full.h"
#else
enum { FULL_RAW = 0, FULL_W = 0, FULL_H = 0, FULL_STRIDE = 0 };	/* only the rear camera has a full size */
#endif

#define CLIENT_USAGE (V4L2_EVENT_PRIVATE_START + 0x08E00000 + 1)	/* v4l2loopback: someone started or stopped looking */
#ifndef TAP_DIR
#define TAP_DIR "/run/cheip-camera"
#endif
#define TAP_FILE TAP_DIR "/focus"
#ifdef FRONT
#define CONTROL_FILE TAP_DIR "/front.control"
#define STATE_FILE TAP_DIR "/front.state"
#else
#define CONTROL_FILE TAP_DIR "/rear.control"
#define STATE_FILE TAP_DIR "/rear.state"
#endif
#define OUT_DIR TAP_DIR "/out"
#ifndef SLOW
#define SLOW "/sys/module/qcom_camss/parameters/slow"
#endif
#ifndef LAMP
#define LAMP "/sys/class/leds/white:flash/brightness"
#endif
#ifndef TURN_DIR
#define TURN_DIR "/run/lumia-cam"
#endif
#ifdef FRONT
#define PIXELS V4L2_PIX_FMT_SGRBG10P
enum { HOLD_MS = 1500, BASE_ISO = 100, TOP_ISO = 1600, MOST_LINES = 5900 };
#else
#define PIXELS V4L2_PIX_FMT_SRGGB10P
enum { HOLD_MS = 10000 };	/* the lens chip takes a while to start, so its power stays on a little longer */
enum { BASE_ISO = 64, TOP_ISO = 3200, MOST_LINES = 65000, LINE = 5008, FULL_LINE = 8000 };	/* one row takes LINE steps of the sensor's clock, at full size more */
#endif
enum { NBUF = 4, MOST_BUFS = 6, WORKERS = 3, LINGER_MS = 1500, STALL_MS = 3000, PHOTO_WAIT_MS = 2600 };

static volatile sig_atomic_t quit, asked;	/* asked: the other service wants the cameras' address */
static int cap = -1, sen = -1, out = -1, turn = -1, viewers, streaming, lens_ready;
static const char *power_path, *cap_path;
#ifndef FRONT
static const char *full_path;	/* "node:pad node:pad ...": the parts between sensor and memory, for full size */
#endif
static char **lens_cmd;
static pid_t lens_pid;
static void *map[MOST_BUFS];
static size_t map_len[MOST_BUFS];
static int over = -1, restarts;	/* the driver's count of lost data */
static long over_seen;
static uint8_t *picture;
static struct moves moves;	/* did the phone move? */
static view_state *old_view;	/* the picture before, to even out noise */
static sum_state *sum;		/* a photo, added up from several pictures */
static sum_state *shot_sum;	/* the same for a photo next to the live view */
static struct rows rows;
static struct view_rows view_rows[WORKERS] __attribute__((aligned(64)));
static struct ae ae;
static int attached, full;	/* full: a photo is being taken, else the live view */
static const char *virt_path;
static struct { long since; int seen, ready, refocused; float mean; } photo;

static void on_signal(int s) { if (s == SIGUSR1) asked = 1; else quit = 1; }

static long now_ms(void)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return (long)(t.tv_sec % 1000000) * 1000 + t.tv_nsec / 1000000;
}

static void say(const char *f, ...)
{
	va_list a;

	va_start(a, f);
	vfprintf(stderr, f, a);
	va_end(a);
	fputc('\n', stderr);
}

static int xioctl(int fd, unsigned long req, void *arg)
{
	int r;

	do r = ioctl(fd, req, arg); while (r < 0 && errno == EINTR);
	return r;
}

static int control(unsigned id, int v)
{
	struct v4l2_control c = { .id = id, .value = v };

	if (!xioctl(sen, VIDIOC_S_CTRL, &c)) return 0;
	say("control %x = %d: %s", id, v, strerror(errno));
	return -1;
}

/* only one of the two cameras may have power; 0 = ours now */
static int take_turn(void)
{
	char b[16];
	ssize_t n;
	int pid;

	if (turn < 0) {
		mkdir(TURN_DIR, 0700);
		turn = open(TURN_DIR "/turn", O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
		if (turn < 0) { say("%s: %s", TURN_DIR, strerror(errno)); return -1; }
	}
	if (!flock(turn, LOCK_EX | LOCK_NB)) {
		n = snprintf(b, sizeof b, "%-11d\n", (int)getpid());
		if (pwrite(turn, b, n, 0) != n) say("turn: %s", strerror(errno));
		asked = 0;
		return 0;
	}
	/* whoever holds it is alive, so this number is right */
	n = pread(turn, b, sizeof b - 1, 0);
	b[n > 0 ? n : 0] = 0;
	pid = atoi(b);
	if (pid > 1) kill(pid, SIGUSR1);
	return -1;
}

static void end_turn(void) { if (turn >= 0) flock(turn, LOCK_UN); asked = 0; }

static void power(int on)
{
	if (!power_path) return;	/* its driver sees to it */
	int fd = open(power_path, O_WRONLY | O_CLOEXEC);

	if (fd < 0 || write(fd, on ? "on" : "auto", on ? 2 : 4) < 0) say("camera power: %s", strerror(errno));
	if (fd >= 0) close(fd);
}

/* full speed while pictures run, or each one starts with the processor waking up */
static void hurry(int on)
{
	for (int i = 0; i < 8; i++) {
		char p[80], v[16];
		int n = 0, fd;

		snprintf(p, sizeof p, "/sys/devices/system/cpu/cpu%d/cpufreq/%s", i, on ? "scaling_max_freq" : "cpuinfo_min_freq");
		fd = open(p, O_RDONLY | O_CLOEXEC);
		if (fd < 0) return;
		n = (int)read(fd, v, sizeof v);
		close(fd);
		snprintf(p, sizeof p, "/sys/devices/system/cpu/cpu%d/cpufreq/scaling_min_freq", i);
		fd = open(p, O_WRONLY | O_CLOEXEC);
		if (fd < 0) return;
		if (n <= 0 || write(fd, v, n) < 0) n = 0;
		close(fd);
	}
}

/* ---- converting on several cores ---- */
enum { ROW_PIECES, ROW_OFFSETS, VIEW, ADD, DEVELOP, COPY };
static struct {
	pthread_mutex_t m;
	pthread_cond_t go, done;
	const uint8_t *raw;
	struct look look;
	unsigned round;
	float trust, share;	/* for the row noise */
	sum_state *sum;		/* what ADD adds to */
	uint8_t *copy;		/* where COPY puts a full-size picture */
	int left, what;
} job = { .m = PTHREAD_MUTEX_INITIALIZER, .go = PTHREAD_COND_INITIALIZER, .done = PTHREAD_COND_INITIALIZER };

static void part(int i)
{
#define FROM(n, unit) ((n) / (unit) * i / WORKERS * (unit))
#define TO(n, unit) ((n) / (unit) * (i + 1) / WORKERS * (unit))
	switch (job.what) {
	case ROW_PIECES: row_pieces(job.raw, &rows, FROM(ROWS, 2), TO(ROWS, 2)); break;
	case ROW_OFFSETS: row_offsets(&rows, &job.look, job.trust, gain_of(ae.gain), job.share, FROM(CH, 1), TO(CH, 1)); break;
#ifdef FRONT
	case VIEW: photo_develop(*sum, picture + PX * 4, PW * 4, &job.look, FROM(CH, 8), TO(CH, 8)); break;
#else
	case VIEW: convert_view(job.raw, picture, &job.look, *old_view, &view_rows[i], FROM(CH, 16), TO(CH, 16)); break;
#endif
	case ADD: photo_add(job.raw, &job.look, *job.sum, FROM(ROWS + 4, 1), TO(ROWS + 4, 1)); break;
	case COPY: { const size_t n = FULL_RAW / 4096; memcpy(job.copy + FROM(n, 1) * 4096, job.raw + FROM(n, 1) * 4096, (TO(n, 1) - FROM(n, 1)) * 4096); break; }
	case DEVELOP: photo_develop(*sum, picture, FW * 4, &job.look, FROM(CH, 8), TO(CH, 8)); break;
	}
}

static void *worker(void *arg)
{
	int i = (int)(intptr_t)arg;
	unsigned seen = 0;

	for (;;) {
		pthread_mutex_lock(&job.m);
		while (job.round == seen) pthread_cond_wait(&job.go, &job.m);
		seen = job.round;
		pthread_mutex_unlock(&job.m);
		part(i);
		pthread_mutex_lock(&job.m);
		if (!--job.left) pthread_cond_signal(&job.done);
		pthread_mutex_unlock(&job.m);
	}
	return NULL;
}

static void together(int what, const uint8_t *raw)
{
	pthread_mutex_lock(&job.m);
	job.what = what;
	job.raw = raw;
	job.left = WORKERS - 1;
	job.round++;
	pthread_cond_broadcast(&job.go);
	pthread_mutex_unlock(&job.m);
	part(0);
	pthread_mutex_lock(&job.m);
	while (job.left) pthread_cond_wait(&job.done, &job.m);
	pthread_mutex_unlock(&job.m);
}

/* ---- the virtual camera ----
 * Its driver lets the viewer choose the size first. While nobody looks it is only watched;
 * it is taken for writing when a viewer starts and let go as soon as that one leaves, so
 * that the next may choose again. */
static int put_picture(void)
{
	const size_t size = full ? RGBA_FULL : RGBA_VIEW;
	ssize_t n;

	do n = write(out, picture, size); while (n < 0 && errno == EINTR);
	if (n == (ssize_t)size) return 0;
	say("virtual camera: %s", n < 0 ? strerror(errno) : "short write");
	return -1;
}

static int watch(void)
{
	struct v4l2_event_subscription sub = { .type = CLIENT_USAGE, .flags = V4L2_EVENT_SUB_FL_SEND_INITIAL };

	out = open(virt_path, O_RDWR | O_CLOEXEC);
	return out < 0 ? -1 : xioctl(out, VIDIOC_SUBSCRIBE_EVENT, &sub);
}

static int read_tap(float *, float *);
static void control_start(void), control_end(void);

static int attach(void)
{
	struct v4l2_format f = { .type = V4L2_BUF_TYPE_VIDEO_OUTPUT };
	float x, y;

	if (xioctl(out, VIDIOC_G_FMT, &f) || xioctl(out, VIDIOC_S_FMT, &f)) return -1;
	if (f.fmt.pix.pixelformat != V4L2_PIX_FMT_RGBA32) { errno = EINVAL; return -1; }
	if (f.fmt.pix.width == FW && f.fmt.pix.height == FH) full = 1;
	else if (f.fmt.pix.width == PW && f.fmt.pix.height == PH) full = 0;
	else { errno = EINVAL; return -1; }
	attached = 1;
	moves.seen = 0;		/* nothing to even out with yet */
	job.look.merged = 0;
	memset(&photo, 0, sizeof photo);
	photo.since = now_ms();
	read_tap(&x, &y);	/* one from before does not count */
	control_start();
	return 0;
}

static int detach(void)
{
	/* leave no picture behind */
	if (attached) {
		control_end();
		memset(picture, 0, RGBA_MOST);
		memset(old_view, 0, sizeof *old_view);
		memset(sum, 0, sizeof *sum);
		memset(view_rows, 0, sizeof view_rows);
		for (int i = 0; i < 4 && !put_picture(); i++) ;
	}
	attached = 0;
	photo.ready = 0;
	job.look.merged = 0;
	close(out);
	return watch();
}

static void read_events(void)
{
	struct v4l2_event e;

	do {
		memset(&e, 0, sizeof e);
		if (xioctl(out, VIDIOC_DQEVENT, &e)) return;
		if (e.type == CLIENT_USAGE) memcpy(&viewers, &e.u, sizeof viewers);
	} while (e.pending);
}

/* ---- the real camera ---- */
static int queue(int i)
{
	struct v4l2_plane p = { 0 };
	struct v4l2_buffer b = { .type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE, .memory = V4L2_MEMORY_MMAP, .index = i, .length = 1, .m.planes = &p };

	return xioctl(cap, VIDIOC_QBUF, &b);
}

static int dequeue(void)
{
	struct v4l2_plane p = { 0 };
	struct v4l2_buffer b = { .type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE, .memory = V4L2_MEMORY_MMAP, .length = 1, .m.planes = &p };

	if (xioctl(cap, VIDIOC_DQBUF, &b)) return -1;
	if (b.flags & V4L2_BUF_FLAG_ERROR) { queue(b.index); errno = EAGAIN; return -1; }
	return b.index;
}

/* When the memory is too busy and the camera's write buffer runs over, the picture gets a little too
 * long: 16 bytes, measured. With picture memory of exactly one picture (what the driver gives when
 * asked the usual way) they landed in memory of other programs, right behind it. So every buffer gets
 * spare room, and a pattern in it shows how much of it was needed. */
enum { SPARE = 65536, MARK = 0xa5 };

static int big;		/* the sensor gives every pixel by itself; only for a photo */
#define RAW_NOW (big ? (size_t)FULL_RAW : (size_t)RAW_SIZE)
static int big_bufs = 3;
#define BUFS (big ? big_bufs : (int)NBUF)

static void check_spare(void)
{
	int n = 0;

	for (int i = 0; i < MOST_BUFS; i++) {
		const uint8_t *s;
		int k = SPARE;

		if (!map[i]) continue;
		s = (const uint8_t *)map[i] + RAW_NOW;
		while (k > n && s[k - 1] == MARK) k--;
		if (k > n) n = k;
	}
	if (n) say("spare room used: %d of %d bytes%s", n, SPARE, n > SPARE / 2 ? ", MORE THAN EXPECTED" : "");
}

static void close_camera(void)
{
	check_spare();
	for (int i = 0; i < MOST_BUFS; i++) {
		if (map[i]) munmap(map[i], map_len[i]);
		map[i] = NULL;
	}
	if (cap >= 0) close(cap);
	cap = -1;
}

/* an open camera device keeps its hardware powered, so it is open only while someone looks */
static int open_camera(void)
{
	struct v4l2_format f = { .type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE };
	const int w = big ? FULL_W : W, h = big ? FULL_H : H, line = big ? FULL_STRIDE : STRIDE, n = BUFS;
	struct v4l2_create_buffers r = { .count = n, .memory = V4L2_MEMORY_MMAP, .flags = V4L2_MEMORY_FLAG_NON_COHERENT };

	cap = open(cap_path, O_RDWR | O_NONBLOCK | O_CLOEXEC);
	if (cap < 0) return -1;
	f.fmt.pix_mp.width = w;
	f.fmt.pix_mp.height = h;
	f.fmt.pix_mp.pixelformat = PIXELS;
	f.fmt.pix_mp.field = V4L2_FIELD_NONE;
	f.fmt.pix_mp.num_planes = 1;
	if (xioctl(cap, VIDIOC_S_FMT, &f)) return -1;
	if ((int)f.fmt.pix_mp.width != w || (int)f.fmt.pix_mp.height != h || f.fmt.pix_mp.pixelformat != PIXELS ||
	    (int)f.fmt.pix_mp.plane_fmt[0].bytesperline != line) { errno = EINVAL; return -1; }
	r.format = f;
	r.format.fmt.pix_mp.plane_fmt[0].sizeimage = (unsigned)(RAW_NOW + SPARE);
	if (xioctl(cap, VIDIOC_CREATE_BUFS, &r)) return -1;
	if ((int)r.count != n) { errno = ENOMEM; return -1; }
	for (int i = 0; i < n; i++) {
		struct v4l2_plane p = { 0 };
		struct v4l2_buffer b = { .type = f.type, .memory = V4L2_MEMORY_MMAP, .index = i, .length = 1, .m.planes = &p };

		if (xioctl(cap, VIDIOC_QUERYBUF, &b)) return -1;
		if (p.length < RAW_NOW + SPARE) { errno = EINVAL; return -1; }
		map[i] = mmap(NULL, p.length, PROT_READ | PROT_WRITE, MAP_SHARED, cap, p.m.mem_offset);
		if (map[i] == MAP_FAILED) { map[i] = NULL; return -1; }
		map_len[i] = p.length;
		memset((uint8_t *)map[i] + RAW_NOW, MARK, SPARE);
	}
	return 0;
}

/* The front camera's live view is a mirror, as everyone expects; a photo shows what others see.
 * The sensor does both by reading out its rows from the other end. */
#ifdef FRONT
static int turned;
static int stream(int on);

static void turn_picture(void)
{
	static int now = -1;
	int t = full ? turned : turned ^ 2;

	if (t == now) return;
	if (streaming) stream(0);	/* it takes effect with the next start, a few hundredths of a second later */
	control(V4L2_CID_HFLIP, t & 1);
	control(V4L2_CID_VFLIP, t >> 1);
	job.look.ox = !(t & 1);		/* green comes first; from the other end, red */
	job.look.oy = t >> 1;
	now = t;
}
#endif

static struct awb awb;
static struct af af;
static struct spot spot = middle;	/* where to focus */
static int tapped, tap = -1;		/* tapped: 1 = the user chose the spot; tap: the file the interface writes taps to */
static long long tap_seen;
/* a tap also says what must be bright enough: until the scene, or the light on it, is another one */
static struct { struct spot at; float light; int on, off; } bright;
static void look_at_middle(void) { spot = middle; tapped = 0; }
static void bright_all(void) { bright.on = 0; ae.spot = 0; }

static void bright_at(struct spot s)
{
	bright.at = s;
	bright.on = ae.spot = 1;
	bright.light = bright.off = 0;
	ae.steady = 0;		/* look again at once */
}

static void bright_check(const struct stats *s)
{
	float now = s->all / (ae.lines * gain_of(ae.gain));

	if (!bright.on || ae.wait || !ae.steady) return;
	if (!bright.light) bright.light = now;
	bright.off = now > 1.8f * bright.light || now < bright.light / 1.8f ? bright.off + 1 : 0;
	if (bright.off >= 10) bright_all();
}

static int stream_with(int on, int lines, int gain)
{
	int type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;

	if (on == streaming || cap < 0) return on == streaming ? 0 : -1;
	if (on) {
		for (int i = 0; i < BUFS; i++)
			if (queue(i)) goto bad;
		if (control(V4L2_CID_EXPOSURE, lines) || control(V4L2_CID_ANALOGUE_GAIN, gain)) goto bad;
		ae.wait = 2;
		over_seen = -1;
	}
	if (xioctl(cap, on ? VIDIOC_STREAMON : VIDIOC_STREAMOFF, &type)) goto bad;
	streaming = on;
	return 0;
bad:
	say("camera %s: %s", on ? "start" : "stop", strerror(errno));
	xioctl(cap, VIDIOC_STREAMOFF, &type);
	streaming = 0;
	return -1;
}

static int stream(int on) { return stream_with(on, ae.lines, ae.gain); }

/* When the memory is too busy (the screen comes first) the camera's write buffer runs over. From
 * then on every picture is moved sideways, until the stream starts again. */
static long lost_data(void)
{
	char b[16];
	ssize_t n = over < 0 ? 0 : pread(over, b, sizeof b - 1, 0);

	if (n <= 0) return 0;
	b[n] = 0;
	return atol(b);
}

/* ---- the lens chip: started by its own program, while pictures already show ---- */
static void lens_start(void)
{
	if (!lens_cmd) return;
	lens_ready = 0;
	af.state = AF_OFF;
	lens_pid = fork();
	if (!lens_pid) {
		execvp(lens_cmd[0], lens_cmd);
		_exit(127);
	}
	if (lens_pid < 0) lens_pid = 0;
}

static void lens_check(int block)
{
	int st;
	pid_t r;

	if (!lens_pid) return;
	do r = waitpid(lens_pid, &st, block ? 0 : WNOHANG); while (r < 0 && errno == EINTR);
	if (r != lens_pid) return;
	lens_pid = 0;
	lens_ready = WIFEXITED(st) && !WEXITSTATUS(st);
	say(lens_ready ? "lens ready" : "lens did not start: pictures without focus");
	if (lens_ready) control(V4L2_CID_FOCUS_ABSOLUTE, af_start(&af));
}

/* pictures off, but the lens chip keeps its program for a quick return */
static void lamp(int on);
static void camera_sleep(void) { lamp(0); stream(0); look_at_middle(); bright_all(); }

static void camera_off(void)
{
	stream(0);
	lens_check(1);	/* never cut the power while the chip is being loaded */
	if (lens_ready) {	/* back to rest in small steps, so that it does not click */
		for (int p = af.pos; p > 0; p -= 60) { control(V4L2_CID_FOCUS_ABSOLUTE, p); usleep(8000); }
		control(V4L2_CID_FOCUS_ABSOLUTE, 0);
	}
	lens_ready = 0;
	af.state = AF_OFF;
	close_camera();
	power(0);
	end_turn();
	hurry(0);
	if (restarts) say("memory too busy: %d fresh starts", restarts);
	restarts = 0;
	say("camera off");
}

/* ---- pictures ---- */
static struct wish {	/* what the user wants, as the interface wrote it */
	int ev, iso, time, white, lens, peak, assist;	/* thirds of a stop; -; us; K; 0..1000 from far to near, -1 = by itself; -; - */
	struct shot { long long n; int size, turn, mirror, raw, flash, cut[4]; char when[20]; } shot;	/* cut: x, y, w, h in 1/10000 */
} wish = { .lens = -1 };

static void look_update(void)
{
	static float lr, lb, ld, lk;
	struct look *l = &job.look;	/* the other cores are idle here */
	float all = gain_of(ae.gain) * ae.digital;

	if (fabsf(awb.r - lr) > 0.01f || fabsf(awb.b - lb) > 0.01f || fabsf(ae.digital - ld) > 0.02f || fabsf(awb.dark - lk) > 0.2f) {
		luts_fill(&l->t, awb.r, awb.b, ae.digital, awb.dark);
		lr = awb.r; lb = awb.b; ld = ae.digital; lk = awb.dark;
	}
	look_colour(l, clampf(1.12f - 0.006f * all, 0.85f, 1), clampf((awb.r - 1.25f) / 0.5f, 0, 1));	/* less colour noise in the dark */
	if (awb.kelvin) look_colour(l, clampf(1.12f - 0.006f * all, 0.85f, 1), clampf((awb.kelvin - 2800) / 2400.0f, 0, 1));
	l->gain = gain_of(ae.gain);
#ifdef FRONT
	l->noise = (uint8_t)clampf(3 + 0.4f * all, 3, 24);
	l->sharp = (uint8_t)clampf(48 - 0.8f * all, 16, 44);
#else
	l->noise = (uint8_t)clampf(3 + 0.25f * all, 3, 12);
	l->sharp = (uint8_t)clampf(56 - 0.8f * all, 28, 52);
	l->peak = wish.peak ? (uint8_t)clampf(4 + 0.8f * l->noise, 6, 16) : 0;
#endif
}

/* with much light there is no row noise to speak of; and what was found is itself a little noisy */
static float row_trust(void) { return clampf((gain_of(ae.gain) - 1.2f) * 2, 0, 0.95f); }

/* A photo waits for brightness and focus, then adds up several pictures against the noise. The
 * program that asked throws the first ones away, so it gets nothing before the photo is done. */
static void photo_picture(const uint8_t *raw, const struct stats *s)
{
	struct look *l = &job.look;
	int still = photo.mean > 0 && fabsf(s->mean - photo.mean) < 0.08f * photo.mean + 1, late = now_ms() - photo.since > PHOTO_WAIT_MS;
	int focused = (!lens_ready && !lens_pid) || (lens_ready && (af.state == AF_WATCH || af.state == AF_OFF));

	photo.mean = s->mean;
	if (!l->merged && !(++photo.seen >= 4 && ((still && ae.steady >= 2 && focused) || late))) return;
	if (!l->merged) look_update();
	job.sum = sum;
	together(ADD, raw);
#ifdef FRONT
	if (++l->merged < (l->gain * ae.digital > 12 ? 16 : l->gain > 4 ? 10 : 6)) return;	/* small pixels: more noise */
#else
	if (++l->merged < (l->gain * ae.digital > 12 ? 8 : 5)) return;
#endif
	together(DEVELOP, NULL);
	photo.ready = 1;
	say("photo: %ld ms, %d pictures, %d lines, gain %.1f x %.1f, lens %d", now_ms() - photo.since, l->merged, ae.lines, l->gain, ae.digital, af.pos);
}

/* Tap to focus and to set the brightness. The interface writes "number x y" to TAP_FILE: a number that is new for every tap,
 * and the place in the video picture, 0 to 10000 from its left and top. */
static int read_tap(float *x, float *y)
{
	char b[64];
	long long n;
	int px, py;
	ssize_t r = tap < 0 ? 0 : pread(tap, b, sizeof b - 1, 0);

	if (r <= 0) return 0;
	b[r] = 0;
	if (sscanf(b, "%lld %d %d", &n, &px, &py) != 3 || n == tap_seen) return 0;
	tap_seen = n;
	if (px < 0 || px > 10000 || py < 0 || py > 10000) return 0;
	*x = (px * (PW / 10000.0f) - PX) / VW;
	*y = py / 10000.0f;
	return *x >= 0 && *x <= 1;	/* not the black sides */
}

static void tap_open(void)
{
	float x, y;

	mkdir(TAP_DIR, 0755);
	tap = open(TAP_FILE, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0622);
	if (tap < 0) { say("%s: %s", TAP_FILE, strerror(errno)); return; }	/* then only the middle */
	fchmod(tap, 0622);		/* whatever a program writes there can only move the lens and change the brightness */
	read_tap(&x, &y);		/* an old one */
}

/* ---- the interface's wishes, and what it is told ---- */
static int ctl = -1;
static gid_t readers;		/* the group that may use cameras */
static long long shot_seen;	/* the last photo asked for */
static struct { int on, lit, lamp, seen, refocused, frames; long since; struct expo with; int is_big, fell_back; } shot;	/* on: 1 = wait for light and focus, 2 = adding up */
static int assisting;		/* the lamp is on for the lens */
static int lamp_on;
static char last_wish[512];
/* What is left to do for a photo once its pictures are taken. The next photo need not wait for it:
 * a few stand in line, and a thread of its own finishes them one after the other. */
static struct task {
	struct shot s;
	struct facts facts;
	struct look look;
	sum_state *sum;
	int is_big, halve, raws;
	uint8_t *raw[MOST_BUFS];	/* the pictures of a big one, still to be added up */
	float red, blue, more, gain;
#ifndef FRONT
	struct full_look big_look;
#endif
} next, line[2], work;		/* being taken, waiting, being finished */
static int in_line;
static struct { pthread_mutex_t m; pthread_cond_t c; volatile int busy, done; } fin = { .m = PTHREAD_MUTEX_INITIALIZER, .c = PTHREAD_COND_INITIALIZER };	/* done: 1 = the files are there, -1 = failed */
static struct { long long n; const char *is; } told[5];	/* newest first */
static unsigned told_times;

static void tell(long long n, const char *is)
{
	int i = 0;

	while (i < 5 && told[i].n != n) i++;
	if (i == 5) { memmove(told + 1, told, sizeof told - sizeof *told); told[i = 0].n = n; }
	told[i].is = is;
	told_times++;
}

static float us_per_line(void) { return 10000.0f / FLICKER; }

static void lamp(int on)
{
#ifndef FRONT
	char was = '0';
	int fd;

	if (on == lamp_on) return;
	fd = open(LAMP, O_RDWR | O_CLOEXEC);
	if (fd < 0) return;
	/* one the user has switched on stays as it is */
	if (on && pread(fd, &was, 1, 0) == 1 && was != '0') { close(fd); return; }
	if (write(fd, on ? "1" : "0", 1) != 1) say("light: %s", strerror(errno));
	else lamp_on = on;
	close(fd);
#else
	(void)on;
#endif
}

static int number(const char *line, const char *name, int *v, int lo, int hi)
{
	size_t k = strlen(name);
	char *e;
	long n;

	if (strncmp(line, name, k) || line[k] != ' ') return 0;
	n = strtol(line + k + 1, &e, 10);
	if (e == line + k + 1 || n < lo || n > hi) return 0;
	*v = (int)n;
	return 1;
}

/* Lines "name value"; what is not known or makes no sense is left out. Always all of them: what is missing is automatic. */
static void read_control(void)
{
	char b[512], *next;
	struct wish w = { .lens = -1, .shot = wish.shot };
	ssize_t n = ctl < 0 ? 0 : pread(ctl, b, sizeof b - 1, 0);

	if (n <= 0) return;
	b[n] = 0;
	if (!strcmp(b, last_wish)) goto ask;
	if (!strstr(b, "\nend\n")) return;	/* half written: next time */
	strcpy(last_wish, b);
	for (char *l = b; l && *l; l = next) {
		struct shot q = { 0 };

		next = strchr(l, '\n');
		if (next) *next++ = 0;
		if (number(l, "ev", &w.ev, -9, 9) || number(l, "iso", &w.iso, 0, TOP_ISO) || number(l, "time", &w.time, 0, 4000000) || number(l, "white", &w.white, 0, 12000) ||
		    number(l, "lens", &w.lens, -1, 1000) || number(l, "peak", &w.peak, 0, 1) || number(l, "assist", &w.assist, 0, 1)) continue;
		if (sscanf(l, "photo %lld %d %d %d %d %d %d %d %d %d %19[0-9: ]", &q.n, &q.size, &q.turn, &q.mirror, &q.raw, &q.flash, q.cut, q.cut + 1, q.cut + 2, q.cut + 3, q.when) < 10) continue;
		if (q.size < 0 || q.size > 2 || q.turn < 0 || q.turn > 270 || q.turn % 90 || q.flash < 0 || q.flash > 2 ||
		    q.cut[0] < 0 || q.cut[1] < 0 || q.cut[2] < 100 || q.cut[3] < 100 || q.cut[0] + q.cut[2] > 10000 || q.cut[1] + q.cut[3] > 10000) continue;
		w.shot = q;
	}
	if (w.iso && w.iso < BASE_ISO) w.iso = BASE_ISO;
	if (w.white && w.white < 2000) w.white = 2000;
	wish = w;
	awb.kelvin = w.white;
#ifdef FRONT
	if (w.time > MOST_LINES * us_per_line()) wish.time = w.time = (int)(MOST_LINES * us_per_line());
#endif
	if (ae_wish(&ae, exp2f(w.ev / 3.0f), w.time ? fmaxf(w.time / us_per_line(), 4) : 0, w.iso ? w.iso / (float)BASE_ISO : 0) && streaming) {
		control(V4L2_CID_EXPOSURE, ae.lines);
		control(V4L2_CID_ANALOGUE_GAIN, ae.gain);
	}
ask:
	if (wish.shot.n == shot_seen || shot.on || in_line == 2) return;	/* one after the other */
	if (!shot_sum && !(shot_sum = calloc(1, sizeof *shot_sum))) return;	/* as soon as there is memory */
	shot_seen = wish.shot.n;
	memset(&shot, 0, sizeof shot);
	shot.on = 1;
	shot.since = now_ms();
	tell(shot_seen, "waits");
}

static void control_open(void)
{
	struct stat st;

	readers = !stat(virt_path, &st) ? st.st_gid : 0;
	ctl = open(CONTROL_FILE, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0620);
	if (ctl < 0) { say("%s: %s", CONTROL_FILE, strerror(errno)); return; }
	mkdir(OUT_DIR, 0770);
	if (fchown(ctl, 0, readers) || fchmod(ctl, 0620) || chown(OUT_DIR, 0, readers) || chmod(OUT_DIR, 0770)) say("%s: %s", TAP_DIR, strerror(errno));
}

static void control_start(void)	/* someone looks: the last program's wishes are not this one's */
{
	if (ctl >= 0 && ftruncate(ctl, 0)) say("%s: %s", CONTROL_FILE, strerror(errno));
	last_wish[0] = 0;
	wish = (struct wish) { .lens = -1 };
	awb.kelvin = 0;
	ae_wish(&ae, 1, 0, 0);
	memset(&shot, 0, sizeof shot);
	shot_seen = 0;
	memset(told, 0, sizeof told);
}

static void control_end(void)
{
	shot.on = assisting = 0;
	lamp(0);
	free(shot_sum);
	shot_sum = NULL;
	unlink(STATE_FILE);
}

static int dark(void) { return ae.exposure > 0.35f * LONGEST * FLICKER * gain_of(GAIN_MAX) && !ae.time && !ae.iso; }

/* the lamp helps the lens where it is too dark for it */
static void assist(const struct stats *s)
{
	if (!wish.assist || wish.lens >= 0 || !lens_ready || (s->mean > 1.5f * AF_DARK && !dark())) return;
	lamp(1);
	assisting = lamp_on;
	if (assisting) ae.steady = 0;
}

static void say_state(const struct stats *s)
{
	static char last[600];
	static long at;
	char b[600], tmp[] = STATE_FILE ".new";
	const struct expo p = ae_photo(&ae);
	const long t = now_ms();
	static unsigned times;
	int fd, n;

	if (t - at < 150 && times == told_times && !access(STATE_FILE, F_OK)) return;
	at = t; times = told_times;
	n = snprintf(b, sizeof b, "cheip-camera 1\ncan lens %d full %d raw 1 iso %d %d time %d %d white 2000 10000\nnow iso %d time %d white %d lens %d dark %d found %d\n",
#ifdef FRONT
		0, 0, BASE_ISO, TOP_ISO, (int)(4 * us_per_line()), (int)(MOST_LINES * us_per_line()),
#else
		lens_ready, full_path != NULL, BASE_ISO, TOP_ISO, (int)(4 * us_per_line()), 4000000,
#endif
		(int)(BASE_ISO * p.gain * p.digital + 0.5f), (int)(p.lines * us_per_line() + 0.5f), awb.kelvin ? awb.kelvin : white_kelvin(awb.r / 1.03f) / 50 * 50,
		lens_ready ? af.pos * 1000 / WHITE : -1, dark() || s->mean < AF_DARK, af.found);
	for (int i = 0; i < 5 && (!i || told[i].n); i++) n += snprintf(b + n, sizeof b - n, "photo %lld %s\n", told[i].n, told[i].n ? told[i].is : "none");
	n += snprintf(b + n, sizeof b - n, "end\n");
	if (!strcmp(b, last) && !access(STATE_FILE, F_OK)) return;
	fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0644);
	if (fd < 0) return;
	if (write(fd, b, n) == n && !fchown(fd, 0, readers) && !fchmod(fd, 0640) && !rename(tmp, STATE_FILE)) strcpy(last, b);
	close(fd);
}

/* the lens, one step per picture; returns the new position or -1 */
static int focus(const uint8_t *raw, const struct stats *s)
{
	static int by_hand;
	int light = ae.steady >= 2, late = now_ms() - photo.since > PHOTO_WAIT_MS, was, pos;

	if (!lens_ready || (full && job.look.merged)) { by_hand = 0; return -1; }
	if (wish.lens >= 0) {	/* the user holds the slider */
		pos = wish.lens * WHITE / 1000;
		if (tapped == 2) tapped = 1;
		if (af.wait > 0) af.wait--;
		if (by_hand && pos == af.pos) return -1;
		by_hand = 1;
		af.state = AF_OFF;
		return af_go(&af, pos);
	}
	if (by_hand) { by_hand = 0; return af_near(&af); }
	if (attached && full) {
		/* found nothing in the dark, but now the flash is on: once more */
		if (af.state == AF_WATCH && !af.found && !photo.refocused && light && s->mean > AF_DARK && photo.seen >= 4) { photo.refocused = 1; return af_start(&af); }
		if (af.state == AF_WATCH) return -1;
		if (late && (af.state == AF_SWEEP || af.state == AF_FINE || af.state == AF_CLIMB)) { af.state = AF_SETTLE; photo.since += 200; return af_go(&af, af.best_pos); }
	}
	if (!full && tapped == 2) {	/* a new one */
		spot = bright.at;
		tapped = 1;
		return af.state == AF_WATCH && af.found && !assisting ? af_near(&af) : af_start(&af);
	}
	was = af.state;
	pos = af_step(&af, detail(raw, &spot), s->mean, light);
	if (tapped && was == AF_WATCH && (af.state == AF_SWEEP || af.state == AF_CLIMB)) { look_at_middle(); bright_all(); }	/* another scene */
	if (tapped && was == AF_SWEEP && af.state == AF_SETTLE && !af.found) { look_at_middle(); return af_start(&af); }	/* nothing there */
	return pos;
}

/* ---- photos next to the live view ----
 * The interface asks for one and the live view hardly stops: the pictures are added up, and
 * developed and packed by a thread of their own while the next ones already show. */
struct packing { const char *tmp, *to; const uint8_t *rgba; int w, small; struct cut c; int ok; };

/* While the sensor sends every pixel the memory is busy enough: with this thread at work as well
 * pictures got lost and had to be taken again. */
static volatile int hold;
static void rest(void) { while (hold) usleep(3000); }

static int give(const char *tmp, const char *to) { return !chown(tmp, 0, readers) && !chmod(tmp, 0660) && !rename(tmp, to); }

static void *pack(void *arg)
{
	struct packing *p = arg;

	p->ok = !(p->small ? jpeg_write(p->tmp, p->rgba, (size_t)p->w * 4, &p->c, 1440, 1440, 88, NULL) : jpeg_write(p->tmp, p->rgba, (size_t)p->w * 4, &p->c, work.halve ? 1920 : 0, 1920, 93, &work.facts)) && give(p->tmp, p->to);
	return NULL;
}

#ifndef FRONT
static struct { int step; const uint8_t *raw; uint8_t *rgba; } share;
enum { HANDS = 3 };

static void *full_part(void *arg)
{
	const int i = (int)(intptr_t)arg;

	rest();
	if (share.step < FULL_STEPS) full_step(share.step, share.raw, i, HANDS);
	else for (int k = i; k < 8 * HANDS; k += HANDS) { rest(); full_develop(share.rgba, FULL_PW * 4, k, 8 * HANDS); }
	return NULL;
}

static void in_parts(const pthread_attr_t *a, int step)
{
	pthread_t t[HANDS];
	int on[HANDS] = { 0 };

	share.step = step;
	for (int i = 1; i < HANDS; i++) on[i] = !pthread_create(&t[i], a, full_part, (void *)(intptr_t)i);
	full_part(0);
	for (int i = 1; i < HANDS; i++) if (on[i]) pthread_join(t[i], NULL); else full_part((void *)(intptr_t)i);
}

static int add_big(const pthread_attr_t *a)
{
	const long t = now_ms();
	const int bad = full_open(work.gain, clampf((work.gain - 1.2f) * 2, 0, 0.95f));

	for (int k = 0; k < work.raws; k++) {
		int x, y, fit;

		if (!bad) {
			share.raw = work.raw[k];
			for (int i = 0; i < FULL_STEPS; i++) in_parts(a, i);
			full_added();
			fit = full_shift(&x, &y);
			if (k) say("  picture %d: moved %d %d, %d%% fits", k + 1, x, y, fit);
		}
		free(work.raw[k]);
	}
	if (!bad) say("  added up in %ld ms", now_ms() - t);
	work.raws = 0;
	return bad;
}
#endif

static void finish_one(const pthread_attr_t *a)
{
	char jpg[80], small[80], dng[80], tmp[80], tmp2[80];
	uint8_t *rgba = NULL;
	int w = FW, h = FH, bad = 0, two;
	pthread_t t;

	(void)a;
#ifndef FRONT
	if (work.is_big) { w = FULL_PW; h = FULL_PH; bad = add_big(a); }
#endif
	snprintf(jpg, sizeof jpg, OUT_DIR "/%lld.jpg", work.s.n); snprintf(small, sizeof small, OUT_DIR "/%lld.small.jpg", work.s.n);
	snprintf(dng, sizeof dng, OUT_DIR "/%lld.dng", work.s.n);
	snprintf(tmp, sizeof tmp, OUT_DIR "/%lld.part", work.s.n); snprintf(tmp2, sizeof tmp2, OUT_DIR "/%lld.part2", work.s.n);
	if (!bad && work.s.raw) {		/* first: once the photo is there everything is */
		const int16_t *raw;
		int rw = CW * 2, rh = ROWS, stride = CW * 2 + 2 * PAD;
#ifndef FRONT
		if (work.is_big) raw = full_raw(&rw, &rh, &stride); else
#endif
		raw = &(*work.sum)[2][PAD];
		if (dng_write(tmp, raw, rw, rh, stride, work.s.turn, work.s.mirror, work.red, work.blue, colour_day, work.more, &work.facts) || !give(tmp, dng)) { say("photo %lld: no raw file: %s", work.s.n, strerror(errno)); unlink(tmp); }
	}
	if (!bad) rgba = aligned_alloc(64, (size_t)w * h * 4);
	if (rgba) {
		struct packing p = { .tmp = tmp, .to = jpg, .rgba = rgba, .w = w }, q;
#define PART_OF(i, whole) ((int)((long long)work.s.cut[i] * (whole) / 10000) & ~1)

#ifndef FRONT
		if (work.is_big) { full_look(&work.big_look); share.rgba = rgba; in_parts(a, FULL_STEPS); }
		else
#endif
		for (int y = 0; y < CH; y += 80) { rest(); photo_develop(*work.sum, rgba, (size_t)w * 4, &work.look, y, y + 80 < CH ? y + 80 : CH); }
		p.c = (struct cut) { .x = PART_OF(0, w), .y = PART_OF(1, h), .w = PART_OF(2, w), .h = PART_OF(3, h), .turn = work.s.turn, .mirror = work.s.mirror };
		q = p; q.tmp = tmp2; q.to = small; q.small = 1;
		two = !pthread_create(&t, a, pack, &q);	/* both at once */
		pack(&p);
		if (two) pthread_join(t, NULL); else pack(&q);
		bad = !p.ok || !q.ok;
		free(rgba);
	} else bad = 1;
#ifndef FRONT
	if (work.is_big) full_close();
#endif
	pthread_mutex_lock(&fin.m);
	fin.done = bad ? -1 : 1;
	pthread_mutex_unlock(&fin.m);
}

static void *finisher(void *arg)
{
	pthread_attr_t a;

	(void)arg;
	pthread_attr_init(&a);
	pthread_attr_setstacksize(&a, 512 << 10);	/* JPEG packing likes some room */
	out_rest = rest;
	setpriority(PRIO_PROCESS, (id_t)syscall(SYS_gettid), 0);	/* the live view comes first; its helpers inherit this */
	for (;;) {
		pthread_mutex_lock(&fin.m);
		while (!fin.busy || fin.done) pthread_cond_wait(&fin.c, &fin.m);
		pthread_mutex_unlock(&fin.m);
		finish_one(&a);
	}
	return NULL;
}

static int finisher_start(void)
{
	pthread_attr_t a;
	pthread_t t;

	pthread_attr_init(&a);
	pthread_attr_setstacksize(&a, 512 << 10);	/* JPEG packing likes some room */
	return pthread_create(&t, &a, finisher, NULL);
}

/* the interface takes the files away; what it left behind goes with the next photo */
static void forget_photo(long long n)
{
	static const char *const what[] = { "jpg", "small.jpg", "dng", "part", "part2" };
	char p[80];

	for (int i = 0; n && i < 5; i++) { snprintf(p, sizeof p, OUT_DIR "/%lld.%s", n, what[i]); unlink(p); }
}

static struct { long long n; long at; } left[4];	/* their files may still be there, newest first */

static void line_on(void)	/* the next one */
{
	if (fin.busy || !in_line) return;
	work = line[0];
	line[0] = line[1];
	in_line--;
	pthread_mutex_lock(&fin.m);
	fin.busy = 1;
	pthread_cond_signal(&fin.c);
	pthread_mutex_unlock(&fin.m);
}

static void finished(void)
{
	const int d = fin.done;

	for (int i = 0; i < 4; i++) if (left[i].n && now_ms() - left[i].at > 60000) { forget_photo(left[i].n); left[i].n = 0; }
	if (!d) return;
	tell(work.s.n, d > 0 ? "done" : "failed");
	say("photo %lld %s", work.s.n, d > 0 ? "written" : "FAILED");
	forget_photo(left[3].n);
	memmove(left + 1, left, sizeof left - sizeof *left);
	left[0].n = work.s.n;
	left[0].at = now_ms();
	free(work.sum);
	work.sum = NULL;
	pthread_mutex_lock(&fin.m);
	fin.busy = fin.done = 0;
	pthread_mutex_unlock(&fin.m);
	line_on();
}

/* light and focus first */
static int shot_ready(const struct stats *s)
{
	const long t = now_ms() - shot.since;
	int focused = (!lens_ready && !lens_pid) || (lens_ready && !af.wait && (af.state == AF_WATCH || af.state == AF_OFF));

	if (!shot.seen++) {
		const int flash = wish.shot.flash == 1 || (wish.shot.flash == 2 && dark());

		if (flash) { shot.lit = 1; ae.steady = 0;
#ifndef FRONT
			shot.lamp = 1; assisting = 0; lamp(1);
#endif
		} else if (lens_ready && !af.found && (af.state == AF_WATCH || af.state == AF_OFF)) assist(s);
		if ((shot.lamp || assisting) && lens_ready && wish.lens < 0 && !af.found) { shot.refocused = 1; control(V4L2_CID_FOCUS_ABSOLUTE, af_start(&af)); return 0; }
	}
	/* found nothing in the dark, but now there is light: once more */
	if (shot.lamp && lens_ready && wish.lens < 0 && !shot.refocused && af.state == AF_WATCH && !af.found && ae.steady >= 2 && shot.seen >= 4) { shot.refocused = 1; control(V4L2_CID_FOCUS_ABSOLUTE, af_start(&af)); return 0; }
	if (assisting && focused && shot.seen >= 4) { assisting = 0; lamp(0); ae.steady = 0; shot.seen = 2; return 0; }	/* the lamp was only for the lens */
	if (t > (shot.lit || shot.refocused ? 4500 : PHOTO_WAIT_MS)) return 1;
	return focused && ae.steady >= 1 && (!shot.lit || shot.seen >= 5);
}

#ifndef FRONT
/* With two by two pixels taken together, lines of more than 10240 steps come out striped, measured.
 * Longer times are therefore taken at full size, and made smaller afterwards. */
enum { HALF_MOST_US = 3000000 };

static int shot_wants_big(float all)
{
	/* by itself: as long as adding up a few keeps the noise low. Zoomed in, the middle has more to show */
	return wish.shot.size == 2 || (wish.shot.size == 1 && all <= (wish.shot.cut[3] <= 5000 ? 12 : 8));
}
#endif

static int shot_big(const struct expo *p)
{
#ifndef FRONT
	const float all = p->gain * p->digital;

	if (!full_path) return 0;
	if (p->lines * us_per_line() > HALF_MOST_US && !shot.fell_back) return 1;
	return shot_wants_big(all);
#else
	(void)p;
	return 0;
#endif
}

#ifndef FRONT
static int big_frames(const struct expo *p)	/* eight a second; the hand does not hold still for long */
{
	const float all = p->gain * p->digital;

	return p->lines * us_per_line() > 200000 ? 1 : all < 1.6f ? 1 : all < 3 ? 2 : all < 5 ? 3 : 4;
}

static long free_mb(void)
{
	char b[400];
	const char *p;
	const int fd = open("/proc/meminfo", O_RDONLY | O_CLOEXEC);
	const ssize_t n = fd < 0 ? 0 : read(fd, b, sizeof b - 1);

	if (fd >= 0) close(fd);
	b[n > 0 ? n : 0] = 0;
	p = strstr(b, "MemAvailable:");
	return p ? atol(p + 13) / 1024 : 0;
}

static void hurry_stop(int on)	/* long pictures: the driver must not wait for the next one */
{
	const int fd = open(SLOW, O_WRONLY | O_CLOEXEC);

	if (fd < 0) return;
	if (write(fd, on ? "1" : "0", 1) != 1) say("%s: %s", SLOW, strerror(errno));
	close(fd);
}
#endif

static void shot_begin(const struct expo *p, int is_big)
{
	const float all = p->gain * p->digital, ms = p->lines * us_per_line() / 1000;
	int most;

	shot.on = 2;
	shot.with = *p;
	shot.is_big = is_big;
#ifdef FRONT
	shot.frames = all > 12 ? 16 : all > 4 ? 10 : 6;	/* small pixels: more noise */
#else
	shot.frames = is_big ? big_frames(p) : all > 12 ? 8 : 5;
#endif
	most = ms < 34 ? 16 : (int)(500 / ms);		/* long ones are not repeated for long */
	if (shot.frames > most && !is_big) shot.frames = most < 1 ? 1 : most;
	next.look.merged = 0;
	look_update();
}

/* one more for the sum; 1 = enough. The live view's own state stays as it is */
static int shot_picture(const uint8_t *raw)
{
	struct look *l = &job.look;
	const int was = l->merged, n = next.look.merged;
	const float gain = l->gain;
#ifdef FRONT
	const float share = l->share;

	l->share = 0;
#endif
	l->merged = n;
	l->gain = shot.with.gain;
	job.sum = shot_sum;
	together(ADD, raw);
	l->merged = was; l->gain = gain;
#ifdef FRONT
	l->share = share;
#endif
	return ++next.look.merged >= shot.frames;
}

/* hand it over; the live view goes on */
static void shot_end(void)
{
	const int n = next.look.merged;
	const float all = shot.with.gain * shot.with.digital;

	next.look = job.look;
	next.look.merged = n;
	next.look.gain = shot.with.gain;
	next.look.peak = 0;
	if (fabsf(shot.with.digital - ae.digital) > 0.01f) {	/* the photo's own brightness */
		luts_fill(&next.look.t, awb.r, awb.b, shot.with.digital, awb.dark);
#ifndef FRONT
		next.look.noise = (uint8_t)clampf(3 + 0.25f * all, 3, 12);
		next.look.sharp = (uint8_t)clampf(56 - 0.8f * all, 28, 52);
#endif
	}
	next.sum = NULL;
	if (!shot.is_big) { next.sum = shot_sum; shot_sum = NULL; }	/* a big one has its pictures */
	next.s = wish.shot;
	next.is_big = shot.is_big;
#ifndef FRONT
	next.halve = shot.is_big && !shot_wants_big(all);
#endif
	next.red = awb.r; next.blue = awb.b; next.more = shot.with.digital; next.gain = shot.with.gain;
	next.facts = (struct facts) { .seconds = shot.with.lines * us_per_line() / 1e6f, .bias = wish.ev / 3.0f, .iso = (int)(BASE_ISO * all + 0.5f),
		.flash = shot.lit, .own_light = wish.time || wish.iso, .own_white = wish.white,
#ifdef FRONT
		.front = 1,
#endif
	};
	snprintf(next.facts.when, sizeof next.facts.when, "%s", wish.shot.when);
	line[in_line++] = next;
	line_on();
	tell(wish.shot.n, "taken");
	say("photo %lld: %ld ms, %d %spictures of %.1f ms, gain %.1f x %.1f, lens %d%s", wish.shot.n, now_ms() - shot.since, n, shot.is_big ? "full " : "", shot.with.lines * us_per_line() / 1000, shot.with.gain, shot.with.digital, af.pos, shot.lamp ? ", lamp" : "");
	if (shot.lamp) { lamp(0); ae.steady = 0; }
	shot.on = 0;
	moves.seen = 0;		/* the live view starts anew */
}

static void shot_failed(const char *why)
{
	say("photo %lld: %s", wish.shot.n, why);
	moves.seen = 0;
	if (shot.is_big && viewers && !quit) {	/* a smaller one is better than none */
		wish.shot.size = shot.is_big = 0;
		shot.fell_back = 1;
		shot.on = 1;
		return;
	}
	tell(wish.shot.n, "failed");
	if (shot.lamp) lamp(0);
	shot.on = 0;
	moves.seen = 0;
}

#ifndef FRONT
static int resize(int w, int h)	/* every part between the sensor and the memory */
{
	const char *p = full_path;

	while (p && *p) {
		struct v4l2_subdev_format f = { .which = V4L2_SUBDEV_FORMAT_ACTIVE, .format = { .width = w, .height = h, .code = 0x300f /* SRGGB10_1X10 */, .field = V4L2_FIELD_NONE } };
		char name[64];
		int pad, k, fd, bad;

		if (sscanf(p, " %63[^: ]:%d%n", name, &pad, &k) != 2) break;
		p += k;
		f.pad = pad;
		fd = open(name, O_RDWR | O_CLOEXEC);
		if (fd < 0) { say("%s: %s", name, strerror(errno)); return -1; }
		bad = xioctl(fd, VIDIOC_SUBDEV_S_FMT, &f) || (int)f.format.width != w || (int)f.format.height != h;
		if (bad) say("%s: size %dx%d: %s", name, w, h, strerror(errno));
		close(fd);
		if (bad) return -1;
	}
	return 0;
}

static int change_size(int to)
{
	close_camera();
	big = to;
	return resize(big ? FULL_W : W, big ? FULL_H : H) || open_camera() ? -1 : 0;
}
#endif

static int next_picture(long until)	/* -1: none, or nobody waits for it any more */
{
	while (now_ms() < until && viewers && !quit) {
		struct pollfd p[2] = { { .fd = out, .events = POLLPRI }, { .fd = cap, .events = POLLIN } };
		int i;

		if (poll(p, 2, 100) <= 0) continue;
		if (p[0].revents & POLLPRI) read_events();
		if (p[1].revents && (i = dequeue()) >= 0) return i;
	}
	return -1;
}

/* A photo that needs the sensor for itself: every pixel, or other times than the live view has.
 * Three quarters of a second and a little; long times longer. */
static void apart(const struct expo *p)
{
	const int want = shot_big(p);
	const float us = p->lines * us_per_line();
	int lines = (int)(p->lines + 0.5f), done = 0, lost = 0, n = 0, slow = 0, got[MOST_BUFS];
	long now;
	const char *why = "no pictures";

	stream(0);
	shot.is_big = want;
#ifndef FRONT
	int blank = 0, width = 0, most = 1;
	struct v4l2_control c = { .id = V4L2_CID_VBLANK };

	slow = us > 150000;
	if (want) {
		/* each picture twice for a moment, then the sum and the finished picture; a rest for all others */
		const long room = (free_mb() - 130) / 32;

		if (room < 1) { shot_failed("not enough memory"); goto on; }
		most = room < big_frames(p) ? (int)room : big_frames(p);
		big_bufs = most + 1 > 3 ? most + 1 : 3;
		if (change_size(1)) {
			close_camera();
			big_bufs = 3;
			if (most > 2) most = 2;
			if (open_camera()) { shot_failed("full size does not start"); goto back; }
		}
		lines = (int)(p->lines * LINE / FULL_LINE + 0.5f);
	}
	if (!want && us > HALF_MOST_US) lines = (int)(HALF_MOST_US / us_per_line());
	if (!xioctl(sen, VIDIOC_G_CTRL, &c)) blank = c.value;
	if (lines > MOST_LINES) {	/* longer than the sensor can count: longer lines */
		c.id = V4L2_CID_HBLANK;
		if (!xioctl(sen, VIDIOC_G_CTRL, &c)) width = c.value;
		const int line = want ? FULL_LINE : LINE, longer = ((int)((float)line * lines / MOST_LINES) + 8) & ~7;

		if (width && !control(V4L2_CID_HBLANK, width + longer - line)) lines = (int)((float)lines * line / longer);
		else { width = 0; lines = MOST_LINES; }
	}
	{
		const int need = (lines + 20 - (want ? FULL_H : H) + 1) & ~1;

		if (need > blank) control(V4L2_CID_VBLANK, need); else blank = -1;
	}
	if (slow) hurry_stop(1);
#endif
	if (lines < 1) lines = 1;
	shot_begin(p, want);
#ifndef FRONT
	if (want && shot.frames > most) shot.frames = most;
#endif
	now = lost_data();
	if (stream_with(1, lines, code_of(p->gain))) { why = "does not start"; goto stop; }
	over_seen = now;
	if (lens_ready) control(V4L2_CID_FOCUS_ABSOLUTE, af.pos);
	while (!done && lost < 4) {
		const int i = next_picture(now_ms() + (long)(2 * us / 1000) + 2000);

		if (i < 0) break;
		now = lost_data();
		if (now != over_seen && (want || lost < 3)) {	/* the rest of this stream is no good */
			why = "data lost";
			say("  data lost, once more");
			lost++;
			n = 0;
			stream(0);
			if (slow) { close_camera(); if (open_camera()) break; }
			if (stream_with(1, lines, code_of(p->gain))) break;
			over_seen = now;
			continue;
		}
		if (want) {		/* only collect them now, the hand moves */
			got[n++] = i;
			done = n >= shot.frames;
			continue;
		}
		together(ROW_PIECES, map[i]);
		job.trust = clampf((p->gain - 1.2f) * 2, 0, 0.95f);
		job.share = 1;
		together(ROW_OFFSETS, NULL);
		rows_done(&rows, 1);
		done = shot_picture(map[i]);
		if (queue(i)) break;
	}
stop:
	stream(0);
#ifndef FRONT
	if (slow) hurry_stop(0);
	if (done && want) {		/* out of the camera's memory, it goes on at once */
		int k = 0;

		for (; k < n && (job.copy = malloc(FULL_RAW)); k++) { together(COPY, map[got[k]]); next.raw[k] = job.copy; }
		next.raws = next.look.merged = k;
		if (!k) { done = 0; why = "not enough memory"; }
		next.big_look = (struct full_look) { awb.r, awb.b, p->digital, awb.dark, p->gain, awb.kelvin ? clampf((awb.kelvin - 2800) / 2400.0f, 0, 1) : clampf((awb.r - 1.25f) / 0.5f, 0, 1) };
	}
#endif
	if (done) shot_end(); else shot_failed(why);
#ifndef FRONT
	if (slow && !want) { close_camera(); if (open_camera()) { say("live view: %s", strerror(errno)); close_camera(); return; } }
	if (width) control(V4L2_CID_HBLANK, width);
	if (blank > 0) control(V4L2_CID_VBLANK, blank);
back:
	if (want && change_size(0)) { say("live view: %s", strerror(errno)); close_camera(); return; }
on:
#endif
	if (!stream(1) && lens_ready) control(V4L2_CID_FOCUS_ABSOLUTE, af.pos);
}

static void shot_apart(const struct expo *p)
{
	hold = p->lines * us_per_line() < 300000;	/* long ones have time enough */
	apart(p);
	hold = 0;
}

static int one_picture(void)
{
	static struct stats s;
	static int again;
	static long fresh = -3001, pause;	/* the last fresh start, and how long to wait until the next */
	int i = dequeue(), newer, pos;
	long now;

	if (i < 0) return errno == EAGAIN ? 0 : -1;
	while ((newer = dequeue()) >= 0) { queue(i); i = newer; }	/* always the latest one */
	now = lost_data();
	if (over_seen < 0) over_seen = now;	/* the first picture of this stream */
	if (now != over_seen) {
		long t = now_ms();

		over_seen = now;
		if (t - fresh >= pause) {	/* if it goes on and on, ever less often: a bad picture is better than none */
			pause = t - fresh > 3000 ? 100 : pause < 800 ? pause * 2 : 1600;
			fresh = t;
			restarts++;
			if (stream(0) || stream(1)) return -1;
			if (lens_ready) control(V4L2_CID_FOCUS_ABSOLUTE, af.pos);
			return 1;
		}
	}
	if (photo.ready) return queue(i) ? -1 : 1;
	if (attached && !full) {
		float x, y;

		read_control();
		if (read_tap(&x, &y)) { bright_at(spot_at(x, y)); if (lens_cmd) { tapped = 2; assist(&s); } }
	}
	again = (ae.steady >= 2 && !full && !again) || shot.on == 2;	/* nothing changes: every other picture will do */
	if (!again) { measure_at(map[i], &job.look, bright.on ? &bright.at : NULL, &s); bright_check(&s); }
	if (!(full && job.look.merged) && !again) {	/* one photo, one brightness */
		if (ae_step(&ae, &s)) { control(V4L2_CID_EXPOSURE, ae.lines); control(V4L2_CID_ANALOGUE_GAIN, ae.gain); }
		awb_step(&awb, &s);
	}
	if (shot.on != 2 && (pos = focus(map[i], &s)) >= 0) control(V4L2_CID_FOCUS_ABSOLUTE, pos);
	if (attached && !full) {
		say_state(&s);
		if (assisting && (af.state == AF_WATCH || af.state == AF_OFF) && !shot.on) { assisting = 0; lamp(0); ae.steady = 0; }
		if (shot.on == 1 && shot_ready(&s)) {
			const struct expo p = ae_photo(&ae);

			if (shot_big(&p) || fabsf(p.lines - ae.lines) > 1 + 0.02f * ae.lines || fabsf(p.gain * p.digital / (gain_of(ae.gain) * ae.digital) - 1) > 0.03f) {
				if (queue(i)) return -1;
				shot_apart(&p);		/* the live view stands still for a moment */
				return streaming ? 1 : -1;
			}
			shot_begin(&p, 0);
		}
	}
	if (attached) {
		float share = moved(&moves, map[i], gain_of(ae.gain));

		together(ROW_PIECES, map[i]);
		job.trust = row_trust();
		job.share = share;
		together(ROW_OFFSETS, NULL);
		rows_done(&rows, share);
#ifdef FRONT
		job.look.share = 0;
#endif
		if (full) photo_picture(map[i], &s);
		else if (shot.on == 2) {	/* a photo out of the live view, which waits meanwhile */
			if (shot_picture(map[i])) shot_end();
			return queue(i) ? -1 : 1;
		} else {
			look_update();
#ifdef FRONT
			fresh_where(&job.look, &moves, job.look.gain * ae.digital, share);
			job.sum = sum;
			together(ADD, map[i]);
			job.look.merged = 1;
#else
			keep_where(&job.look, &moves, job.look.gain * ae.digital, share);
#endif
			together(VIEW, map[i]);
		}
	}
	if (queue(i)) return -1;
	return attached && !full && put_picture() ? -1 : 1;
}

int main(int argc, char **argv)
{
	int misfit = 0;			/* a program that wants a size there is not: it gets nothing, the next one is welcome */
	struct sigaction sa = { .sa_handler = on_signal };
	long seen = 0, last = 0;
	int awake = 0, fails = 0, waiting = 0;

#ifdef FRONT
	if (argc < 4) { fprintf(stderr, "usage: %s CAPTURE SENSOR VIRTUAL [TURN]\n", argv[0]); return 2; }
	turned = argc > 4 ? atoi(argv[4]) & 3 : 0;
#else
	if (argc < 6) { fprintf(stderr, "usage: %s CAPTURE SENSOR VIRTUAL POWER LENS-COMMAND...\n", argv[0]); return 2; }
	power_path = argv[4];
	lens_cmd = argv + 5;
#endif
	sigaction(SIGUSR1, &sa, NULL);
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);
	cap_path = argv[1];
	picture = aligned_alloc(64, RGBA_MOST);
	old_view = calloc(1, sizeof *old_view);
	sum = calloc(1, sizeof *sum);
	if (!picture || !old_view || !sum) return 1;
	memset(picture, 0, RGBA_MOST);
	hurry(0);
	sen = open(argv[2], O_RDWR | O_CLOEXEC);
	if (sen < 0) { say("%s: %s", argv[2], strerror(errno)); return 1; }
	virt_path = argv[3];
	over = open("/sys/module/qcom_camss/parameters/overflows", O_RDONLY | O_CLOEXEC);
	if (watch()) { say("%s: %s", argv[3], strerror(errno)); return 1; }
	tap_open();
	control_open();
#ifndef FRONT
	full_path = getenv("LUMIA_CAM_PATH");
#endif
	{
		const char *file = getenv("LUMIA_COLOURS");

#ifdef FRONT
		if (!colours_read(file ? file : "/var/lib/lumia-cam/colours", "front")) say("plain colours");
#else
		if (!colours_read(file ? file : "/var/lib/lumia-cam/colours", "rear")) say("plain colours");
		full_colours(file ? file : "/var/lib/lumia-cam/colours");
#endif
	}
	ae_init(&ae);
	awb.r = 1.2f; awb.b = 2.3f;
	look_update();
	shade_init(&job.look);
	for (int i = 1; i < WORKERS; i++) {
		pthread_t t;

		if (pthread_create(&t, NULL, worker, (void *)(intptr_t)i)) { say("threads: %s", strerror(errno)); return 1; }
	}
	if (finisher_start()) { say("threads: %s", strerror(errno)); return 1; }
	say("ready");
	while (!quit) {
		struct pollfd p[2] = { { .fd = out, .events = POLLPRI }, { .fd = streaming ? cap : -1, .events = POLLIN } };
		int r = poll(p, 2, photo.ready ? 4 : waiting ? 30 : fin.busy ? 20 : awake || lens_pid ? 200 : left[0].n ? 5000 : -1);
		long t = now_ms();

		if (r < 0 && errno != EINTR) break;
		if (r > 0 && p[0].revents & POLLPRI) read_events();
		lens_check(0);
		finished();
		if (viewers) seen = t;
		if (!viewers && attached && detach()) { say("%s: %s", virt_path, strerror(errno)); break; }
		if (!viewers) misfit = 0;
		if (viewers && !attached && misfit < 3 && attach()) {
			if (!misfit++) say("viewer: %s", strerror(errno));
			if (detach()) break;
			usleep(100000);
			continue;
		}
#ifdef FRONT
		if (viewers && streaming) turn_picture();
#endif
		if (viewers && attached && !streaming) {
			if (fails >= 3) { say("the camera does not start"); break; }	/* the service manager tries again */
			if (!awake) {
				if (take_turn()) { if (!waiting++) say("waiting for the other camera"); continue; }
				waiting = 0;
				power(1); hurry(1); awake = 1; say("camera on");
			}
			if (cap < 0 && open_camera()) {
				say("%s: %s", cap_path, strerror(errno));
				close_camera();
				fails++;
				usleep(300000);
				continue;
			}
#ifdef FRONT
			turn_picture();
#endif
			if (stream(1)) { fails++; usleep(300000); continue; }
			last = t;
			if (!lens_ready && !lens_pid) lens_start();
			else if (lens_ready) control(V4L2_CID_FOCUS_ABSOLUTE, af.pos);
		}
		if (streaming && r > 0 && p[1].revents) {
			int k = one_picture();

			if (k > 0) { last = now_ms(); fails = 0; }
			else if (k < 0) { say("picture: %s", strerror(errno)); stream(0); fails++; }
		}
		/* the finished photo, again and again until the program has enough of it */
		if (photo.ready && attached && viewers && put_picture()) { say("photo: %s", strerror(errno)); fails++; photo.ready = 0; }
		if (streaming && t - last > STALL_MS) { say("no pictures, starting again"); stream(0); fails++; }
		if (streaming && !viewers && t - seen > LINGER_MS) camera_sleep();
		if (awake && !viewers && (asked || (!streaming && t - seen > HOLD_MS))) { camera_sleep(); camera_off(); awake = 0; }
		if (!viewers) waiting = 0;
	}
	if (awake) camera_off();	/* also stops a stream that is still on */
	unlink(STATE_FILE);
	if (attached) detach();
	return quit ? 0 : 1;
}
