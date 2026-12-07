note
	description: "[
		A whole decoded song in memory: interleaved float32 frames in a
		MANAGED_POINTER (the layout of simple_audio's AUDIO_FLOAT_BUFFER.data
		and of simple_dsp's DSP_SIGNAL, so a client can pass pointers between
		them). `analyze' finds the attacks once; players and the offline
		stretcher need an analyzed source.

		Numbering: frames and channels count from 0 (a frame is a position in
		time); onsets count from 1 (a list index).
	]"
	author: "Larry Rix"

class
	STRETCH_SOURCE

inherit
	STRETCH_KERNELS

create
	make,
	make_from_pointer

feature {NONE} -- Initialization

	make (a_channels, a_sample_rate, a_frames: INTEGER)
			-- A silent source.
		require
			channels_valid: a_channels >= 1 and a_channels <= Max_channels
			rate_positive: a_sample_rate > 0
			frames_not_negative: a_frames >= 0
			frames_fit: a_frames.to_integer_64 * a_channels <= Max_samples.to_integer_64
		do
			channels := a_channels
			sample_rate := a_sample_rate
			frames := a_frames
			create data.make ((a_frames * a_channels * 4).max (4))
				-- MANAGED_POINTER.make comes zeroed (calloc), and untouched: zeroing it again touched every page, 41 to
				-- 63 ms for 4 minutes of stereo under WSL, inside a playback turn when a drum stem is attached.
			create mono.make (4)
			create onsets_data.make (4)
			create segment_starts.make (4)
			create segment_marks.make (4)
		ensure
			channels_set: channels = a_channels
			rate_set: sample_rate = a_sample_rate
			frames_set: frames = a_frames
			not_analyzed: not is_analyzed
		end

	make_from_pointer (a_source: POINTER; a_channels, a_sample_rate, a_frames: INTEGER)
			-- A source holding a copy of `a_frames' interleaved float32 frames read from `a_source'.
		require
			source_given: a_frames > 0 implies a_source /= default_pointer
			channels_valid: a_channels >= 1 and a_channels <= Max_channels
			rate_positive: a_sample_rate > 0
			frames_not_negative: a_frames >= 0
			frames_fit: a_frames.to_integer_64 * a_channels <= Max_samples.to_integer_64
		do
			make (a_channels, a_sample_rate, a_frames)
			if a_frames > 0 then
				c_move_bytes (data.item, a_source, a_frames.to_integer_64 * a_channels * 4)
			end
		ensure
			channels_set: channels = a_channels
			rate_set: sample_rate = a_sample_rate
			frames_set: frames = a_frames
			not_analyzed: not is_analyzed
		end

feature -- Access

	channels: INTEGER
			-- Interleaved channels per frame.

	sample_rate: INTEGER
			-- Frames per second.

	frames: INTEGER
			-- Number of frames.

	duration: REAL_64
			-- Length in seconds.
		do
			Result := frames / sample_rate
		ensure
			not_negative: Result >= 0.0
		end

	data: MANAGED_POINTER
			-- The samples: `frames' * `channels' float32 values, frame after frame.

	item (a_frame, a_channel: INTEGER): REAL_32
			-- Sample of channel `a_channel' in frame `a_frame'.
		require
			frame_valid: a_frame >= 0 and a_frame < frames
			channel_valid: a_channel >= 0 and a_channel < channels
		do
			Result := data.read_real_32 ((a_frame * channels + a_channel) * 4)
		end

feature -- Change

	put (a_value: REAL_32; a_frame, a_channel: INTEGER)
			-- Set a sample. The source must be analyzed again before a player is made from it.
		require
			frame_valid: a_frame >= 0 and a_frame < frames
			channel_valid: a_channel >= 0 and a_channel < channels
		do
			data.put_real_32 (a_value, (a_frame * channels + a_channel) * 4)
			is_analyzed := False
		ensure
			value_set: item (a_frame, a_channel) = a_value
			not_analyzed: not is_analyzed
		end

feature -- Analysis

	is_analyzed: BOOLEAN
			-- Have the attacks been found for the current samples?

	analyze
			-- Find the attacks (energy flux on the mono mix) and cut the source into segments.
			-- Takes a fraction of a second for a song; run it once, off the playback thread.
		local
			l_capacity: INTEGER
		do
			l_capacity := frames // 256 + 2
			create mono.make ((frames * 4).max (4))
			create onsets_data.make (l_capacity * 4)
			create segment_starts.make ((l_capacity + 1) * 4)
			create segment_marks.make ((l_capacity + 1) * 4)
			if frames > 0 then
				c_mono_mix (data.item, channels, frames, mono.item)
			end
			onset_count := c_detect_onsets (mono.item, frames, onsets_data.item)
			segment_count := c_segments (onsets_data.item, onset_count, segment_starts.item, segment_marks.item)
			is_analyzed := True
		ensure
			analyzed: is_analyzed
			onset_count_fits: onset_count >= 0 and onset_count <= frames // 256 + 1
			segments_fit: segment_count >= 1 and segment_count <= onset_count + 1
		end

	onset_count: INTEGER
			-- Attacks found by `analyze'.

	onset_frame (a_index: INTEGER): INTEGER
			-- Frame of attack number `a_index', in increasing order.
		require
			analyzed: is_analyzed
			index_valid: a_index >= 1 and a_index <= onset_count
		do
			Result := onsets_data.read_integer_32 ((a_index - 1) * 4)
		ensure
			in_source: Result >= 0 and Result < frames
		end

	segment_count: INTEGER
			-- Segments of the source: the start, then one per attack that is at least 256 frames after the last cut.

	mono: MANAGED_POINTER
			-- Mean of the channels, float32, `frames' values (filled by `analyze').

feature -- Raw analysis data

	onsets_data, segment_starts, segment_marks: MANAGED_POINTER
			-- Attack frames (`onset_count' int32 values), segment start frames and the attack frame
			-- of each segment (`segment_count' int32 values each); for the engine, for tests and for tools.

feature -- Constants

	Max_channels: INTEGER = 8
			-- Most channels a source can hold.

	Max_samples: INTEGER = 536870000
			-- Most float32 values (frames times channels) a source can hold, so the byte count fits in 31 bits.

invariant
	channels_valid: channels >= 1 and channels <= Max_channels
	rate_positive: sample_rate > 0
	frames_not_negative: frames >= 0
	data_big_enough: data.count >= frames * channels * 4
	analysis_fits: is_analyzed implies mono.count >= frames * 4

end
