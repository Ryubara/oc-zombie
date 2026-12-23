# The paid door: a locked `door.tscn` instance with a `PaidDoor` child. The first use pays the
# price (the run's manager, in the `rounds` group), unlocks and opens the door; the run that
# cannot pay keeps it locked (the door said `blocked`, the manager said `spend_rejected`); a paid
# door is an ordinary door after that. One case walks the pay through the player's own
# interactor, as a player does.
extends GdUnitTestSuite

const DOOR := "res://gameplay/door/door.tscn"

var _arena: PlayArena
var _player: Player
var _door: Door
var _paid: PaidDoor
var _manager: RoundManager


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_player = _arena.add_player(Vector3.ZERO)
	_manager = auto_free(RoundManager.new())
	add_child(_manager)
	_manager.start_round(1)
	_door = auto_free((load(DOOR) as PackedScene).instantiate())
	_door.locked = true
	_door.position = Vector3.ZERO
	add_child(_door)
	_paid = auto_free(PaidDoor.new())
	_paid.name = "PaidDoor"
	_paid.price = 750
	_door.add_child(_paid)
	# The player stands within the reach of the door's `Interactable`, facing it.
	_player.position = Vector3(0.0, 0.0, 1.2)
	_player.facing = PI
	await InputSim.ticks(get_tree(), 2)


func after_test() -> void:
	InputSim.release_all()
	AudioDrain.stop_all(_arena)
	_paid = null
	_door = null
	_manager = null
	_player = null
	_arena = null


func _usable() -> Interactable:
	for child in _door.get_children():
		if child is Interactable:
			return child
	return null


func test_the_first_use_pays_and_opens_the_door() -> void:
	var blocked: Array[int] = []
	_door.blocked.connect(func() -> void: blocked.append(1))
	_manager.add_points(1000)
	_usable().interact(_player)
	assert_array(blocked).is_equal([1])
	assert_int(_manager.points).is_equal(250)
	assert_bool(_door.locked).is_false()
	await InputSim.ticks(get_tree(), 60)
	assert_bool(_door.is_open()).is_true()


func test_the_run_cannot_pay_and_the_door_stays_locked() -> void:
	var refused: Array[int] = []
	_manager.spend_rejected.connect(func(cost: int) -> void: refused.append(cost))
	_usable().interact(_player)
	assert_array(refused).is_equal([750])
	assert_int(_manager.points).is_equal(0)
	assert_bool(_door.locked).is_true()
	assert_float(_door.openness()).is_equal(0.0)


func test_a_paid_door_is_an_ordinary_door() -> void:
	_manager.add_points(1000)
	_usable().interact(_player)
	await InputSim.ticks(get_tree(), 60)
	assert_bool(_door.is_open()).is_true()
	# Closing and opening again costs nothing.
	_usable().interact(_player)
	await InputSim.ticks(get_tree(), 60)
	assert_float(_door.openness()).is_equal(0.0)
	assert_int(_manager.points).is_equal(250)
	_usable().interact(_player)
	await InputSim.ticks(get_tree(), 60)
	assert_bool(_door.is_open()).is_true()
	assert_int(_manager.points).is_equal(250)


func test_the_prompt_shows_the_price_then_the_plain_word() -> void:
	assert_str(_usable().prompt).is_equal("Open — 750 points")
	_manager.add_points(1000)
	_usable().interact(_player)
	assert_str(_usable().prompt).is_equal("Open")


func test_the_prompt_text_is_the_price_near_and_empty_when_paid_or_far() -> void:
	assert_str(_paid.prompt_text(_player)).is_equal("Open — 750 points")
	_player.position = Vector3(6.0, 0.0, 0.0)
	assert_str(_paid.prompt_text(_player)).is_equal("")
	_player.position = Vector3(0.0, 0.0, 1.2)
	_manager.add_points(1000)
	_usable().interact(_player)
	assert_str(_paid.prompt_text(_player)).is_equal("")


func test_the_pay_walks_through_the_players_own_interactor() -> void:
	_manager.add_points(1000)
	var used := _player.interact()
	assert_object(used).is_same(_door)
	assert_int(_manager.points).is_equal(250)
	assert_bool(_door.locked).is_false()
