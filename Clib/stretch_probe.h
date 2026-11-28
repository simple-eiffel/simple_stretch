/*
 * stretch_probe.h - measurement kernels for the tests of simple_stretch
 * (testing/stretch_probe.e). Not used by the library classes. Pure functions,
 * no mutable statics.
 */
#ifndef STRETCH_PROBE_H
#define STRETCH_PROBE_H

#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdint.h>

/* Largest absolute difference between consecutive samples of any channel. */
static double stp_max_jump (const float *x, int64_t frames, int channels)
{
	double worst = 0.0;
	int64_t i;
	int c;
	for (i = 1; i < frames; i++) {
		for (c = 0; c < channels; c++) {
			double d = fabs ((double) x[i * channels + c] - (double) x[(i - 1) * channels + c]);
			if (d > worst) worst = d;
		}
	}
	return worst;
}

/* Largest absolute difference over all samples of `frames' frames. */
static double stp_max_diff_all (const float *a, const float *b, int64_t frames, int channels)
{
	double worst = 0.0;
	int64_t i, n = frames * channels;
	for (i = 0; i < n; i++) {
		double d = fabs ((double) a[i] - (double) b[i]);
		if (d > worst) worst = d;
	}
	return worst;
}

/* Largest absolute difference at frames farther than `radius' from every join (sorted). */
static double stp_max_diff_away (const float *a, const float *b, int64_t frames, int channels,
	const int32_t *joins, int join_count, int radius)
{
	double worst = 0.0;
	int64_t i;
	int c, j = 0;
	for (i = 0; i < frames; i++) {
		int is_close = 0;
		while (j < join_count && (int64_t) joins[j] + radius < i) j++;
		if (j < join_count && (int64_t) joins[j] - radius <= i) is_close = 1;
		if (is_close) continue;
		for (c = 0; c < channels; c++) {
			double d = fabs ((double) a[i * channels + c] - (double) b[i * channels + c]);
			if (d > worst) worst = d;
		}
	}
	return worst;
}

static double stp_env (const float *m, int64_t k)
{
	double sum = 0.0;
	int i;
	for (i = 0; i < 32; i++) {
		double v = (double) m[k * 16 + i];
		sum += v * v;
	}
	return sqrt (sum / 32.0);
}

/* Mean 10-to-90-percent rise time of the attacks, in milliseconds (S1 measurement). */
static double stp_mean_rise_ms (const float *m, int64_t count, int rate, const int32_t *onsets, int n_onsets)
{
	int64_t n = (count - 32) / 16, k, lo, hi, peak_k, t90, t10;
	double *env, peak, total = 0.0;
	int i;
	if (n < 1 || n_onsets < 1) return 0.0;
	env = (double *) malloc ((size_t) n * sizeof (double));
	if (env == NULL) return 0.0;
	for (k = 0; k < n; k++) env[k] = stp_env (m, k);
	for (i = 0; i < n_onsets; i++) {
		lo = ((int64_t) onsets[i] - 256) / 16;
		if (lo < 0) lo = 0;
		hi = ((int64_t) onsets[i] + 1500) / 16;
		if (hi > n - 1) hi = n - 1;
		peak = 0.0;
		peak_k = lo;
		for (k = lo; k <= hi; k++) {
			if (env[k] > peak) {
				peak = env[k];
				peak_k = k;
			}
		}
		t90 = lo;
		while (!(t90 >= peak_k || env[t90] >= 0.9 * peak)) t90++;
		t10 = t90;
		while (!(t10 <= lo || env[t10] < 0.1 * peak)) t10--;
		total += (double) ((t90 - t10) * 16) * 1000.0 / (double) rate;
	}
	free (env);
	return total / (double) n_onsets;
}

/* Frequency from interpolated positive-going zero crossings in from .. to (S1 measurement). */
static double stp_zero_crossing_hz (const float *m, int64_t from, int64_t to, int rate)
{
	int64_t i;
	int n = 0;
	double t, first = 0.0, last = 0.0;
	for (i = from; i < to; i++) {
		if (m[i - 1] < 0.0f && m[i] >= 0.0f) {
			t = (double) (i - 1) + (-(double) m[i - 1]) / ((double) m[i] - (double) m[i - 1]);
			if (n == 0) first = t;
			last = t;
			n++;
		}
	}
	if (n >= 3) return (double) (n - 1) * (double) rate / (last - first);
	return 0.0;
}

/* 1 when the two byte ranges are equal. */
static int stp_same (const void *a, const void *b, int64_t bytes)
{
	return memcmp (a, b, (size_t) bytes) == 0;
}

/* Largest absolute sample value. */
static double stp_peak (const float *x, int64_t count)
{
	double worst = 0.0;
	int64_t i;
	for (i = 0; i < count; i++) {
		double v = fabs ((double) x[i]);
		if (v > worst) worst = v;
	}
	return worst;
}

/*
 * First frame in near - radius .. near + radius where the mono signal reaches a quarter of the
 * largest absolute value in that range: a stable "start of the attack" that does not depend
 * on block alignment, used to compare the timing of the same attack in two signals.
 */
static int64_t stp_attack_start (const float *m, int64_t count, int64_t near_frame, int radius)
{
	int64_t lo = near_frame - radius, hi = near_frame + radius, i;
	double peak = 0.0;
	if (lo < 0) lo = 0;
	if (hi > count - 1) hi = count - 1;
	for (i = lo; i <= hi; i++) {
		double v = fabs ((double) m[i]);
		if (v > peak) peak = v;
	}
	for (i = lo; i <= hi; i++) {
		if (fabs ((double) m[i]) >= 0.25 * peak) return i;
	}
	return lo;
}

/*
 * The largest ratio, over the blocks around `pos', of a 256-frame block's energy to the mean energy of the 8 blocks
 * before it: the number the onset detector compares with 3 (and with 0.0001 absolute).
 */
static double stp_flux_ratio_near (const float *m, int64_t count, int64_t pos)
{
	int64_t b0 = pos / 256, b, from, j;
	double best = 0.0;
	for (b = b0 - 1; b <= b0 + 2; b++) {
		double base = 0.0, e = 0.0;
		if (b < 1 || (b + 1) * 256 > count) continue;
		from = (b - 8 > 0) ? b - 8 : 0;
		for (j = from; j < b; j++) {
			int64_t k;
			double sum = 0.0;
			for (k = 0; k < 256; k++) sum += (double) m[j * 256 + k] * (double) m[j * 256 + k];
			base += sum / 256.0;
		}
		base /= (double) (b - from);
		for (j = 0; j < 256; j++) e += (double) m[b * 256 + j] * (double) m[b * 256 + j];
		e /= 256.0;
		if (base > 0.0 && e / base > best) best = e / base;
	}
	return best;
}

#endif
