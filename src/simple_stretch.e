note
	description: "[
		Facade of simple_stretch: factories for the time-stretch classes.
		Change the playback speed from 0.25 to 2.0 times and keep the pitch,
		for a practice player: a STRETCH_SOURCE holds a decoded song and finds
		its attacks once; a STRETCH_PLAYER renders it in pull-style chunks with
		seek, speed changes and a loop; STRETCH_OFFLINE stretches a whole song.
	]"
	author: "Larry Rix"

class
	SIMPLE_STRETCH

feature -- Sources

	new_source (a_channels, a_sample_rate, a_frames: INTEGER): STRETCH_SOURCE
			-- A silent source.
		require
			channels_valid: a_channels >= 1 and a_channels <= {STRETCH_SOURCE}.Max_channels
			rate_positive: a_sample_rate > 0
			frames_not_negative: a_frames >= 0
			frames_fit: a_frames.to_integer_64 * a_channels <= {STRETCH_SOURCE}.Max_samples.to_integer_64
		do
			create Result.make (a_channels, a_sample_rate, a_frames)
		ensure
			shape_set: Result.channels = a_channels and Result.sample_rate = a_sample_rate and Result.frames = a_frames
		end

	new_source_from_pointer (a_source: POINTER; a_channels, a_sample_rate, a_frames: INTEGER): STRETCH_SOURCE
			-- A source holding a copy of `a_frames' interleaved float32 frames read from `a_source'.
		require
			source_given: a_frames > 0 implies a_source /= default_pointer
			channels_valid: a_channels >= 1 and a_channels <= {STRETCH_SOURCE}.Max_channels
			rate_positive: a_sample_rate > 0
			frames_not_negative: a_frames >= 0
			frames_fit: a_frames.to_integer_64 * a_channels <= {STRETCH_SOURCE}.Max_samples.to_integer_64
		do
			create Result.make_from_pointer (a_source, a_channels, a_sample_rate, a_frames)
		ensure
			shape_set: Result.channels = a_channels and Result.sample_rate = a_sample_rate and Result.frames = a_frames
		end

feature -- Players

	new_player (a_source: STRETCH_SOURCE): STRETCH_PLAYER
			-- A player at the start of `a_source'.
		require
			source_analyzed: a_source.is_analyzed
		do
			create Result.make (a_source)
		ensure
			source_set: Result.source = a_source
		end

	new_offline: STRETCH_OFFLINE
			-- A whole-song stretcher.
		do
			create Result
		end

	stretched (a_source: STRETCH_SOURCE; a_speed: REAL_64): STRETCH_SOURCE
			-- `a_source' at `a_speed' as a new source (not analyzed).
		require
			source_analyzed: a_source.is_analyzed
			source_not_empty: a_source.frames > 0
			speed_valid: a_speed >= {STRETCH_PLAYER}.Minimum_speed and a_speed <= {STRETCH_PLAYER}.Maximum_speed
		local
			l_offline: STRETCH_OFFLINE
		do
			create l_offline
			Result := l_offline.stretch (a_source, a_speed)
		ensure
			same_shape: Result.channels = a_source.channels and Result.sample_rate = a_source.sample_rate
		end

end
