note
	description: "[
		Measurements for the tests of simple_stretch, in C (Clib/stretch_probe.h)
		so that millions of samples take milliseconds: largest jump between
		samples, largest difference between two sources, 10-to-90 percent rise
		time, zero-crossing frequency, start of an attack, byte equality.
	]"
	author: "Larry Rix"

class
	STRETCH_PROBE

feature -- Measurements

	max_jump (a_source: STRETCH_SOURCE): REAL_64
			-- Largest absolute difference between consecutive samples of any channel.
		do
			Result := c_max_jump (a_source.data.item, a_source.frames, a_source.channels)
		ensure
			not_negative: Result >= 0.0
		end

	max_difference (a_one, a_two: STRETCH_SOURCE): REAL_64
			-- Largest absolute difference between samples, over the shorter of the two lengths.
		require
			same_channels: a_one.channels = a_two.channels
		do
			Result := c_max_diff_all (a_one.data.item, a_two.data.item, a_one.frames.min (a_two.frames), a_one.channels)
		ensure
			not_negative: Result >= 0.0
		end

	max_difference_away_from (a_one, a_two: STRETCH_SOURCE; a_joins: MANAGED_POINTER; a_join_count, a_radius: INTEGER): REAL_64
			-- Largest absolute difference at frames more than `a_radius' away from every join (int32 frames, sorted).
		require
			same_channels: a_one.channels = a_two.channels
			radius_not_negative: a_radius >= 0
			joins_fit: a_joins.count >= a_join_count * 4
		do
			Result := c_max_diff_away (a_one.data.item, a_two.data.item, a_one.frames.min (a_two.frames), a_one.channels,
				a_joins.item, a_join_count, a_radius)
		ensure
			not_negative: Result >= 0.0
		end

	mean_rise_ms (a_source: STRETCH_SOURCE): REAL_64
			-- Mean 10-to-90-percent rise time of the attacks of an analyzed source, in milliseconds.
		require
			analyzed: a_source.is_analyzed
		do
			Result := c_mean_rise_ms (a_source.mono.item, a_source.frames, a_source.sample_rate,
				a_source.onsets_data.item, a_source.onset_count)
		ensure
			not_negative: Result >= 0.0
		end

	zero_crossing_hz (a_source: STRETCH_SOURCE; a_from, a_to: INTEGER): REAL_64
			-- Frequency of the mono mix between frames `a_from' and `a_to', from interpolated zero crossings.
		require
			analyzed: a_source.is_analyzed
			range_valid: a_from >= 1 and a_from < a_to and a_to <= a_source.frames
		do
			Result := c_zero_crossing_hz (a_source.mono.item, a_from, a_to, a_source.sample_rate)
		ensure
			not_negative: Result >= 0.0
		end

	attack_start (a_source: STRETCH_SOURCE; a_near, a_radius: INTEGER): INTEGER
			-- First frame within `a_radius' of `a_near' that reaches a quarter of the largest value there.
		require
			analyzed: a_source.is_analyzed
			near_valid: a_near >= 0 and a_near < a_source.frames
			radius_not_negative: a_radius >= 0
		do
			Result := c_attack_start (a_source.mono.item, a_source.frames, a_near, a_radius).to_integer_32
		ensure
			in_source: Result >= 0 and Result < a_source.frames
		end

	flux_ratio_near (a_source: STRETCH_SOURCE; a_frame: INTEGER): REAL_64
			-- The energy-flux ratio around `a_frame' that the onset detector compares with 3.
		require
			analyzed: a_source.is_analyzed
			frame_valid: a_frame >= 0 and a_frame < a_source.frames
		do
			Result := c_flux_ratio_near (a_source.mono.item, a_source.frames, a_frame)
		ensure
			not_negative: Result >= 0.0
		end

	same_samples (a_one, a_two: STRETCH_SOURCE): BOOLEAN
			-- Do the two sources hold exactly the same bytes?
		do
			Result := a_one.channels = a_two.channels and a_one.frames = a_two.frames
				and c_same (a_one.data.item, a_two.data.item, a_one.frames.to_integer_64 * a_one.channels * 4)
		end

	same_bytes (a_one, a_two: MANAGED_POINTER; a_count: INTEGER): BOOLEAN
			-- Are the first `a_count' bytes equal?
		require
			count_fits: a_count >= 0 and a_count <= a_one.count and a_count <= a_two.count
		do
			Result := c_same (a_one.item, a_two.item, a_count.to_integer_64)
		end

	now: REAL_64
			-- Seconds on a monotonic clock.
		external "C inline use %"stretch_timer.h%""
		alias "return (EIF_REAL_64) stretch_now_seconds ();"
		end

feature {NONE} -- C

	c_max_jump (a_data: POINTER; a_frames, a_channels: INTEGER): REAL_64
		external "C inline use %"stretch_probe.h%""
		alias "return (EIF_REAL_64) stp_max_jump ((const float *) $a_data, (int64_t) $a_frames, (int) $a_channels);"
		end

	c_max_diff_all (a_one, a_two: POINTER; a_frames, a_channels: INTEGER): REAL_64
		external "C inline use %"stretch_probe.h%""
		alias "return (EIF_REAL_64) stp_max_diff_all ((const float *) $a_one, (const float *) $a_two, (int64_t) $a_frames, (int) $a_channels);"
		end

	c_max_diff_away (a_one, a_two: POINTER; a_frames, a_channels: INTEGER; a_joins: POINTER; a_join_count, a_radius: INTEGER): REAL_64
		external "C inline use %"stretch_probe.h%""
		alias "[
			return (EIF_REAL_64) stp_max_diff_away ((const float *) $a_one, (const float *) $a_two, (int64_t) $a_frames,
				(int) $a_channels, (const int32_t *) $a_joins, (int) $a_join_count, (int) $a_radius);
		]"
		end

	c_mean_rise_ms (a_mono: POINTER; a_frames, a_rate: INTEGER; a_onsets: POINTER; a_count: INTEGER): REAL_64
		external "C inline use %"stretch_probe.h%""
		alias "[
			return (EIF_REAL_64) stp_mean_rise_ms ((const float *) $a_mono, (int64_t) $a_frames, (int) $a_rate,
				(const int32_t *) $a_onsets, (int) $a_count);
		]"
		end

	c_zero_crossing_hz (a_mono: POINTER; a_from, a_to, a_rate: INTEGER): REAL_64
		external "C inline use %"stretch_probe.h%""
		alias "return (EIF_REAL_64) stp_zero_crossing_hz ((const float *) $a_mono, (int64_t) $a_from, (int64_t) $a_to, (int) $a_rate);"
		end

	c_attack_start (a_mono: POINTER; a_frames, a_near, a_radius: INTEGER): INTEGER_64
		external "C inline use %"stretch_probe.h%""
		alias "return (EIF_INTEGER_64) stp_attack_start ((const float *) $a_mono, (int64_t) $a_frames, (int64_t) $a_near, (int) $a_radius);"
		end

	c_flux_ratio_near (a_mono: POINTER; a_frames, a_frame: INTEGER): REAL_64
		external "C inline use %"stretch_probe.h%""
		alias "return (EIF_REAL_64) stp_flux_ratio_near ((const float *) $a_mono, (int64_t) $a_frames, (int64_t) $a_frame);"
		end

	c_same (a_one, a_two: POINTER; a_bytes: INTEGER_64): BOOLEAN
		external "C inline use %"stretch_probe.h%""
		alias "return (EIF_BOOLEAN) stp_same ($a_one, $a_two, (int64_t) $a_bytes);"
		end

end
