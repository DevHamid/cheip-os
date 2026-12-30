// SPDX-License-Identifier: GPL-2.0-only
/*
 * alsa-tono.c -- prueba de sonido minima por ioctl de ALSA, sin libasound.
 *
 * Uso: alsa-tono [pcm_dev] [segundos] [freq_hz]
 *      por defecto: /dev/snd/pcmC0D0p 3 440
 *
 * Enciende los interruptores DAPM del altavoz y de la ruta DL1 -> I2S3 de
 * la tarjeta mt6768-sound, abre el PCM de reproduccion, genera un tono
 * senoidal y lo escribe por el PCM. Compilar estatico para aarch64:
 *
 *   aarch64-linux-gnu-gcc -static -O2 -Wall -o alsa-tono alsa-tono.c -lm
 */

#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <sound/asound.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

static struct snd_mask *hw_mask(struct snd_pcm_hw_params *p, int var)
{
	return &p->masks[var - SNDRV_PCM_HW_PARAM_FIRST_MASK];
}

static struct snd_interval *hw_interval(struct snd_pcm_hw_params *p, int var)
{
	return &p->intervals[var - SNDRV_PCM_HW_PARAM_FIRST_INTERVAL];
}

static void mask_set(struct snd_mask *m, unsigned int v)
{
	memset(m, 0, sizeof(*m));
	m->bits[v / 32] |= 1u << (v % 32);
}

static void interval_set(struct snd_interval *i, unsigned int v)
{
	memset(i, 0, sizeof(*i));
	i->min = v;
	i->max = v;
	i->integer = 1;
}

static void params_init(struct snd_pcm_hw_params *p)
{
	unsigned int i;

	memset(p, 0, sizeof(*p));
	for (i = 0; i <= SNDRV_PCM_HW_PARAM_LAST_MASK -
				SNDRV_PCM_HW_PARAM_FIRST_MASK; i++)
		memset(&p->masks[i], 0xff, sizeof(p->masks[i]));
	for (i = 0; i <= SNDRV_PCM_HW_PARAM_LAST_INTERVAL -
				SNDRV_PCM_HW_PARAM_FIRST_INTERVAL; i++) {
		p->intervals[i].min = 0;
		p->intervals[i].max = UINT32_MAX;
	}
}

static int ctl_find_numid(int fd, const char *name)
{
	struct snd_ctl_elem_list list;
	struct snd_ctl_elem_id *ids;
	unsigned int i, total;
	int found = -1;

	memset(&list, 0, sizeof(list));
	if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_LIST, &list) < 0)
		return -1;
	if (!list.count)
		return -1;
	total = list.count;

	ids = calloc(total, sizeof(*ids));
	if (!ids)
		return -1;

	memset(&list, 0, sizeof(list));
	list.offset = 0;
	list.space = total;
	list.pids = ids;
	if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_LIST, &list) < 0)
		goto out;

	for (i = 0; i < list.count; i++) {
		if (strcmp((char *)ids[i].name, name) == 0) {
			found = ids[i].numid;
			break;
		}
	}

out:
	free(ids);
	return found;
}

static void ctl_set_uno(int ctl_fd, const char *name)
{
	struct snd_ctl_elem_value val;
	int numid;

	numid = ctl_find_numid(ctl_fd, name);
	if (numid < 0) {
		printf("control '%s': no existe\n", name);
		return;
	}

	memset(&val, 0, sizeof(val));
	val.id.numid = numid;
	val.value.integer.value[0] = 1;
	if (ioctl(ctl_fd, SNDRV_CTL_IOCTL_ELEM_WRITE, &val) < 0)
		printf("control '%s': error al escribir: %s\n",
		       name, strerror(errno));
	else
		printf("control '%s': 1\n", name);
}

