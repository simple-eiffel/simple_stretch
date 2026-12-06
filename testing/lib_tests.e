note
	description: "[
		Tests for simple_stretch. Self-contained: the synthetic groove of spike
		S1 is generated here, no files outside the repository are read, and
		files are written only by `write_listening_files' (run with the
		argument "wavs"). Every pass mark prints its number and PASS or FAIL
		through `report_mark'; `mark_failures' lists the failed ones.
	]"
	author: "Larry Rix"

class
	LIB_TESTS

inherit
	TEST_SET_BASE

feature -- Pass marks

	mark_passes: INTEGER
			-- Marks reported as PASS so far.

	mark_failures: ARRAYED_LIST [STRING]
			-- Marks reported as FAIL so far, each with its detail.
		attribute
			create Result.make (8)
		end

	mark_accepted: ARRAYED_LIST [STRING]
			-- Marks that fail but were accepted by the owner as a limit of the counting detector, each with its detail.
		attribute
			create Result.make (4)
		end

	report_limit_mark (a_id: STRING; a_ok: BOOLEAN; a_detail: STRING)
			-- Like `report_mark', for the onset-count marks Larry accepted on 2026-11-28 (a limit of the counting
			-- detector; mark A shows every generated hit copied exactly and on time). A pass is still a pass.
		do
			if a_ok then
				report_mark (a_id, True, a_detail)
			else
				mark_accepted.extend (a_id + "  " + a_detail)
				print ("  MARK " + a_id + ": ACCEPTED (counting-detector limit; Larry 2026-11-28; mark A confirms every hit)  " + a_detail + "%N")
			end
		end

	report_mark (a_id: STRING; a_ok: BOOLEAN; a_detail: STRING)
			-- Print one mark with its verdict and keep the count.
		do
			if a_ok then
				mark_passes := mark_passes + 1
				print ("  MARK " + a_id + ": PASS  " + a_detail + "%N")
			else
				mark_failures.extend (a_id + "  " + a_detail)
				print ("  MARK " + a_id + ": FAIL  " + a_detail + "%N")
			end
		end

feature -- Source basics

	test_source_basics
			-- A source is zeroed, holds what is put, copies from a pointer, and finds three clicks.
		local
			l_source, l_copy, l_clicks: STRETCH_SOURCE
			l_clicks_at: ARRAY [INTEGER]
			i, k, l_at: INTEGER
		do
			create l_source.make (2, 48000, 1000)
			assert_integers_equal ("channels", 2, l_source.channels)
			assert_integers_equal ("frames", 1000, l_source.frames)
			assert_true ("duration", (l_source.duration - 1000.0 / 48000.0).abs < 1.0e-12)
			assert_true ("zeroed", l_source.item (999, 1) = 0.0)
			l_source.put (0.25, 7, 1)
			assert_true ("put", l_source.item (7, 1) = 0.25)
			assert_true ("other channel untouched", l_source.item (7, 0) = 0.0)
			l_source.analyze
			assert_true ("analyzed", l_source.is_analyzed)
			l_source.put (0.5, 8, 0)
			assert_false ("put clears analyzed", l_source.is_analyzed)
			create l_copy.make_from_pointer (l_source.data.item, 2, 48000, 1000)
			assert_true ("copy has the sample", l_copy.item (7, 1) = 0.25 and l_copy.item (8, 0) = 0.5)
			l_copy.put (0.75, 7, 1)
			assert_true ("copy is independent", l_source.item (7, 1) = 0.25)
			create l_clicks.make (1, 44100, 44100)
			l_clicks_at := <<10000, 20000, 30000>>
			from i := 1 until i > 3 loop
				from k := 0 until k >= 200 loop
					l_at := l_clicks_at [i] + k
					l_clicks.put ((0.8 * (1 - 2 * (k \\ 2))).truncated_to_real, l_at, 0)
					k := k + 1
				end
				i := i + 1
			end
			l_clicks.analyze
			assert_integers_equal ("three clicks", 3, l_clicks.onset_count)
			from i := 1 until i > 3 loop
				assert_true ("click " + i.out + " near " + l_clicks_at [i].out + " at " + l_clicks.onset_frame (i).out,
					(l_clicks.onset_frame (i) - l_clicks_at [i]).abs <= 300)
				i := i + 1
			end
			assert_integers_equal ("segments", 4, l_clicks.segment_count)
			print ("  clicks found at " + l_clicks.onset_frame (1).out + ", " + l_clicks.onset_frame (2).out + ", " + l_clicks.onset_frame (3).out + "%N")
		end

feature -- Pass mark 1

	test_marks_a_to_d
			-- Pass mark 1: S1's marks a to d at seven speeds (length, pitch, onset count, rise time).
		local
			l_speeds: ARRAY [REAL_64]
			l_out: STRETCH_SOURCE
			i, l_bar_out: INTEGER
			s, l_error_ms, l_hz, l_rise, l_in_rise: REAL_64
			l_ok_a, l_ok_b, l_ok_c, l_ok_d: BOOLEAN
			l_tag: STRING
		do
			l_speeds := <<0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0>>
			l_in_rise := probe.mean_rise_ms (groove)
			print ("  input: " + groove.frames.out + " frames, " + groove.onset_count.out + " onsets, " + groove.segment_count.out
				+ " segments, mean rise " + fmt (l_in_rise, 3) + " ms, largest jump " + fmt (probe.max_jump (groove), 3) + "%N")
			from i := 1 until i > l_speeds.count loop
				s := l_speeds [i]
				l_tag := "1 @" + fmt (s, 2)
				l_out := offline.stretch (groove, s)
				l_out.analyze
				l_error_ms := (l_out.frames - groove.frames / s).abs * 1000.0 / Rate
				l_ok_a := l_error_ms <= 5.0
				l_bar_out := (Bar_frames / s).rounded
				l_hz := probe.zero_crossing_hz (l_out, l_out.frames - l_bar_out + l_bar_out // 4, l_out.frames - l_bar_out // 4)
				l_ok_b := ((l_hz - 440.0) / 440.0).abs <= 0.01
				l_ok_c := l_out.onset_count = groove.onset_count
				l_rise := probe.mean_rise_ms (l_out)
				l_ok_d := l_rise <= 1.5 * l_in_rise
				report_mark (l_tag + " a length", l_ok_a, l_out.frames.out + " frames, error " + fmt (l_error_ms, 3) + " ms (limit 5)")
				report_mark (l_tag + " b pitch", l_ok_b, fmt (l_hz, 2) + " Hz (440 +-1 percent)")
				if s >= 1.25 then
					report_limit_mark (l_tag + " c onsets", l_ok_c, l_out.onset_count.out + " (input " + groove.onset_count.out + ")")
				else
					report_mark (l_tag + " c onsets", l_ok_c, l_out.onset_count.out + " (input " + groove.onset_count.out + ")")
				end
				report_mark (l_tag + " d rise", l_ok_d, fmt (l_rise, 3) + " ms (input " + fmt (l_in_rise, 3) + ", limit " + fmt (1.5 * l_in_rise, 3) + ")")
				assert_true ("a length at " + fmt (s, 2), l_ok_a)
				assert_true ("b pitch at " + fmt (s, 2), l_ok_b)
				assert_true ("d rise at " + fmt (s, 2), l_ok_d)
				if s >= 0.5 and s <= 1.0 then
					assert_true ("c onset count at " + fmt (s, 2), l_ok_c)
				end
				i := i + 1
			end
		end

feature -- Diagnosis of pass mark 1 c

	test_onset_margins
			-- Why the onset count of mark 1 c moves at speeds 1.25 to 2.0: how far above the detector's threshold 3 the
			-- groove's own attacks are, and what those same attacks measure in the stretched output.
		local
			l_speeds: ARRAY [REAL_64]
			l_out: STRETCH_SOURCE
			i, a, l_out_weak, l_marginal: INTEGER
			s, l_in_ratio, l_out_ratio, l_in_min, l_out_min: REAL_64
		do
			l_speeds := <<1.25, 1.5, 2.0>>
			l_in_min := 1.0e300
			from a := 1 until a > groove.onset_count loop
				if groove.onset_frame (a) >= 4096 then
					l_in_ratio := probe.flux_ratio_near (groove, groove.onset_frame (a))
					l_in_min := l_in_min.min (l_in_ratio)
					if l_in_ratio < 4.0 then
						l_marginal := l_marginal + 1
					end
				end
				a := a + 1
			end
			print ("  input: " + l_marginal.out + " of " + (groove.onset_count - 1).out + " attacks after the first have a flux ratio below 4 (detector threshold 3); weakest "
				+ fmt (l_in_min, 2) + " (the first attack, at the start of the file, has no baseline and is left out)%N")
			from i := 1 until i > l_speeds.count loop
				s := l_speeds [i]
				l_out := offline.stretch (groove, s)
				l_out.analyze
				l_out_min := 1.0e300
				l_out_weak := 0
				from a := 1 until a > groove.onset_count loop
					if groove.onset_frame (a) >= 4096 then
						l_out_ratio := probe.flux_ratio_near (l_out, ((groove.onset_frame (a) / s).rounded).min (l_out.frames - 1))
						l_out_min := l_out_min.min (l_out_ratio)
						if l_out_ratio < 3.0 then
							l_out_weak := l_out_weak + 1
						end
					end
					a := a + 1
				end
				print ("  speed " + fmt (s, 2) + ": the same attacks in the output: " + l_out_weak.out + " fall below 3, weakest " + fmt (l_out_min, 2)
					+ "; detector finds " + l_out.onset_count.out + " of " + groove.onset_count.out + "%N")
				i := i + 1
			end
			assert_true ("some input attacks are close to the threshold (that is the point of the diagnosis)", l_marginal > 0 and l_in_min > 1.0)
		end

feature -- Attacks copied exactly (evidence that does not use the onset detector)

	test_attacks_copied_exactly
			-- For every hit the generator placed (not the detector's list), the first 88 frames (2 ms) must appear in the
			-- output within 2 ms of the ideal time, differing by at most 1e-2 of the hit's own peak.
		local
			l_speeds: ARRAY [REAL_64]
			l_out: STRETCH_SOURCE
			i, h: INTEGER
		do
			assert_true ("groove has its hits", groove.is_analyzed and groove_maker.hit_frames.count = 128)
			l_speeds := <<0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0>>
			from i := 1 until i > l_speeds.count loop
				l_out := offline.stretch (groove, l_speeds [i])
				reset_tally
				from h := 1 until h > groove_maker.hit_frames.count loop
					tally_hit (l_out, h, (groove_maker.hit_frames.i_th (h) / l_speeds [i]).rounded)
					h := h + 1
				end
				report_tally ("A attacks @" + fmt (l_speeds [i], 2))
				if l_speeds [i] = 1.0 then
					assert_true ("speed 1.0 hits exact", tally_worst <= 1.0e-6)
				end
				i := i + 1
			end
			check_attack_loop (0.5)
			check_attack_loop (0.75)
			check_attack_loop (1.0)
			check_attack_loop (1.25)
		end

feature -- Where the attack finder puts each attack

	test_attack_localization
			-- The refined attack position against the true frame of each hit: the generator's 128 drum hits, and twelve hits
			-- of five other sounds (slow ramps, a click, noise, bass) over a quiet pad, which the finder was not designed on.
		local
			l_other: STRETCH_SOURCE
			l_sharp, l_brush: ARRAYED_LIST [INTEGER]
			i: INTEGER
		do
			check_localization (groove, groove_maker.hit_frames, "L drum groove, 128 hits", True)
			l_other := groove_maker.new_other
			l_other.analyze
			create l_sharp.make (10)
			create l_brush.make (2)
			from i := 1 until i > groove_maker.other_hit_frames.count loop
				if (i - 1) \\ 5 = 4 then
					l_brush.extend (groove_maker.other_hit_frames.i_th (i))
				else
					l_sharp.extend (groove_maker.other_hit_frames.i_th (i))
				end
				i := i + 1
			end
			check_localization (l_other, l_sharp, "L other sounds with ramps up to 3 ms (tom, click, bass, noise), 10 hits", True)
			check_localization (l_other, l_brush, "L (report) brush with a 6 ms ramp, 2 hits", False)
		end

feature -- Timeline position

	test_timeline_position
			-- The smooth ideal-clock position: exact advance, monotone, within a frame of the ideal clock at 1,000 checkpoints
			-- across speed changes, seeks and loop wraps, and within the documented bound of source_position.
		do
			check_timeline_constant (0.5)
			check_timeline_constant (0.75)
			check_timeline_constant (1.25)
			check_timeline_journey (False, 600)
			check_timeline_journey (True, 400)
		end

feature -- Pass mark 2

	test_speed_one_identity
			-- Pass mark 2: at speed 1 the output is the input, except near segment joins; the largest difference is reported.
		local
			l_out: STRETCH_SOURCE
			l_all, l_away: REAL_64
		do
			l_out := offline.stretch (groove, 1.0)
			l_all := probe.max_difference (groove, l_out)
			l_away := probe.max_difference_away_from (groove, l_out, groove.segment_starts, groove.segment_count, Rate // 100)
			assert_integers_equal ("same length", groove.frames, l_out.frames)
			print ("  speed 1.0: largest difference everywhere " + sci (l_all) + ", farther than 10 ms from a join " + sci (l_away)
				+ " (" + groove.segment_count.out + " joins, " + (groove.frames * 2).out + " samples)%N")
			report_mark ("2 (report) identity at 1.0", l_all <= 1.0e-6, "largest difference " + sci (l_all) + " (limit 1e-6 away from joins: " + sci (l_away) + ")")
			assert_true ("equal away from joins", l_away <= 1.0e-6)
			assert_true ("equal everywhere", l_all <= 1.0e-6)
		end

feature -- Pass mark 3

	test_chunk_independence
			-- Pass mark 3: random chunk sizes of 1 to 4,096 frames give the bytes of one call, at 0.5 and 0.75.
		do
			check_chunks (0.5, False)
			check_chunks (0.75, False)
			check_chunks (0.6, True)
		end

feature -- Pass mark 4

	test_position_ramp
			-- Pass mark 4: source_position is within 1 frame of where the output came from, at least 100 checkpoints per speed.
		local
			l_ramp: STRETCH_SOURCE
		do
			l_ramp := groove_maker.new_ramp (441000)
			l_ramp.analyze
			print ("  ramp: " + l_ramp.onset_count.out + " onsets, " + l_ramp.segment_count.out + " segment%N")
			check_ramp (l_ramp, 0.5, False)
			check_ramp (l_ramp, 0.75, False)
			check_ramp (l_ramp, 1.25, False)
			check_ramp (l_ramp, 0.5, True)
		end

feature -- Pass mark 5

	test_seek
			-- Pass mark 5: after a seek the first attack comes at the time the source implies; the position is the seek point.
		do
			check_seek (0.5)
			check_seek (0.75)
			check_seek (1.25)
			check_seek (1.0)
		end

feature -- Pass mark 6

	test_speed_change
			-- Pass mark 6: 0.5 to 0.75 to 1.0 at frame boundaries gives no click and the right total length.
		local
			i: INTEGER
		do
			seed := 4242
			from i := 1 until i > 5 loop
				check_speed_change (i)
				i := i + 1
			end
		end

feature -- Pass mark 7

	test_loop
			-- Pass mark 7: ten passes of a two-bar loop give ten times the onsets, no click at the wrap, position inside the loop.
		do
			check_loop (0.5)
			check_loop (0.75)
			check_loop (1.0)
			check_loop (1.25)
		end

feature -- Pass mark 8

	test_speed_performance
			-- Pass mark 8: a 240-second stereo song, median of 5 runs: analyze, render at 0.5 and at 1.0; 75 percent overlap reported.
		local
			l_song: STRETCH_SOURCE
			l_times: ARRAYED_LIST [REAL_64]
			l_run: INTEGER
			t0: REAL_64
		do
			l_song := groove_maker.new_song (groove, 240)
			print ("  song: " + l_song.frames.out + " frames, " + l_song.duration.out + " seconds, stereo, " + l_song.sample_rate.out + " Hz%N")
			create l_times.make (5)
			from l_run := 1 until l_run > 5 loop
				t0 := probe.now
				l_song.analyze
				l_times.extend (probe.now - t0)
				l_run := l_run + 1
			end
			print ("  song has " + l_song.onset_count.out + " onsets, " + l_song.segment_count.out + " segments%N")
			report_timing ("8 analyze", l_times, 0.5, 240.0, True)
			assert_true ("analyze found onsets", l_song.onset_count > 700)
			time_render (l_song, 0.5, False, "8 render at 0.5", 4.0, True)
			time_render (l_song, 1.0, False, "8 render at 1.0", 2.0, True)
			time_render (l_song, 0.5, True, "8 (report) render at 0.5, 75 percent overlap", 0.0, False)
			time_render (l_song, 1.0, True, "8 (report) render at 1.0, 75 percent overlap", 0.0, False)
		end

feature -- Behavior

	test_offline_equals_player
			-- The offline stretch and a player rendering everything are the same samples; the facade gives the same.
		local
			l_offline: STRETCH_SOURCE
			l_player_out: STRETCH_SOURCE
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_frames: INTEGER
			l_facade: SIMPLE_STRETCH
		do
			l_offline := offline.stretch (groove, 0.6)
			l_frames := l_offline.frames
			create l_player.make (groove)
			l_player.set_speed (0.6)
			create l_buffer.make (l_frames * 8)
			l_player.render (l_buffer.item, l_frames)
			create l_player_out.make_from_pointer (l_buffer.item, 2, Rate, l_frames)
			assert_true ("offline equals player", probe.same_samples (l_offline, l_player_out))
			assert_true ("player is at its end", l_player.is_at_end)
			create l_facade
			assert_true ("facade equals offline", probe.same_samples (l_offline, l_facade.stretched (groove, 0.6)))
			print ("  offline " + l_frames.out + " frames equals the player's output byte for byte%N")
		end

	test_end_of_source
			-- After the end the player writes silence, reports the end and keeps its counters.
		local
			l_ramp: STRETCH_SOURCE
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_silent: STRETCH_SOURCE
			l_audio: INTEGER
		do
			l_ramp := groove_maker.new_ramp (100000)
			l_ramp.analyze
			create l_player.make (l_ramp)
			l_player.set_speed (2.0)
			create l_buffer.make (100000 * 8)
			l_player.render (l_buffer.item, 100000)
			l_audio := l_player.last_render_audio_frames
			print ("  speed 2.0 over 100000 frames: " + l_audio.out + " audio frames, then silence%N")
			assert_true ("audio about half", (l_audio - 50000).abs <= 2)
			assert_true ("at end", l_player.is_at_end)
			assert_integers_equal ("position at the end", 100000, l_player.source_position)
			create l_silent.make_from_pointer (l_buffer.item.plus (l_audio * 8), 2, Rate, 100000 - l_audio)
			assert_true ("silence after the end", probe.max_jump (l_silent) = 0.0 and l_silent.item (0, 0) = 0.0 and l_silent.item (l_silent.frames - 1, 1) = 0.0)
			l_player.render (l_buffer.item, 0)
			assert_integers_equal ("zero frames rendered", 0, l_player.last_render_audio_frames)
			assert_true ("counter keeps counting", l_player.output_frames_rendered = 100000)
			l_player.seek (50000)
			assert_false ("seek leaves the end", l_player.is_at_end)
			assert_integers_equal ("seek position", 50000, l_player.source_position)
			l_player.seek (100000)
			assert_true ("seek to the end", l_player.is_at_end)
		end

	test_overlap_four
			-- The 75 percent overlap setting: marks a, b and d at 0.5, identity at 1.0, count reported.
		local
			l_out, l_one: STRETCH_SOURCE
			l_rise, l_hz: REAL_64
			l_bar_out: INTEGER
		do
			l_out := render_whole (groove, 0.5, True)
			l_out.analyze
			l_bar_out := (Bar_frames / 0.5).rounded
			l_hz := probe.zero_crossing_hz (l_out, l_out.frames - l_bar_out + l_bar_out // 4, l_out.frames - l_bar_out // 4)
			l_rise := probe.mean_rise_ms (l_out)
			print ("  75 percent overlap at 0.5: " + l_out.frames.out + " frames, " + fmt (l_hz, 2) + " Hz, " + l_out.onset_count.out
				+ " onsets (input " + groove.onset_count.out + "), rise " + fmt (l_rise, 3) + " ms%N")
			assert_integers_equal ("length", (groove.frames / 0.5).rounded, l_out.frames)
			assert_true ("pitch", ((l_hz - 440.0) / 440.0).abs <= 0.01)
			assert_true ("rise", l_rise <= 1.5 * probe.mean_rise_ms (groove))
			l_one := render_whole (groove, 1.0, True)
			print ("  75 percent overlap at 1.0: largest difference to the input " + sci (probe.max_difference (groove, l_one)) + "%N")
			assert_true ("identity at 1.0", probe.max_difference (groove, l_one) <= 1.0e-6)
		end

	test_channel_counts
			-- One and three channels stretch with the right length.
		local
			l_mono, l_three, l_out: STRETCH_SOURCE
			i, k: INTEGER
		do
			create l_mono.make (1, 22050, 66150)
			create l_three.make (3, 22050, 66150)
			from i := 0 until i >= 66150 loop
				l_mono.put ((0.5 * math.sine (2.0 * 3.14159265358979 * 220.0 * i / 22050.0)).truncated_to_real, i, 0)
				from k := 0 until k >= 3 loop
					l_three.put ((0.3 * math.sine (2.0 * 3.14159265358979 * 330.0 * (k + 1) * i / 22050.0)).truncated_to_real, i, k)
					k := k + 1
				end
				i := i + 1
			end
			l_mono.analyze
			l_three.analyze
			l_out := offline.stretch (l_mono, 0.5)
			assert_integers_equal ("mono length", 132300, l_out.frames)
			assert_integers_equal ("mono channels", 1, l_out.channels)
			l_out := offline.stretch (l_three, 1.5)
			assert_integers_equal ("three-channel length", 44100, l_out.frames)
			assert_integers_equal ("three channels", 3, l_out.channels)
			assert_true ("three-channel sample present", l_out.item (1000, 2) /= 0.0 or l_out.item (1001, 2) /= 0.0)
			print ("  mono 66150 -> " + offline.stretch (l_mono, 0.5).frames.out + " frames at 0.5; three channels -> " + l_out.frames.out + " at 1.5%N")
		end

	test_facade
			-- The facade makes sources, players and offline stretchers.
		local
			l_facade: SIMPLE_STRETCH
			l_source: STRETCH_SOURCE
			l_copy: STRETCH_SOURCE
			l_player: STRETCH_PLAYER
		do
			create l_facade
			l_source := l_facade.new_source (2, 44100, 5000)
			assert_integers_equal ("frames", 5000, l_source.frames)
			l_source.put (0.5, 100, 0)
			l_copy := l_facade.new_source_from_pointer (l_source.data.item, 2, 44100, 5000)
			assert_true ("copied", l_copy.item (100, 0) = 0.5)
			l_copy.analyze
			l_player := l_facade.new_player (l_copy)
			assert_true ("player source", l_player.source = l_copy)
			assert_true ("offline", l_facade.new_offline /= Void)
			assert_integers_equal ("crossfade length", 441, l_player.loop_crossfade_frames)
			assert_true ("speed range", {STRETCH_PLAYER}.Minimum_speed = 0.25 and {STRETCH_PLAYER}.Maximum_speed = 2.0)
		end

feature -- Pass mark 9: a companion track

	test_companion
			-- A companion is stretched in lockstep: with a copy of the song it gives the song again, the song less it is
			-- silence, the first gains leave the song untouched, a switch ramps over 10 milliseconds with no gap, and a
			-- companion set while playing is whole from the 1,025th frame on.
		local
			l_copy, l_half, l_plain, l_out: STRETCH_SOURCE
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_ramp, l_frames, l_before, i: INTEGER
			l_worst, l_ideal, l_factor, l_peak: REAL_64
		do
			create l_copy.make_from_pointer (groove.data.item, 2, Rate, groove.frames)
			create l_half.make (2, Rate, groove.frames)
			from i := 0 until i >= groove.frames loop
				l_half.put (groove.item (i, 0) * {REAL_32} 0.5, i, 0)
				l_half.put (groove.item (i, 1) * {REAL_32} 0.5, i, 1)
				i := i + 1
			end
			l_plain := scripted (groove, Void, 1.0, 0.0)
			l_frames := l_plain.frames
				-- 10a: first gains, companion set: the song, sample for sample.
			l_out := scripted (groove, l_copy, 1.0, 0.0)
			report_mark ("10a", probe.same_samples (l_plain, l_out), "a companion at the first gains leaves the song as it was (" + l_frames.out + " frames through speeds, a seek and a loop wrap)")
				-- 10b: the companion alone, a copy of the song: the song, sample for sample (lockstep).
			l_out := scripted (groove, l_copy, 0.0, 1.0)
			report_mark ("10b", probe.same_samples (l_plain, l_out), "the companion alone, a copy of the song, gives the song sample for sample: it follows the same positions")
				-- 10c: the song less a copy of itself: silence.
			l_out := scripted (groove, l_copy, 1.0, -1.0)
			l_peak := peak_of (l_out)
			report_mark ("10c", l_peak = 0.0, "the song less its copy is silence: peak " + l_peak.out)
				-- 10d: a switch from the song to half of it ramps over 441 frames, linearly, with no gap.
			create l_player.make (groove)
			l_player.set_companion (l_half)
			create l_buffer.make (20000 * 8)
			l_player.render (l_buffer.item, 10000)
			l_player.set_mix (0.0, 1.0)
			l_ramp := l_player.mix_ramp_left
			l_player.render (l_buffer.item.plus (10000 * 8), 10000)
			create l_out.make_from_pointer (l_buffer.item, 2, Rate, 20000)
			l_plain := render_whole_frames (groove, 20000)
			from i := 0 until i >= 20000 loop
				if i < 10000 then
					l_factor := 1.0
				elseif i < 10000 + l_ramp then
					l_factor := 1.0 - 0.5 * (i - 10000 + 1) / l_ramp
				else
					l_factor := 0.5
				end
				l_ideal := l_plain.item (i, 0) * l_factor
				l_worst := l_worst.max ((l_out.item (i, 0) - l_ideal).abs)
				i := i + 1
			end
			report_mark ("10d", l_ramp = l_player.loop_crossfade_frames and l_player.mix_ramp_left = 0 and l_player.last_render_audio_frames = 10000 and l_worst < 1.0e-5,
				"song to companion over " + l_ramp.out + " frames (10 ms), every frame rendered; largest difference from the ideal linear ramp " + l_worst.out)
				-- 10e: a companion set while playing is whole once the frames already made are out.
			l_before := 30000
			create l_player.make (groove)
			l_player.set_mix (0.0, 1.0)
			create l_buffer.make (80000 * 8)
			l_player.render (l_buffer.item, l_before)
			l_player.set_companion (l_copy)
			l_player.render (l_buffer.item.plus (l_before * 8), 80000 - l_before)
			create l_out.make_from_pointer (l_buffer.item, 2, Rate, 80000)
			l_plain := render_whole_frames (groove, 80000)
			from
				i := l_before + 1024
				l_worst := 0.0
			until
				i >= 80000
			loop
				l_worst := l_worst.max ((l_out.item (i, 0) - l_plain.item (i, 0)).abs).max ((l_out.item (i, 1) - l_plain.item (i, 1)).abs)
				i := i + 1
			end
			report_mark ("10e", l_worst = 0.0, "a companion set after " + l_before.out + " frames is whole from 1,024 frames later: largest difference " + l_worst.out)
				-- 10f: removed again, the song as it was.
			l_player.remove_companion
			l_player.seek (0)
			l_player.render (l_buffer.item, 80000)
			create l_out.make_from_pointer (l_buffer.item, 2, Rate, 80000)
			create l_player.make (groove)
			l_player.seek (0)
			l_player.render (l_buffer.item, 80000)
			create l_plain.make_from_pointer (l_buffer.item, 2, Rate, 80000)
			report_mark ("10f", probe.same_samples (l_plain, l_out), "with the companion removed the song plays as it was")
		end

	scripted (a_source: STRETCH_SOURCE; a_companion: detachable STRETCH_SOURCE; a_main, a_companion_gain: REAL_64): STRETCH_SOURCE
			-- A session on `a_source' with `a_companion' at the given gains (set before the companion, so at once):
			-- 30,000 frames at 0.7 in 777-frame pieces, a seek to 200,000, 30,000 at 1.3, a loop 400,000 to 500,000 from
			-- 380,000 for 150,000 frames (it wraps).
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_done: INTEGER
		do
			create l_player.make (a_source)
			l_player.set_mix (a_main, a_companion_gain)
			if attached a_companion as al_companion then
				l_player.set_companion (al_companion)
			end
			create l_buffer.make (210000 * a_source.channels * 4)
			l_player.set_speed (0.7)
			l_done := render_pieces (l_player, l_buffer, 0, 30000)
			l_player.seek (200000)
			l_player.set_speed (1.3)
			l_done := render_pieces (l_player, l_buffer, l_done, 30000)
			l_player.set_loop (400000, 500000)
			l_player.seek (380000)
			l_done := render_pieces (l_player, l_buffer, l_done, 150000)
			create Result.make_from_pointer (l_buffer.item, a_source.channels, a_source.sample_rate, l_done)
		end

	render_pieces (a_player: STRETCH_PLAYER; a_buffer: MANAGED_POINTER; a_at, a_count: INTEGER): INTEGER
			-- Render `a_count' frames into `a_buffer' from frame `a_at' in pieces of 777; the new frame count.
		local
			l_piece, l_done: INTEGER
		do
			from until l_done >= a_count loop
				l_piece := (a_count - l_done).min (777)
				a_player.render (a_buffer.item.plus ((a_at + l_done) * a_player.source.channels * 4), l_piece)
				l_done := l_done + l_piece
			end
			Result := a_at + a_count
		end

	render_whole_frames (a_source: STRETCH_SOURCE; a_frames: INTEGER): STRETCH_SOURCE
			-- The first `a_frames' of `a_source' at speed 1 from a plain player.
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
		do
			create l_player.make (a_source)
			create l_buffer.make (a_frames * a_source.channels * 4)
			l_player.render (l_buffer.item, a_frames)
			create Result.make_from_pointer (l_buffer.item, a_source.channels, a_source.sample_rate, a_frames)
		end

	peak_of (a_source: STRETCH_SOURCE): REAL_64
			-- Largest absolute sample.
		local
			i, c: INTEGER
		do
			from i := 0 until i >= a_source.frames loop
				from c := 0 until c >= a_source.channels loop
					Result := Result.max (a_source.item (i, c).abs)
					c := c + 1
				end
				i := i + 1
			end
		end

