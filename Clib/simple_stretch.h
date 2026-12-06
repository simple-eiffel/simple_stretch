/*
 * simple_stretch.h - the time-stretch engine of simple_stretch (2026-11-28).
 *
 * Pure functions plus one state structure that the Eiffel classes own (a
 * MANAGED_POINTER of str_state_size () bytes). No mutable statics: each
 * generated C file that includes this header gets its own copy of every
 * static, so state here would fork.
 *
 * The algorithm is spike S1 (WSOLA with onset cuts), made streaming:
 *  - Audio is float32, interleaved. Similarity is searched on a mono mix.
 *  - Frames of 1024 samples, Hann window, synthesis hop 512 (50 percent
 *    overlap) or 256 (75 percent, window gain 1/2), search plus or minus 256,
 *    similarity on every second sample.
 *  - Segments start 192 samples before each detected attack (S1: 128). The
 *    first frame of a segment sits at the exact input position (no search)
 *    with a window that complements the later frames, so an attack is copied
 *    once and is never stretched. The old segment fades out over 64 samples;
 *    its input is masked 128 samples before the attack (S1: 8), which is where
 *    the cross-fade ends.
 *  - Output is overlap-added into a ring of doubles. Frames are made when
 *    the output reaches them ("just in time"), so a speed change takes effect
 *    at the next frame and a render call can end anywhere.
 *  - A boundary (next segment, loop wrap, end of source) is found one frame
 *    ahead; the old stream's already-added frames are faded afterwards
 *    ("retro fade"), which is valid because nothing at or after the boundary
 *    has been handed out yet.
 *
 * Changes from S1 that the pass marks force:
 *  - Pre-roll 192 and mask 128 before the attack (S1: 128 and 8). The refined
 *    attack position is the steepest energy rise, which can lie more than 100
 *    samples after the true start; frames that read ahead of the old segment's
 *    nominal position then played the first samples of the next attack too early
 *    (a tick up to 12 ms before the beat; seen after a seek at speeds 0.5 and
 *    0.75, pass mark 5). With the mask at the end of the cross-fade nothing of
 *    the next attack's start is read.
 *  - Segment starts are placed so the ATTACK lands on the ideal output time
 *    (S1 placed the segment start there, which moved every attack by
 *    128 * (1 / speed - 1) samples). Needed for "the first stretched onset
 *    occurs where the source onset implies" after a seek.
 *  - The similarity sum is float32 SIMD; a candidate must beat the best by a
 *    relative 1e-6 (S1: absolute 1e-12 in double) so rounding noise cannot
 *    move a frame that would otherwise sit exactly on its natural position.
 */
#ifndef SIMPLE_STRETCH_H
#define SIMPLE_STRETCH_H

#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdint.h>

#if defined(__SSE2__) || defined(_M_X64) || (defined(_M_IX86_FP) && _M_IX86_FP >= 2)
#include <emmintrin.h>
#define STR_SSE2 1
#endif

#define STR_PI 3.14159265358979323846
#define STR_FRAME 1024
#define STR_RADIUS 256
#define STR_STRIDE 2
#define STR_REF 512 /* STR_FRAME / STR_STRIDE */
#define STR_CANDS 513 /* 2 * STR_RADIUS + 1 */
#define STR_SPAN 1536 /* STR_CANDS - 1 + STR_FRAME */
#define STR_FADE 64
#define STR_PRE_ROLL 192 /* S1: 128 */
#define STR_MASK_GAP 128 /* S1: 8 */
#define STR_FADE_GUARD 8
#define STR_LOOP_MARGIN 64
#ifndef STR_ATTACK_FRACTION
#define STR_ATTACK_FRACTION 0.1
#endif
#define STR_RING 4096
#define STR_RING_MASK 4095
#define STR_MAX_CHANNELS 8

#define STR_KIND_NONE 0
#define STR_KIND_SEG 1
#define STR_KIND_LOOP 2
#define STR_KIND_END 3

