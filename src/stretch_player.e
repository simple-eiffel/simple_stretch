note
	description: "[
		Random-access, pull-style time stretch for a player. The player keeps
		its own position; each `render' call writes the next output frames
		(interleaved float32) and advances. Speed 0.25 to 2.0, pitch kept.

		What a client can rely on:
		- Rendering in any chunk sizes gives the same samples as one big call.
		- `set_speed' takes effect at the next frame boundary inside `render'
		  (at most 512 output frames later; `frames_to_speed_change' says how
		  many), with no click.
		- `seek' restarts there: the first output frame comes from that source
		  frame, after a 64-frame fade-in (none when an attack sits within 72
		  frames, so the attack stays exact).
		- `source_position' is the source frame that the next output frame
		  corresponds to, exact to within 1 frame (where the audio content is);
		  `timeline_position' is the smooth ideal-clock position for a cursor.
		- A loop wraps from its end to its start with a cross-fade of at most
		  10 milliseconds; the source position stays inside the loop.
		- After the end of the source (no loop) `render' writes silence.
		- A companion (`set_companion': a second track of the same length,
		  a drum stem, say) is stretched in lockstep with the source: the
		  same positions, windows and fades, so the two never drift apart.
		  The output is then `main_gain' times the source plus
		  `companion_gain' times the companion; `set_mix' moves to new gains
		  over 10 milliseconds, so a switch has no gap and no click. With
		  the first gains (1 and 0) the output is the source's, sample for
		  sample. The companion only follows: the attacks and the
		  similarity search come from the source alone.

		The player reads the memory of the source and of the companion
		directly: do not change their samples while the player uses them.
	]"
	author: "Larry Rix"

class
	STRETCH_PLAYER

inherit
	STRETCH_KERNELS

create
	make

feature {NONE} -- Initialization

	make (a_source: STRETCH_SOURCE)
			-- A player at the start of `a_source' at speed 1.
		require
			source_analyzed: a_source.is_analyzed
		do
			source := a_source
			speed := 1.0
			main_gain := 1.0
			create state.make (c_state_size)
			c_init (state.item, a_source.data.item, a_source.mono.item, a_source.segment_starts.item,
				a_source.segment_marks.item, a_source.segment_count, a_source.frames.to_integer_64,
				a_source.channels, a_source.sample_rate)
		ensure
			source_set: source = a_source
			at_start: source_position = 0
			nothing_rendered: output_frames_rendered = 0
			speed_one: speed = 1.0
			no_loop: not has_loop
			half_overlap: not overlap_four
			no_companion: companion = Void
			source_only: main_gain = 1.0 and companion_gain = 0.0
		end

feature -- Access

	source: STRETCH_SOURCE
			-- What is played.

	speed: REAL_64
			-- The speed last set: 1 is original, 0.5 is half as fast.

	overlap_four: BOOLEAN
			-- Is the quality setting of 75 percent overlap (hop 256) chosen? Default is 50 percent (hop 512).

	source_position: INTEGER
			-- The source frame that the next output frame corresponds to; `source'.`frames' at the end.
		do
			Result := c_position (state.item).to_integer_32
		ensure
			in_source: Result >= 0 and Result <= source.frames
		end

	timeline_position: REAL_64
			-- The song position of the next output frame on the ideal clock, in source frames, for a cursor or a count-in.
			-- Within a constant speed it advances by exactly `speed' per output frame; right after `seek' it is the seek
			-- frame exactly; in a loop it follows the timing of each pass and wraps at `loop_end'. It never jumps with the
			-- WSOLA shift. It differs from `source_position' (where the audio content is) by at most
			-- 512 * D + 256 + 64 + 2 frames, where D is the largest |1 - speed| used since the last seek (the attack lead built under an
			-- earlier speed lasts until the next attack; at most 834 frames in the whole range 0.25 to 2.0), except during a loop cross-fade (the last 10 milliseconds of a pass plus 64 source frames, where the content position mixes two places).
		do
			Result := c_timeline (state.item)
		ensure
			in_source: Result >= 0.0 and Result <= source.frames
			inside_loop_after_wrap: (has_loop and loop_wrapped) implies (Result >= loop_start and Result <= loop_end)
		end

	loop_wrapped: BOOLEAN
			-- Has the loop wrapped since it was set or since the last seek?
		do
			Result := c_loop_wrapped (state.item)
		end

	output_frames_rendered: INTEGER_64
			-- Output frames written since creation or the last `seek' (silence after the end included).
		do
			Result := c_output_count (state.item)
		ensure
			not_negative: Result >= 0
		end

	last_render_audio_frames: INTEGER
			-- Frames of the last `render' call that are music; the rest is silence after the end.
		do
			Result := c_audio_in_last_render (state.item).to_integer_32
		ensure
			not_negative: Result >= 0
		end

	frames_to_speed_change: INTEGER
			-- Output frames to render until the next frame boundary, where a new speed takes effect.
		do
			Result := c_frames_to_speed_point (state.item).to_integer_32
		ensure
			within_a_frame: Result >= 0 and Result <= 1024
		end

	is_at_end: BOOLEAN
			-- Has the end of the source been rendered, with no loop to wrap into?
		do
			Result := c_at_end (state.item)
		end