feature -- Listening files

	write_listening_files
			-- Write tools/out/groove_input.wav and groove_025, 050, 075, 100, 150 (32-bit float, 44,100 Hz, stereo).
		local
			l_speeds: ARRAY [REAL_64]
			l_names: ARRAY [STRING]
			i: INTEGER
			l_out: STRETCH_SOURCE
		do
			wav.write (groove, "tools/out/groove_input.wav")
			print ("  wrote tools/out/groove_input.wav (" + groove.frames.out + " frames) ok=" + wav.last_ok.out + "%N")
			l_speeds := <<0.25, 0.5, 0.75, 1.0, 1.5>>
			l_names := <<"025", "050", "075", "100", "150">>
			from i := 1 until i > l_speeds.count loop
				l_out := offline.stretch (groove, l_speeds [i])
				wav.write (l_out, "tools/out/groove_" + l_names [i] + ".wav")
				print ("  wrote tools/out/groove_" + l_names [i] + ".wav (" + l_out.frames.out + " frames) ok=" + wav.last_ok.out + "%N")
				i := i + 1
			end
		end

feature {NONE} -- Attack tally

	tally_count, tally_1e3, tally_1e2, tally_1e1, tally_worst_frame, tally_worst_shift, tally_max_shift: INTEGER
			-- Hits seen; hits with error at most 1e-3, 1e-2, 1e-1; where the worst one is; its shift; largest shift.

	tally_worst: REAL_64
			-- Largest error.

	tally_worst_name: STRING
			-- Drum at the worst hit.
		attribute
			create Result.make_empty
		end

	tally_failures: ARRAYED_LIST [STRING]
			-- Hits above 1e-2.
		attribute
			create Result.make (4)
		end

	last_shift: INTEGER
			-- Shift found by the last `attack_error'.

	mark_offset (a_frame: INTEGER): INTEGER
			-- Frames from the hit at `a_frame' to the nearest attack position the onset detector gave (diagnosis only).
		local
			i, d: INTEGER
			l_best: INTEGER
		do
			l_best := 1000000
			from i := 1 until i > groove.onset_count loop
				d := groove.onset_frame (i) - a_frame
				if d.abs < l_best.abs then
					l_best := d
				end
				i := i + 1
			end
			Result := l_best
		end

	reset_tally
			-- Start a count.
		do
			tally_count := 0
			tally_1e3 := 0
			tally_1e2 := 0
			tally_1e1 := 0
			tally_worst := 0.0
			tally_worst_frame := 0
			tally_worst_shift := 0
			tally_max_shift := 0
			tally_worst_name := ""
			create tally_failures.make (4)
		end

	tally_hit (a_out: STRETCH_SOURCE; a_hit, a_ideal: INTEGER)
			-- Compare hit number `a_hit' with the output near output frame `a_ideal'.
		local
			l_error: REAL_64
			l_frame: INTEGER
		do
			l_frame := groove_maker.hit_frames.i_th (a_hit)
			l_error := attack_error (a_out, l_frame, a_ideal, 88)
			tally_count := tally_count + 1
			if l_error <= 1.0e-3 then
				tally_1e3 := tally_1e3 + 1
			end
			if l_error <= 1.0e-2 then
				tally_1e2 := tally_1e2 + 1
			else
				tally_failures.extend ("frame " + l_frame.out + " (" + groove_maker.hit_names.i_th (a_hit) + ") error " + sci (l_error) + " shift " + last_shift.out
					+ "; detector mark " + mark_offset (l_frame).out + " frames from the hit")
			end
			if l_error <= 1.0e-1 then
				tally_1e1 := tally_1e1 + 1
			end
			tally_max_shift := tally_max_shift.max (last_shift.abs)
			if l_error > tally_worst then
				tally_worst := l_error
				tally_worst_frame := l_frame
				tally_worst_shift := last_shift
				tally_worst_name := groove_maker.hit_names.i_th (a_hit)
			end
		end

	attack_error (a_out: STRETCH_SOURCE; a_frame, a_ideal, a_range: INTEGER): REAL_64
			-- Smallest, over shifts of plus or minus 88 frames, of the largest difference between the 88 frames of the
			-- input from `a_frame' and the output from `a_ideal' plus the shift, divided by the input window peak.
		local
			l_shift, k, c, l_ch: INTEGER
			l_peak, l_diff, l_best, l_x, l_y: REAL_64
		do
			from k := 0 until k >= 88 loop
				from l_ch := 0 until l_ch > 1 loop
					l_x := groove.item (a_frame + k, l_ch)
					l_peak := l_peak.max (l_x.abs)
					l_ch := l_ch + 1
				end
				k := k + 1
			end
			l_best := 1.0e300
			from l_shift := - a_range until l_shift > a_range loop
				c := a_ideal + l_shift
				if c >= 0 and c + 88 <= a_out.frames then
					l_diff := 0.0
					from k := 0 until k >= 88 or l_diff >= l_best loop
						from l_ch := 0 until l_ch > 1 loop
							l_x := a_out.item (c + k, l_ch)
							l_y := groove.item (a_frame + k, l_ch)
							l_diff := l_diff.max ((l_x - l_y).abs)
							l_ch := l_ch + 1
						end
						k := k + 1
					end
					if l_diff < l_best then
						l_best := l_diff
						last_shift := l_shift
					end
				end
				l_shift := l_shift + 1
			end
			Result := l_best / l_peak.max (1.0e-9)
		end

	report_tally (a_id: STRING)
			-- Print the tally of the hits just compared and its verdict.
		local
			i: INTEGER
		do
			report_mark (a_id, tally_1e2 = tally_count and tally_max_shift <= 88,
				"hits expected " + tally_count.out + ", error <= 1e-3: " + tally_1e3.out + ", <= 1e-2: " + tally_1e2.out + ", <= 1e-1: " + tally_1e1.out
				+ ", worst " + sci (tally_worst) + " at frame " + tally_worst_frame.out + " (" + tally_worst_name + "), its shift " + tally_worst_shift.out
				+ " frames, largest shift " + tally_max_shift.out + " (limit 88 = 2 ms)")
			from i := 1 until i > tally_failures.count.min (12) loop
				print ("      " + tally_failures.i_th (i) + "%N")
				i := i + 1
			end
		end

