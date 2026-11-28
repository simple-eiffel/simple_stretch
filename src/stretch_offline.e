note
	description: "[
		Whole-song stretch: a new STRETCH_SOURCE of the whole song at one
		speed. It is a STRETCH_PLAYER rendering everything, so offline and
		player output are the same samples.
	]"
	author: "Larry Rix"

class
	STRETCH_OFFLINE

feature -- Stretch

	stretch (a_source: STRETCH_SOURCE; a_speed: REAL_64): STRETCH_SOURCE
			-- `a_source' played at `a_speed' (0.5 is half as fast), pitch kept, from its first frame to its last.
		require
			source_analyzed: a_source.is_analyzed
			source_not_empty: a_source.frames > 0
			speed_valid: a_speed >= {STRETCH_PLAYER}.Minimum_speed and a_speed <= {STRETCH_PLAYER}.Maximum_speed
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_capacity, l_produced, l_chunk: INTEGER
			l_frame_bytes: INTEGER
		do
			create l_player.make (a_source)
			l_player.set_speed (a_speed)
			l_capacity := (a_source.frames / a_speed).ceiling + 4096
			l_frame_bytes := a_source.channels * 4
			create l_buffer.make (l_capacity * l_frame_bytes)
			from
			until
				l_player.is_at_end or l_produced >= l_capacity
			loop
				l_chunk := (l_capacity - l_produced).min (Chunk_frames)
				l_player.render (l_buffer.item.plus (l_produced * l_frame_bytes), l_chunk)
				l_produced := l_produced + l_player.last_render_audio_frames
			end
			create Result.make_from_pointer (l_buffer.item, a_source.channels, a_source.sample_rate, l_produced)
		ensure
			result_not_empty: Result.frames > 0
			same_shape: Result.channels = a_source.channels and Result.sample_rate = a_source.sample_rate
			length_close: (Result.frames - a_source.frames / a_speed).abs <= 2.0
		end

feature {NONE} -- Constants

	Chunk_frames: INTEGER = 8192
			-- Frames rendered per call.

end
