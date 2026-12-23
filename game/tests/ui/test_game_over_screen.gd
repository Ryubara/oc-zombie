# The game-over screen: the round reached, the points held and the best run so far; `Restart`
# begins the run again — the tree's scene reload, or the test's own counter through the `reloader`
# seam, after the host has closed and unpaused — and `Main menu` leaves for the menu. Esc does
# not close it: there is no going back into a run that ended.
extends GdUnitTestSuite

const SCREEN := "res://ui/menus/game_over_screen.tscn"

var _touch_mouse := true


func before_test() -> void:
	_touch_mouse = Input.emulate_mouse_from_touch
	UIMotion.reduced = true


func after_test() -> void:
	UIMotion.reduced = false
	get_tree().paused = false
	await MenuFixture.clear(get_tree())
	Input.emulate_mouse_from_touch = _touch_mouse
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _show(params := {}) -> GameOverScreen:
	UIRouter.reset((load(SCREEN) as PackedScene).instantiate(), UITransition.Kind.CUT, params)
	assert_bool(await MenuFixture.settle(get_tree())).is_true()
	return UIRouter.top() as GameOverScreen


func test_the_screen_shows_the_round_the_points_and_the_best() -> void:
	var screen := await _show({"round": 7, "points": 350})
	assert_str((screen.get_node("%RoundLabel") as Label).text).is_equal("Round reached: 7")
	assert_str((screen.get_node("%PointsLabel") as Label).text).is_equal("Points held: 350")
	# The harness run's default path is empty (`BestRun`): there is no record to show.
	assert_str((screen.get_node("%BestLabel") as Label).text).is_equal("Best run: none yet")


func test_the_screen_reads_the_runs_manager_without_params() -> void:
	var manager: RoundManager = auto_free(RoundManager.new())
	add_child(manager)
	manager.start_round(2)
	manager.add_points(120)
	var screen := await _show()
	assert_str((screen.get_node("%RoundLabel") as Label).text).is_equal("Round reached: 2")
	assert_str((screen.get_node("%PointsLabel") as Label).text).is_equal("Points held: 120")


func test_the_screen_refuses_to_go_back_and_starts_on_restart() -> void:
	var screen := await _show()
	assert_bool(screen.allow_back).is_false()
	assert_object(get_viewport().gui_get_focus_owner()).is_same(screen.get_node("%RestartButton"))
	InputSim.key(KEY_ESCAPE, true)
	InputSim.key(KEY_ESCAPE, false)
	await MenuFixture.settle(get_tree())
	assert_object(UIRouter.top()).is_same(screen)


func test_restart_starts_the_run_over_through_the_seam() -> void:
	var screen := await _show()
	var started: Array[int] = []
	screen.reloader = func() -> void: started.append(1)
	(screen.get_node("%RestartButton") as Button).pressed.emit()
	assert_array(started).is_equal([1])


func test_restart_closes_the_host_before_the_run_starts_over() -> void:
	var host := ScreenHost.new()
	host.pause_on_focus_loss = false
	add_child(host)
	host.open(load(SCREEN), UITransition.Kind.CUT)
	await MenuFixture.settle(get_tree())
	assert_bool(host.is_open()).is_true()
	assert_bool(get_tree().paused).is_true()
	var screen := UIRouter.top() as GameOverScreen
	var started: Array[int] = []
	screen.reloader = func() -> void: started.append(1)
	(screen.get_node("%RestartButton") as Button).pressed.emit()
	await MenuFixture.settle(get_tree())
	assert_bool(host.is_open()).is_false()
	assert_bool(get_tree().paused).is_false()
	assert_array(started).is_equal([1])
	host.free()


func test_the_main_menu_button_leaves_for_the_menu_scene() -> void:
	var host := ScreenHost.new()
	host.pause_on_focus_loss = false
	add_child(host)
	host.open(load(SCREEN), UITransition.Kind.CUT)
	await MenuFixture.settle(get_tree())
	var changed: Array[String] = []
	host.scene_changer = func(path: String) -> void: changed.append(path)
	var screen := UIRouter.top() as GameOverScreen
	(screen.get_node("%MainMenuButton") as Button).pressed.emit()
	assert_array(changed).is_equal(["res://ui/menus/menu_scene.tscn"])
	assert_bool(host.is_open()).is_false()
	assert_bool(get_tree().paused).is_false()
	host.free()