feature {NONE} -- Timeline checks

	check_timeline_constant (a_speed: REAL_64)
			-- Constant speed, no loop: after any N output frames the timeline has moved by speed times N, and never backwards.
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			i, l_chunk: INTEGER
			l_before, l_after, l_worst, l_total, l_start: REAL_64
			l_monotone: BOOLEAN
		do
			create l_player.make (groove)
			l_player.set_speed (a_speed)
			l_player.seek (2 * Bar_frames)
			l_start := l_player.timeline_position
			create l_buffer.make (12000 * 8)
			l_monotone := True
			seed := 2468
			l_before := l_start
			from i := 1 until i > 300 loop
				l_chunk := random_between (1, 4096)
				l_player.render (l_buffer.item, l_chunk)
				l_after := l_player.timeline_position
				l_worst := l_worst.max ((l_after - l_before - a_speed * l_chunk).abs)
				l_total := l_total + l_chunk
				if l_after < l_before then
					l_monotone := False
				end
				l_before := l_after
				i := i + 1
			end
			report_mark ("T advance @" + fmt (a_speed, 2), l_worst <= 1.0e-6 and l_monotone and (l_before - l_start - a_speed * l_total).abs <= 1.0e-6,
				"300 chunks of 1 to 4096 frames (" + l_total.truncated_to_integer.out + " output frames) across " + l_player.source.segment_count.out
				+ " segments: largest error of advance minus speed x N " + sci (l_worst) + " (limit 1e-6), monotone " + l_monotone.out)
			assert_true ("timeline advance exact at " + fmt (a_speed, 2), l_worst <= 1.0e-6 and l_monotone)
		end

	check_timeline_journey (a_loop: BOOLEAN; a_checkpoints: INTEGER)
			-- Random chunks, speed changes at frame boundaries, seeks and (optionally) loop wraps; compare with a reference clock.
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_speeds: ARRAY [REAL_64]
			i, l_chunk, l_gap, l_pick, l_start, l_end, l_wraps, l_skipped: INTEGER
			l_ref, l_speed, l_old_speed, l_len, l_t, l_p, l_err, l_worst_err, l_worst_gap, l_bound, l_prev, l_slack, l_dev: REAL_64
			l_ok, l_monotone_break: BOOLEAN
		do
			l_speeds := <<0.5, 0.75, 1.0, 1.25, 1.5>>
			l_start := 4 * Bar_frames
			l_end := 6 * Bar_frames
			l_len := l_end - l_start
			create l_player.make (groove)
			create l_buffer.make (12000 * 8)
			l_speed := 1.0
			l_old_speed := 1.0
			l_player.set_speed (l_speed)
			if a_loop then
				l_player.seek (l_start + 20000)
				l_player.set_loop (l_start, l_end)
				l_ref := l_start + 20000
			else
				l_player.seek (Bar_frames)
				l_ref := Bar_frames
			end
			seed := if a_loop then 1357 else 9753 end
			l_ok := True
			l_prev := l_ref
			l_dev := 0.0
			from i := 1 until i > a_checkpoints loop
				l_pick := random_between (1, 100)
				if l_pick <= 25 then
					l_gap := l_player.frames_to_speed_change
					if l_gap > 0 then
						l_player.render (l_buffer.item, l_gap)
						l_ref := l_ref + l_speed * l_gap
					end
					l_old_speed := l_speed
					l_speed := l_speeds [random_between (1, 5)]
					l_player.set_speed (l_speed)
					l_dev := l_dev.max ((1.0 - l_speed).abs)
				elseif l_pick <= 30 and not a_loop then
					l_p := random_between (1, 15) * Bar_frames + random_between (0, 100000)
					l_player.seek (l_p.truncated_to_integer)
					l_ref := l_p.truncated_to_integer
					l_prev := l_ref
					l_dev := (1.0 - l_speed).abs
				elseif l_pick <= 27 and a_loop then
					l_p := l_start + random_between (0, 200000)
					l_player.seek (l_p.truncated_to_integer)
					l_ref := l_p.truncated_to_integer
					l_prev := l_ref
					l_dev := (1.0 - l_speed).abs
				end
				if not a_loop and l_ref > groove.frames - 20000 then
					l_player.seek (Bar_frames)
					l_ref := Bar_frames
					l_prev := l_ref
					l_dev := (1.0 - l_speed).abs
				end
				if a_loop then
					l_chunk := random_between (1, 9000)
				else
					l_chunk := random_between (1, 3000)
				end
				l_player.render (l_buffer.item, l_chunk)
				l_ref := l_ref + l_speed * l_chunk
				if a_loop and l_ref >= l_end then
					l_ref := l_start + (l_ref - l_end)
					l_wraps := l_wraps + 1
				end
				l_t := l_player.timeline_position
				l_err := (l_t - l_ref).abs
				l_worst_err := l_worst_err.max (l_err)
				if l_err > 2.0 then
					print ("    clock off at checkpoint " + i.out + ": timeline " + fmt (l_t, 1) + " reference " + fmt (l_ref, 1) + " speed " + fmt (l_speed, 2) + " previous " + fmt (l_old_speed, 2) + " pick " + l_pick.out + " chunk " + l_chunk.out + " wrapped " + l_player.loop_wrapped.out + "%N")
				end
				l_ok := l_ok and l_err <= l_speed.max (l_old_speed) and l_t >= 0.0 and l_t <= groove.frames
				if a_loop then
					l_ok := l_ok and l_t >= l_start and l_t <= l_end
				end
				if not a_loop and l_t < l_prev then
					l_monotone_break := True
				end
				l_prev := l_t
				l_bound := 512.0 * l_dev + 256.0 + 64.0 + 2.0
				if not (a_loop and l_t >= l_end - 1000.0) then
					if (l_t - l_player.source_position).abs - l_bound > 0.0 then
						print ("    excess at checkpoint " + i.out + ": timeline " + fmt (l_t, 1) + " source_position " + l_player.source_position.out + " speed " + fmt (l_speed, 2) + " previous " + fmt (l_old_speed, 2) + " pick " + l_pick.out + "%N")
					end
					l_worst_gap := l_worst_gap.max ((l_t - l_player.source_position).abs - l_bound)
				else
					l_skipped := l_skipped + 1
				end
				i := i + 1
			end
			report_mark ("T clock " + (if a_loop then "with loop" else "no loop" end), l_ok and not l_monotone_break,
				a_checkpoints.out + " checkpoints, speeds changed at frame boundaries, seeks" + (if a_loop then ", " + l_wraps.out + " loop wraps" else "" end)
				+ ": largest distance to the ideal clock " + fmt (l_worst_err, 3) + " frames (limit: the speed, at most 1.5), timeline within the source" + (if a_loop then " and the loop" else ", monotone between seeks" end))
			report_mark ("T bound " + (if a_loop then "with loop" else "no loop" end), l_worst_gap <= 0.0,
				"|timeline - source_position| never above 512 x D + 256 + 64 + 2 frames, D the largest |1 - speed| used since the seek (checked at " + (a_checkpoints - l_skipped).out + " checkpoints, "
				+ l_skipped.out + " in a loop cross-fade skipped); largest excess over the bound " + fmt ((l_worst_gap).max (0.0), 3) + " frames")
			assert_true ("timeline follows the ideal clock", l_ok)
			l_slack := l_worst_gap
		end

