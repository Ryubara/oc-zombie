# The move stick under the identifier shapes an iPhone actually sends (stick-diag3, round 3):
# Godot 4.7.2 hands `InputEventScreen*.index` the raw iOS `touch.identifier`, i32-cast, with no
# remapping (godot#95941, open 4.3 -> 4.7). WebKit seeds that identifier from `arc4random()`
# exposed as signed 32-bit, so roughly half of all iOS sessions emit NEGATIVE identifiers for
# every touch (deckhand#304; the same family as Construct 2018 and the "overflow?" reports), and
# other sessions report it incrementing per event regardless of finger (churn). Three index-
# dependent killers were reproduced at engine level and through the real deployed shell:
#
#   1. the negative i32 wrap read the `-1` "no finger" sentinel as a finger: the push was
#      zeroed, the ring never left rest, and every touch died the same way — the pause menu
#      powerless (shape N: Noah's exact symptom set, stick dead + look alive + buttons alive);
#   2. churned ids + a first drag past the 150-px leash: attribution died and the ring froze
#      at the touchdown for the whole touch (shape D/D2: "the ring appears, freezes");
#   3. a lost lift + a far re-press inside the takeover window, or a far lift while a look
#      finger is held: the stale push ran with no finger on the stick (shapes H/E2/I: drift).
#
# Every case here was RED on the unfixed main (`4c593ed`) and is GREEN with the index-agnostic
# stick: the explicit held-state, the opaque lift token, the origin-follow attribution and the
# far-press takeover. The look path (dict keyed by index) and the buttons are untouched: a look
# finger on churned ids stays the documented limitation (engine shape K).
extends GdUnitTestSuite

const ACTIONS: Array[StringName] = [
	&"move_left", &"move_right", &"move_forward", &"move_back", &"sprint"
]

## psoul-art's observed iOS identifier base (godot#95941, Jul 2026, iPhone 13 Pro, Godot 4.7).
const IOS_ID_BASE := 1738566069

var _touch: TouchControls
var _looks: Array[Vector2] = []
var _added: Array[StringName] = []
var _ev_n := 0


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
	_ev_n = 0
	await InputSim.ticks(get_tree(), 3)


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


## The next churned id: a huge base incrementing per event whatever the finger (godot#95941's
## "increments for each screen touch event regardless of finger").
func _next_churn() -> int:
	_ev_n += 1
	return IOS_ID_BASE + _ev_n


## The ring's rest place in canvas pixels: every shape starts its thumb here.
func _home() -> Vector2:
	return _touch.stick_home()


func _ring_alpha() -> float:
	return (_touch.stick.get_node("%Ring") as Control).modulate.a


func _knob_offset() -> Vector2:
	var knob := _touch.stick.get_node("%Knob") as Control
	return knob.position + knob.size * 0.5


func _total_look() -> Vector2:
	var total := Vector2.ZERO
	for turn in _looks:
		total += turn
	return total


func _assert_still() -> void:
	for action: StringName in ACTIONS:
		(
			assert_bool(Input.is_action_pressed(action))
			. override_failure_message("%s stays pressed with no finger on the stick" % action)
			. is_false()
		)
	assert_vector(_touch.stick_vector()).is_equal(Vector2.ZERO)


func test_a_stable_negative_id_drives_the_stick_and_lights_the_ring() -> void:
	# Shape N — Noah's incident: the i32 wrap of one huge identifier, stable per finger. The
	# `-1` sentinel read it as "no finger": the push was zeroed, the ring never left rest, and
	# every touch died the same way, so the pause menu could not heal it. The token is opaque
	# now: the sign is never read, the held-state decides.
	var neg := -IOS_ID_BASE
	_down(neg, _home())
	(
		assert_float(_ring_alpha())
		. override_failure_message("the ring stays at rest under a negative id")
		. is_equal_approx(TouchStick.RING_TOUCHING, 0.001)
	)
	for step in range(1, 7):
		_drag(neg, _home() + Vector2(0.0, -25.0 * step))
		assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
		var want := (25.0 * step / _touch.stick_radius - _touch.deadzone) / (1.0 - _touch.deadzone)
		assert_float(_touch.stick_vector().y).is_equal_approx(-want, 0.001)
		assert_float(_knob_offset().y).is_equal_approx(-25.0 * step, 0.001)
	assert_bool(Input.is_action_pressed(&"sprint")).is_true()
	_up(neg, _home() + Vector2(0.0, -150.0))
	_assert_still()
	assert_float(_ring_alpha()).is_equal_approx(TouchStick.RING_RESTING, 0.001)