typedef struct {
	/* source, not owned */
	const float *src;
	const float *mono;
	const int32_t *starts;
	const int32_t *marks;
	int seg_count;
	int64_t frames;
	int channels;
	int rate;
	/* companion track, not owned: as many frames and channels as src, stretched in lockstep with it */
	const float *comp;
	/* mix of the two while a companion is set: gains now, gains wanted, frames of ramp left */
	double g_main;
	double g_comp;
	double t_main;
	double t_comp;
	int mix_ramp;
	/* settings */
	double speed_pending;
	int ov4_pending;
	int has_loop;
	int64_t loop_start;
	int64_t loop_end;
	int loop_fade;
	/* current stream */
	double speed;
	int ov4;
	int hop;
	int seg;
	int64_t mask;
	int64_t first_pos;
	int64_t prev_pos;
	int kframe;
	int64_t q_next;
	double apos;
	double tclock;
	double xi;
	int64_t ea_start;
	int ea_len;
	int64_t eb_start;
	int eb_len;
	int looped;
	int loop_chain;
	int64_t loop_T;
	double loop_speed;
	/* output */
	int64_t n_out;
	int ended;
	int64_t end_out;
	int64_t fb_pos;
	int64_t fb_q;
	int64_t audio_last;
	/* windows: index 0 = hop 512, 1 = hop 256 */
	double win[2][STR_FRAME];
	double win0[2][STR_FRAME];
	/* overlap-add ring */
	double acc[STR_MAX_CHANNELS][STR_RING];
	double pos_acc[STR_RING];
	double w_acc[STR_RING];
} str_state;

static size_t str_state_size (void) { return sizeof (str_state); }

/* Channels held in the overlap-add ring: the source's, then the companion's. */
static int str_ring_channels (const str_state *st) { return st->comp ? 2 * st->channels : st->channels; }

static int64_t str_round (double x) { return (int64_t) floor (x + 0.5); }

/* ------------------------------------------------------------ analysis -- */

static double str_window_energy (const float *m, int64_t start)
{
	double sum = 0.0;
	int i;
	for (i = 0; i < 32; i++) {
		double v = (double) m[start + i];
		sum += v * v;
	}
	return sum;
}

/* Mono mix (mean of the channels) of interleaved float32 frames. */
static void str_mono_mix (const float *data, int channels, int64_t frames, float *mono)
{
	int64_t i;
	int c;
	if (channels == 1) {
		memcpy (mono, data, (size_t) frames * sizeof (float));
		return;
	}
	for (i = 0; i < frames; i++) {
		double sum = 0.0;
		const float *f = data + i * channels;
		for (c = 0; c < channels; c++) sum += (double) f[c];
		mono[i] = (float) (sum / channels);
	}
}

/* Sample of the steepest 32-sample energy rise near block b (S1 refine). */
static int64_t str_refine (const float *m, int64_t count, int64_t b)
{
	int64_t lo = (b - 2) * 256, hi = (b + 1) * 256, w, result;
	double prev, cur, best = -1.0;
	if (lo < 0) lo = 0;
	if (hi > count - 32) hi = count - 32;
	result = lo;
	prev = str_window_energy (m, lo);
	for (w = lo + 16; w <= hi; w += 16) {
		cur = str_window_energy (m, w);
		if (cur - prev > best) {
			best = cur - prev;
			result = (w - 16 > 0) ? w - 16 : 0;
		}
		prev = cur;
	}
	return result;
}

/* Rms of the 16 samples from `start' (the fine envelope: windows of 16, hop 8). */
static double str_env16 (const float *m, int64_t start)
{
	double sum = 0.0;
	int i;
	for (i = 0; i < 16; i++) {
		double v = (double) m[start + i];
		sum += v * v;
	}
	return sqrt (sum / 16.0);
}

/*
 * Start of the attack whose steepest energy rise is at r0. On the fine envelope: the floor is the lowest value in the
 * 512 samples before r0 (the quiet just before the attack), the peak the highest in the 256 after it; walking back from
 * r0, the start is the first window whose envelope is above floor + 10 percent of (peak - floor). That is the usual
 * 10 percent point of a rise, found from the signal itself (no constant tied to a sound); the answer is at most one
 * window (16 samples) before the true start. Needs 16 samples of room after every window it reads.
 */
static int64_t str_attack_start (const float *m, int64_t count, int64_t r0)
{
	int64_t klo = (r0 - 512) / 8, kmid = r0 / 8, khi = (r0 + 256) / 8, k;
	double vals[80], floor_v, peak = 0.0, thr, e;
	int n = 0, i, j;
	int64_t kpeak;
	if (klo < 0) klo = 0;
	if (khi > (count - 16) / 8) khi = (count - 16) / 8;
	if (kmid > khi) kmid = khi;
	if (kmid < klo || kmid - klo >= 79) return r0;
	for (k = klo; k <= kmid; k++) {
		e = str_env16 (m, 8 * k);
		for (i = n; i > 0 && vals[i - 1] > e; i--) vals[i] = vals[i - 1];
		vals[i] = e;
		n++;
	}
	floor_v = vals[n / 2];
	if (r0 < 512) floor_v = 0.0; /* the file starts from silence */
	kpeak = kmid;
	for (k = kmid; k <= khi; k++) {
		e = str_env16 (m, 8 * k);
		if (e > peak) {
			peak = e;
			kpeak = k;
		}
	}
	(void) j;
	if (peak <= floor_v) return r0;
	thr = floor_v + STR_ATTACK_FRACTION * (peak - floor_v);
	/* walk back through the attack; a dip below the threshold shorter than 8 windows (a zero crossing of a low note) is bridged */
	k = kpeak;
	{
		int64_t j = kpeak;
		while (j > klo && kpeak - j >= 0) {
			j--;
			if (str_env16 (m, 8 * j) > thr) {
				k = j;
			} else if (k - j > 8) {
				break;
			}
		}
	}
	{
		/* sample accuracy inside that window: the first step of the signal that is 10 percent of the largest step in the next 32 */
		int64_t i0 = 8 * k, i, j, hi = i0 + 24;
		if (i0 < 1) i0 = 1;
		if (hi + 32 > count) hi = count - 32;
		for (i = i0; i <= hi; i++) {
			double big = 0.0, d = fabs ((double) m[i] - (double) m[i - 1]);
			for (j = i; j < i + 32; j++) {
				double dj = fabs ((double) m[j] - (double) m[j - 1]);
				if (dj > big) big = dj;
			}
			if (d >= 0.1 * big) return i;
		}
	}
	return 8 * k;
}