static void llenar_tono(uint8_t *buf, unsigned int frames, unsigned int fmt,
			unsigned int rate, double freq, uint64_t inicio)
{
	unsigned int i;
	int bpf = (fmt == SNDRV_PCM_FORMAT_S16_LE) ? 4 : 8;

	for (i = 0; i < frames; i++) {
		double v = sin(2.0 * M_PI * freq *
			       ((double)(inicio + i) / (double)rate));
		uint8_t *p = buf + i * bpf;
		int ch;

		if (fmt == SNDRV_PCM_FORMAT_S16_LE) {
			int16_t s = (int16_t)(v * 12000.0);

			for (ch = 0; ch < 2; ch++) {
				p[ch * 2] = s & 0xff;
				p[ch * 2 + 1] = (s >> 8) & 0xff;
			}
		} else if (fmt == SNDRV_PCM_FORMAT_S24_LE) {
			int32_t s = (int32_t)(v * 4194304.0);
			uint32_t u = (uint32_t)s & 0x00ffffff;

			for (ch = 0; ch < 2; ch++) {
				p[ch * 4] = u & 0xff;
				p[ch * 4 + 1] = (u >> 8) & 0xff;
				p[ch * 4 + 2] = (u >> 16) & 0xff;
				p[ch * 4 + 3] = 0;
			}
		} else {
			int32_t s = (int32_t)(v * 1200000000.0);

			for (ch = 0; ch < 2; ch++) {
				p[ch * 4] = s & 0xff;
				p[ch * 4 + 1] = (s >> 8) & 0xff;
				p[ch * 4 + 2] = (s >> 16) & 0xff;
				p[ch * 4 + 3] = (s >> 24) & 0xff;
			}
		}
	}
}

