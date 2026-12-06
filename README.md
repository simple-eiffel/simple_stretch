# simple_stretch

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Eiffel](https://img.shields.io/badge/Eiffel-25.02-blue.svg)](https://www.eiffel.org/)
[![Design by Contract](https://img.shields.io/badge/DbC-enforced-orange.svg)]()

Time stretch for Eiffel: change the playback speed of a song from 0.25 to 2.0 times and keep the pitch. It was built
for the drum-practice player of simple_drums (decision D-004: the stretch is its own reusable library), so it works
the way a player needs: the whole song sits in memory, the player pulls the next chunk of output whenever the sound
card asks, and it can seek, change speed and loop without a click.

The method is WSOLA (waveform-similarity overlap-add) with cuts at drum attacks, from spike S1. An attack is copied
once at its original speed and is never stretched, doubled or smeared; the music between attacks is stretched.

Part of the [Simple Eiffel](https://github.com/simple-eiffel) ecosystem. Version 0.2.0.

## Status

**Development.** All 19 tests of 0.2.0 pass on Windows and on Linux (WSL Ubuntu); the 18 tests of 0.1.0 passed on
macOS (arm64, Mac Mini M4), and 0.2.0 there is still to run. The C is plain C99 with an SSE2 fast path guarded by compiler macros; arm64 runs the plain loops and
gives the same marks bit for bit (identity at speed 1.0, chunk independence, every hit copied exactly). The pass marks are listed below with their real numbers. The tally is 86 PASS, 4 ACCEPTED, 0 FAIL: the four accepted marks are limits of the onset-counting detector that Larry accepted on 2026-11-28 (below).

## What each class is for

| Class | Use it to |
|---|---|
| `STRETCH_SOURCE` | hold a whole decoded song: interleaved float32 frames in a `MANAGED_POINTER` (the layout of `AUDIO_FLOAT_BUFFER.data` in simple_audio and of `DSP_SIGNAL` in simple_dsp). `analyze` finds the attacks once (about 20 milliseconds for 240 seconds). |
| `STRETCH_PLAYER` | play a source in pull style: `set_speed`, `seek`, `render (pointer, frames)`, `source_position` (where the audio content is), `timeline_position` (the smooth ideal-clock position for a cursor or a count-in), `set_loop`, `clear_loop`, `is_at_end`. A **companion** (`set_companion`: a second track as long as the source, a drum stem, say) is stretched in lockstep and mixed in with `set_mix (main_gain, companion_gain)`, reached over 10 milliseconds: 1 and 0 is the source, 0 and 1 the companion, 1 and -1 the source less the companion. |
| `STRETCH_OFFLINE` | stretch a whole song to a new source. It is a player rendering everything, so the samples are the same as the player's. |
| `SIMPLE_STRETCH` | facade with a factory for each of the above. |

simple_stretch does not depend on simple_audio or simple_dsp; it only agrees with them on the memory layout, so a
player can pass pointers between the three.

Frames and channels count from **0** (a frame is a position in time); onset numbers count from **1** (a list index).

## Quick start

```eiffel
local
    l_source: STRETCH_SOURCE
    l_player: STRETCH_PLAYER
do
    -- l_pointer holds l_frames interleaved float32 frames (for example the data of a decoded buffer)
    create l_source.make_from_pointer (l_pointer, 2, 44100, l_frames)
    l_source.analyze                    -- once per song; run it off the playback thread

    create l_player.make (l_source)
    l_player.set_speed (0.75)           -- 75 percent speed, pitch unchanged
    l_player.seek (l_source.sample_rate * 30)

    -- in the audio callback, whenever the card wants 512 frames:
    l_player.render (l_output_pointer, 512)
    show (l_player.source_position)     -- the source frame that the next output frame corresponds to

    l_player.set_loop (bar_3_frame, bar_5_frame)    -- wraps with a cross-fade of at most 10 milliseconds

    -- 0.2.0: a drum stem of the same song, stretched in lockstep with it
    l_player.set_companion (l_drum_stem)            -- as many frames and channels as l_source
    l_player.set_mix (1.0, -1.0)                    -- the song without its drums, reached over 10 ms
end
```

```eiffel
-- Whole song to a new source, for export or for a quick listen:
l_slow := (create {STRETCH_OFFLINE}).stretch (l_source, 0.5)
```

## What a player can rely on

- **Chunk independence.** Rendering in any chunk sizes (1 to 4,096 frames tested) gives the same bytes as one call.
- **Speed changes** (`set_speed`, 0.25 to 2.0) take effect at the next frame boundary inside `render`, at most 512
  output frames (11.6 milliseconds at 44,100 hertz) later, with no click. `frames_to_speed_change` says how many frames
  are left until that boundary, so a caller that needs the change at an exact place can render up to it first.
- **Seek** restarts cleanly: the first output frame comes from that source frame, after a 64-frame fade-in (no
  fade-in when an attack sits within 72 frames, so the attack stays exact). `source_position` is the seek frame right away.
- **`source_position`** is the source frame the next output frame corresponds to, exact to within 1 frame (the content position; it carries the WSOLA shift).
- **`timeline_position`** (REAL_64, source frames) follows the ideal clock: within a constant speed it advances by exactly the speed per output frame (error 1e-10 in the tests), it is exactly the seek frame after a seek, it wraps at the loop end on each pass's timing, and it never jumps with the WSOLA shift. It lies in 0 .. frames and inside the loop after a wrap. It differs from `source_position` by at most 512 x D + 256 + 64 + 2 frames, D being the largest |1 - speed| used since the last seek (the attack lead built under an earlier speed lasts until the next attack; at most 834 frames over the range 0.25 to 2.0), except during a loop cross-fade.
- **Loop**: the end wraps to the start with a cross-fade of at most 10 milliseconds. The cross-fade is made *before* the
  loop end (the old audio fades out over the last 10 milliseconds of the loop, the new audio fades in from 10 milliseconds
  before the loop start), so nothing beyond the loop end is played and the reported position stays inside the loop.
  A loop must be at least 4,096 frames long.
- **End**: after the end of the source (no loop) `render` writes silence and `is_at_end` is true;
  `last_render_audio_frames` says how much of the last call was music.
- **Quality setting**: `set_overlap_four (True)` chooses 75 percent overlap (hop 256) instead of 50 percent (hop 512).
  It costs about twice the time and takes effect at the next seek or the next attack segment.

## How the speed compares with a real-time need

One 240-second stereo 44,100 hertz song, finalized code with contracts on (`ec.sh test`), median of 5 runs, Windows:

| Work | Time | Times real time | Mark |
|---|---|---|---|
| `analyze` | 0.021 seconds | 11,200 | limit 0.5 seconds: PASS |
| Render all of it at 0.5 (480 seconds of output) | 0.853 seconds | 562 | limit 4 seconds: PASS |
| Render all of it at 1.0 | 0.418 seconds | 575 | limit 2 seconds: PASS |
| Render at 0.5, 75 percent overlap | 1.715 seconds | 280 | no mark |
| Render at 1.0, 75 percent overlap | 0.847 seconds | 284 | no mark |

S1 ran at 0.11 times real time in pure Eiffel. Every per-sample loop (the energy pass, the correlation search, the
windowed overlap-add) is now inline C in `Clib/simple_stretch.h`; the correlation search is float32 SSE2 on x86-64.

## Pass marks, with real numbers

All numbers come from `tools/logs/windows_run.txt` (the same run on WSL is in `tools/logs/wsl_run.txt`, with the same
results except the timings). The material is the synthetic groove of S1, generated inside the tests: 16 bars of kick,
snare and hi-hat at 100 beats per minute plus one bar of 440 hertz, 1,799,280 frames, 129 attacks.

| Mark | Result | Verdict |
|---|---|---|
| 1 a, length within 5 ms of input / speed, at 0.25 0.5 0.75 1.0 1.25 1.5 2.0 | 0.000 ms at all seven | PASS |
| 1 b, 440 hertz within 1 percent | 439.93 439.95 439.98 440.00 440.02 440.05 440.05 | PASS |
| 1 c, onset count equals the input's (129) | 0.25: 129. 0.5: 129. 0.75: 129. 1.0: 129. 1.25: 127. 1.5: 123. 2.0: 113 | PASS at 0.25, 0.5, 0.75, 1.0; **ACCEPTED (counting-detector limit; Larry 2026-11-28; mark A confirms every hit)** at 1.25, 1.5, 2.0 |
| 1 d, mean rise time at most 1.5 times the input's (2.152 ms) | 1.282 1.370 1.274 1.434 1.274 1.319 1.342 ms | PASS |
| 2, speed 1.0 equals the input to 1e-6 (report) | largest difference 0 (every sample), including near the 129 joins | PASS |
| 3, chunk independence, random chunks of 1 to 4,096 | bit-identical at 0.5 (1,739 chunks), 0.75 (1,135 chunks), and 0.6 with 75 percent overlap | PASS |
| 4, `source_position` within 1 frame, 100 or more checkpoints | 150 checkpoints per speed, worst 0.500 at 0.5, 0.492 at 0.75, 0.492 at 1.25 (and 0.492 with 75 percent overlap) | PASS |
| 5, first attack after a seek within 2 ms of the implied time | 13 seeks per speed, worst 0.091 ms at 0.5, 0.023 at 0.75, 0.023 at 1.25, 0.000 at 1.0; position equals the seek frame every time | PASS |
| 6, speed change 0.5 to 0.75 to 1.0 at frame boundaries; each part's input read from `timeline_position` (Larry 2026-11-28) | 5 runs, no jump above the input's 1.236; total length off by 0.006, 0.006, 0.000, 0.006, 0.006 ms (limit 5) | PASS |
| 7, 2-bar loop, 10 passes | at 0.5, 0.75, 1.0: 160 onsets = 10 times 16, largest jump 1.195 (input 1.236), position always inside. At 1.25: 150 onsets (jump and position pass) | PASS at 0.5, 0.75, 1.0; **ACCEPTED (counting-detector limit; Larry 2026-11-28; mark A confirms every hit)** at 1.25 (onsets only) |
| 8, 240 seconds: analyze at most 0.5 s; render at 0.5 at most 4 s; at 1.0 at most 2 s | 0.021 s; 0.853 s; 0.418 s | PASS |
| T, `timeline_position` (new, fixed 2026-11-28) | advance minus speed x N at most 1e-6 over 300 random chunks at 0.5, 0.75, 1.25 (largest 0 and 1.16e-10), monotone; 1,000 checkpoints (600 without a loop, 400 with a loop and 8 wraps) across speed changes at frame boundaries and seeks: largest distance to the ideal clock 0.333 frames (no loop) and 0.509 (loop), limit the speed; bound to `source_position` never exceeded | PASS |
| 9, Windows and WSL, all tests pass | 19 of 19 on both (0.2.0); 18 of 18 on macOS arm64 (0.1.0) | PASS |
| 10, companion (new in 0.2.0) | a companion at the first gains leaves the song as it was, through speeds, a seek and a loop wrap (10a); the companion alone, a copy of the song, gives the song sample for sample (10b); the song less its copy is silence, peak 0 (10c); a switch ramps linearly over 441 frames, largest difference from the ideal ramp 2.5e-9 (10d); a companion set while playing is whole 1,024 frames later, difference 0 (10e); removed again, the song as it was (10f) | PASS |

### Marks 1 c (1.25, 1.5, 2.0) and 7 (1.25) are accepted

Larry accepted these on 2026-11-28 as a limit of the counting detector: they stay measured and printed with the same numbers, reported as
`ACCEPTED`, and tallied apart from PASS and FAIL. Mark A below shows that every generated hit is copied exactly and on time at those speeds.
The mark counts attacks with S1's own energy-flux detector (a 256-frame block fires when its energy is more than 3 times the mean of the
8 blocks before it). 16 of the groove's 128 attacks after the first have a flux ratio below 4 in the input itself (weakest 2.86; quiet
hi-hats right after a kick tail). Time-compressing a decaying tail puts the louder part of the tail into the 8 blocks before the hat, so the
same attacks measure lower in the output: 2 fall below 3 at 1.25, 6 at 1.5, 16 at 2.0 (`test_onset_margins`), and the detector finds 127,
123 and 113 attacks.

### Mark 6 now reads the timeline

`source_position` carries the WSOLA shift (each frame sits within plus or minus 256 frames of its nominal place), so two readings of it at
frame boundaries made run 2 miss by 8.821 ms. Larry agreed that each part's input is measured from `timeline_position` instead. The limit
stays 5 ms and the five runs keep their seeds: the differences are now 0.006 ms at most.

### Attacks copied exactly, and where the finder puts an attack

`test_attacks_copied_exactly` takes the generator's own hit list (128 hits, not the detector's) and compares the first 88 frames
of each hit with the output within plus or minus 88 frames (2 ms) of round (hit / speed); the error is the largest difference
over the window divided by the hit's own peak. After the changes below, all 128 hits are within 1e-3 (error 0) at every speed
0.25 to 2.0, the largest timing shift being 6 frames (at 0.25; 2, 1, 0, 0, 1, 1 at the other speeds). In a 2-bar loop at 0.5, 0.75,
1.0 and 1.25 over 20 passes (320 hits each) all hits are within 1e-3, the largest shift is 2 frames, and the same hit moves 0 frames
between pass 1 and pass 20. (Before: 98 to 126 of 128 per speed, and 44 of 160 in the loop.)

`test_attack_localization`: the refined attack position against the true hit frame. Drum groove: all 128 found, worst 2 frames,
median 0 (limit 44 = 1 ms). Five sounds the finder was not designed on (a tom with a 3 ms ramp, a click, a bass note with a 2 ms
ramp, a noise burst, all over a quiet three-note pad): 10 of 10 found, worst 32 frames, median 0. A brush with a 6 ms linear ramp
(reported, no mark): 28 and 86 frames, because a gradual attack's 10 percent point lies inside the ramp.

### Changes from spike S1 and why

- **Attack position found from the signal** (marks A and 5). S1's refined position was the steepest 32-frame energy rise, up to 42
  frames before and 236 after the true start. The unstretched pre-roll then moved each hit by (hit - mark) x (1 / speed - 1)
  frames. Now, after the S1 detection, the start is refined on a 16-frame envelope (hop 8): the floor is the median of the
  512 frames before the steepest rise, the peak the highest value in the 256 after; walking back from the peak, the start is the
  first window above floor + 10 percent of (peak - floor), a dip shorter than 8 windows (a zero crossing of a low note) being
  bridged; inside that window the start is the first step that is 10 percent of the largest step in the next 32 frames. Where
  the file starts within 512 frames the floor is zero. No constant is tied to a sound: 10 percent is the usual definition of where
  a rise begins, the windows are fractions of a millisecond, and every threshold is relative to the signal's own floor and peak.
  How it was kept general: the fraction was chosen on the drum groove alone (0.1, 0.2 and 0.3 were tried; 0.1 is the textbook
  value); the bridging of low-note dips and the sample step were added after a second material (`new_other`: a tom, a click,
  a bass note, a noise burst and a brush over a pad, written after the constants were set) showed errors of 200 frames on the
  low notes; the second material has no drum of the groove in it. No real music is available in the repository, so this is not
  proof on real music.
- **Loop passes timed from the ideal clock** (mark A, loop). S1 had no loops. The first version timed the wrap from the nominal
  frame position, which lags the ideal time (about 38 frames per pass at 1.25, 341 after ten passes). Now pass k starts exactly
  loop_T + k x round ((loop_end - loop_start) / speed); the cross-fade (10 ms at most) ends 64 source frames before the loop start,
  so an attack just before the loop start is not caught in it. A speed change inside a loop makes the next wrap fall back to
  timing from the ideal position.
- **`timeline_position`** (new): the ideal clock as a REAL_64, for a cursor and a count-in. Two defects found while checking it were fixed: a wrap timed on the fixed period after a speed change inside the pass, and a speed change that reached a stream's first frame after its ideal start.
- **Seek next to an attack** keeps the attack exact: no fade-in when an attack mark lies within 32 frames before the seek frame
  or within 72 after.
- **Pre-roll 192 and mask 128 before the attack** (S1: 128 and 8; mark 5), **attack placement** (mark 5) and the **float32 SSE2
  similarity search with a relative 1e-6 margin** (speed, identity at 1.0), as before.

The WSOLA parameters are S1's: frame 1,024, hop 512, search plus or minus 256, similarity on every second frame, 64-frame
fades, Hann window.

## A known property to design around

Inside a segment the stretched music runs slightly *ahead* of the ideal time line: the first frame after an attack is
copied 1:1 for 512 frames, so the position lead is `(512 - pre-roll) x (1 - speed)` frames (160 frames at 0.5).
`source_position` reports where the audio really is. A speed change therefore makes "input consumed / speed" differ from
the output length by up to about 3 milliseconds for the 0.5 to 0.75 to 1.0 sequence of mark 6, and more for larger jumps
(the lead at 0.25 is 240 frames).

## Listening files

The tests write nothing outside `EIFGENs` unless asked. To write the files for listening (no mark; judge by ear),
run the test executable from the repository root with the argument `wavs`:

```
/d/prod/ec.sh test -config simple_stretch.ecf -target simple_stretch_tests
./EIFGENs/simple_stretch_tests/F_code/simple_stretch.exe wavs
```

This writes `tools/out/groove_input.wav` and `groove_025.wav`, `groove_050.wav`, `groove_075.wav`, `groove_100.wav`,
`groove_150.wav` (32-bit float WAV, 44,100 hertz, stereo; about 140 megabytes in all). `tools/out/` is in `.gitignore`.

## Building and testing

```
/d/prod/ec.sh check -config simple_stretch.ecf -target simple_stretch_tests    # quick type check
/d/prod/ec.sh run   -config simple_stretch.ecf -target simple_stretch_tests    # build, finalize, run
MSYS_NO_PATHCONV=1 wsl.exe -e bash /mnt/d/prod/ec_linux.sh run -config /mnt/d/prod/simple_stretch/simple_stretch.ecf -target simple_stretch_tests
```

The test run takes about 30 seconds. Only ISE base, simple_testing and inline C (`Clib/*.h`, static functions, no
mutable statics, no `.c` files) are used. Void-safe, SCOOP-compatible, contracts on every exported feature.

## Files

- `src/`: `stretch_source.e`, `stretch_player.e`, `stretch_offline.e`, `simple_stretch.e`, `stretch_kernels.e` (the inline C bridge)
- `Clib/simple_stretch.h` (the engine), `Clib/stretch_probe.h` and `Clib/stretch_timer.h` (measurements for the tests)
- `testing/`: `lib_tests.e`, `test_app.e`, `stretch_groove.e` (the synthetic material), `stretch_probe.e`, `stretch_wav.e` (float WAV writer)
- `tools/logs/`: `windows_run.txt`, `wsl_run.txt`, `wavs_run.txt`

## License

MIT License, see `LICENSE`.