/*
 * S1 onset detector on the mono mix: blocks of 256 samples; a block fires when
 * its mean square exceeds 3 times the mean of the previous 8 blocks and
 * 0.0001; 8-block refractory; position refined. `onsets' needs
 * frames / 256 + 2 entries. Returns the number of onsets.
 */
static int str_detect_onsets (const float *m, int64_t count, int32_t *onsets)
{
	int64_t blocks = count / 256, b, j, from, next = 0;
	double *energy;
	int n = 0;
	if (blocks < 1 || count < 288) return 0;
	energy = (double *) malloc ((size_t) blocks * sizeof (double));
	if (energy == NULL) return 0;
	for (b = 0; b < blocks; b++) {
		double sum = 0.0;
		for (j = 0; j < 256; j++) {
			double v = (double) m[b * 256 + j];
			sum += v * v;
		}
		energy[b] = sum / 256.0;
	}
	for (b = 0; b < blocks; b++) {
		if (b >= next) {
			double base = 0.0;
			from = (b - 8 > 0) ? b - 8 : 0;
			for (j = from; j < b; j++) base += energy[j];
			if (b > from) base /= (double) (b - from);
			if (energy[b] > 3.0 * base && energy[b] > 0.0001) {
				onsets[n++] = (int32_t) str_attack_start (m, count, str_refine (m, count, b));
				next = b + 8;
			}
		}
	}
	free (energy);
	return n;
}

/* Segment starts (128 before an attack) and marks (the attacks). Returns the count; arrays need onsets + 1 entries. */
static int str_segments (const int32_t *onsets, int count, int32_t *starts, int32_t *marks)
{
	int i, n = 1;
	starts[0] = 0;
	marks[0] = 0;
	for (i = 0; i < count; i++) {
		int32_t o = onsets[i];
		if (o - STR_PRE_ROLL > starts[n - 1] + 2 * STR_PRE_ROLL) {
			starts[n] = o - STR_PRE_ROLL;
			marks[n] = o;
			n++;
		}
	}
	return n;
}

/* ------------------------------------------------------------- windows -- */

static void str_make_windows (str_state *st)
{
	double h[STR_FRAME];
	int j, k, m;
	for (j = 0; j < STR_FRAME; j++) h[j] = 0.5 - 0.5 * cos (2.0 * STR_PI * (double) j / (double) STR_FRAME);
	for (m = 0; m < 2; m++) {
		int hop = m ? 256 : 512;
		double g = m ? 0.5 : 1.0;
		for (j = 0; j < STR_FRAME; j++) st->win[m][j] = g * h[j];
		/* first frame of a stream: one minus what the later frames add, so the sum stays 1 */
		for (j = 0; j < STR_FRAME; j++) {
			double s = 0.0;
			for (k = 1; k * hop <= j; k++) s += g * h[j - k * hop];
			st->win0[m][j] = 1.0 - s;
		}
	}
}

/* ---------------------------------------------------- similarity search -- */

