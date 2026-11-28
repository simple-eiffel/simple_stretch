note
	description: "[
		The synthetic test material of spike S1, generated here so the tests
		need no files: 16 bars of a drum groove at 100 beats per minute (kick,
		snare, closed hi-hat; 105,840 frames per bar at 44,100 Hz) followed by
		one bar of a 440 Hz sine. Also a ramp source whose sample value encodes
		its own frame number, and a long song made by repeating the groove.
	]"
	author: "Larry Rix"

class
	STRETCH_GROOVE

inherit
	DOUBLE_MATH

feature -- Sources

	new_groove: STRETCH_SOURCE
			-- Stereo, 44,100 Hz, 17 bars (1,799,280 frames), not analyzed.
		local
			l_bar, l_step, l_at, i, l_eighth: INTEGER
		do
			create Result.make (2, Rate, (Groove_bars + 1) * Bar_frames)
			target := Result
			seed := 12345
			create hit_frames.make (140)
			create hit_names.make (140)
			l_eighth := Bar_frames // 8
			from l_bar := 0 until l_bar >= Groove_bars loop
				from l_step := 0 until l_step >= 8 loop
					l_at := l_bar * Bar_frames + l_step * l_eighth
					if l_step = 0 or l_step = 4 or l_step = 5 then
						add_kick (l_at)
						hit_names.extend ("kick+hat")
					elseif l_step = 2 or l_step = 6 then
						add_snare (l_at)
						hit_names.extend ("snare+hat")
					else
						hit_names.extend ("hat")
					end
					hit_frames.extend (l_at)
					add_hat (l_at)
					l_step := l_step + 1
				end
				l_bar := l_bar + 1
			end
			from i := 0 until i >= Bar_frames loop
				l_at := Groove_bars * Bar_frames + i
				Result.put ((0.5 * sine (2.0 * Pi * 440.0 * i / Rate) * (i / 221).min (1.0)).truncated_to_real, l_at, 0)
				Result.put (Result.item (l_at, 0), l_at, 1)
				i := i + 1
			end
		ensure
			shape: Result.channels = 2 and Result.sample_rate = Rate and Result.frames = (Groove_bars + 1) * Bar_frames
			not_analyzed: not Result.is_analyzed
		end

	new_ramp (a_frames: INTEGER): STRETCH_SOURCE
			-- Stereo source: channel 0 holds frame / 2^22, channel 1 half of that, so a sample says which frame it came from.
		require
			frames_valid: a_frames > 0 and a_frames < 8000000
		local
			i: INTEGER
		do
			create Result.make (2, Rate, a_frames)
			from i := 0 until i >= a_frames loop
				Result.put ((i / Ramp_scale).truncated_to_real, i, 0)
				Result.put ((0.5 * i / Ramp_scale).truncated_to_real, i, 1)
				i := i + 1
			end
		ensure
			shape: Result.channels = 2 and Result.frames = a_frames
		end

	new_song (a_groove: STRETCH_SOURCE; a_seconds: INTEGER): STRETCH_SOURCE
			-- `a_seconds' of music made by repeating `a_groove' (same shape), not analyzed.
		require
			groove_given: a_groove.frames > 0
			seconds_valid: a_seconds > 0
			fits: a_seconds.to_integer_64 * a_groove.sample_rate * a_groove.channels <= {STRETCH_SOURCE}.Max_samples.to_integer_64
		local
			l_frames, l_at, l_take, l_frame_bytes: INTEGER
		do
			l_frames := a_seconds * a_groove.sample_rate
			create Result.make (a_groove.channels, a_groove.sample_rate, l_frames)
			l_frame_bytes := a_groove.channels * 4
			from l_at := 0 until l_at >= l_frames loop
				l_take := (l_frames - l_at).min (a_groove.frames)
				Result.data.item.plus (l_at * l_frame_bytes).memory_copy (a_groove.data.item, l_take * l_frame_bytes)
				l_at := l_at + l_take
			end
		ensure
			length: Result.frames = a_seconds * a_groove.sample_rate
		end

