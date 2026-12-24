# The round manager's rounds: the design's curve pinned by value (health 150 +100 a round
# to 950, then 10% compounding; the count table then 24 + floor(0.09 round²); the spawn gap
# about 2 s shrinking ×0.95 to its 0.08 floor at round 64; the speed 0.85 climbing 0.22 a
# round to its 5.0 cap at round 20), the alive cap, the round-start and round-end transitions,
# the spawn schedule the spawner reads, and the reporting API the zombie driver calls: spawn
# accounting, the quota met ending the round, the beat, and the auto-advance with its signals
# in order. The round-1 grace, the melee anchor and the curve's shape are test_balance_curve's.
extends GdUnitTestSuite


func test_the_health_curve_is_the_design_numbers() -> void:
	var expected := [150, 250, 350, 450, 550, 650, 750, 850, 950, 1045, 1149, 1264]
	for index in expected.size():
		assert_int(RoundManager.zombie_health(index + 1)).is_equal(expected[index])
	# The docs' landmarks beyond the table.
	assert_int(RoundManager.zombie_health(20)).is_equal(2710)
	assert_int(RoundManager.zombie_health(30)).is_equal(7030)


func test_the_count_curve_is_the_design_numbers() -> void:
	var expected := [6, 8, 13, 18, 24, 27, 28, 28, 29, 33, 34, 36]
	for index in expected.size():
		assert_int(RoundManager.zombie_count(index + 1)).is_equal(expected[index])
	assert_int(RoundManager.zombie_count(20)).is_equal(60)
	assert_int(RoundManager.zombie_count(30)).is_equal(105)
	assert_int(RoundManager.zombie_count(50)).is_equal(249)


func test_the_spawn_gap_shrinks_to_its_floor() -> void:
	# Round 1 sits in the design's "~2–3 s".
	var first := RoundManager.spawn_delay(1)
	assert_float(first).is_between(2.0, 3.0)
	# It shrinks ×0.95 a round while above the floor, and never below it.
	for number in range(2, 64):
		var gap := RoundManager.spawn_delay(number)
		var shrunk := RoundManager.spawn_delay(number - 1) * RoundManager.SPAWN_SHRINK
		assert_float(gap).is_equal_approx(shrunk, 0.000001)
		assert_bool(gap > RoundManager.SPAWN_FLOOR).is_true()
	# It bottoms out at its floor near round 64 and stays there.
	assert_float(RoundManager.spawn_delay(64)).is_equal(RoundManager.SPAWN_FLOOR)
	assert_float(RoundManager.spawn_delay(100)).is_equal(RoundManager.SPAWN_FLOOR)


func test_the_speed_curve_climbs_to_its_cap() -> void:
	# Round 1 shambles at 0.85 — about half the player's walk (1.7); the curve climbs 0.22 a
	# round to the player's walk at round 5, the player's run (4.0) near round 15, and its 5.0
	# cap at round 20: above the run, below the sprint (6.5).
	assert_float(RoundManager.zombie_speed(1)).is_equal_approx(0.85, 0.000001)
	assert_float(RoundManager.zombie_speed(5)).is_equal_approx(1.73, 0.000001)
	assert_float(RoundManager.zombie_speed(10)).is_equal_approx(2.83, 0.000001)
	assert_float(RoundManager.zombie_speed(15)).is_equal_approx(3.93, 0.000001)
	assert_float(RoundManager.zombie_speed(20)).is_equal(RoundManager.SPEED_CAP)
	assert_float(RoundManager.zombie_speed(50)).is_equal(RoundManager.SPEED_CAP)


func test_the_alive_cap_is_the_design_number() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	assert_int(rounds.alive_cap).is_equal(24)


func test_a_round_starts_with_its_curve_numbers() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	var changed: Array[int] = []
	var started: Array[int] = []
	rounds.round_changed.connect(func(value: int) -> void: changed.append(value))
	rounds.round_started.connect(func(value: int) -> void: started.append(value))
	rounds.start_round(1)
	assert_int(rounds.round).is_equal(1)
	assert_int(rounds.zombies_to_spawn).is_equal(6)
	assert_int(rounds.zombies_remaining).is_equal(6)
	assert_float(rounds.spawn_interval).is_equal_approx(RoundManager.spawn_delay(1), 0.000001)
	assert_array(changed).is_equal([1])
	assert_array(started).is_equal([1])