static float str_dot (const float *a, const float *b)
{
#ifdef STR_SSE2
	__m128 s0 = _mm_setzero_ps (), s1 = _mm_setzero_ps (), s2 = _mm_setzero_ps (), s3 = _mm_setzero_ps ();
	float t[4];
	int i;
	for (i = 0; i < STR_REF; i += 16) {
		s0 = _mm_add_ps (s0, _mm_mul_ps (_mm_loadu_ps (a + i), _mm_loadu_ps (b + i)));
		s1 = _mm_add_ps (s1, _mm_mul_ps (_mm_loadu_ps (a + i + 4), _mm_loadu_ps (b + i + 4)));
		s2 = _mm_add_ps (s2, _mm_mul_ps (_mm_loadu_ps (a + i + 8), _mm_loadu_ps (b + i + 8)));
		s3 = _mm_add_ps (s3, _mm_mul_ps (_mm_loadu_ps (a + i + 12), _mm_loadu_ps (b + i + 12)));
	}
	s0 = _mm_add_ps (_mm_add_ps (s0, s1), _mm_add_ps (s2, s3));
	_mm_storeu_ps (t, s0);
	return (t[0] + t[1]) + (t[2] + t[3]);
#else
	float s[8] = {0, 0, 0, 0, 0, 0, 0, 0};
	int i, k;
	for (i = 0; i < STR_REF; i += 8) {
		for (k = 0; k < 8; k++) s[k] += a[i + k] * b[i + k];
	}
	return ((s[0] + s[1]) + (s[2] + s[3])) + ((s[4] + s[5]) + (s[6] + s[7]));
#endif
}

/* dst[i] = mono[from + i] inside 0 .. mask - 1, else 0. */
static void str_fetch (const float *mono, int64_t mask, int64_t from, int n, float *dst)
{
	int64_t lo = from < 0 ? 0 : from;
	int64_t hi = (from + n > mask) ? mask : from + n;
	memset (dst, 0, (size_t) n * sizeof (float));
	if (hi > lo) memcpy (dst + (lo - from), mono + lo, (size_t) (hi - lo) * sizeof (float));
}

/*
 * Frame start within plus or minus 256 of `nominal' whose waveform best
 * continues the decimated samples at `ref_start': highest dot / sqrt (energy),
 * candidates tried 0, +1, -1, +2, -2 ... so ties keep the smallest shift.
 */
static int64_t str_best_position (const str_state *st, int64_t nominal, int64_t ref_start, int64_t mask)
{
	float win[STR_SPAN], ev[STR_SPAN / 2], od[STR_SPAN / 2], ref[STR_REF], tmp[STR_FRAME];
	double ee[STR_RADIUS + 2], eo[STR_RADIUS + 2], score[STR_CANDS], best, sc;
	int64_t base = nominal - STR_RADIUS, result = nominal;
	int i, a, m, d, c;

	str_fetch (st->mono, mask, base, STR_SPAN, win);
	for (i = 0; i < STR_SPAN / 2; i++) {
		ev[i] = win[2 * i];
		od[i] = win[2 * i + 1];
	}
	str_fetch (st->mono, mask, ref_start, STR_FRAME, tmp);
	for (i = 0; i < STR_REF; i++) ref[i] = tmp[2 * i];

	ee[0] = 0.0;
	eo[0] = 0.0;
	for (i = 0; i < STR_REF; i++) {
		ee[0] += (double) ev[i] * (double) ev[i];
		eo[0] += (double) od[i] * (double) od[i];
	}
	for (a = 0; a < STR_RADIUS; a++) {
		ee[a + 1] = ee[a] - (double) ev[a] * (double) ev[a] + (double) ev[a + STR_REF] * (double) ev[a + STR_REF];
		eo[a + 1] = eo[a] - (double) od[a] * (double) od[a] + (double) od[a + STR_REF] * (double) od[a + STR_REF];
	}
	for (c = 0; c < STR_CANDS; c++) {
		double en;
		float dot;
		if (nominal + (c - STR_RADIUS) < 0) {
			score[c] = -1.0e300;
			continue;
		}
		if (c & 1) {
			dot = str_dot (ref, od + (c >> 1));
			en = eo[c >> 1];
		} else {
			dot = str_dot (ref, ev + (c >> 1));
			en = ee[c >> 1];
		}
		if (en < 0.0) en = 0.0;
		score[c] = (double) dot / sqrt (en + 1.0e-9);
	}
	best = score[STR_RADIUS];
	for (m = 1; m < STR_CANDS; m++) {
		d = (m + 1) / 2;
		if ((m & 1) == 0) d = -d;
		sc = score[d + STR_RADIUS];
		if (sc > -1.0e299 && sc > best + 1.0e-6 * fabs (best) + 1.0e-12) {
			best = sc;
			result = nominal + d;
		}
	}
	return result;
}

/* -------------------------------------------------------- frame output -- */

/*
 * Overlap-add one windowed frame of input at `pos' into the ring at output
 * index `q'. Weights: window, times the stream's two ramps-in, times the
 * fade-out that starts at fo_start (fo_len > 0), clipped at clip_end (>= 0).
 */