int main(int argc, char **argv)
{
	const char *pcm_dev = argc > 1 ? argv[1] : "/dev/snd/pcmC0D0p";
	double seconds = argc > 2 ? atof(argv[2]) : 3.0;
	double freq = argc > 3 ? atof(argv[3]) : 440.0;
	const char *controles[] = {
		"Speaker Switch",
		"I2S3_CH1 DL1_CH1 Switch",
		"I2S3_CH2 DL1_CH2 Switch",
	};
	const unsigned int formatos[] = {
		SNDRV_PCM_FORMAT_S16_LE,
		SNDRV_PCM_FORMAT_S24_LE,
		SNDRV_PCM_FORMAT_S32_LE,
	};
	const char *nombres_fmt[] = { "S16_LE", "S24_LE", "S32_LE" };
	struct snd_pcm_info info;
	struct snd_pcm_hw_params params;
	struct snd_pcm_sw_params sw;
	struct snd_xferi xfer;
	unsigned int i, rate, channels, period_size, periods, bpf;
	uint64_t total_frames, escritos = 0;
	uint8_t *buf = NULL;
	int ctl_fd, fd = -1, fmt_idx = -1;

	setbuf(stdout, NULL);

	ctl_fd = open("/dev/snd/controlC0", O_RDWR);
	if (ctl_fd < 0) {
		printf("no se puede abrir /dev/snd/controlC0: %s\n",
		       strerror(errno));
	} else {
		for (i = 0; i < sizeof(controles) / sizeof(controles[0]); i++)
			ctl_set_uno(ctl_fd, controles[i]);
		close(ctl_fd);
	}

	for (i = 0; i < sizeof(formatos) / sizeof(formatos[0]); i++) {
		fd = open(pcm_dev, O_WRONLY);
		if (fd < 0) {
			printf("no se puede abrir %s: %s\n",
			       pcm_dev, strerror(errno));
			return 1;
		}

		params_init(&params);
		mask_set(hw_mask(&params, SNDRV_PCM_HW_PARAM_ACCESS),
			 SNDRV_PCM_ACCESS_RW_INTERLEAVED);
		mask_set(hw_mask(&params, SNDRV_PCM_HW_PARAM_FORMAT),
			 formatos[i]);
		mask_set(hw_mask(&params, SNDRV_PCM_HW_PARAM_SUBFORMAT),
			 SNDRV_PCM_SUBFORMAT_STD);
		interval_set(hw_interval(&params, SNDRV_PCM_HW_PARAM_RATE), 48000);
		interval_set(hw_interval(&params, SNDRV_PCM_HW_PARAM_CHANNELS), 2);
		interval_set(hw_interval(&params,
					 SNDRV_PCM_HW_PARAM_PERIOD_SIZE), 1024);
		interval_set(hw_interval(&params,
					 SNDRV_PCM_HW_PARAM_PERIODS), 4);

		if (ioctl(fd, SNDRV_PCM_IOCTL_HW_PARAMS, &params) == 0) {
			fmt_idx = i;
			break;
		}
		printf("HW_PARAMS %s: %s\n", nombres_fmt[i], strerror(errno));
		close(fd);
		fd = -1;
	}
	if (fd < 0) {
		printf("ningun formato aceptado\n");
		return 1;
	}

	memset(&info, 0, sizeof(info));
	if (ioctl(fd, SNDRV_PCM_IOCTL_INFO, &info) == 0)
		printf("pcm: %s / %s\n", (char *)info.id, (char *)info.name);

	rate = hw_interval(&params, SNDRV_PCM_HW_PARAM_RATE)->min;
	channels = hw_interval(&params, SNDRV_PCM_HW_PARAM_CHANNELS)->min;
	period_size = hw_interval(&params,
				  SNDRV_PCM_HW_PARAM_PERIOD_SIZE)->min;
	periods = hw_interval(&params, SNDRV_PCM_HW_PARAM_PERIODS)->min;
	if (!rate || !channels || !period_size || !periods) {
		printf("parametros raros: rate=%u ch=%u period=%u n=%u\n",
		       rate, channels, period_size, periods);
		close(fd);
		return 1;
	}
	printf("hw: %s %u Hz %u canales period_size=%u periodos=%u\n",
	       nombres_fmt[fmt_idx], rate, channels, period_size, periods);

	memset(&sw, 0, sizeof(sw));
	sw.tstamp_mode = SNDRV_PCM_TSTAMP_NONE;
	sw.period_step = 1;
	sw.avail_min = period_size;
	sw.start_threshold = period_size * periods;
	sw.stop_threshold = period_size * periods;
	if (ioctl(fd, SNDRV_PCM_IOCTL_SW_PARAMS, &sw) < 0)
		printf("SW_PARAMS: %s\n", strerror(errno));

	if (ioctl(fd, SNDRV_PCM_IOCTL_PREPARE) < 0)
		printf("PREPARE: %s\n", strerror(errno));

	bpf = (formatos[fmt_idx] == SNDRV_PCM_FORMAT_S16_LE) ? 4 : 8;
	buf = malloc((size_t)period_size * bpf);
	if (!buf) {
		close(fd);
		return 1;
	}

	total_frames = (uint64_t)(seconds * rate);
	printf("tono: %.0f Hz durante %.1f s\n", freq, seconds);
	while (escritos < total_frames) {
		unsigned int n = period_size;
		int r;

		if (total_frames - escritos < n)
			n = (unsigned int)(total_frames - escritos);
		llenar_tono(buf, n, formatos[fmt_idx], rate, freq, escritos);

		memset(&xfer, 0, sizeof(xfer));
		xfer.buf = buf;
		xfer.frames = n;
		r = ioctl(fd, SNDRV_PCM_IOCTL_WRITEI_FRAMES, &xfer);
		if (r < 0) {
			if (errno == EAGAIN) {
				usleep(1000);
				continue;
			}
			if (errno == EPIPE) {
				ioctl(fd, SNDRV_PCM_IOCTL_PREPARE);
				continue;
			}
			printf("WRITE: %s (escritos %llu)\n", strerror(errno),
			       (unsigned long long)escritos);
			break;
		}
		if (xfer.result <= 0) {
			usleep(1000);
			continue;
		}
		escritos += (uint64_t)xfer.result;
	}

	printf("escritos %llu frames de %llu\n",
	       (unsigned long long)escritos,
	       (unsigned long long)total_frames);
	if (ioctl(fd, SNDRV_PCM_IOCTL_DRAIN) < 0)
		printf("DRAIN: %s\n", strerror(errno));
	else
		printf("DRAIN ok, tono terminado\n");

	free(buf);
	close(fd);
	return escritos == total_frames ? 0 : 2;
}
