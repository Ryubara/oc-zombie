# The stick under an iOS-shaped lift: iOS web exports report unstable touch indices
# (godot#95941), so a finger's lift can name another finger's index. One such lift must not
# kill the stick for the rest of the session and must not leave the last push pressing its
# actions (the phantom drift of the 2026-12-24 playtest incident); a finger that is genuinely
# held keeps its stick, and the two-finger contract is never broken.
#
# The second round (stick-diag2) is the lift that never arrives at all — a system gesture
# steal that never fires cancel, an identifier churn: the layer counts one press outstanding
# forever, and the old gate read that outstanding press as a finger possibly down, blocking
# every later takeover (a held look finger consumed the gate's one-press tolerance, so
# "lost stick lift + held look finger" — the twin-stick normal state — killed the stick while
# look and buttons lived, Noah's exact combination), and the stale push kept the character
# running with no finger down (8.67 m in 1.0 s measured). The liveness proof is silence now:
# a recorded stick finger that sees no event for a moment is presumed gone by the next
# move-zone press, which lets go of its stale push first — the drift of a lost lift ends at
# the next touch that proves the finger gone, not on a self-timer.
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


func test_the_next_touch_lets_go_of_a_lost_lifts_stale_push_and_recovers_the_stick() -> void:
	# The second round of the incident: the stick finger's lift never arrives (a system gesture
	# steal that never fires cancel, an identifier churn). The old gate counted presses, and the
	# lost lift left one press outstanding forever: the next landing press looked exactly like a
	# held finger's, the takeover stayed blocked, and the stale push kept the character running
	# with no finger down (8.67 m in 1.0 s measured in the diagnosis). The silence liveness lets
	# the next move-zone touch presume the finger gone and take the stick over, releasing the
	# stale push first: the drift ends at the touch, and the recovery finger drives the stick.
	_down(0, _left_thumb())
	_drag(0, _left_thumb() + Vector2(0.0, -140.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
	assert_bool(Input.is_action_pressed(&"sprint")).is_true()
	# The lift never arrives. Wait past the takeover window (0.4 s = 24 ticks; 45 leaves the
	# idle frames the silence counts in room to spare), then touch again.
	await InputSim.ticks(get_tree(), 45)
	# A new finger, far from the frozen stick position (so no position fallback can fake it),
	# takes the stick over — and lets go of the stale push first.
	_down(1, Vector2(700.0, 800.0))
	for action in [&"move_left", &"move_right", &"move_forward", &"move_back", &"sprint"]:
		assert_bool(Input.is_action_pressed(action)).is_false()
	assert_vector(_touch.stick_vector()).is_equal(Vector2.ZERO)
	_drag(1, Vector2(800.0, 800.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_true()
	assert_float(_touch.stick_vector().x).is_greater(0.5)
	_up(1, Vector2(800.0, 800.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_false()


func test_a_lost_stick_lift_with_a_held_look_finger_recovers_on_the_next_touch() -> void:
	# The twin-stick normal state (#23): a look finger is held while the stick finger works. A
	# lost stick lift plus the held look finger leaves two presses outstanding; the old gate's
	# one-press tolerance was consumed by the look finger, not by the stale stick, and the
	# takeover stayed blocked while look and buttons kept working — Noah's exact combination.
	# The silence liveness does not count presses at all: a held look finger cannot mask the
	# stick finger's silence.
	_down(0, _left_thumb())
	_drag(0, _left_thumb() + Vector2(0.0, -140.0))
	_down(1, _right_thumb())
	_drag(1, _right_thumb() + Vector2(40.0, 0.0))
	await get_tree().process_frame
	var earlier := _total_look().x
	# The stick finger's lift never arrives; the look finger stays down. Past the takeover
	# window, the next move-zone touch takes the stick over although the look finger is still
	# held — far from the frozen stick position, so only a real takeover can drive it — and
	# lets go of the stale push first.
	await InputSim.ticks(get_tree(), 45)
	_down(2, Vector2(700.0, 800.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_false()
	assert_bool(Input.is_action_pressed(&"sprint")).is_false()
	_drag(2, Vector2(800.0, 800.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_true()
	# The held look finger still turns the view: the drag is turned by `_process` over frames,
	# so the emit is waited for in ticks, not read in the same breath as the drag.
	_drag(1, _right_thumb() + Vector2(80.0, 0.0))
	await InputSim.ticks(get_tree(), 3)
	assert_float(_total_look().x - earlier).is_equal_approx(40.0 * _touch.look_sensitivity, 0.001)
	_up(2, Vector2(800.0, 800.0))
	_up(1, _right_thumb() + Vector2(80.0, 0.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_false()


func test_two_lost_stick_lifts_still_recover_the_stick() -> void:
	# Two fingers work the move zone in turn and both lifts are lost — the churn shape at its
	# worst: two presses outstanding with no finger down. The old gate blocked every later
	# takeover (its count proof could never read zero again), and far lifts cleared nothing by
	# position. The silence liveness reads the same shape: the recorded finger's silence is the
	# proof, however many presses rode along — and the takeover lets go of the stale push first.
	_down(0, _left_thumb())
	_drag(0, _left_thumb() + Vector2(0.0, -140.0))
	# The first lift never arrives. A second finger works the move zone; its lift is lost too.
	# Inside the window the second press does not take over: the layer cannot yet tell the
	# silent finger from a held one's twin — the two-finger contract holds.
	_down(1, Vector2(700.0, 800.0))
	_drag(1, Vector2(800.0, 800.0))
	# Past the takeover window, the next touch recovers the stick from both frozen positions.
	await InputSim.ticks(get_tree(), 45)
	_down(2, Vector2(300.0, 900.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_false()
	assert_bool(Input.is_action_pressed(&"sprint")).is_false()
	assert_vector(_touch.stick_vector()).is_equal(Vector2.ZERO)
	_drag(2, Vector2(400.0, 900.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_true()
	assert_float(_touch.stick_vector().x).is_greater(0.5)
	_up(2, Vector2(400.0, 900.0))
	assert_bool(Input.is_action_pressed(&"move_right")).is_false()
