# Changelog

All notable changes to simple_stretch.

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
