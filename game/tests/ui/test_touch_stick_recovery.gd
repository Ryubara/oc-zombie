# The stick under an iOS-shaped lift: iOS web exports report unstable touch indices
# (godot#95941), so a finger's lift can name another finger's index. One such lift must not
# kill the stick for the rest of the session and must not leave the last push pressing its
# actions (the phantom drift of the 2026-12-24 playtest incident); a finger that is genuinely
# held keeps its stick, and the two-finger contract is never broken.
extends GdUnitTestSuite

const ACTIONS: Array[StringName] = [
	&"move_left", &"move_right", &"move_forward", &"move_back", &"sprint"
]

var _touch: TouchControls
var _looks: Array[Vector2] = []
var _added: Array[StringName] = []


func before_test() -> void:
	for action in ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			_added.append(action)
	_touch = load("res://ui/touch/touch_controls.tscn").instantiate()
	_touch.look_smoothing = 0.0
	add_child(_touch)
	_touch.look_turned.connect(func(degrees: Vector2) -> void: _looks.append(degrees))
	_looks.clear()
	await get_tree().process_frame


func after_test() -> void:
	_touch.free()
	for action in ACTIONS:
		Input.action_release(action)
	for action in _added:
		InputMap.erase_action(action)
	_added.clear()
	Input.emulate_mouse_from_touch = true


func _down(index: int, at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = true
	_touch._input(event)


func _up(index: int, at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = false
	_touch._input(event)


func _drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	_touch._input(event)


func _total_look() -> Vector2:
	var total := Vector2.ZERO
	for turn in _looks:
		total += turn
	return total


func _left_thumb() -> Vector2:
	return Vector2(400.0, 700.0)


func _right_thumb() -> Vector2:
	return Vector2(1500.0, 500.0)


func test_a_lift_that_names_another_index_releases_the_sticks_last_push() -> void:
	# The incident: the stick finger lifts, and the lift names another finger's index. The
	# move actions of the last push must not stay pressed (the 10.62 m of phantom drift).
	_down(0, _left_thumb())
	_drag(0, _left_thumb() + Vector2(0.0, -80.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
	_up(1, _left_thumb() + Vector2(0.0, -80.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_false()
	for action in [&"move_left", &"move_right", &"move_back", &"sprint"]:
		assert_bool(Input.is_action_pressed(action)).is_false()
	assert_vector(_touch.stick_vector()).is_equal(Vector2.ZERO)


func test_a_mismatched_lift_at_the_sticks_place_frees_it_while_another_finger_is_held() -> void:
	# Noah's posture: the stick finger and the look finger are down together. The stick
	# finger's lift names an index of no finger down (iOS shapes), and the accounting alone
	# cannot free the stick while the look finger is held: the lift happening where the stick
	# finger was frees it, and the look finger keeps working.
	_down(0, _left_thumb())
	_drag(0, _left_thumb() + Vector2(0.0, -80.0))
	_down(1, _right_thumb())
	_up(7, _left_thumb() + Vector2(0.0, -80.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_false()
	assert_vector(_touch.stick_vector()).is_equal(Vector2.ZERO)
	_drag(1, _right_thumb() + Vector2(40.0, 0.0))
	await get_tree().process_frame
	assert_float(_total_look().x).is_equal_approx(40.0 * _touch.look_sensitivity, 0.001)


func test_a_lift_with_another_index_and_no_finger_left_down_frees_the_stick() -> void:
	# The lift names another index and happens nowhere near the stick (a cancel with no
	# usable position, say): every press the layer has seen is matched by a release, so no
	# finger is down and the stick cannot be held.
	_down(0, _left_thumb())
	_drag(0, _left_thumb() + Vector2(100.0, 0.0))
	_up(3, _right_thumb())
	assert_bool(Input.is_action_pressed(&"move_right")).is_false()
	assert_vector(_touch.stick_vector()).is_equal(Vector2.ZERO)


func test_a_fresh_touch_recovers_the_stick_after_a_mismatched_lift() -> void:
	# The recovery the incident denied: after the missed lift, a fresh left-half touch works
	# the stick again, and lifting it is clean.
	_down(0, _left_thumb())
	_drag(0, _left_thumb() + Vector2(0.0, -80.0))
	_up(1, _left_thumb() + Vector2(0.0, -80.0))
	_down(2, _left_thumb())
	_drag(2, _left_thumb() + Vector2(100.0, 0.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_true()
	assert_float(_touch.stick_vector().x).is_greater(0.5)
	_up(2, _left_thumb() + Vector2(100.0, 0.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_false()


func test_a_drag_with_another_index_still_tracks_the_stick() -> void:
	# iOS web exports can report an index that changes per event (godot#95941), so the
	# stick finger's drags name no known finger: where a drag is — inside the move zone,
	# near the stick's last position — is what identifies it.
	_down(0, _left_thumb())
	_drag(7, _left_thumb() + Vector2(60.0, 0.0))
	assert_float(_touch.stick_vector().x).is_greater(0.2)
	_drag(8, _left_thumb() + Vector2(120.0, 0.0))
	assert_float(_touch.stick_vector().x).is_greater(0.5)
	_up(9, _left_thumb() + Vector2(120.0, 0.0))
	for action in [&"move_left", &"move_right", &"move_forward", &"move_back"]:
		assert_bool(Input.is_action_pressed(action)).is_false()


func test_a_mismatched_lift_away_from_the_stick_leaves_a_held_stick_alone() -> void:
	# The contract the fix must not break: a second finger in the move zone lifts naming
	# another index, far from the stick, while the stick finger is genuinely held. The
	# accounting still shows a finger down, so the stick is left alone and keeps working.
	_down(0, _left_thumb())
	_down(1, Vector2(800.0, 300.0))
	_up(5, Vector2(800.0, 300.0))
	_drag(0, _left_thumb() + Vector2(100.0, 0.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_true()
	_up(0, _left_thumb() + Vector2(100.0, 0.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_false()
