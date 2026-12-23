# The boarded window: plank life and death (a chewed plank is gone, the last one opens the
# window), board-up repair (the most recently broken plank comes back, the repair pays the run's
# points up to the window's cap, the cap rising with the round), the player's own shot not
# harming the board (a lethal one still breaks it), and the one-byte net state.
extends GdUnitTestSuite

const BARRIER := "res://gameplay/barrier/barrier.tscn"

var _arena: PlayArena
var _player: Player
var _barrier: Barrier
var _manager: RoundManager


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_player = _arena.add_player(Vector3.ZERO)
	_manager = auto_free(RoundManager.new())
	add_child(_manager)
	_manager.start_round(1)
	_barrier = auto_free((load(BARRIER) as PackedScene).instantiate())
	_barrier.position = Vector3(10.0, 2.0, 0.0)
	add_child(_barrier)
	await InputSim.ticks(get_tree(), 2)


func after_test() -> void:
	InputSim.release_all()
	AudioDrain.stop_all(_arena)
	_barrier = null
	_manager = null
	_player = null
	_arena = null


func _planks() -> Array[Node3D]:
	var found: Array[Node3D] = []
	for child in _barrier.get_children():
		var plank := child as Node3D
		if plank is StaticBody3D and Health.of(plank) != null:
			found.append(plank)
	return found


func _board_up() -> void:
	(_barrier.get_node("Interactable") as Interactable).interact(_player)


func _chew(plank: Node3D, amount: float) -> void:
	Health.of(plank).apply(HitRecord.blow(amount, null))


func test_the_barrier_starts_boarded_with_three_planks() -> void:
	assert_bool(_barrier.is_boarded()).is_true()
	assert_int(_barrier.plank_count()).is_equal(3)
	assert_float(_planks()[0].position.y).is_equal_approx(-0.6, 0.0001)
	assert_float(_planks()[2].position.y).is_equal_approx(0.6, 0.0001)


func test_a_chewed_plank_is_gone_and_the_next_comes() -> void:
	var opened: Array[int] = []
	_barrier.opened.connect(func() -> void: opened.append(1))
	_chew(_planks()[0], 100.0)
	assert_int(_barrier.plank_count()).is_equal(2)
	assert_bool(_barrier.is_boarded()).is_true()
	assert_array(opened).is_empty()
	# The front is the next plank in the stack: the middle one, at y 0.
	assert_float(_barrier.front_plank().position.y).is_equal(0.0)


func test_the_last_plank_opening_says_opened() -> void:
	var opened: Array[int] = []
	_barrier.opened.connect(func() -> void: opened.append(1))
	for plank in _planks().duplicate():
		_chew(plank, 100.0)
	assert_array(opened).is_equal([1])
	assert_bool(_barrier.is_boarded()).is_false()
	assert_int(_barrier.plank_count()).is_equal(0)
	assert_object(_barrier.front_plank()).is_null()


func test_boarding_up_brings_the_last_broken_plank_back() -> void:
	_manager.add_points(100)
	_chew(_planks()[0], 100.0)
	_chew(_planks()[1], 100.0)
	assert_int(_barrier.plank_count()).is_equal(1)
	_board_up()
	assert_int(_barrier.plank_count()).is_equal(2)
	# The most recently broken comes back first, and the stack is by height again.
	assert_float(_barrier.front_plank().position.y).is_equal(0.0)
	_board_up()
	assert_int(_barrier.plank_count()).is_equal(3)
	assert_float(_barrier.front_plank().position.y).is_equal_approx(-0.6, 0.0001)
	assert_int(_manager.points).is_equal(120)


func test_boarding_up_pays_and_the_window_cap_holds() -> void:
	# Round 1's cap is 6: seven board-ups pay six times, ten points each.
	for index in 7:
		_chew(_barrier.front_plank(), 50.0)
		_board_up()
	assert_int(_manager.points).is_equal(60)


func test_the_cap_rises_with_the_round() -> void:
	_manager.start_round(3)
	# Round 3's cap is 6 + floor(0.5 x 3) = 7: seven board-ups pay seven times.
	for index in 7:
		_chew(_barrier.front_plank(), 50.0)
		_board_up()
	assert_int(_manager.points).is_equal(70)


func test_the_repair_window_resets_after_its_seconds() -> void:
	_barrier.repair_window_seconds = 1.0
	# Six board-ups fill round 1's window of six.
	for index in 6:
		_chew(_barrier.front_plank(), 50.0)
		_board_up()
	assert_int(_manager.points).is_equal(60)
	# The window runs out, and the next board-up pays again.
	await InputSim.ticks(get_tree(), 90)
	_chew(_barrier.front_plank(), 50.0)
	_board_up()
	assert_int(_manager.points).is_equal(70)


func test_boarding_up_is_a_no_op_when_every_plank_is_whole() -> void:
	_manager.add_points(100)
	_board_up()
	assert_int(_manager.points).is_equal(100)
	assert_int(_barrier.plank_count()).is_equal(3)


func test_a_players_own_shot_does_not_harm_the_board() -> void:
	var plank := _barrier.front_plank()
	var health := Health.of(plank)
	var shot := HitRecord.shot(30.0, &"chest", &"spine_03", Vector3.INF, Vector3.ZERO, 0.0, _player)
	health.apply(shot)
	assert_float(health.value).is_equal(100.0)
	assert_bool(health.is_dead()).is_false()


func test_a_lethal_player_shot_still_breaks_the_plank() -> void:
	var plank := _barrier.front_plank()
	var shot := HitRecord.shot(
		999.0, &"chest", &"spine_03", Vector3.INF, Vector3.ZERO, 0.0, _player
	)
	Health.of(plank).apply(shot)
	assert_int(_barrier.plank_count()).is_equal(2)


func test_the_board_up_is_off_when_nothing_needs_boarding() -> void:
	var usable := _barrier.get_node("Interactable") as Interactable
	# Whole planks and nothing in the graveyard: there is nothing to board.
	assert_bool(usable.enabled).is_false()
	_chew(_barrier.front_plank(), 50.0)
	assert_bool(usable.enabled).is_true()
	_board_up()
	assert_bool(usable.enabled).is_false()


func test_the_net_state_is_one_byte_of_plank_count() -> void:
	assert_array(_barrier.net_write(0)).is_equal([3])
	assert_bool(_barrier.net_read(PackedByteArray([2]), 0)).is_true()
	assert_int(_barrier.plank_count()).is_equal(2)
	assert_bool(_barrier.net_read(PackedByteArray([3]), 0)).is_true()
	assert_int(_barrier.plank_count()).is_equal(3)
	assert_bool(_barrier.net_read(PackedByteArray([1, 2]), 0)).is_false()
