# The character's touch layer: the base's touch controls with the twin-stick-minimal set — five
# buttons more (fire, aim, crouch, melee and reload) as nodes of their own scene, seven in all
# (Noah approved 2026-12-23: lean L/R, prone and swap are cut from the touch set; they stay on
# keys and pad, and weapon switching taps the HUD's weapon slots). A finger on each presses its
# action, and the player crouches, aims and shoots from them.
extends GdUnitTestSuite

const SCENE := "res://ui/touch/third_person_touch_controls.tscn"

var _scene: Node
var _touch: TouchControls
var _player: Player


func before_test() -> void:
	# Another suite may have left a button down (a base suite leaves `fire` pressed).
	InputSim.release_all()
	_scene = scene_runner("res://main.tscn").scene()
	_touch = _scene.get_node("PlayerRig/TouchControls")
	_player = _scene.get_node("PlayerRig/Player")
	await InputSim.ticks(get_tree(), 8)


func after_test() -> void:
	InputSim.release_all()
	AudioDrain.stop_all(_scene)


func _button(button_name: String) -> TouchButton:
	return _touch.buttons_root.get_node(button_name)


func _index(button_name: String) -> int:
	return _button(button_name).get_index()


func _touch_event(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	_touch._input(event)


func _touch_drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	_touch._input(event)


func test_the_scene_holds_the_seven_buttons_of_the_minimal_set() -> void:
	var packed := load(SCENE) as PackedScene
	var inherited := auto_free(packed.instantiate()) as TouchControls
	add_child(inherited)
	await get_tree().process_frame
	assert_int(inherited.button_count()).is_equal(7)
	var actions := {}
	for button in inherited.buttons_root.get_children():
		actions[(button as TouchButton).action] = (button as TouchButton).label
	(
		assert_dict(actions)
		. is_equal(
			{
				&"jump": "Jump",
				&"interact": "Use",
				&"fire": "Fire",
				&"aim": "Aim",
				&"crouch": "Crouch",
				&"melee": "Melee",
				&"reload": "Reload",
			}
		)
	)
	assert_array(inherited._get_configuration_warnings()).is_empty()


func test_the_cut_verbs_have_no_touch_button() -> void:
	# Lean L/R, prone and swap stay on keys and pad (weapon switching taps the HUD's slots);
	# the touch set does not expose them (Noah, 2026-12-23).
	var packed := load(SCENE) as PackedScene
	var inherited := auto_free(packed.instantiate()) as TouchControls
	add_child(inherited)
	await get_tree().process_frame
	for cut: StringName in [&"lean_left", &"lean_right", &"prone", &"next_weapon"]:
		for button in inherited.buttons_root.get_children():
			(
				assert_str(String((button as TouchButton).action))
				. override_failure_message("a %s button is back" % cut)
				. is_not_equal(String(cut))
			)


func test_the_stick_waits_bottom_left_under_the_left_thumb() -> void:
	# The approved ring place: 12% x 85% of the safe area — under the left thumb's rest, out of
	# the top-left stack's way (the documented 568x320 overlap died with the move).
	var safe := _touch.safe_area.get_global_rect()
	var home := _touch.stick_home()
	assert_vector(home).is_equal_approx(
		safe.position + Vector2(0.12, 0.85) * safe.size, Vector2.ONE * 0.5
	)
	var view := _touch.get_viewport().get_visible_rect()
	assert_float(home.x).is_less(view.size.x * 0.35)
	assert_float(home.y).is_greater(view.size.y * 0.7)


func test_the_buttons_keep_a_fingertip_width_and_their_reach_apart() -> void:
	# 150 canvas px is the floor that keeps every button a 44 CSS px fingertip at 568x320, and a
	# miss between two buttons must land on empty space, not the neighbour's action.
	for index in _touch.button_count():
		assert_float(_touch.button_size_of(index)).is_greater_equal(150.0)
	for first in _touch.button_count():
		for second in range(first + 1, _touch.button_count()):
			var apart := _touch.button_center(first).distance_to(_touch.button_center(second))
			var reaches := (
				_touch.button_size_of(first) * 0.58 + _touch.button_size_of(second) * 0.58
			)
			(
				assert_float(apart)
				. override_failure_message("buttons %d and %d share reach" % [first, second])
				. is_greater_equal(reaches)
			)


func test_the_new_buttons_do_not_cover_each_other_or_the_old_ones() -> void:
	var rects: Array[Rect2] = []
	for button in _touch.buttons_root.get_children():
		rects.append((button as TouchButton).get_global_rect())
	for first in rects.size():
		for second in range(first + 1, rects.size()):
			(
				assert_bool(rects[first].intersects(rects[second]))
				. override_failure_message("buttons %d and %d overlap" % [first, second])
				. is_false()
			)
	var view := _touch.get_viewport().get_visible_rect()
	for rect in rects:
		assert_bool(view.encloses(rect)).is_true()


func test_a_finger_on_the_crouch_button_crouches_and_lifting_it_stands() -> void:
	var at := _touch.button_center(_index("Crouch"))
	_touch_event(5, at, true)
	await InputSim.ticks(get_tree(), 20)
	assert_bool(Input.is_action_pressed(&"crouch")).is_true()
	assert_bool(_player.crouching).is_true()
	assert_bool(_button("Crouch").held).is_true()
	_touch_event(5, at, false)
	await InputSim.ticks(get_tree(), 30)
	assert_bool(_player.crouching).is_false()


func test_a_finger_on_the_aim_button_aims_and_shows_the_crosshair() -> void:
	var at := _touch.button_center(_index("Aim"))
	_touch_event(5, at, true)
	await InputSim.ticks(get_tree(), 10)
	assert_bool(_player.aiming).is_true()
	assert_bool((_scene.get_node("Hud/Root/Center/Crosshair") as Control).visible).is_true()
	_touch_event(5, at, false)
	await InputSim.ticks(get_tree(), 10)
	assert_bool(_player.aiming).is_false()
	assert_bool((_scene.get_node("Hud/Root/Center/Crosshair") as Control).visible).is_false()


func test_a_finger_on_the_fire_button_shoots_and_two_fingers_aim_and_fire() -> void:
	# Its own copy, single shot: the pistol is an automatic now (Noah's directive, 2026-12-23)
	# and a held button pulls its rate; this test is the button mapping, one shot per press.
	_player.weapon.definition = _player.weapon.definition.duplicate()
	_player.weapon.definition.fire_mode = WeaponDef.FireMode.SINGLE
	var shots := []
	_player.weapon.fired.connect(func(shot: Projectile) -> void: shots.append(shot))
	_touch_event(5, _touch.button_center(_index("Aim")), true)
	await InputSim.ticks(get_tree(), 20)
	_touch_event(6, _touch.button_center(_index("Fire")), true)
	await InputSim.ticks(get_tree(), 20)
	assert_array(shots).has_size(1)
	assert_bool(_player.aiming).is_true()
	_touch_event(6, _touch.button_center(_index("Fire")), false)
	await InputSim.ticks(get_tree(), 20)
	_touch_event(6, _touch.button_center(_index("Fire")), true)
	await InputSim.ticks(get_tree(), 20)
	assert_array(shots).has_size(2)


func test_a_finger_on_the_use_melee_and_reload_buttons_presses_their_actions_and_lifts_them(
) -> void:
	# The three kept verbs whose effect a page cannot show at the spawn (a reload at a full
	# magazine, a blow at air, an interact with nothing near): the press itself is pinned here,
	# on the scene, without the web smoke's page-load race.
	for entry in [["Use", &"interact"], ["Melee", &"melee"], ["Reload", &"reload"]]:
		var action: StringName = entry[1]
		var at := _touch.button_center(_index(entry[0]))
		_touch_event(5, at, true)
		await InputSim.ticks(get_tree(), 20)
		(
			assert_bool(Input.is_action_pressed(action))
			. override_failure_message("%s holds with no finger on it" % action)
			. is_true()
		)
		_touch_event(5, at, false)
		await InputSim.ticks(get_tree(), 20)
		assert_bool(Input.is_action_pressed(action)).is_false()


func test_a_mismatched_lift_stops_the_drift_and_a_fresh_touch_moves_the_player() -> void:
	# The playtest incident of 2026-12-24, end to end: the stick finger pushes forward and
	# sprints, its lift names another finger's index (iOS web exports report unstable touch
	# indices, godot#95941). The last push must not keep the player running with no finger
	# down (the phantom drift), and a fresh left-half touch must move the player again.
	# The spot is the left half's free corridor below the top-left stack's band at the 16:9 test
	# viewport: the weapon slots now stack top-left, so the bottom left belongs to the stick
	# alone, and the cluster sits far right.
	var at := Vector2(480.0, 1000.0)
	_touch_event(0, at, true)
	await InputSim.ticks(get_tree(), 3)
	_touch_drag(0, at + Vector2(0.0, -140.0))
	await InputSim.ticks(get_tree(), 20)
	assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
	assert_bool(Input.is_action_pressed(&"sprint")).is_true()
	_touch_event(1, at + Vector2(0.0, -140.0), false)
	await InputSim.ticks(get_tree(), 60)
	assert_bool(Input.is_action_pressed(&"move_forward")).is_false()
	assert_bool(Input.is_action_pressed(&"sprint")).is_false()
	var stopped := _player.global_position
	await InputSim.ticks(get_tree(), 30)
	assert_float(stopped.distance_to(_player.global_position)).is_less(0.2)
	_touch_event(2, at, true)
	await InputSim.ticks(get_tree(), 3)
	_touch_drag(2, at + Vector2(0.0, -140.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
	await InputSim.ticks(get_tree(), 45)
	assert_float(stopped.distance_to(_player.global_position)).is_greater(1.0)


func test_a_lost_lift_stops_the_drift_at_the_next_touch_and_a_fresh_touch_moves_the_player(
) -> void:
	# The second round of the playtest incident, end to end with the real player: the stick
	# finger's lift never arrives (a system gesture steal that never fires cancel, an identifier
	# churn — the diagnosis's lost-lift shape). The old gate counted presses, read the lost lift's
	# outstanding press as a finger possibly down, and blocked every later takeover, while the
	# stale sprint push ran the player away with no finger down (8.67 m in 1.0 s measured). The
	# silence liveness lets the next touch presume the finger gone and take the stick over: the
	# stale push is let go first, the player stops, and a fresh drag drives them again.
	var at := Vector2(480.0, 1000.0)
	_touch_event(0, at, true)
	await InputSim.ticks(get_tree(), 3)
	_touch_drag(0, at + Vector2(0.0, -140.0))
	await InputSim.ticks(get_tree(), 20)
	assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
	assert_bool(Input.is_action_pressed(&"sprint")).is_true()
	# The lift never arrives: the player keeps running on the stale push — the drift a lost lift
	# leaves — until a touch proves the finger gone. (A self-timer that released the push on its
	# own was tried first: it cut the web smoke's held-stick walk short — CI's web job read 0.50 m
	# of the 0.8 m the check asks — and no window size serves both: without events, a held-but-
	# still thumb and a lost lift are the same shape.)
	await InputSim.ticks(get_tree(), 45)
	# A fresh touch takes the stick over and lets go of the stale push first: with the finger
	# held at rest, the player slows and stops.
	_touch_event(2, at, true)
	await InputSim.ticks(get_tree(), 3)
	assert_bool(Input.is_action_pressed(&"move_forward")).is_false()
	assert_bool(Input.is_action_pressed(&"sprint")).is_false()
	await InputSim.ticks(get_tree(), 60)
	var stopped := _player.global_position
	await InputSim.ticks(get_tree(), 30)
	assert_float(stopped.distance_to(_player.global_position)).is_less(0.2)
	# A fresh drag moves the player again — backwards, the way they came, so the reading never
	# depends on what the drift ran into.
	_touch_drag(2, at + Vector2(0.0, 140.0))
	assert_bool(Input.is_action_pressed(&"move_back")).is_true()
	await InputSim.ticks(get_tree(), 45)
	assert_float(stopped.distance_to(_player.global_position)).is_greater(1.0)