func test_a_churn_id_and_a_first_drag_past_the_radius_still_attributes() -> void:
	# Shape D — the ring appears at the touchdown and freezes: churned ids never match the
	# recorded token, and the first touchmove lands 300 px away (a swipe-start on a loaded
	# page, iOS touchmove coalescing), past the leash the old attribution drew. The origin
	# follows the thumb instead — one radius behind — and the drag is never dropped.
	_down(_next_churn(), _home())
	_drag(_next_churn(), _home() + Vector2(0.0, -300.0))
	(
		assert_bool(Input.is_action_pressed(&"move_forward"))
		. override_failure_message("the far first drag is dropped: the ring freezes")
		. is_true()
	)
	assert_bool(Input.is_action_pressed(&"sprint")).is_true()
	assert_float(_touch.stick_vector().y).is_less(-0.9)
	assert_float(_knob_offset().y).is_less(-100.0)
	# The thumb comes back inside the leash: the push eases with it (the ring stays one radius
	# behind where the far drag left it).
	_drag(_next_churn(), _home() + Vector2(0.0, -200.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
	assert_float(_touch.stick_vector().y).is_greater(-0.5)
	_up(_next_churn(), _home() + Vector2(0.0, -200.0))
	_assert_still()


func test_a_churn_stick_tracks_while_a_stable_look_finger_turns_the_view() -> void:
	# Shape K's far-drag variant — the twin-stick posture of the incident: the stick on churned
	# ids with a far first drag, the look finger on a stable id. The stick half tracks (the
	# origin follows); the look half lives on its stable id. A look finger on churned ids stays
	# the documented limitation (engine K): its dict can never match a churned drag.
	var look := Vector2(1500.0, 500.0)
	_down(_next_churn(), _home())
	_down(2, look)
	_drag(_next_churn(), _home() + Vector2(0.0, -300.0))
	(
		assert_bool(Input.is_action_pressed(&"move_forward"))
		. override_failure_message("the churn stick freezes while the look finger lives")
		. is_true()
	)
	_drag(2, look + Vector2(60.0, 0.0))
	await get_tree().process_frame
	await get_tree().process_frame
	assert_float(_total_look().x).is_equal_approx(60.0 * _touch.look_sensitivity, 0.001)
	_up(_next_churn(), _home() + Vector2(0.0, -300.0))
	_up(2, look + Vector2(60.0, 0.0))
	_assert_still()


func test_a_far_repress_inside_the_takeover_window_takes_the_stick_at_once() -> void:
	# Shape H — the lost lift's window: the stick finger pushed and its lift never arrived; a
	# far re-press inside the 0.4 s silence was blocked by the silence gate, and the stale push
	# ran with the new finger ignored. A press that lands far from the frozen stick takes over
	# at once when the recorded finger was steering (had an attributed drag), releasing the
	# stale push first; the silence still protects a finger that never moved.
	_down(_next_churn(), _home())
	for step in range(1, 4):
		_drag(_next_churn(), _home() + Vector2(0.0, -25.0 * step))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
	# The lift never arrives. ~0.15 s of silence: inside the 0.4 s window.
	await InputSim.ticks(get_tree(), 9)
	var again := _home() + Vector2(250.0, 0.0)
	_down(_next_churn(), again)
	(
		assert_bool(Input.is_action_pressed(&"move_forward"))
		. override_failure_message(
			"the far re-press inside the window is blocked: the stale push runs"
		)
		. is_false()
	)
	assert_vector(_touch.stick_vector()).is_equal(Vector2.ZERO)
	# The new finger drives the stick.
	_drag(_next_churn(), again + Vector2(0.0, -100.0))
	assert_bool(Input.is_action_pressed(&"move_forward")).is_true()
	assert_float(_touch.stick_vector().y).is_less(-0.5)
	_up(_next_churn(), again + Vector2(0.0, -100.0))
	_assert_still()


func test_a_zone_exit_drag_and_a_far_lift_do_not_drift_with_a_look_finger_held() -> void:
	# Shape E2 — the drift between lifts: the stick finger drags out of the move zone (the push
	# strands at the boundary), the look finger on a stable id is held, and the stick's lift
	# lands far: the position proof fails and the press count still shows the look finger, so
	# the stale push ran with no finger on the stick until the look finger lifted. A lift that
	# names no recorded finger and lands outside the move zone is the stick finger's lost lift:
	# it clears the stick, releasing the stale push at once.
	var look := Vector2(1500.0, 500.0)
	_down(2, look)
	_down(_next_churn(), _home())
	var at := _home()
	for step in range(1, 9):
		at = _home() + Vector2(150.0 * step, 0.0)
		_drag(_next_churn(), at)
	# The push is stranded at full right while the finger is out in the look half.
	assert_bool(Input.is_action_pressed(&"move_right")).is_true()
	assert_bool(Input.is_action_pressed(&"sprint")).is_true()
	# The held look finger still turns the view.
	_drag(2, look + Vector2(12.0, 0.0))
	await get_tree().process_frame
	await get_tree().process_frame
	assert_float(_total_look().x).is_greater(0.0)
	# The far lift, outside the move zone: the stale push must not survive it.
	_up(_next_churn(), at + Vector2(150.0, 0.0))
	(
		assert_bool(Input.is_action_pressed(&"move_right"))
		. override_failure_message(
			"the far lift leaves the stale push running: drift with no finger"
		)
		. is_false()
	)
	assert_bool(Input.is_action_pressed(&"sprint")).is_false()
	assert_vector(_touch.stick_vector()).is_equal(Vector2.ZERO)
	_up(2, look)
	_assert_still()
