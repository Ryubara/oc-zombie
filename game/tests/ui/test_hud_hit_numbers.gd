# The combat feedback overlay (`HudHitNumbers`): the damage number a hit says at its place, the
# points popups the earn moments pay — the kill's pop and the hit's tick — gated on the economy's
# own payment window and showing the points the run really gained, a spend silent, a death
# erasing the pending hit tick (the economy's rule mirrored). The wiring is the `RunAudio`'s,
# proved here the way the driver's is: a `BehaviourArena` stood up as the run (the run-scene
# gate), a real `RoundManager`, spawner and driver, and the overlay adopting them by group. The
# pins are the presence and the wiring — the amounts are read off the manager, never hardcoded
# (the balance sweep owns the values).
extends GdUnitTestSuite

const ZOMBIE := "res://gameplay/ai/characters/zombie.tscn"
const WIDGET := "res://ui/hud/hud_hit_numbers.tscn"
const MAIN := "res://main.tscn"
## The slack a place assertion carries: the horde's bodies step between the hit and the read.
const SLACK := Vector3.ONE * 0.5

var _arena: BehaviourArena
var _manager: RoundManager
var _spawner: AiSpawner
var _widget: HudHitNumbers
var _host: Control
var _previous_scene: Node


func before_test() -> void:
	_arena = auto_free(BehaviourArena.new())
	add_child(_arena)
	_arena.build()
	await _arena.settle()
	_arena.add_director()
	# The overlay acts only in the tree's current scene (the run-scene gate, the driver's own):
	# this suite stands its copy of the world up as the run, and gives it back after.
	_previous_scene = get_tree().current_scene
	get_tree().current_scene = self
	_manager = RoundManager.new()
	_arena.add_child(_manager)
	# Round 2, not round 1: the balance sweep holds the run's first round's spawns a grace
	# (`ROUND_ONE_GRACE`, 8 s of game time) — too long for a suite's tick budget. A later round
	# holds nothing, and the driver adopts a round already running instead of kicking one off.
	_manager.start_round(2)
	_spawner = ZombieSpawner.new()
	_spawner.scene = load(ZOMBIE)
	_spawner.count = 2
	_spawner.markers = [_marker(Vector3(-4.0, 0.0, -4.0)), _marker(Vector3(4.0, 0.0, -4.0))]
	_spawner.respawn_delay = -1.0
	_spawner.wake_range = 0.0
	_spawner.enabled = false
	_arena.add_child(_spawner)
	# The driver reports the horde's hits and kills to the manager — the payments the overlay's
	# popups mirror. It adopts the round already running (round 2 above) instead of kicking one off.
	var driver := ZombieDriver.new()
	_arena.add_child(driver)
	# The overlay under a Control host (the `Hud`'s root's stand-in: the projection divides by
	# its scale, the way it divides by the root's).
	_host = Control.new()
	_arena.add_child(_host)
	_widget = auto_free((load(WIDGET) as PackedScene).instantiate())
	_host.add_child(_widget)
	await _ticks(4)


func after_test() -> void:
	get_tree().current_scene = _previous_scene
	AudioDrain.stop_all(_arena)
	for spawner: AiSpawner in _arena.find_children("*", "AiSpawner", false, false):
		spawner.pool().clear()


func _ticks(count: int) -> void:
	for _i in count:
		await get_tree().physics_frame


## The round's first zombie (the driver's adoption spawns it through the adopted spawner).
func _first_zombie() -> AiCharacter:
	for _i in 10:
		if not _spawner.alive.is_empty():
			return _spawner.alive[0]
		await _ticks(1)
	assert_int(_spawner.alive.size()).is_equal(1)
	return _spawner.alive[0]


func _marker(spot: Vector3) -> Marker3D:
	var marker := Marker3D.new()
	marker.position = spot
	_arena.add_child(marker)
	return marker


## A camera looking along -Z from `spot`, for the projection's tests.
func _camera_at(spot: Vector3) -> Camera3D:
	var camera := Camera3D.new()
	camera.position = spot
	_arena.add_child(camera)
	camera.make_current()
	return camera


## What the manager paid since `was`: what a popup must show, whatever the balance sets.
func _paid(was: int) -> int:
	return _manager.points - was


