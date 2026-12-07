# Changelog

All notable changes to simple_stretch.

## 0.2.1 - 2026-12-07

### Fixed
- `STRETCH_SOURCE.make` no longer zeroes its samples a second time: `MANAGED_POINTER.make` already gives zeroed
  memory (calloc) without touching it. The second pass touched every page, 41 to 63 ms for 4 minutes of stereo under
  WSL, inside simple_drums' playback turn when a drum stem is attached; opening that stem now takes 0.3 ms on Windows
  and 5.5 ms on Linux.

## 0.2.0 - 2026-12-04

A companion track stretched in lockstep, for drums solo and drums muted in simple_drums (step 3c).

### Added
- `STRETCH_PLAYER.set_companion`, `remove_companion`, `companion`: a second source with as many frames and channels
  (at most 4) as the player's source, stretched with the same positions, windows and fades, so the two never drift
  apart. The attacks and the similarity search still come from the source alone. Output frames already made when it
  is set lack it (at most 1,024); after a seek it is whole at once.
- `STRETCH_PLAYER.set_mix (main, companion)`, `main_gain`, `companion_gain`, `mix_ramp_left`: the output is
  main times the source plus companion times the companion, reached over the loop cross-fade length (10 ms) with no
  gap. With the first gains (1 and 0) the output is the source's, sample for sample. Constants
  `Max_companion_channels` (4) and `Maximum_gain` (4.0).
- The engine (`Clib/simple_stretch.h`): `str_set_companion`, `str_set_mix`, `str_mix_ramp_left`; the companion's
  channels sit in the overlap-add ring after the source's.
- Pass marks 10a to 10f: a companion at the first gains leaves the song as it was; the companion alone, a copy of the
  song, gives the song sample for sample; the song less its copy is exact silence; a switch ramps linearly over 441
  frames (largest difference from the ideal 2.5e-9); a companion set while playing is whole 1,024 frames later; removed
  again, the song as it was. 19 tests, 86 PASS, 4 ACCEPTED, 0 FAIL.
- Windows, Linux (WSL) and macOS (arm64): 19 of 19, 86 PASS, 4 ACCEPTED, 0 FAIL, the same marks on all three
  (10d 2.47e-9, 10e 0).

## 0.1.0 - 2026-11-28

First release. The streaming, random-access form of spike S1 (WSOLA time stretch with cuts at attacks) for the
simple_drums practice player (decision D-004).

### Added
- `STRETCH_SOURCE`: a whole song as interleaved float32 frames in a `MANAGED_POINTER`; `analyze` (S1's energy-flux onset
  detector in C, then the segment cuts), `onset_count`, `onset_frame`, `item`, `put`, `duration`, `data`, `mono`.
- `STRETCH_PLAYER`: pull-style rendering with `set_speed` (0.25 to 2.0), `seek`, `render`, `source_position`,
  `output_frames_rendered`, `last_render_audio_frames`, `frames_to_speed_change`, `set_loop`, `clear_loop`,
  `is_at_end`, `set_overlap_four`.
- `STRETCH_OFFLINE`: the whole song at one speed, through a player.
- `SIMPLE_STRETCH`: facade with factories.
- The engine in `Clib/simple_stretch.h`: every per-sample loop (onset energy pass, float32 SSE2 correlation search,
  windowed overlap-add, fades) in inline C; static functions only, no mutable statics.
- 18 tests (84 pass marks: 80 PASS, 4 ACCEPTED, 0 FAIL) with a synthetic groove generated in the test; `wavs` argument writes listening files.

- `STRETCH_PLAYER.timeline_position` (REAL_64) and `loop_wrapped`: the smooth ideal-clock song position for a cursor and a count-in
  (exact advance of speed per output frame, exactly the seek frame after a seek, wraps at the loop end on the pass timing, never jumps
  with the WSOLA shift). `source_position` is unchanged. New marks T: advance 1e-6, monotone, 1,000 checkpoints within one output frame
  of the ideal clock across speed changes, seeks and loop wraps, and the documented bound to `source_position`.

### Changed from spike S1 (forced by the pass marks)
- Attack positions are refined to the start of the attack (16-frame envelope, 10 percent point above the median floor, then the
  first 10 percent step); all 128 hits of the groove are found within 2 frames. Every hit is copied exactly at every speed.
- Loop passes are timed from the ideal clock (no drift between passes); the cross-fade ends 64 source frames before the loop start.
- A seek next to an attack keeps the attack exact (no fade-in).
- Segment starts are placed so the attack, not the segment start, lands on the ideal output time.
- Pre-roll 192 and input mask 128 before the attack (S1: 128 and 8).
- Float32 similarity search; a candidate must beat the best by a relative 1e-6.

### Measured
- 240-second stereo song: analyze 0.021 seconds; render at 0.5 in 0.853 seconds (562 times real time); at 1.0 in 0.418 seconds.
- Speed 1.0 reproduces the input exactly (largest difference 0).
- Position within 0.5 frame; chunk-independent to the byte.

### Accepted limits (Larry 2026-11-28)
- Onset count (mark 1 c) at 1.25, 1.5 and 2.0 and in the loop at 1.25 (mark 7): a limit of the counting detector, which loses quiet
  attacks in compressed tails (`test_onset_margins`); mark A confirms every hit is copied exactly and on time. Reported as ACCEPTED, tallied apart.
- Mark 6 now measures each part's input from `timeline_position`, not `source_position` (agreed with Larry); limit still 5 ms, same seeds.

### Not done
- macOS (arm64): 18 of 18, 80 PASS, 4 ACCEPTED, 0 FAIL, the same marks as Windows and WSL.
