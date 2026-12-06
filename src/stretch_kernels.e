note
	description: "[
		The inline C bridge of simple_stretch: every external call into
		Clib/simple_stretch.h lives here, so the other classes stay in Eiffel.
		None of these calls back into Eiffel, so passing the address of a
		MANAGED_POINTER is safe while they run. Descendants use them; clients
		of the library do not.
	]"
	author: "Larry Rix"

deferred class
	STRETCH_KERNELS

feature {NONE} -- Analysis

	c_mono_mix (a_data: POINTER; a_channels: INTEGER; a_frames: INTEGER_64; a_mono: POINTER)
			-- Mean of the channels of each frame, as float32.
		external "C inline use %"simple_stretch.h%""
		alias "str_mono_mix ((const float *) $a_data, (int) $a_channels, (int64_t) $a_frames, (float *) $a_mono);"
		end

	c_detect_onsets (a_mono: POINTER; a_frames: INTEGER_64; a_onsets: POINTER): INTEGER
			-- S1 onset detector; `a_onsets' needs frames // 256 + 2 entries of 4 bytes.
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_INTEGER_32) str_detect_onsets ((const float *) $a_mono, (int64_t) $a_frames, (int32_t *) $a_onsets);"
		end

	c_segments (a_onsets: POINTER; a_count: INTEGER; a_starts, a_marks: POINTER): INTEGER
			-- Segment starts and marks from the onsets; arrays need `a_count' + 1 entries.
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_INTEGER_32) str_segments ((const int32_t *) $a_onsets, (int) $a_count, (int32_t *) $a_starts, (int32_t *) $a_marks);"
		end

feature {NONE} -- Player state

	c_state_size: INTEGER
			-- Bytes of one player state.
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_INTEGER_32) str_state_size ();"
		end

	c_init (a_state, a_data, a_mono, a_starts, a_marks: POINTER; a_segments: INTEGER; a_frames: INTEGER_64; a_channels, a_rate: INTEGER)
		external "C inline use %"simple_stretch.h%""
		alias "[
			str_init ((str_state *) $a_state, (const float *) $a_data, (const float *) $a_mono, (const int32_t *) $a_starts,
				(const int32_t *) $a_marks, (int) $a_segments, (int64_t) $a_frames, (int) $a_channels, (int) $a_rate);
		]"
		end

	c_restart (a_state: POINTER; a_frame: INTEGER_64; a_fade_in: BOOLEAN)
		external "C inline use %"simple_stretch.h%""
		alias "str_restart ((str_state *) $a_state, (int64_t) $a_frame, $a_fade_in ? 1 : 0);"
		end

	c_render (a_state, a_target: POINTER; a_frames: INTEGER_64)
		external "C inline use %"simple_stretch.h%""
		alias "str_render ((str_state *) $a_state, (float *) $a_target, (int64_t) $a_frames);"
		end

	c_set_speed (a_state: POINTER; a_speed: REAL_64)
		external "C inline use %"simple_stretch.h%""
		alias "((str_state *) $a_state)->speed_pending = (double) $a_speed;"
		end

	c_set_overlap (a_state: POINTER; a_four: BOOLEAN)
		external "C inline use %"simple_stretch.h%""
		alias "str_set_overlap ((str_state *) $a_state, $a_four ? 1 : 0);"
		end

	c_set_loop (a_state: POINTER; a_start, a_end: INTEGER_64)
		external "C inline use %"simple_stretch.h%""
		alias "str_set_loop ((str_state *) $a_state, (int64_t) $a_start, (int64_t) $a_end);"
		end

	c_clear_loop (a_state: POINTER)
		external "C inline use %"simple_stretch.h%""
		alias "str_clear_loop ((str_state *) $a_state);"
		end

	c_position (a_state: POINTER): INTEGER_64
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_INTEGER_64) str_position ((const str_state *) $a_state);"
		end

	c_loop_wrapped (a_state: POINTER): BOOLEAN
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_BOOLEAN) (((const str_state *) $a_state)->looped != 0);"
		end

	c_timeline (a_state: POINTER): REAL_64
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_REAL_64) str_timeline ((const str_state *) $a_state);"
		end

	c_at_end (a_state: POINTER): BOOLEAN
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_BOOLEAN) str_at_end ((const str_state *) $a_state);"
		end

	c_frames_to_speed_point (a_state: POINTER): INTEGER_64
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_INTEGER_64) str_frames_to_speed_point ((const str_state *) $a_state);"
		end

	c_output_count (a_state: POINTER): INTEGER_64
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_INTEGER_64) str_output_count ((const str_state *) $a_state);"
		end

	c_audio_in_last_render (a_state: POINTER): INTEGER_64
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_INTEGER_64) str_audio_in_last_render ((const str_state *) $a_state);"
		end

	c_set_companion (a_state, a_companion: POINTER)
			-- Stretch the float32 frames at `a_companion' in lockstep with the source (default_pointer: none).
		external "C inline use %"simple_stretch.h%""
		alias "str_set_companion ((str_state *) $a_state, (const float *) $a_companion);"
		end

	c_set_mix (a_state: POINTER; a_main, a_companion: REAL_64)
			-- Gains of the source and the companion in the output, reached over the loop cross-fade length.
		external "C inline use %"simple_stretch.h%""
		alias "str_set_mix ((str_state *) $a_state, (double) $a_main, (double) $a_companion);"
		end

	c_mix_ramp_left (a_state: POINTER): INTEGER
			-- Output frames left until the gains last set are reached.
		external "C inline use %"simple_stretch.h%""
		alias "return (EIF_INTEGER_32) str_mix_ramp_left ((const str_state *) $a_state);"
		end

feature {NONE} -- Memory

	c_move_bytes (a_target, a_source: POINTER; a_count: INTEGER_64)
			-- Copy `a_count' bytes (the ranges may overlap).
		external "C inline use %"simple_stretch.h%""
		alias "memmove ($a_target, $a_source, (size_t) $a_count);"
		end

end