feature {NONE} -- Localization and loop timing

	check_localization (a_source: STRETCH_SOURCE; a_hits: ARRAYED_LIST [INTEGER]; a_id: STRING; a_is_mark: BOOLEAN)
			-- For each hit the onset the detector gave within 300 frames; report the distribution of position minus hit.
		local
			l_offsets: ARRAYED_LIST [INTEGER]
			h, i, d, l_best, l_found, l_worst, l_early, l_late, j, l_swap: INTEGER
			l_text: STRING
		do
			create l_offsets.make (a_hits.count)
			from h := 1 until h > a_hits.count loop
				l_best := 100000
				from i := 1 until i > a_source.onset_count loop
					d := a_source.onset_frame (i) - a_hits.i_th (h)
					if d.abs <= 300 and d.abs < l_best.abs then
						l_best := d
					end
					i := i + 1
				end
				if l_best.abs <= 300 then
					l_found := l_found + 1
					l_offsets.extend (l_best)
					l_worst := l_worst.max (l_best.abs)
					l_early := l_early.min (l_best)
					l_late := l_late.max (l_best)
				end
				h := h + 1
			end
			from i := 1 until i >= l_offsets.count loop
				from j := 1 until j > l_offsets.count - i loop
					if l_offsets.i_th (j).abs > l_offsets.i_th (j + 1).abs then
						l_swap := l_offsets.i_th (j)
						l_offsets.put_i_th (l_offsets.i_th (j + 1), j)
						l_offsets.put_i_th (l_swap, j + 1)
					end
					j := j + 1
				end
				i := i + 1
			end
			l_text := l_found.out + " of " + a_hits.count.out + " hits found by the detector, |position - hit|: worst " + l_worst.out + ", median "
				+ l_offsets.i_th ((l_offsets.count + 1) // 2).abs.out + " frames (limit 44 = 1 ms); earliest " + l_early.out + ", latest " + l_late.out
			if a_is_mark then
				report_mark (a_id, l_found = a_hits.count and l_worst <= 44, l_text)
			else
				print ("  " + a_id + " (no mark): " + l_text + "%N")
			end
		end

	check_attack_loop (a_speed: REAL_64)
			-- Twenty passes of the loop from bar 4 to bar 6: every hit of every pass near its ideal time, and no drift.
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_out: STRETCH_SOURCE
			l_start, l_end, l_period, l_frames, l_done, l_chunk, l_pass, h, l_in_region, l_drift, l_ref: INTEGER
			l_first_shifts: ARRAYED_LIST [INTEGER]
		do
			l_start := 4 * Bar_frames
			l_end := 6 * Bar_frames
			l_period := ((l_end - l_start) / a_speed).rounded
			l_frames := 20 * l_period
			create l_buffer.make (l_frames * 8)
			create l_player.make (groove)
			l_player.set_speed (a_speed)
			l_player.seek (l_start)
			l_player.set_loop (l_start, l_end)
			seed := 5
			from until l_done >= l_frames loop
				l_chunk := random_between (1, 4096).min (l_frames - l_done)
				l_player.render (l_buffer.item.plus (l_done * 8), l_chunk)
				l_done := l_done + l_chunk
			end
			create l_out.make_from_pointer (l_buffer.item, 2, Rate, l_frames)
			create l_first_shifts.make (16)
			reset_tally
			from l_pass := 0 until l_pass >= 20 loop
				l_ref := 0
				from h := 1 until h > groove_maker.hit_frames.count loop
					if groove_maker.hit_frames.i_th (h) >= l_start and groove_maker.hit_frames.i_th (h) < l_end then
						tally_hit (l_out, h, ((groove_maker.hit_frames.i_th (h) - l_start) / a_speed).rounded + l_pass * l_period)
						if l_pass = 0 then
							l_first_shifts.extend (last_shift)
						elseif l_pass = 19 then
							l_ref := l_ref + 1
							l_drift := l_drift.max ((last_shift - l_first_shifts.i_th (l_ref)).abs)
						end
						l_in_region := l_in_region + 1
					end
					h := h + 1
				end
				l_pass := l_pass + 1
			end
			report_tally ("A attacks in the loop @" + fmt (a_speed, 2) + ", 20 passes")
			report_mark ("A loop drift @" + fmt (a_speed, 2), l_drift <= 1,
				"largest shift difference of the same hit between pass 1 and pass 20: " + l_drift.out + " frames (limit 1); pass length " + l_period.out + " frames")
		end

feature {NONE} -- Checks

	check_chunks (a_speed: REAL_64; a_four: BOOLEAN)
			-- Render all of the groove in one call and in random chunks; compare the bytes.
		local
			l_frames, l_done, l_chunk, l_count: INTEGER
			l_whole, l_chunked: MANAGED_POINTER
			l_one, l_many: STRETCH_PLAYER
		do
			l_frames := (groove.frames / a_speed).ceiling + 8192
			create l_whole.make (l_frames * 8)
			create l_chunked.make (l_frames * 8)
			create l_one.make (groove)
			l_one.set_speed (a_speed)
			l_one.set_overlap_four (a_four)
			l_one.render (l_whole.item, l_frames)
			create l_many.make (groove)
			l_many.set_speed (a_speed)
			l_many.set_overlap_four (a_four)
			seed := 777
			from until l_done >= l_frames loop
				l_chunk := random_between (1, 4096).min (l_frames - l_done)
				l_many.render (l_chunked.item.plus (l_done * 8), l_chunk)
				l_done := l_done + l_chunk
				l_count := l_count + 1
			end
			report_mark ("3 chunks @" + fmt (a_speed, 2) + overlap_text (a_four), probe.same_bytes (l_whole, l_chunked, l_frames * 8),
				l_count.out + " random chunks of 1 to 4096 frames, " + l_frames.out + " frames, bytes compared")
			assert_true ("bit identical at " + fmt (a_speed, 2), probe.same_bytes (l_whole, l_chunked, l_frames * 8))
			assert_true ("same end", l_one.is_at_end = l_many.is_at_end)
			assert_integers_equal ("same position", l_one.source_position, l_many.source_position)
		end

	check_ramp (a_ramp: STRETCH_SOURCE; a_speed: REAL_64; a_four: BOOLEAN)
			-- Render the ramp in random chunks; at 150 checkpoints compare source_position with the next frame's value.
		local
			l_player: STRETCH_PLAYER
			l_buffer, l_one: MANAGED_POINTER
			i, l_chunk, l_position: INTEGER
			l_real0, l_real1, l_worst0, l_worst1: REAL_64
		do
			create l_player.make (a_ramp)
			l_player.set_speed (a_speed)
			l_player.set_overlap_four (a_four)
			create l_buffer.make (3000 * 8)
			create l_one.make (8)
			seed := 99
			from i := 1 until i > 150 loop
				l_chunk := random_between (1, 3000)
				l_player.render (l_buffer.item, l_chunk)
				l_position := l_player.source_position
				l_player.render (l_one.item, 1)
				l_real0 := l_one.read_real_32 (0) * {STRETCH_GROOVE}.Ramp_scale
				l_real1 := l_one.read_real_32 (4) * {STRETCH_GROOVE}.Ramp_scale * 2.0
				l_worst0 := l_worst0.max ((l_real0 - l_position).abs)
				l_worst1 := l_worst1.max ((l_real1 - l_position).abs)
				i := i + 1
			end
			report_mark ("4 position @" + fmt (a_speed, 2) + overlap_text (a_four), l_worst0 <= 1.0 and l_worst1 <= 1.0,
				"150 checkpoints, output reached " + l_player.output_frames_rendered.out + ", worst difference " + fmt (l_worst0, 3) + " (channel 0), " + fmt (l_worst1, 3) + " (channel 1), limit 1")
			assert_true ("position within 1 frame at " + fmt (a_speed, 2), l_worst0 <= 1.0 and l_worst1 <= 1.0)
			assert_true ("ramp is a ramp (not at the end)", not l_player.is_at_end)
		end

	check_seek (a_speed: REAL_64)
			-- Seek to many places before an attack; the first attack must come at the implied time (2 ms).
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_out: STRETCH_SOURCE
			m, p, o, i, l_first, l_cases, l_bad, l_worst_error: INTEGER
			l_implied, l_error: REAL_64
			l_attack_in, l_attack_out: INTEGER
		do
			create l_buffer.make (70000 * 8)
			from m := 10 until m > 100 loop
				o := groove.onset_frame (m)
				p := o - 9000
				if p > groove.onset_frame (m - 1) + 3000 then
					create l_player.make (groove)
					l_player.set_speed (a_speed)
					l_player.seek (p)
					assert_integers_equal ("position right after seek", p, l_player.source_position)
					l_player.render (l_buffer.item, 70000)
					create l_out.make_from_pointer (l_buffer.item, 2, Rate, 70000)
					l_out.analyze
					l_first := 0
					from i := 1 until i > l_out.onset_count or l_first > 0 loop
						if l_out.onset_frame (i) > 1500 then
							l_first := l_out.onset_frame (i)
						end
						i := i + 1
					end
					assert_true ("an onset follows the seek", l_first > 0)
					l_attack_in := probe.attack_start (groove, o, 400)
					l_attack_out := probe.attack_start (l_out, l_first, 400)
					l_implied := (l_attack_in - p) / a_speed
					l_error := (l_attack_out - l_implied).abs
					l_cases := l_cases + 1
					l_worst_error := l_worst_error.max (l_error.rounded)
					if l_error > 0.002 * Rate then
						l_bad := l_bad + 1
						print ("    seek to " + p.out + ": attack at " + l_attack_out.out + ", implied " + fmt (l_implied, 1) + "%N")
					end
				end
				m := m + 7
			end
			report_mark ("5 seek @" + fmt (a_speed, 2), l_bad = 0 and l_cases >= 10,
				l_cases.out + " seeks, " + l_bad.out + " off by more than 2 ms, worst " + fmt (l_worst_error * 1000.0 / Rate, 3) + " ms; position = seek point every time")
			assert_true ("enough seeks at " + fmt (a_speed, 2), l_cases >= 10)
		end

	check_speed_change (a_trial: INTEGER)
			-- One run: 0.5, then 0.75, then 1.0, each change at a frame boundary.
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_out: STRETCH_SOURCE
			l_done, l_n1, l_n2, l_gap, l_capacity: INTEGER
			l_expect, l_diff_ms, l_jump, l_input_jump, l_p1, l_p2: REAL_64
			l_ok: BOOLEAN
		do
			l_capacity := groove.frames * 2 + 16384
			create l_buffer.make (l_capacity * 8)
			create l_player.make (groove)
			l_player.set_speed (0.5)
			l_n1 := 512 * random_between (100, 500)
			l_player.render (l_buffer.item, l_n1)
			l_gap := l_player.frames_to_speed_change
			l_player.render (l_buffer.item.plus ((l_n1) * 8), l_gap)
			l_done := l_n1 + l_gap
			l_p1 := l_player.timeline_position
			l_player.set_speed (0.75)
			l_n2 := 512 * random_between (100, 500)
			l_player.render (l_buffer.item.plus (l_done * 8), l_n2)
			l_done := l_done + l_n2
			l_gap := l_player.frames_to_speed_change
			l_player.render (l_buffer.item.plus (l_done * 8), l_gap)
			l_done := l_done + l_gap
			l_p2 := l_player.timeline_position
			l_player.set_speed (1.0)
			from until l_player.is_at_end loop
				l_player.render (l_buffer.item.plus (l_done * 8), 4096)
				l_done := l_done + l_player.last_render_audio_frames
			end
			l_expect := l_p1 / 0.5 + (l_p2 - l_p1) / 0.75 + (groove.frames - l_p2) / 1.0
			l_diff_ms := (l_done - l_expect).abs * 1000.0 / Rate
			create l_out.make_from_pointer (l_buffer.item, 2, Rate, l_done)
			l_jump := probe.max_jump (l_out)
			l_input_jump := probe.max_jump (groove)
			l_ok := l_diff_ms <= 5.0 and l_jump <= l_input_jump
			report_mark ("6 speed change run " + a_trial.out, l_ok,
				"changes at output " + (l_done - l_n2).out + " and about " + l_p2.truncated_to_integer.out + " (timeline), total " + l_done.out + " frames, expected "
				+ fmt (l_expect, 1) + ", difference " + fmt (l_diff_ms, 3) + " ms (limit 5), largest jump " + fmt (l_jump, 3) + " (input " + fmt (l_input_jump, 3) + ")")
			assert_true ("no click in run " + a_trial.out, l_jump <= l_input_jump)
		end

	check_loop (a_speed: REAL_64)
			-- Ten passes of the loop from bar 4 to bar 6.
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_out: STRETCH_SOURCE
			l_start, l_end, l_frames, l_done, l_chunk, i, l_in_region, l_outside, l_position, l_lowest, l_highest: INTEGER
			l_jump, l_input_jump: REAL_64
			l_ok_count, l_ok_jump, l_ok_position: BOOLEAN
		do
			l_start := 4 * Bar_frames
			l_end := 6 * Bar_frames
			from i := 1 until i > groove.onset_count loop
				if groove.onset_frame (i) >= l_start and groove.onset_frame (i) < l_end then
					l_in_region := l_in_region + 1
				end
				i := i + 1
			end
			l_frames := (10.0 * (l_end - l_start) / a_speed).rounded
			create l_buffer.make (l_frames * 8)
			create l_player.make (groove)
			l_player.set_speed (a_speed)
			l_player.seek (l_start)
			l_player.set_loop (l_start, l_end)
			l_lowest := l_end
			seed := 31337
			from until l_done >= l_frames loop
				l_chunk := random_between (1, 4096).min (l_frames - l_done)
				l_player.render (l_buffer.item.plus (l_done * 8), l_chunk)
				l_done := l_done + l_chunk
				l_position := l_player.source_position
				l_lowest := l_lowest.min (l_position)
				l_highest := l_highest.max (l_position)
				if l_position < l_start or l_position > l_end then
					l_outside := l_outside + 1
				end
			end
			create l_out.make_from_pointer (l_buffer.item, 2, Rate, l_frames)
			l_out.analyze
			l_jump := probe.max_jump (l_out)
			l_input_jump := probe.max_jump (groove)
			l_ok_count := l_out.onset_count = 10 * l_in_region
			l_ok_jump := l_jump <= l_input_jump
			l_ok_position := l_outside = 0
			if a_speed >= 1.25 then
				report_limit_mark ("7 loop onsets @" + fmt (a_speed, 2), l_ok_count, l_out.onset_count.out + " onsets in 10 passes, expected 10 x " + l_in_region.out + " = " + (10 * l_in_region).out)
			else
				report_mark ("7 loop onsets @" + fmt (a_speed, 2), l_ok_count, l_out.onset_count.out + " onsets in 10 passes, expected 10 x " + l_in_region.out + " = " + (10 * l_in_region).out)
			end
			report_mark ("7 loop jump @" + fmt (a_speed, 2), l_ok_jump, "largest jump " + fmt (l_jump, 3) + " (input " + fmt (l_input_jump, 3) + "), " + l_frames.out + " frames")
			report_mark ("7 loop position @" + fmt (a_speed, 2), l_ok_position, l_outside.out + " positions outside " + l_start.out + " .. " + l_end.out + " (seen " + l_lowest.out + " .. " + l_highest.out + ")")
			assert_true ("no click at the wrap at " + fmt (a_speed, 2), l_ok_jump)
			assert_true ("position inside the loop at " + fmt (a_speed, 2), l_ok_position)
			if a_speed <= 1.0 then
				assert_true ("onset count of ten passes at " + fmt (a_speed, 2), l_ok_count)
			end
		end

feature {NONE} -- Speed measurements

	time_render (a_song: STRETCH_SOURCE; a_speed: REAL_64; a_four: BOOLEAN; a_id: STRING; a_limit: REAL_64; a_has_mark: BOOLEAN)
			-- Render the whole song in 4,096-frame calls, five times; report the median.
		local
			l_times: ARRAYED_LIST [REAL_64]
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_run, l_audio: INTEGER
			t0: REAL_64
		do
			create l_times.make (5)
			create l_buffer.make (4096 * 8)
			from l_run := 1 until l_run > 5 loop
				create l_player.make (a_song)
				l_player.set_speed (a_speed)
				l_player.set_overlap_four (a_four)
				l_audio := 0
				t0 := probe.now
				from until l_player.is_at_end loop
					l_player.render (l_buffer.item, 4096)
					l_audio := l_audio + l_player.last_render_audio_frames
				end
				l_times.extend (probe.now - t0)
				l_run := l_run + 1
			end
			print ("  " + a_id + ": " + l_audio.out + " output frames (" + fmt (l_audio / Rate, 1) + " s of audio)%N")
			report_timing (a_id, l_times, a_limit, l_audio / Rate, a_has_mark)
		end

	report_timing (a_id: STRING; a_times: ARRAYED_LIST [REAL_64]; a_limit, a_audio_seconds: REAL_64; a_has_mark: BOOLEAN)
			-- Print every run and the median; verdict against `a_limit' when there is a mark.
		local
			l_sorted: ARRAYED_LIST [REAL_64]
			l_median: REAL_64
			i, j: INTEGER
			l_swap: REAL_64
			l_text: STRING
		do
			create l_sorted.make (a_times.count)
			l_sorted.append (a_times)
			from i := 1 until i >= l_sorted.count loop
				from j := 1 until j > l_sorted.count - i loop
					if l_sorted.i_th (j) > l_sorted.i_th (j + 1) then
						l_swap := l_sorted.i_th (j)
						l_sorted.put_i_th (l_sorted.i_th (j + 1), j)
						l_sorted.put_i_th (l_swap, j + 1)
					end
					j := j + 1
				end
				i := i + 1
			end
			l_median := l_sorted.i_th ((l_sorted.count + 1) // 2)
			l_text := "runs"
			from i := 1 until i > a_times.count loop
				l_text := l_text + " " + fmt (a_times.i_th (i), 3)
				i := i + 1
			end
			l_text := l_text + " s, median " + fmt (l_median, 3) + " s, " + fmt (a_audio_seconds / l_median.max (0.0001), 1) + " times real time"
			if a_has_mark then
				report_mark (a_id, l_median <= a_limit, l_text + " (limit " + fmt (a_limit, 1) + " s)")
			else
				print ("  " + a_id + " (no mark): " + l_text + "%N")
			end
		end

feature {NONE} -- Helpers

	groove_cache: detachable STRETCH_SOURCE
			-- The analyzed groove, made once.

	groove: STRETCH_SOURCE
			-- The synthetic groove of S1 (17 bars, 1,799,280 frames), analyzed.
		do
			if attached groove_cache as l_cached then
				Result := l_cached
			else
				Result := groove_maker.new_groove
				Result.analyze
				groove_cache := Result
			end
		ensure
			analyzed: Result.is_analyzed
		end

	groove_maker: STRETCH_GROOVE
			-- Makes the test material.
		once
			create Result
		end

	probe: STRETCH_PROBE
			-- Measurements.
		once
			create Result
		end

	offline: STRETCH_OFFLINE
			-- Whole-song stretcher.
		once
			create Result
		end

	wav: STRETCH_WAV
			-- WAV writer.
		once
			create Result
		end

	math: DOUBLE_MATH
			-- Mathematical functions.
		once
			create Result
		end

	Rate: INTEGER = 44100
			-- Sample rate of the test material.

	Bar_frames: INTEGER = 105840
			-- Frames per bar of the groove.

	render_whole (a_source: STRETCH_SOURCE; a_speed: REAL_64; a_four: BOOLEAN): STRETCH_SOURCE
			-- Everything of `a_source' at `a_speed', through a player with the given quality setting.
		local
			l_player: STRETCH_PLAYER
			l_buffer: MANAGED_POINTER
			l_capacity, l_done, l_chunk: INTEGER
		do
			l_capacity := (a_source.frames / a_speed).ceiling + 4096
			create l_buffer.make (l_capacity * a_source.channels * 4)
			create l_player.make (a_source)
			l_player.set_speed (a_speed)
			l_player.set_overlap_four (a_four)
			from until l_player.is_at_end loop
				l_chunk := (l_capacity - l_done).min (4096)
				l_player.render (l_buffer.item.plus (l_done * a_source.channels * 4), l_chunk)
				l_done := l_done + l_player.last_render_audio_frames
			end
			create Result.make_from_pointer (l_buffer.item, a_source.channels, a_source.sample_rate, l_done)
		end

	overlap_text (a_four: BOOLEAN): STRING
			-- " (75 percent overlap)" or nothing.
		do
			if a_four then
				Result := " (75 percent overlap)"
			else
				Result := ""
			end
		end

	seed: INTEGER_64
			-- State of the pseudo-random generator.

	random_between (a_low, a_high: INTEGER): INTEGER
			-- A pseudo-random integer in a_low .. a_high (Park and Miller's minimal standard generator).
		require
			range_valid: a_low <= a_high
		do
			seed := (seed * 48271) \\ 2147483647
			Result := a_low + (seed \\ (a_high - a_low + 1)).to_integer_32
		ensure
			in_range: Result >= a_low and Result <= a_high
		end

	fmt (a_x: REAL_64; a_decimals: INTEGER): STRING
			-- `a_x' with `a_decimals' digits after the point, with a minus sign when negative.
		require
			decimals_valid: a_decimals >= 0 and a_decimals <= 6
		local
			l_scale, l_scaled: INTEGER_64
			l_frac: STRING
			i: INTEGER
		do
			l_scale := 1
			from i := 1 until i > a_decimals loop
				l_scale := l_scale * 10
				i := i + 1
			end
			l_scaled := (a_x.abs * l_scale).rounded_real_64.truncated_to_integer_64
			Result := (l_scaled // l_scale).out
			if a_decimals > 0 then
				l_frac := (l_scaled \\ l_scale).out
				from until l_frac.count >= a_decimals loop
					l_frac.prepend_character ('0')
				end
				Result.append_character ('.')
				Result.append (l_frac)
			end
			if a_x < 0.0 and l_scaled > 0 then
				Result.prepend_character ('-')
			end
		ensure
			not_empty: not Result.is_empty
		end

	sci (a_x: REAL_64): STRING
			-- `a_x' in scientific notation with three digits.
		local
			l_exp, l_digits: INTEGER
			l_m: REAL_64
			l_text: STRING
		do
			if a_x = 0.0 then
				Result := "0"
			else
				l_exp := math.log10 (a_x.abs).floor
				l_m := a_x.abs / (10.0 ^ l_exp)
				l_digits := (l_m * 100.0).rounded
				if l_digits >= 1000 then
					l_digits := l_digits // 10
					l_exp := l_exp + 1
				end
				l_text := l_digits.out
				Result := l_text.substring (1, 1) + "." + l_text.substring (2, 3) + "e" + l_exp.out
				if a_x < 0.0 then
					Result.prepend_character ('-')
				end
			end
		end

end