# The overlay in the run's own HUD: full-screen under the root, over the regions, every control
# in it ignoring the mouse like every other control under the root — and not one of the `Hud`'s
# counted parts (the widget count the layout pins stays the HUD's).
func test_the_overlay_sits_in_the_hud_scene_over_the_regions_and_ignores_the_mouse() -> void:
	var scene: Node = scene_runner(MAIN).scene()
	var hud: Hud = scene.get_node("Hud")
	var overlay: HudHitNumbers = hud.root.get_node("HitNumbers")
	assert_object(overlay).is_not_null()
	assert_bool(hud.root.is_ancestor_of(overlay)).is_true()
	assert_bool(hud.safe_area.is_ancestor_of(overlay)).is_false()
	assert_int(hud.widgets().size()).is_equal(11)
	assert_int(overlay.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	for node in overlay.find_children("*", "Control", true, false):
		assert_int((node as Control).mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)


# A hit on a zombie says a damage number wired to the hit: the signal carries the damage and the
# hit's own place, and the pooled label shows the damage (a camera gives the place to float it).
func test_a_hit_says_a_damage_number_wired_to_the_hit() -> void:
	var zombie := await _first_zombie()
	_camera_at(Vector3(0.0, 0.0, 10.0))
	var said: Array = []
	_widget.damage_shown.connect(
		func(amount: float, at: Vector3) -> void: said.append([amount, at])
	)
	var spot := zombie.global_position + Vector3.UP * 1.3
	zombie.take_hit(HitRecord.shot(25.0, &"chest", &"spine_03", spot, Vector3.FORWARD, 0.0))
	assert_int(said.size()).is_equal(1)
	var entry: Array = said[0]
	assert_float(entry[0]).is_equal(25.0)
	assert_vector(entry[1]).is_equal_approx(spot, Vector3.ONE * 0.001)
	assert_int(_widget._active.size()).is_equal(1)
	var label: Label = _widget._active[0]["label"]
	assert_str(label.text).is_equal("25")


# The kill pops the points the run was paid — the amount read off the manager, never pinned (the
# balance sweep owns the values) — at the killing blow's place.
func test_a_kill_pops_the_points_the_run_was_paid() -> void:
	var zombie := await _first_zombie()
	var said: Array = []
	_widget.points_shown.connect(func(amount: int, at: Vector3) -> void: said.append([amount, at]))
	var was_points := _manager.points
	var spot := zombie.global_position + Vector3.UP * 1.4
	zombie.take_hit(HitRecord.shot(500.0, &"head", &"Head", spot, Vector3.FORWARD, 0.0))
	assert_int(_paid(was_points)).is_greater(0)  # The economy paid the kill.
	assert_int(said.size()).is_equal(1)
	var entry: Array = said[0]
	assert_int(entry[0]).is_equal(_paid(was_points))
	assert_vector(entry[1]).is_equal_approx(spot, Vector3.ONE * 0.001)


# A hit the zombie lived through ticks its points when the flush pays them (the economy's own
# deferred beat) — a blow with no point says them at the body's chest.
func test_a_live_hit_ticks_its_points_when_the_flush_pays() -> void:
	var zombie := await _first_zombie()
	var said: Array = []
	_widget.points_shown.connect(func(amount: int, at: Vector3) -> void: said.append([amount, at]))
	var was_points := _manager.points
	zombie.hit(10.0)
	var chest := zombie.global_position + Vector3.UP * 1.3
	assert_int(said.size()).is_equal(0)  # Pending: the flush has not run yet.
	await _ticks(3)
	assert_int(said.size()).is_equal(1)
	var entry: Array = said[0]
	assert_int(entry[0]).is_equal(_paid(was_points))
	assert_vector(entry[1]).is_equal_approx(chest, SLACK)


# A spend moves the counter and says nothing: the popups are the earn moments'.
func test_a_spend_is_silent() -> void:
	var said: Array = []
	_widget.points_shown.connect(func(_amount: int, _at: Vector3) -> void: said.append(1))
	_manager.add_points(500)
	assert_bool(said.is_empty()).is_true()  # No fight behind it: no popup.
	_manager.spend_points(500)
	assert_bool(said.is_empty()).is_true()


# The economy's rule mirrored: a death erases the zombie's pending hits, so a blow that lands and
# a death before the flush pays the kill alone — one popup, the kill's.
func test_a_death_erases_the_pending_hit_tick() -> void:
	var zombie := await _first_zombie()
	var said: Array = []
	_widget.points_shown.connect(func(amount: int, at: Vector3) -> void: said.append([amount, at]))
	var was_points := _manager.points
	zombie.hit(10.0)  # Pending: the flush has not run yet.
	zombie.die()  # The death erases the pending hit before the flush runs.
	await _ticks(3)
	assert_int(said.size()).is_equal(1)  # The kill's pop, and no tick for the erased hit.
	var entry: Array = said[0]
	assert_int(entry[0]).is_equal(_paid(was_points))


# The two queues stay in step through a whole fight's worth of payments: two hits' ticks pop two
# marks, and the death after them still finds its place (the capture's own shape: the tick's pop
# took the place but left the mark, and the death read past the end).
func test_two_hit_ticks_then_a_death_stay_in_step() -> void:
	var zombie := await _first_zombie()
	var said: Array = []
	_widget.points_shown.connect(func(amount: int, at: Vector3) -> void: said.append([amount, at]))
	zombie.hit(5.0)
	zombie.hit(5.0)
	await _ticks(3)  # The flush pays both hits' ticks.
	assert_int(said.size()).is_equal(2)
	var after_ticks := _manager.points
	zombie.die()
	await _ticks(3)
	assert_int(said.size()).is_equal(3)  # The kill's pop, after the two ticks.
	var kill_entry: Array = said[2]
	assert_int(kill_entry[0]).is_equal(_manager.points - after_ticks)


# The popup waits on the manager's own payment window: a death the economy does not pay (the
# round's zombies spent) says no popup — the run was paid nothing.
func test_the_kill_popup_waits_on_the_rounds_payment_window() -> void:
	var zombie := await _first_zombie()
	var said: Array = []
	_widget.points_shown.connect(func(_amount: int, _at: Vector3) -> void: said.append(1))
	_manager.zombies_remaining = 0  # The round's zombies are spent: the kill pays nothing.
	var was_points := _manager.points
	zombie.die()
	await _ticks(3)
	assert_int(_paid(was_points)).is_equal(0)  # The economy indeed paid nothing.
	assert_bool(said.is_empty()).is_true()


# The pool is the cap: more numbers than the pool says the oldest, and the numbers fade back to
# the pool (hidden, nothing processing) when their lives end.
func test_the_pool_is_capped_and_the_numbers_fade_back() -> void:
	_camera_at(Vector3(0.0, 0.0, 10.0))
	var spot := Vector3(0.0, 0.0, 0.0)
	for _i in 25:
		_widget.spawn_damage(spot, 10.0)
	assert_int(_widget._active.size()).is_equal(HudHitNumbers.POOL_SIZE)
	var visible := 0
	for label in _widget._pool:
		if label.visible:
			visible += 1
	assert_int(visible).is_equal(HudHitNumbers.POOL_SIZE)
	_widget._process(2.0)
	assert_int(_widget._active.size()).is_equal(0)
	for label in _widget._pool:
		assert_bool(label.visible).is_false()


# A hit behind the camera says no number: there is no place on the screen to float it.
func test_a_hit_behind_the_camera_says_no_number() -> void:
	_camera_at(Vector3.ZERO)
	var shown: Array = []
	_widget.damage_shown.connect(func(_amount: float, _at: Vector3) -> void: shown.append(1))
	_widget.spawn_damage(Vector3(0.0, 0.0, 5.0), 10.0)  # Behind the camera (it looks along -Z).
	assert_int(shown.size()).is_equal(1)  # The hit was said...
	assert_int(_widget._active.size()).is_equal(0)  # ...but no number has a place.


# The number floats at the hit's projected place: the label's centre at the camera's projection
# of the hit, divided by the host's scale (the HUD root's own scale, the way `fit()` sets it),
# the jitter within a fingertip's width.
func test_the_number_floats_at_the_projected_hit() -> void:
	var camera := _camera_at(Vector3(0.0, 0.0, 10.0))
	var window := get_tree().root.size
	get_tree().root.size = Vector2i(1280, 720)
	await get_tree().process_frame
	_host.scale = Vector2(1.5, 1.5)
	var spot := Vector3(1.0, 0.5, 0.0)
	_widget.spawn_damage(spot, 30.0)
	assert_int(_widget._active.size()).is_equal(1)
	var label: Label = _widget._active[0]["label"]
	var expected := camera.unproject_position(spot) / 1.5
	var centre := label.position + label.size * 0.5
	assert_vector(centre).is_equal_approx(expected, Vector2.ONE * 10.0)
	_host.scale = Vector2.ONE
	get_tree().root.size = window