static void str_add_frame (str_state *st, int64_t pos, int64_t q, int first, int64_t fo_start, int fo_len, int64_t clip_end)
{
	const double *w = first ? st->win0[st->ov4] : st->win[st->ov4];
	const int ch = st->channels;
	int64_t jmax = STR_FRAME, j;
	if (pos + jmax > st->mask) jmax = st->mask - pos;
	if (clip_end >= 0 && q + jmax > clip_end) jmax = clip_end - q;
	if (fo_len > 0 && q + jmax > fo_start + fo_len) jmax = fo_start + fo_len - q;
	for (j = 0; j < jmax; j++) {
		int64_t o = q + j;
		double wt = w[j];
		const float *sp;
		int64_t slot;
		int c;
		if (wt == 0.0) continue;
		if (st->ea_len > 0 && o < st->ea_start + st->ea_len) wt *= (double) (o - st->ea_start) / (double) st->ea_len;
		if (st->eb_len > 0 && o < st->eb_start + st->eb_len) wt *= (double) (o - st->eb_start) / (double) st->eb_len;
		if (fo_len > 0 && o >= fo_start) wt *= 1.0 - (double) (o - fo_start) / (double) fo_len;
		slot = o & STR_RING_MASK;
		sp = st->src + (pos + j) * ch;
		for (c = 0; c < ch; c++) st->acc[c][slot] += wt * (double) sp[c];
		if (st->comp) {
			const float *cp = st->comp + (pos + j) * ch;
			for (c = 0; c < ch; c++) st->acc[ch + c][slot] += wt * (double) cp[c];
		}
		st->pos_acc[slot] += wt * (double) (pos + j);
		st->w_acc[slot] += wt;
	}
}

static void str_retro_fade (str_state *st, int64_t from, int len)
{
	int x, c;
	for (x = 0; x < len; x++) {
		int64_t slot = (from + x) & STR_RING_MASK;
		double f = 1.0 - (double) x / (double) len;
		for (c = 0; c < str_ring_channels (st); c++) st->acc[c][slot] *= f;
		st->pos_acc[slot] *= f;
		st->w_acc[slot] *= f;
	}
}

static void str_clear_range (str_state *st, int64_t from, int len)
{
	int x, c;
	for (x = 0; x < len; x++) {
		int64_t slot = (from + x) & STR_RING_MASK;
		for (c = 0; c < str_ring_channels (st); c++) st->acc[c][slot] = 0.0;
		st->pos_acc[slot] = 0.0;
		st->w_acc[slot] = 0.0;
	}
}

/* ------------------------------------------------------------- streams -- */

static int str_seg_of (const str_state *st, int64_t pos)
{
	int lo = 0, hi = st->seg_count - 1;
	while (lo < hi) {
		int mid = (lo + hi + 1) / 2;
		if ((int64_t) st->starts[mid] <= pos) lo = mid; else hi = mid - 1;
	}
	return lo;
}

static void str_start_stream (str_state *st, int seg, int64_t first_pos, int64_t q0, double t0, double xi0,
	int64_t ea_start, int ea_len, int64_t eb_start, int eb_len)
{
	st->seg = seg;
	st->mask = (seg + 1 < st->seg_count) ? (int64_t) st->marks[seg + 1] - STR_MASK_GAP : st->frames;
	st->first_pos = first_pos;
	st->prev_pos = first_pos;
	st->apos = (double) first_pos;
	st->kframe = 0;
	st->q_next = q0;
	st->tclock = t0;
	st->xi = xi0;
	st->ov4 = st->ov4_pending;
	st->hop = st->ov4 ? 256 : 512;
	st->ea_start = ea_start;
	st->ea_len = ea_len;
	st->eb_start = eb_start;
	st->eb_len = eb_len;
}

/* Put the next frame of the current stream at q_next, then step. */
static void str_place (str_state *st, int64_t fo_start, int fo_len, int64_t clip_end)
{
	int64_t pos;
	if (st->kframe == 0) {
		pos = st->first_pos;
	} else {
		pos = str_best_position (st, str_round (st->apos), st->prev_pos + st->hop, st->mask);
	}
	str_add_frame (st, pos, st->q_next, st->kframe == 0, fo_start, fo_len, clip_end);
	st->prev_pos = pos;
	if (st->q_next <= st->n_out) {
		st->fb_pos = pos + (st->n_out - st->q_next);
		st->fb_q = st->n_out;
	}
	st->kframe++;
	st->q_next += st->hop;
}

/* Next frame of the same stream at speed `s'. The ideal position moves with the speed of the hop it crosses. */
static void str_advance (str_state *st, double s)
{
	st->xi += (double) st->hop * st->speed;
	st->apos += (double) st->hop * s;
	st->tclock += (double) st->hop;
	st->speed = s;
}

