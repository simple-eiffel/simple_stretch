/*
 * stretch_timer.h - a monotonic clock in seconds, for the speed measurements of
 * testing/lib_tests.e. No mutable statics.
 */
#ifndef STRETCH_TIMER_H
#define STRETCH_TIMER_H

#ifdef _WIN32
#include <windows.h>
static double stretch_now_seconds (void) {
	LARGE_INTEGER f, c;
	QueryPerformanceFrequency (&f);
	QueryPerformanceCounter (&c);
	return (double) c.QuadPart / (double) f.QuadPart;
}
#else
#include <time.h>
static double stretch_now_seconds (void) {
	struct timespec ts;
	clock_gettime (CLOCK_MONOTONIC, &ts);
	return (double) ts.tv_sec + 1e-9 * (double) ts.tv_nsec;
}
#endif

#endif
