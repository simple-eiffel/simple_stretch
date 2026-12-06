note
	description: "Test application for SIMPLE_STRETCH"
	author: "Larry Rix"

class
	TEST_APP

inherit
	ARGUMENTS_32

create
	make

feature {NONE} -- Initialization

	make
			-- Run the tests (no arguments) or write the listening files (argument `wavs').
		do
			create lib_tests
			if argument_count >= 1 and then argument (1).same_string ("wavs") then
				print ("Writing the SIMPLE_STRETCH listening files...%N")
				lib_tests.write_listening_files
			else
				run_all
			end
		end

	run_all
			-- Every test, then the verdict of every pass mark.
		local
			i: INTEGER
		do
			print ("Running SIMPLE_STRETCH tests...%N%N")
			passed := 0
			failed := 0
			run_test (agent lib_tests.test_source_basics, "test_source_basics")
			run_test (agent lib_tests.test_marks_a_to_d, "test_marks_a_to_d")
			run_test (agent lib_tests.test_onset_margins, "test_onset_margins")
			run_test (agent lib_tests.test_attacks_copied_exactly, "test_attacks_copied_exactly")
			run_test (agent lib_tests.test_attack_localization, "test_attack_localization")
			run_test (agent lib_tests.test_timeline_position, "test_timeline_position")
			run_test (agent lib_tests.test_speed_one_identity, "test_speed_one_identity")
			run_test (agent lib_tests.test_chunk_independence, "test_chunk_independence")
			run_test (agent lib_tests.test_position_ramp, "test_position_ramp")
			run_test (agent lib_tests.test_seek, "test_seek")
			run_test (agent lib_tests.test_speed_change, "test_speed_change")
			run_test (agent lib_tests.test_loop, "test_loop")
			run_test (agent lib_tests.test_offline_equals_player, "test_offline_equals_player")
			run_test (agent lib_tests.test_end_of_source, "test_end_of_source")
			run_test (agent lib_tests.test_overlap_four, "test_overlap_four")
			run_test (agent lib_tests.test_channel_counts, "test_channel_counts")
			run_test (agent lib_tests.test_facade, "test_facade")
			run_test (agent lib_tests.test_companion, "test_companion")
			run_test (agent lib_tests.test_speed_performance, "test_speed_performance")
			print ("%N========================%N")
			print ("Results: " + passed.out + " passed, " + failed.out + " failed%N")
			print ("Pass marks: " + lib_tests.mark_passes.out + " PASS, " + lib_tests.mark_accepted.count.out + " ACCEPTED, " + lib_tests.mark_failures.count.out + " FAIL%N")
			from i := 1 until i > lib_tests.mark_accepted.count loop
				print ("  ACCEPTED (counting-detector limit; Larry 2026-11-28; mark A confirms every hit) " + lib_tests.mark_accepted.i_th (i) + "%N")
				i := i + 1
			end
			from i := 1 until i > lib_tests.mark_failures.count loop
				print ("  FAIL " + lib_tests.mark_failures.i_th (i) + "%N")
				i := i + 1
			end
			if failed > 0 then
				print ("TESTS FAILED%N")
			else
				print ("ALL TESTS PASSED%N")
			end
		end

feature {NONE} -- Test Infrastructure

	lib_tests: LIB_TESTS
			-- The tests (they keep the pass-mark tally).

	run_test (a_test: PROCEDURE; a_name: STRING)
			-- Run a single test.
		local
			l_failed: BOOLEAN
		do
			if not l_failed then
				print ("[RUN ] " + a_name + "%N")
				a_test.call (Void)
				passed := passed + 1
				print ("[PASS] " + a_name + "%N")
			end
		rescue
			l_failed := True
			failed := failed + 1
			print ("[FAIL] " + a_name + "%N")
			if attached (create {EXCEPTION_MANAGER}).last_exception as al_e and then attached al_e.description as al_why then
				print ("       why: " + al_why.to_string_8 + "%N")
			end
			retry
		end

	passed: INTEGER
	failed: INTEGER

end