/*
 * Output frames from the start of a loop wrap to the ideal time of the loop start: the cross-fade, then a margin of
 * STR_LOOP_MARGIN source frames in which only the new pass plays, so an attack that begins just before the loop start
 * (the refined attack start lies up to 16 frames before the true one) is not caught in the cross-fade.
 */
static int64_t str_loop_lead (const str_state *st, double s)
{
	return (int64_t) st->loop_fade + str_round ((double) STR_LOOP_MARGIN / s);
}

/*
 * Which boundary, if any, falls before the next frame (kind and the ideal output time of the new stream's
 * first frame in *best_t). Changes nothing: it looks at the state as it would be after the step to the
 * next frame.
 */
static int str_pick (const str_state *st, double s, double *best_t)
{
	const int hop = st->hop;
	int kind = STR_KIND_NONE;
	double t, xi = st->xi, apos = st->apos, tclock = st->tclock, horizon;

	if (st->kframe > 0) {
		xi += (double) hop * st->speed;
		apos += (double) hop * s;
		tclock += (double) hop;
	} else if (tclock < (double) st->q_next) {
		/* the first frame of a stream comes a little after its ideal start: carry the ideal clock there at the old speed */
		xi += st->speed * ((double) st->q_next - tclock);
		tclock = (double) st->q_next;
	}
	horizon = tclock + (double) hop;
	*best_t = 1.0e300;
	if (st->seg + 1 < st->seg_count) {
		int pre = st->marks[st->seg + 1] - st->starts[st->seg + 1];
		t = tclock + ((double) st->marks[st->seg + 1] - xi) / s - (double) pre;
		if (t <= horizon) {
			kind = STR_KIND_SEG;
			*best_t = t;
		}
	}
	if (st->has_loop && xi < (double) st->loop_end) {
		if (st->loop_chain && s == st->loop_speed && s == st->speed) {
			/* every pass is timed from the first: pass k starts at loop_T + k * P, nothing carried from pass to pass */
			t = (double) (st->loop_T + str_round ((double) (st->loop_end - st->loop_start) / s) - str_loop_lead (st, s));
		} else {
			double bl = (double) st->loop_end - (double) str_loop_lead (st, s) * s;
			t = tclock + ((bl > xi) ? (bl - xi) / s : 0.0);
		}
		if (t <= horizon && t <= *best_t) {
			kind = STR_KIND_LOOP;
			*best_t = t;
		}
	}
	t = tclock + ((xi < (double) st->frames) ? ((double) st->frames - xi) / s : 0.0);
	if (t <= horizon && t <= *best_t) {
		kind = STR_KIND_END;
		*best_t = t;
	}
	return kind;
}

/* Make whatever the output needs at n_out: the next frame, or a boundary and the frames around it. */
static void str_gen (str_state *st)
{
	const double s = st->speed_pending;
	int kind;
	double best_t;
	int64_t out_b, limit;
	int fade = 0, first = 1;

	kind = str_pick (st, s, &best_t);
	if (s != st->speed) st->loop_chain = 0; /* a speed change since the wrap: the pass is no longer on the fixed period */
	if (st->kframe > 0) {
		str_advance (st, s);
	} else {
		if (st->tclock < (double) st->q_next) {
			st->xi += st->speed * ((double) st->q_next - st->tclock);
			st->tclock = (double) st->q_next;
		}
		st->speed = s;
	}

	if (kind == STR_KIND_NONE) {
		str_place (st, 0, 0, -1);
		return;
	}

	out_b = str_round (best_t);
	if (out_b < st->q_next) out_b = st->q_next;
	if (out_b < st->n_out) out_b = st->n_out;
	if (kind == STR_KIND_SEG) fade = STR_FADE;
	if (kind == STR_KIND_LOOP) fade = st->loop_fade;
	if (kind == STR_KIND_END) {
		str_clear_range (st, out_b, 2048);
		limit = out_b;
	} else {
		str_retro_fade (st, out_b, fade);
		/* earlier frames reach past the fade; the old stream has nothing there */
		str_clear_range (st, out_b + fade, 1536);
		limit = out_b + fade;
	}
	while (st->q_next < limit) {
		if (!first) str_advance (st, s);
		first = 0;
		str_place (st, out_b, fade, (kind == STR_KIND_END) ? out_b : -1);
	}
	if (kind == STR_KIND_SEG) {
		int nseg = st->seg + 1;
		int p = st->marks[nseg] - st->starts[nseg];
		str_start_stream (st, nseg, (int64_t) st->starts[nseg], out_b, best_t, (double) st->marks[nseg] - (double) p * s,
			st->ea_start, st->ea_len, out_b, STR_FADE);
	} else if (kind == STR_KIND_LOOP) {
		int64_t lead = str_loop_lead (st, s);
		int64_t p0 = st->loop_start - str_round ((double) lead * s);
		if (p0 < 0) p0 = 0;
		str_start_stream (st, str_seg_of (st, p0), p0, out_b, best_t, (double) st->loop_start - (double) lead * s,
			out_b, st->loop_fade, 0, 0);
		st->looped = 1;
		st->loop_chain = 1;
		st->loop_T = out_b + lead;
		st->loop_speed = s;
	} else {
		st->ended = 1;
		st->end_out = out_b;
		st->q_next = out_b;
	}
}