func test_next_round_starts_the_next_one() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	rounds.next_round()
	assert_int(rounds.round).is_equal(1)
	rounds.next_round()
	assert_int(rounds.round).is_equal(2)
	assert_int(rounds.zombies_to_spawn).is_equal(8)
	assert_int(rounds.zombies_remaining).is_equal(8)


func test_the_last_kill_ends_the_round_and_advances_by_itself() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	var order: Array[String] = []
	rounds.round_changed.connect(func(value: int) -> void: order.append("changed %d" % value))
	rounds.round_started.connect(func(value: int) -> void: order.append("started %d" % value))
	rounds.round_ended.connect(func(value: int) -> void: order.append("ended %d" % value))
	rounds.start_round(1)
	for _kill in range(5):
		assert_bool(rounds.report_zombie_killed()).is_false()
	assert_bool(rounds.report_zombie_killed()).is_true()
	assert_int(rounds.zombies_remaining).is_equal(0)
	# The beat runs on the caller's clock: no spawn is due while it counts down, and the
	# next round starts by itself when it ends.
	assert_float(rounds.next_spawn_delay()).is_equal(RoundManager.ROUND_BEAT_SECONDS)
	assert_bool(rounds.advance(1.0)).is_false()
	assert_bool(rounds.advance(2.0)).is_false()
	assert_int(rounds.round).is_equal(2)
	assert_int(rounds.zombies_to_spawn).is_equal(8)
	assert_int(rounds.zombies_remaining).is_equal(8)
	# The new round's first zombie is due at once.
	assert_bool(rounds.advance(0.5)).is_true()
	assert_array(order).is_equal(["changed 1", "started 1", "ended 1", "changed 2", "started 2"])


func test_a_killing_report_during_the_beat_is_ignored() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	rounds.start_round(1)
	for _kill in range(6):
		rounds.report_zombie_killed()
	var points_at_end := rounds.points
	assert_bool(rounds.report_zombie_killed()).is_false()
	assert_int(rounds.points).is_equal(points_at_end)


func test_spawn_accounting_and_the_quota() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	# Round 5 is the first whose count (24) reaches the alive cap.
	rounds.start_round(5)
	assert_int(rounds.zombies_to_spawn).is_equal(24)
	for _spawn in range(24):
		rounds.report_zombie_spawned()
	assert_int(rounds.zombies_to_spawn).is_equal(0)
	# A report beyond the quota is ignored, and the kills still owed are the round's.
	rounds.report_zombie_spawned()
	assert_int(rounds.zombies_to_spawn).is_equal(0)
	assert_int(rounds.zombies_remaining).is_equal(24)
	# With the quota spent no spawn is due, however long the round runs.
	assert_bool(rounds.advance(100.0)).is_false()
	assert_float(rounds.next_spawn_delay()).is_equal(0.0)


func test_the_spawn_schedule_releases_one_per_gap() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	# A later round: the first round holds its spawns a grace, which test_balance_curve pins.
	rounds.start_round(2)
	# The round's first zombie is due at once.
	assert_bool(rounds.advance(0.5)).is_true()
	# Then one per gap: half a gap early is not due, the next half is.
	assert_bool(rounds.advance(rounds.spawn_interval * 0.5)).is_false()
	assert_bool(rounds.advance(rounds.spawn_interval * 0.5)).is_true()


func test_no_round_means_no_spawns_and_no_reports() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	assert_bool(rounds.advance(1.0)).is_false()
	assert_float(rounds.next_spawn_delay()).is_equal(0.0)
	rounds.report_zombie_spawned()
	assert_int(rounds.zombies_to_spawn).is_equal(0)
	assert_bool(rounds.report_zombie_killed()).is_false()
	assert_int(rounds.points).is_equal(0)


func test_starting_a_round_again_resets_its_reserve() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	rounds.start_round(2)
	rounds.report_zombie_spawned()
	rounds.report_zombie_killed()
	rounds.start_round(3)
	assert_int(rounds.round).is_equal(3)
	assert_int(rounds.zombies_to_spawn).is_equal(13)
	assert_int(rounds.zombies_remaining).is_equal(13)


func test_the_manager_joins_the_rounds_group() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	add_child(rounds)
	assert_bool(rounds.is_in_group(&"rounds")).is_true()