feature -- Loop

	has_loop: BOOLEAN
			-- Is a loop set?

	loop_start: INTEGER
			-- First source frame of the loop.

	loop_end: INTEGER
			-- Source frame after the last one of the loop.

	loop_crossfade_frames: INTEGER
			-- Length of the cross-fade at the wrap: 10 milliseconds, at most 512 frames.
		do
			Result := (source.sample_rate // 100).min (512).max (1)
		ensure
			at_most_ten_milliseconds: Result * 100 <= source.sample_rate or Result = 1
		end

feature -- Companion

	companion: detachable STRETCH_SOURCE
			-- A second track stretched in lockstep with `source' (a drum stem, say); Void when none.

	main_gain: REAL_64
			-- Gain of `source' in the output while a companion is set (1 at first).

	companion_gain: REAL_64
			-- Gain of `companion' in the output (0 at first).

	mix_ramp_left: INTEGER
			-- Output frames left until `main_gain' and `companion_gain' are reached (0 when they are).
		do
			Result := c_mix_ramp_left (state.item)
		ensure
			within_a_fade: Result >= 0 and Result <= loop_crossfade_frames
		end

	set_companion (a_companion: STRETCH_SOURCE)
			-- Stretch `a_companion' in lockstep with `source' and mix it in at `companion_gain'. It need not be analyzed.
			-- Output frames already made when it is set lack it (at most 1,024 of them); after a seek it is whole at once.
		require
			same_frames: a_companion.frames = source.frames
			same_channels: a_companion.channels = source.channels
			same_rate: a_companion.sample_rate = source.sample_rate
			room: source.channels <= Max_companion_channels
		do
			companion := a_companion
			c_set_companion (state.item, a_companion.data.item)
		ensure
			companion_set: companion = a_companion
			gains_kept: main_gain = old main_gain and companion_gain = old companion_gain
		end

	remove_companion
			-- Play `source' alone again, as it is.
		do
			companion := Void
			c_set_companion (state.item, default_pointer)
		ensure
			no_companion: companion = Void
		end

	set_mix (a_main, a_companion: REAL_64)
			-- Output `a_main' times `source' plus `a_companion' times `companion' (1 and 0: the source; 0 and 1: the companion;
			-- 1 and -1: the source less the companion), reached over `loop_crossfade_frames' output frames from the gains in
			-- use. Without a companion the gains are taken at once and `source' plays as it is.
		require
			main_valid: a_main.abs <= Maximum_gain
			companion_valid: a_companion.abs <= Maximum_gain
		do
			main_gain := a_main
			companion_gain := a_companion
			c_set_mix (state.item, a_main, a_companion)
		ensure
			gains_set: main_gain = a_main and companion_gain = a_companion
			ramp_with_companion: companion /= Void implies mix_ramp_left = loop_crossfade_frames
			at_once_without: companion = Void implies mix_ramp_left = 0
		end