/* Restart at source frame p: clean ring, first frame exactly at p. */
static void str_restart (str_state *st, int64_t p, int fade_in)
{
	int len = fade_in ? STR_FADE : 0;
	int seg;
	memset (st->acc, 0, sizeof (st->acc));
	memset (st->pos_acc, 0, sizeof (st->pos_acc));
	memset (st->w_acc, 0, sizeof (st->w_acc));
	st->n_out = 0;
	st->ended = 0;
	st->end_out = 0;
	st->looped = 0;
	st->loop_chain = 0;
	st->audio_last = 0;
	st->fb_pos = p;
	st->fb_q = 0;
	if (p >= st->frames) {
		st->ended = 1;
		st->q_next = 0;
		return;
	}
	seg = str_seg_of (st, p);
	if (len > 0) {
		/* an attack at the seek point must stay exact: end the ramp before it */
		int64_t o;
		o = st->marks[seg];
		if (o - p > -32 && o - p < len + STR_FADE_GUARD) len = (int) ((o - p - STR_FADE_GUARD > 0) ? o - p - STR_FADE_GUARD : 0);
		if (seg + 1 < st->seg_count) {
			o = st->marks[seg + 1];
			if (o - p > -32 && o - p < len + STR_FADE_GUARD) len = (int) ((o - p - STR_FADE_GUARD > 0) ? o - p - STR_FADE_GUARD : 0);
		}
	}
	str_start_stream (st, seg, p, 0, 0.0, (double) p, 0, len, 0, 0);
}

static void str_init (str_state *st, const float *src, const float *mono, const int32_t *starts, const int32_t *marks,
	int seg_count, int64_t frames, int channels, int rate)
{
	memset (st, 0, sizeof (str_state));
	st->src = src;
	st->mono = mono;
	st->starts = starts;
	st->marks = marks;
	st->seg_count = seg_count;
	st->frames = frames;
	st->channels = channels;
	st->rate = rate;
	st->g_main = 1.0;
	st->t_main = 1.0;
	st->speed_pending = 1.0;
	st->speed = 1.0;
	st->loop_fade = rate / 100;
	if (st->loop_fade > 512) st->loop_fade = 512;
	if (st->loop_fade < 1) st->loop_fade = 1;
	str_make_windows (st);
	str_restart (st, 0, 0);
}

/* ------------------------------------------------------------- queries -- */

static int64_t str_position (const str_state *st)
{
	int64_t slot, pos;
	if (st->ended && st->n_out >= st->end_out) return st->frames;
	slot = st->n_out & STR_RING_MASK;
	if (st->w_acc[slot] > 1.0e-6) {
		pos = str_round (st->pos_acc[slot] / st->w_acc[slot]);
	} else {
		pos = st->fb_pos + (st->n_out - st->fb_q);
	}
	if (st->looped && st->has_loop) {
		if (pos < st->loop_start) pos = st->loop_start;
		if (pos > st->loop_end) pos = st->loop_end;
	}
	if (pos < 0) pos = 0;
	if (pos > st->frames) pos = st->frames;
	return pos;
}

/*
 * The ideal clock as a source position (double): within a constant speed it advances by exactly the speed per output
 * frame, equals the seek frame after a seek, and in a loop wraps at the loop end on the pass timing. Unlike
 * str_position it carries no WSOLA shift and no attack lead.
 */
static double str_timeline (const str_state *st)
{
	double n = (double) st->n_out, x;
	if (st->ended && st->n_out >= st->end_out) return (double) st->frames;
	x = st->xi + st->speed * (n - st->tclock);
	if (st->has_loop && st->looped) {
		/* the stream that began the new pass starts its line a cross-fade before the loop start: continue the old pass until then */
		if (n < (double) st->loop_T) x += (double) (st->loop_end - st->loop_start);
		if (x < (double) st->loop_start) x = (double) st->loop_start;
		if (x > (double) st->loop_end) x = (double) st->loop_end;
	}
	if (x < 0.0) x = 0.0;
	if (x > (double) st->frames) x = (double) st->frames;
	return x;
}

static int str_at_end (const str_state *st)
{
	return st->ended && st->n_out >= st->end_out;
}

/* ------------------------------------------------------------- settings -- */