feature -- Other material (timbres the attack finder was not designed on)

	new_other: STRETCH_SOURCE
			-- Twelve hits, 0.5 s apart, cycling through five sounds unlike the drums: a tom with a 3 ms ramp, a click, a bass
			-- note with a 2 ms ramp, a noise burst and a brush with a 6 ms ramp; under all of them a quiet three-note pad.
			-- `other_hit_frames' says where each starts. Not analyzed.
		local
			i, k, l_at, l_len, l_kind: INTEGER
			t, l_env, l_v: REAL_64
		do
			create Result.make (2, Rate, 4410 + 12 * 22050)
			target := Result
			seed := 777
			create other_hit_frames.make (12)
			from i := 0 until i >= Result.frames loop
				t := i / Rate
				l_v := 0.03 * (sine (2.0 * Pi * 220.0 * t) + sine (2.0 * Pi * 277.2 * t) + sine (2.0 * Pi * 329.6 * t))
				Result.put (l_v.truncated_to_real, i, 0)
				Result.put (l_v.truncated_to_real, i, 1)
				i := i + 1
			end
			from k := 0 until k >= 12 loop
				l_at := 4410 + k * 22050
				other_hit_frames.extend (l_at)
				l_kind := k \\ 5
				l_len := 17640
				from i := 0 until i >= l_len or else l_at + i >= Result.frames loop
					t := i / Rate
					inspect l_kind
					when 0 then
						l_env := (i / 132).min (1.0) * exp (- t / 0.12)
						l_v := 0.7 * l_env * sine (2.0 * Pi * 110.0 * t)
					when 1 then
						if i < 2 then
							l_v := 0.8 * (1 - 2 * i)
						else
							l_v := 0.6 * exp (- t / 0.002) * sine (2.0 * Pi * 6000.0 * t)
						end
					when 2 then
						l_env := (i / 88).min (1.0) * exp (- t / 0.25)
						l_v := 0.7 * l_env * sine (2.0 * Pi * 60.0 * t)
					when 3 then
						l_v := 0.5 * noise * exp (- t / 0.02)
					else
						l_env := (i / 264).min (1.0) * exp (- t / 0.05)
						l_v := 0.5 * noise * l_env
					end
					mix (l_at + i, l_v, l_v)
					i := i + 1
				end
				k := k + 1
			end
		ensure
			shape: Result.channels = 2 and Result.frames = 4410 + 12 * 22050
		end

	other_hit_frames: ARRAYED_LIST [INTEGER]
			-- The frame where `new_other' starts each of its twelve hits.
		attribute
			create Result.make (1)
		end

feature -- Hits placed by the generator

	hit_frames: ARRAYED_LIST [INTEGER]
			-- The frame where `new_groove' placed each hit (kick, snare or none, always with a hat), in order.
		attribute
			create Result.make (1)
		end

	hit_names: ARRAYED_LIST [STRING]
			-- What was placed at each of `hit_frames'.
		attribute
			create Result.make (1)
		end

feature -- Constants

	Rate: INTEGER = 44100
			-- Sample rate.

	Bar_frames: INTEGER = 105840
			-- Frames per bar.

	Groove_bars: INTEGER = 16
			-- Bars of drums before the 440 Hz bar.

	Ramp_scale: REAL_64 = 4194304.0
			-- Divisor of the ramp: a power of two, so every ramp value is exact in float32.

feature {NONE} -- Implementation

	target: STRETCH_SOURCE
			-- The source being written.
		attribute
			create Result.make (1, 1, 0)
		end

	seed: INTEGER_64
			-- State of the noise generator.

	noise: REAL_64
			-- Next white noise value in -1 .. 1.
		do
			seed := (seed * 1103515245 + 12345) \\ 2147483648
			Result := seed / 1073741824.0 - 1.0
		ensure
			in_range: Result >= -1.0 and Result <= 1.0
		end

	add_kick (a_at: INTEGER)
			-- Pitched sine sweep with fast decay, centered.
		require
			at_valid: a_at >= 0
		local
			i, l_len: INTEGER
			t, l_phase, l_v: REAL_64
		do
			l_len := (0.35 * Rate).rounded
			from i := 0 until i >= l_len or else a_at + i >= target.frames loop
				t := i / Rate
				l_phase := l_phase + 2.0 * Pi * (50.0 + 110.0 * exp (- t / 0.03)) / Rate
				l_v := 0.9 * exp (- t / 0.09) * sine (l_phase + 1.2)
				mix (a_at + i, l_v, l_v)
				i := i + 1
			end
		end

	add_snare (a_at: INTEGER)
			-- Noise burst plus 190 Hz tone, centered.
		require
			at_valid: a_at >= 0
		local
			i, l_len: INTEGER
			t, l_v: REAL_64
		do
			l_len := (0.25 * Rate).rounded
			from i := 0 until i >= l_len or else a_at + i >= target.frames loop
				t := i / Rate
				l_v := 0.5 * noise * exp (- t / 0.05) + 0.4 * sine (2.0 * Pi * 190.0 * t) * exp (- t / 0.06)
				mix (a_at + i, l_v, l_v)
				i := i + 1
			end
		end

	add_hat (a_at: INTEGER)
			-- Closed hi-hat: differenced (high-passed) noise, short decay, panned left.
		require
			at_valid: a_at >= 0
		local
			i, l_len: INTEGER
			t, l_prev, l_cur, l_v: REAL_64
		do
			l_len := (0.06 * Rate).rounded
			from i := 0 until i >= l_len or else a_at + i >= target.frames loop
				t := i / Rate
				l_cur := noise
				l_v := 0.25 * (l_cur - l_prev) * 0.5 * exp (- t / 0.012)
				l_prev := l_cur
				mix (a_at + i, l_v * 0.7, l_v)
				i := i + 1
			end
		end

	mix (a_at: INTEGER; a_left, a_right: REAL_64)
			-- Add into the target, clamped.
		require
			at_valid: a_at >= 0 and a_at < target.frames
		do
			target.put ((target.item (a_at, 0) + a_left).max (-1.0).min (1.0).truncated_to_real, a_at, 0)
			target.put ((target.item (a_at, 1) + a_right).max (-1.0).min (1.0).truncated_to_real, a_at, 1)
		end

end
