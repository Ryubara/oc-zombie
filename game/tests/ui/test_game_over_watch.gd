# The game-over watch: the run's end, listened to. A player of the `player` group dies while the
# watch's scene is the tree's `current_scene`: the run's round and points travel to the screen
# through `ScreenHost` (which pauses the tree and releases the mouse), once. Outside a run — the
# scene runner's tests, the menu — the watch is inert. The best record itself is `test_best_run.gd`.
extends GdUnitTestSuite

var _previous_scene: Node
var _touch_mouse := true
var _arena: PlayArena
var _player: Player
var _manager: RoundManager
var _host: ScreenHost
var _watch: GameOverWatch


func before_test() -> void:
	_touch_mouse = Input.emulate_mouse_from_touch
	UIMotion.reduced = true
	# The watch acts only in the tree's current scene (the run's scene); the suite stands in
	# for it, as `test_zombie_driver.gd` does for the driver.
	_previous_scene = get_tree().current_scene
	get_tree().current_scene = self
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	# The player first: the watch connects the group's players at its ready.
	_player = _arena.add_player(Vector3.ZERO)
	_manager = auto_free(RoundManager.new())
	add_child(_manager)
	_manager.start_round(1)
	_manager.add_points(120)
	_host = auto_free(ScreenHost.new())
	_host.pause_on_focus_loss = false
	add_child(_host)
	_watch = auto_free(GameOverWatch.new())
	_host.add_child(_watch)
	await InputSim.ticks(get_tree(), 2)


func after_test() -> void:
	get_tree().paused = false
	await MenuFixture.clear(get_tree())
	UIMotion.reduced = false
	get_tree().current_scene = _previous_scene
	Input.emulate_mouse_from_touch = _touch_mouse
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioDrain.stop_all(_arena)
	_watch = null
	_host = null
	_manager = null
	_player = null
	_arena = null


func test_a_death_in_the_run_opens_the_screen_over_the_paused_game() -> void:
	_player.die()
	await MenuFixture.settle(get_tree())
	var screen := UIRouter.top() as GameOverScreen
	assert_object(screen).is_not_null()
	assert_dict(screen.params).is_equal({"round": 1, "points": 120})
	assert_bool(get_tree().paused).is_true()
	assert_int(UIRouter.depth()).is_equal(1)


func test_a_second_death_does_not_open_a_second_screen() -> void:
	_player.die()
	await MenuFixture.settle(get_tree())
	var screen := UIRouter.top()
	# The watch has seen the run end: another death (a puppet's, a second life's) changes nothing.
	_player.emit_signal(&"died")
	await MenuFixture.settle(get_tree())
	assert_object(UIRouter.top()).is_same(screen)
	assert_int(UIRouter.depth()).is_equal(1)


func test_the_watch_is_inert_outside_a_run() -> void:
	# Without the run as the tree's current scene, a death opens nothing.
	get_tree().current_scene = null
	_player.die()
	await MenuFixture.settle(get_tree())
	assert_int(UIRouter.depth()).is_zero()
	assert_bool(get_tree().paused).is_false()