static void str_set_overlap (str_state *st, int four)
{
	st->ov4_pending = four ? 1 : 0;
	if (st->kframe == 0 && st->n_out == 0) {
		st->ov4 = st->ov4_pending;
		st->hop = st->ov4 ? 256 : 512;
	}
}

static void str_set_loop (str_state *st, int64_t from, int64_t to)
{
	st->has_loop = 1;
	st->loop_chain = 0;
	st->loop_start = from;
	st->loop_end = to;
	st->looped = 0;
}

static void str_clear_loop (str_state *st)
{
	st->loop_chain = 0;
	st->has_loop = 0;
	st->looped = 0;
}

/* -------------------------------------------------------------- render -- */

/* Write `frames' interleaved float32 frames; silence once the source has ended. */
static void str_render (str_state *st, float *out, int64_t frames)
{
	int64_t done = 0;
	const int ch = st->channels;
	st->audio_last = 0;
	while (done < frames) {
		int64_t n = frames - done, i;
		if (!st->ended) {
			while (!st->ended && st->q_next <= st->n_out) str_gen (st);
		}
		if (st->ended && st->n_out >= st->end_out) {
			memset (out + done * ch, 0, (size_t) ((frames - done) * ch) * sizeof (float));
			st->n_out += frames - done;
			done = frames;
			break;
		}
		if (st->ended) {
			if (n > st->end_out - st->n_out) n = st->end_out - st->n_out;
		} else if (n > st->q_next - st->n_out) {
			n = st->q_next - st->n_out;
		}
		for (i = 0; i < n; i++) {
			int64_t slot = (st->n_out + i) & STR_RING_MASK;
			int c;
			if (st->comp) {
				if (st->mix_ramp > 0) {
					st->g_main += (st->t_main - st->g_main) / (double) st->mix_ramp;
					st->g_comp += (st->t_comp - st->g_comp) / (double) st->mix_ramp;
					st->mix_ramp--;
					if (st->mix_ramp == 0) {
						st->g_main = st->t_main;
						st->g_comp = st->t_comp;
					}
				}
				for (c = 0; c < ch; c++) {
					out[(done + i) * ch + c] = (float) (st->g_main * st->acc[c][slot] + st->g_comp * st->acc[ch + c][slot]);
					st->acc[c][slot] = 0.0;
					st->acc[ch + c][slot] = 0.0;
				}
			} else {
				for (c = 0; c < ch; c++) {
					out[(done + i) * ch + c] = (float) st->acc[c][slot];
					st->acc[c][slot] = 0.0;
				}
			}
			st->pos_acc[slot] = 0.0;
			st->w_acc[slot] = 0.0;
		}
		st->n_out += n;
		done += n;
		st->audio_last += n;
	}
	/* the frame due now is made at the next call (so a new speed reaches it), except the one that ends the source */
	if (!st->ended && st->q_next <= st->n_out) {
		double t;
		if (str_pick (st, st->speed_pending, &t) == STR_KIND_END) str_gen (st);
	}
}

/* Output frames until the next frame boundary, where a new speed takes effect (0 when it takes effect at once). */
static int64_t str_frames_to_speed_point (const str_state *st)
{
	if (st->ended) return 0;
	return (st->q_next > st->n_out) ? st->q_next - st->n_out : 0;
}

static int64_t str_output_count (const str_state *st) { return st->n_out; }

/*
 * Stretch `comp' (as many frames and channels as the source; NULL for none) in lockstep with the source: the same
 * positions, windows and fades, so the two never drift apart. Output frames already in the ring when it is set lack
 * the companion (at most STR_FRAME of them); after a seek it is whole at once.
 */
static void str_set_companion (str_state *st, const float *comp)
{
	int c;
	if (comp == NULL) {
		for (c = st->channels; c < 2 * st->channels && c < STR_MAX_CHANNELS; c++) memset (st->acc[c], 0, sizeof (st->acc[0]));
	}
	st->comp = comp;
}

/*
 * Output = main_gain * source + comp_gain * companion while a companion is set, reached over a ramp of loop_fade
 * frames (10 ms) from the gains in use; with no companion the gains are taken at once and the source plays as it is.
 */
static void str_set_mix (str_state *st, double main_gain, double comp_gain)
{
	st->t_main = main_gain;
	st->t_comp = comp_gain;
	if (st->comp == NULL) {
		st->g_main = main_gain;
		st->g_comp = comp_gain;
		st->mix_ramp = 0;
	} else {
		st->mix_ramp = st->loop_fade;
	}
}

static int str_mix_ramp_left (const str_state *st) { return st->mix_ramp; }

static int64_t str_audio_in_last_render (const str_state *st) { return st->audio_last; }

#endif
