# The points economy: the design's earn table pinned by value (hit 10, torso 60, limb 50,
# headshot 100, melee 130), the rewards the reporting API pays (report_zombie_hit,
# report_zombie_killed by kind, the torso by default), the spend rules at their edges
# (nothing, too much, exactly enough, a negative cost), and that the total never goes below
# zero. Save/load is a later PR: the PERSISTENCE HOOK in the script is where it plugs in.
extends GdUnitTestSuite


func test_the_earn_table_is_the_design_numbers() -> void:
	assert_int(RoundManager.HIT_REWARD).is_equal(10)
	assert_int(RoundManager.kill_reward(RoundManager.KillKind.TORSO)).is_equal(60)
	assert_int(RoundManager.kill_reward(RoundManager.KillKind.LIMB)).is_equal(50)
	assert_int(RoundManager.kill_reward(RoundManager.KillKind.HEAD)).is_equal(100)
	assert_int(RoundManager.kill_reward(RoundManager.KillKind.MELEE)).is_equal(130)


func test_a_hit_pays_the_hit_reward() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	var seen: Array[int] = []
	rounds.points_changed.connect(func(value: int) -> void: seen.append(value))
	rounds.report_zombie_hit()
	assert_int(rounds.points).is_equal(10)
	assert_array(seen).is_equal([10])
	rounds.report_zombie_hit()
	assert_int(rounds.points).is_equal(20)
	assert_array(seen).is_equal([10, 20])


func test_a_kill_pays_by_where_it_landed() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	rounds.start_round(1)
	assert_bool(rounds.report_zombie_killed(RoundManager.KillKind.HEAD)).is_false()
	assert_int(rounds.points).is_equal(100)
	assert_bool(rounds.report_zombie_killed(RoundManager.KillKind.MELEE)).is_false()
	assert_int(rounds.points).is_equal(230)
	assert_bool(rounds.report_zombie_killed(RoundManager.KillKind.LIMB)).is_false()
	assert_int(rounds.points).is_equal(280)
	# The torso is the default: a kill report without a kind pays 60.
	assert_bool(rounds.report_zombie_killed()).is_false()
	assert_int(rounds.points).is_equal(340)


func test_add_points_ignores_zero_and_negatives() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	var seen: Array[int] = []
	rounds.points_changed.connect(func(value: int) -> void: seen.append(value))
	rounds.add_points(0)
	rounds.add_points(-5)
	assert_int(rounds.points).is_equal(0)
	assert_array(seen).is_empty()
	rounds.add_points(250)
	assert_int(rounds.points).is_equal(250)
	assert_array(seen).is_equal([250])


func test_the_spend_rules_at_the_edges() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	# Nothing yet: nothing costs anything, and a negative cost is not a cost.
	assert_bool(rounds.can_afford(0)).is_true()
	assert_bool(rounds.can_afford(1)).is_false()
	assert_bool(rounds.can_afford(-1)).is_false()
	assert_bool(rounds.spend_points(1)).is_false()
	rounds.add_points(500)
	assert_bool(rounds.can_afford(500)).is_true()
	assert_bool(rounds.can_afford(501)).is_false()
	assert_bool(rounds.spend_points(501)).is_false()
	assert_int(rounds.points).is_equal(500)
	assert_bool(rounds.spend_points(500)).is_true()
	assert_int(rounds.points).is_equal(0)
	assert_bool(rounds.spend_points(1)).is_false()
	# Spending nothing succeeds and changes nothing.
	var seen: Array[int] = []
	rounds.points_changed.connect(func(value: int) -> void: seen.append(value))
	assert_bool(rounds.spend_points(0)).is_true()
	assert_int(rounds.points).is_equal(0)
	assert_array(seen).is_empty()


func test_points_never_go_below_zero() -> void:
	var rounds: RoundManager = auto_free(RoundManager.new())
	rounds.add_points(100)
	rounds.spend_points(60)
	assert_int(rounds.points).is_equal(40)
	rounds.spend_points(41)
	assert_int(rounds.points).is_equal(40)
	rounds.report_zombie_hit()
	assert_int(rounds.points).is_equal(50)
	assert_bool(rounds.spend_points(50)).is_true()
	assert_int(rounds.points).is_equal(0)