feature -- Change

	set_speed (a_speed: REAL_64)
			-- Play at `a_speed' times the original speed from the next frame boundary on.
		require
			speed_valid: a_speed >= Minimum_speed and a_speed <= Maximum_speed
		do
			speed := a_speed
			c_set_speed (state.item, a_speed)
		ensure
			speed_set: speed = a_speed
		end

	set_overlap_four (a_on: BOOLEAN)
			-- Choose 75 percent overlap (better on sustained sounds, about twice the time) or the default 50 percent.
			-- Takes effect at the next seek or the next attack segment.
		do
			overlap_four := a_on
			c_set_overlap (state.item, a_on)
		ensure
			overlap_set: overlap_four = a_on
		end

	seek (a_frame: INTEGER)
			-- Restart cleanly at source frame `a_frame'.
		require
			frame_valid: a_frame >= 0 and a_frame <= source.frames
		do
			c_restart (state.item, a_frame.to_integer_64, True)
		ensure
			at_frame: source_position = a_frame
			timeline_at_frame: timeline_position = a_frame
			counter_reset: output_frames_rendered = 0
		end

	set_loop (a_start, a_end: INTEGER)
			-- Wrap from source frame `a_end' back to `a_start' while rendering.
			-- A loop set behind the current position is ignored until a seek puts the position before its end.
		require
			start_valid: a_start >= 0
			end_valid: a_end <= source.frames
			long_enough: a_end - a_start >= Minimum_loop_frames
		do
			has_loop := True
			loop_start := a_start
			loop_end := a_end
			c_set_loop (state.item, a_start.to_integer_64, a_end.to_integer_64)
		ensure
			loop_set: has_loop and loop_start = a_start and loop_end = a_end
		end

	clear_loop
			-- Play on to the end of the source.
		do
			has_loop := False
			loop_start := 0
			loop_end := 0
			c_clear_loop (state.item)
		ensure
			no_loop: not has_loop
		end

	render (a_target: POINTER; a_frame_count: INTEGER)
			-- Write the next `a_frame_count' output frames, interleaved float32, to `a_target'.
		require
			count_not_negative: a_frame_count >= 0
			target_given: a_frame_count > 0 implies a_target /= default_pointer
		do
			c_render (state.item, a_target, a_frame_count.to_integer_64)
		ensure
			counted: output_frames_rendered = old output_frames_rendered + a_frame_count
			audio_fits: last_render_audio_frames <= a_frame_count
		end

feature -- Constants

	Minimum_speed: REAL_64 = 0.25
			-- Slowest speed.

	Maximum_speed: REAL_64 = 2.0
			-- Fastest speed.

	Minimum_loop_frames: INTEGER = 4096
			-- Shortest loop.

	Max_companion_channels: INTEGER = 4
			-- Most channels a source can have and still take a companion (the engine holds 8 channels in all).

	Maximum_gain: REAL_64 = 4.0
			-- Largest gain, either sign, of the source or the companion.

feature {NONE} -- Implementation

	state: MANAGED_POINTER
			-- The engine state (Clib/simple_stretch.h).

invariant
	speed_valid: speed >= Minimum_speed and speed <= Maximum_speed
	loop_valid: has_loop implies (loop_start >= 0 and loop_end <= source.frames and loop_end - loop_start >= Minimum_loop_frames)
	companion_matches: attached companion as al_companion implies (al_companion.frames = source.frames and al_companion.channels = source.channels)
	gains_valid: main_gain.abs <= Maximum_gain and companion_gain.abs <= Maximum_gain

end
