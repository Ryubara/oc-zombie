@tool
class_name TouchControls
extends CanvasLayer
## Phone controls that press the game's own input actions, so gameplay code does not fork: a
## floating stick on the left (it appears where the thumb lands) that presses the four move
## actions, a drag zone on the right that turns the view (`look_turned`), and round buttons that
## press an action each. Pushing the stick out to its ring presses the sprint action.
##
## Everything you see is a node of `touch_controls.tscn`, so open the scene and arrange it in the
## 2D editor: move `TouchStick` to change where the stick waits, drag the `TouchButton` nodes (add
## one by instancing `touch_button.tscn` under `Buttons`), resize the two zones that decide which
## finger does what, restyle any part. The script reads their places and never draws. The editor
## shows the controls even when `show_mode` hides them in the game.
##
## It shows only on a touch screen: when the device has one, or at the first touch. A key or a
## pad button hides it again, and a mouse never does (a browser sends a finger as mouse motion
## too). While it shows, the engine's mouse emulation from touch is off, or every touch would
## also click.
##
## Each finger does one job, decided where it lands, and its own position is read (never the
## `relative` of a drag, which is wrong with two fingers down in a browser). The view turns a
## share of what was dragged every drawn frame, not once per finger sample.
##
## A finger's index is an opaque token, never a sentinel: the web export hands it the raw iOS
## `touch.identifier`, i32-cast with no remapping (godot#95941) — WebKit seeds it from
## `arc4random()` exposed as signed 32-bit, so about half of iOS sessions report every touch
## with a NEGATIVE index, and some sessions report it incrementing per event whatever the
## finger. The sign says nothing about who owns the stick: an explicit held-state does, and the
## recorded index is stored and compared for equality only. A lift frees the stick by that
## equality, by happening where the stick finger was, by every press being matched by a
## release, or by naming no recorded finger and landing outside the move zone (a lost lift a
## churned identifier or a gesture steal left behind: the stale push would drift with no
## finger on the stick). A move-zone touch-down takes the stick over when the recorded finger
## has seen no event for a moment (#29's silence), or when it was steering and the press lands
## far from the frozen stick — letting go of the stale push first, so one missed lift neither
## kills the stick nor keeps the character running on a push no finger owns. A drag with an
## unknown index is the stick finger's where it is: inside the move zone and near the stick it
## is matched by position, and beyond the leash the ring follows the thumb — one radius behind
## — instead of the drag being dropped, while a jobless finger that landed in the move zone
## keeps its own drag to itself. A press that is still unmatched keeps its finger's jobs, so
## two fingers never swap.
##
## Other parts of the screen can be places a finger presses an action on (a HUD's weapon slots):
## `add_zone_source(node)` with a node whose `touch_zones()` gives `{rect, action}` boxes in canvas
## pixels. A finger that lands in one presses its action while it stays down, before any button,
## and does nothing else.

## The look finger dragged: turn the camera by `degrees` (x to the right, y down).
signal look_turned(degrees: Vector2)
## The layer appeared or went away.
signal shown_changed(shown: bool)

enum ShowMode {
	AUTO,  ## Only on a touch screen: at its first touch.
	ALWAYS,  ## Always (to try it on a computer).
	NEVER,  ## Never.
}

## Seconds a recorded stick finger may see no event before the next move-zone press presumes it
## gone and takes the stick over, letting go of its stale push first. The takeover proof cannot
## count presses alone: a lift that goes missing leaves one press outstanding forever, and the
## landing press of a finger that is genuinely held looks exactly like it — the 2026-12-24
## incident's second round, where a held look finger consumed the old gate's one-press
## tolerance and the stick died while look and buttons lived. Silence is the only proof left:
## a finger that is held and moving keeps proving itself with its drags, and once this long
## passes with no event from the recorded finger, the next press takes the stick over. A finger
## genuinely held but perfectly still for this long is presumed gone like a lost lift — the two
## cannot be told apart without events — and a later move-zone press takes the stick over from
## it, while its own drags keep steering the stick until then. Inside the window the silence
## still protects a finger that never moved (a fresh touchdown reads as held), but a press that
## lands far from the frozen stick takes the stick over at once when the recorded finger was
## steering: that far press is the lost lift's re-press (the diagnosis's shape H), and blocking
## it left the stale push running with the new finger ignored.
const STICK_TAKEOVER_SILENCE := 0.4

@export_group("When it shows")
## Auto shows it on a touch screen only; the other two force it.
@export var show_mode: ShowMode = ShowMode.AUTO
## Also shows the two zones (where a finger moves the character and where it turns the view) in
## the game. The editor always shows them.
@export var show_zones := false:
	set(value):
		show_zones = value
		_show_zones()

@export_group("Stick")
## The action the left stick presses pushed left.
@export var move_left: StringName = &"move_left"
## The action the left stick presses pushed right.
@export var move_right: StringName = &"move_right"
## The action the left stick presses pushed up.
@export var move_forward: StringName = &"move_forward"
## The action the left stick presses pushed down.
@export var move_back: StringName = &"move_back"
## Pressed while the stick is out at its ring. Empty keeps the ring off.
@export var sprint_action: StringName = &"sprint":
	set(value):
		sprint_action = value
		_size_stick()
## How far the thumb goes for a full push.
@export_range(60.0, 320.0, 1.0, "suffix:px") var stick_radius := 150.0:
	set(value):
		stick_radius = value
		_size_stick()
## The share of the radius that is ignored around the middle.
@export_range(0.0, 0.8, 0.01) var deadzone := 0.15
## Past this share of the radius the sprint action is pressed.
@export_range(0.5, 1.0, 0.01) var sprint_ring := 0.92:
	set(value):
		sprint_ring = value
		_size_stick()

@export_group("Look")
## Degrees the view turns for a drag of one pixel (a pixel of the 1080-high canvas).
@export_range(0.01, 1.0, 0.01, "suffix:deg/px") var look_sensitivity := 0.1
## How closely the view follows a drag: higher follows sooner. Zero turns it at once.
@export_range(0.0, 80.0, 1.0, "suffix:1/s") var look_smoothing := 30.0
## A finger on a button also turns the view when it drags, so the thumb that jumps can still
## look.
@export var buttons_also_look := true

@export_group("Look of the controls")
## How solid the controls are drawn.
@export_range(0.1, 1.0, 0.01) var opacity := 0.5:
	set(value):
		opacity = value
		_show_opacity()
## The room kept between the controls and the screen edge, on top of the device's safe area.
@export_range(0.0, 240.0, 1.0, "suffix:px") var margin := 70.0:
	set(value):
		margin = value
		_fit_to_screen()

@export_group("Parts")
## The box the stick and the buttons sit in: the screen less the device's safe area and `margin`.
@export var safe_area: Control:
	set(value):
		safe_area = value
		update_configuration_warnings()
## The stick: the node is where it waits, its children are the rings and the knob.
@export var stick: TouchStick:
	set(value):
		stick = value
		update_configuration_warnings()
## The node whose `TouchButton` children are the buttons.
@export var buttons_root: Control:
	set(value):
		buttons_root = value
		update_configuration_warnings()
## A finger that lands inside this box and not on a button works the stick.
@export var move_zone: Control:
	set(value):
		move_zone = value
		update_configuration_warnings()
## A finger that lands inside this box and not on a button turns the view.
@export var look_zone: Control:
	set(value):
		look_zone = value
		update_configuration_warnings()

var _shown := false
## True while a finger owns the stick. The iOS touch index is an opaque token, never a
## sentinel: the i32 cast of an overflowing identifier wraps negative (about half of iOS
## sessions, arc4random exposed as signed 32-bit), so the sign says nothing about ownership —
## only this held-state does. Every gate that used to read `_stick_finger >= 0` reads this.
var _stick_active := false
## The recorded stick finger's index: an opaque lift token, stored and compared for equality
## only, never sign-checked (godot#95941).
var _stick_token := -1
var _stick_origin := Vector2.ZERO
var _stick_at := Vector2.ZERO
var _stick_push := Vector2.ZERO
## True once the recorded stick finger has seen an attributed drag since it took the stick:
## the proof that it was steering, so a far press inside the silence window may presume a lost
## lift and take over (a finger that never moved keeps the window's protection).
var _stick_dragged := false
## Seconds since the recorded stick finger last saw an event of its own: a drag with its index,
## or a drag matched to it by position.
var _stick_silent_s := 0.0
var _look_fingers: Dictionary[int, Vector2] = {}
var _button_fingers: Dictionary[int, int] = {}
## Fingers that landed in the move zone and took no job (the stick was held, #29's window):
## their drags are their own, and while one is down a drag beyond the leash is not the
## stick finger's — it could be this finger's.
var _idle_fingers: Dictionary[int, Vector2] = {}
var _pending_look := Vector2.ZERO
var _pressed: Dictionary[StringName, float] = {}
var _zone_sources: Array[Object] = []
var _zone_fingers: Dictionary[int, StringName] = {}
## Every touch the layer has seen: a press and its lift, whatever job the finger took. The
## counts are never reset (not even by `_release_all`): a press counted before a suspend
## keeps its bookkeeping, or a late lift would look like it freed a finger the layer never
## saw, and the stick could be taken from a finger that is genuinely held.
var _touch_presses := 0
var _touch_releases := 0


func _ready() -> void:
	_fit_to_screen()
	_size_stick()
	_show_opacity()
	_show_zones()
	if Engine.is_editor_hint():
		return
	get_viewport().size_changed.connect(_fit_to_screen)
	var first := show_mode == ShowMode.ALWAYS
	first = first or (show_mode == ShowMode.AUTO and DisplayServer.is_touchscreen_available())
	_set_shown(first, true)


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	_release_all()
	if _shown:
		Input.emulate_mouse_from_touch = true


func _process(delta: float) -> void:
	if _shown and not Engine.is_editor_hint():
		_turn_view(delta)
		if _stick_active:
			# The takeover proof is this silence: it grows until the recorded finger's own
			# drag ends it, or until a move-zone press presumes it gone and takes the stick.
			_stick_silent_s += delta


func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if show_mode == ShowMode.AUTO and touch.pressed and not _shown:
			_set_shown(true)
		if _shown:
			if touch.pressed:
				_touch_presses += 1
				_finger_down(touch.index, touch.position)
			else:
				_touch_releases += 1
				_finger_up(touch.index, touch.position)
	elif event is InputEventScreenDrag and _shown:
		var drag := event as InputEventScreenDrag
		_finger_moved(drag.index, drag.position)
	elif show_mode == ShowMode.AUTO and _shown and _is_other_device(event):
		_set_shown(false)


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	var parts := {
		"safe_area": safe_area,
		"stick": stick,
		"buttons_root": buttons_root,
		"move_zone": move_zone,
		"look_zone": look_zone,
	}
	for part_name: String in parts:
		if parts[part_name] == null:
			warnings.append("Set `%s` in the Parts group: the controls need that node." % part_name)
	return warnings


## True while the controls are on screen.
func is_shown() -> bool:
	return _shown


## The stick's push, each axis from -1 to 1 (x right, y down), deadzone taken out.
func stick_vector() -> Vector2:
	return _stick_push


## Adds `source`, a node whose `touch_zones()` gives places a finger presses (`{rect, action}`,
## canvas pixels), asked at each touch.
func add_zone_source(source: Object) -> void:
	if source != null and not _zone_sources.has(source):
		_zone_sources.append(source)


## Stops asking `source` for places.
func remove_zone_source(source: Object) -> void:
	_zone_sources.erase(source)


## The action of the first place of a zone source that holds `at` (canvas pixels), or empty.
func zone_action_at(at: Vector2) -> StringName:
	for source in _zone_sources:
		if not is_instance_valid(source) or not source.has_method(&"touch_zones"):
			continue
		for zone: Dictionary in source.call(&"touch_zones"):
			if (zone.get("rect", Rect2()) as Rect2).has_point(at):
				return zone.get("action", &"")
	return &""


## How many buttons there are: the `TouchButton` children of `buttons_root`.
func button_count() -> int:
	return _buttons().size()


## Where button `index` is, in canvas pixels: its centre.
func button_center(index: int) -> Vector2:
	return _buttons()[index].center()


## How wide button `index` is, in canvas pixels.
func button_size_of(index: int) -> float:
	return maxf(_buttons()[index].size.x, _buttons()[index].size.y)


## Where a stick rests, drawn faintly, until a thumb lands: canvas pixels.
func stick_home() -> Vector2:
	return stick.home() if stick != null else Vector2.ZERO


## The part of the canvas the controls keep to: the whole canvas less the device's safe area.
func safe_rect() -> Rect2:
	var view := get_viewport().get_visible_rect()
	var screen := Vector2(DisplayServer.screen_get_size())
	var window := Vector2(DisplayServer.window_get_size())
	if screen.x <= 0.0 or screen.y <= 0.0 or window.distance_to(screen) > 2.0:
		return view
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if safe.size.x <= 0.0:
		return view
	var view_scale := view.size / screen
	var left := maxf(safe.position.x, 0.0) * view_scale.x
	var top := maxf(safe.position.y, 0.0) * view_scale.y
	var right := maxf(screen.x - safe.end.x, 0.0) * view_scale.x
	var bottom := maxf(screen.y - safe.end.y, 0.0) * view_scale.y
	return Rect2(
		view.position + Vector2(left, top), view.size - Vector2(left + right, top + bottom)
	)


func _buttons() -> Array[TouchButton]:
	var found: Array[TouchButton] = []
	if buttons_root != null:
		for child in buttons_root.get_children():
			if child is TouchButton:
				found.append(child as TouchButton)
	return found


# Puts the safe area's edges inside the device's safe area, `margin` in from it.
func _fit_to_screen() -> void:
	if safe_area == null or not is_inside_tree():
		return
	var view := get_viewport().get_visible_rect()
	var inner := safe_rect() if not Engine.is_editor_hint() else view
	safe_area.offset_left = inner.position.x - view.position.x + margin
	safe_area.offset_top = inner.position.y - view.position.y + margin
	safe_area.offset_right = inner.end.x - view.end.x - margin
	safe_area.offset_bottom = inner.end.y - view.end.y - margin


func _size_stick() -> void:
	if stick != null:
		stick.configure(stick_radius, sprint_ring if sprint_action != &"" else 0.0)


func _show_opacity() -> void:
	if safe_area != null:
		safe_area.modulate.a = opacity


func _show_zones() -> void:
	var visible_zones := Engine.is_editor_hint() or show_zones
	for zone in [move_zone, look_zone]:
		if zone != null:
			(zone as Control).visible = visible_zones


func _is_other_device(event: InputEvent) -> bool:
	if event is InputEventKey:
		return (event as InputEventKey).pressed
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	return false


func _set_shown(value: bool, force := false) -> void:
	if value == _shown and not force:
		return
	_shown = value
	if not value:
		_release_all()
	Input.emulate_mouse_from_touch = not value
	visible = value
	shown_changed.emit(value)


func _finger_down(index: int, at: Vector2) -> void:
	var zone_action := zone_action_at(at)
	if zone_action != &"":
		_zone_fingers[index] = zone_action
		_press(zone_action, 1.0)
		return
	var button := _button_at(at)
	if button >= 0:
		_button_fingers[index] = button
		_buttons()[button].held = true
		_press(_buttons()[button].action, 1.0)
		if buttons_also_look:
			_look_fingers[index] = at
		return
	if _in_zone(move_zone, at, true):
		if _stick_may_take_over(at):
			_take_over_stick(index, at)
		elif index != _stick_token:
			# The window holds the stick for the recorded finger: this landing finger takes
			# no job and keeps its own drag to itself until it lifts.
			_idle_fingers[index] = at
	elif _in_zone(look_zone, at, false):
		_look_fingers[index] = at


# True when `at` is inside `zone`. A scene with no zone falls back to the left half of the
# screen for the stick and the right half for the look.
func _in_zone(zone: Control, at: Vector2, left_half: bool) -> bool:
	if zone != null:
		return zone.get_global_rect().has_point(at)
	var view := get_viewport().get_visible_rect()
	var on_left := at.x < view.position.x + view.size.x * 0.5
	return on_left == left_half


func _finger_moved(index: int, at: Vector2) -> void:
	if _stick_active and index == _stick_token:
		# The stick finger's own drag — its opaque token, whatever sign it carries.
		_stick_dragged = true
		_stick_silent_s = 0.0
		_stick_at = at
		_apply_stick()
	elif _idle_fingers.has(index):
		# A jobless finger that landed in the move zone: its drag is its own, never the
		# stick's — the two-finger contract.
		_idle_fingers[index] = at
	elif _stick_claims_drag(at):
		# Position attribution: the identifier is not the recorded token's (godot#95941
		# churn, a gesture steal), so where the drag is decides. Beyond the leash the ring
		# follows the thumb — one radius behind (deadnight's origin-follow) — instead of the
		# drag being dropped and the ring freezing at the touchdown.
		_stick_dragged = true
		_stick_silent_s = 0.0
		if at.distance_to(_stick_at) > stick_radius:
			_stick_origin = _anchor_toward(_stick_origin, at)
		_stick_at = at
		_apply_stick()
	if _look_fingers.has(index):
		_pending_look += (at - _look_fingers[index]) * look_sensitivity
		_look_fingers[index] = at


func _finger_up(index: int, lift_at: Vector2) -> void:
	if _zone_fingers.has(index):
		_press(_zone_fingers[index], 0.0)
		_zone_fingers.erase(index)
	if (
		_stick_active
		and (
			index == _stick_token
			or _stick_is_gone(lift_at)
			or (not _finger_recorded(index) and not _in_zone(move_zone, lift_at, true))
		)
	):
		# The lift is the stick finger's: by its opaque token (whatever sign it carries), by
		# happening where the stick finger was or with every press matched, or by naming no
		# recorded finger and landing outside the move zone — the lost lift a churned
		# identifier or a gesture steal left behind, which would otherwise keep the stale push
		# running with no finger on the stick (the drift between lifts).
		_clear_stick()
	if _idle_fingers.has(index):
		_idle_fingers.erase(index)
	else:
		# A lift naming no finger of its own: it is the jobless finger's when it happens
		# where that finger is.
		for idle_token: int in _idle_fingers.keys().duplicate():
			if (_idle_fingers[idle_token] as Vector2).distance_to(lift_at) <= stick_radius:
				_idle_fingers.erase(idle_token)
	if _button_fingers.has(index):
		var button := _buttons()[_button_fingers[index]]
		button.held = false
		_press(button.action, 0.0)
		_button_fingers.erase(index)
	_look_fingers.erase(index)


# Takes the stick for the finger that just landed in the move zone. A recorded stick finger
# that is gone lets the stick go first: the actions its last push pressed are released, so a
# stale stick never keeps the character drifting. Every clear path releases the stale push
# first — `_clear_stick` is the only way the stick lets go.
func _take_over_stick(index: int, at: Vector2) -> void:
	if _stick_active:
		_clear_stick()
	_stick_active = true
	_stick_token = index
	_stick_origin = at
	_stick_at = at
	_stick_dragged = false
	_stick_silent_s = 0.0
	_apply_stick()


# Lets the stick go and releases everything its push pressed.
func _clear_stick() -> void:
	_stick_active = false
	_stick_dragged = false
	_apply_stick()


# True while the recorded stick finger could still be down, and a move-zone press at `at` may
# take the stick over. The proof is the finger's silence, not the press counts: a lift that
# goes missing leaves a press outstanding forever, and the landing press of a finger that is
# genuinely held looks exactly like it (the incident's second round), so a count can never tell
# a stale press from a held finger. A finger that is held and moving keeps proving itself with
# its drags; once this long passes with no event from the recorded finger, the next move-zone
# press presumes it gone and takes the stick over. Inside the window the silence protects a
# finger that never moved — a fresh touchdown reads as held, and a second finger landing far
# away must not steal it — but a far press takes the stick over at once when the recorded
# finger was steering: the frozen stick of a lost lift whose re-press the window would
# otherwise block (the diagnosis's shape H, where the stale push ran on).
func _stick_may_take_over(at: Vector2) -> bool:
	if not _stick_active:
		return true
	if _stick_silent_s >= STICK_TAKEOVER_SILENCE:
		return true
	return _stick_dragged and at.distance_to(_stick_at) > stick_radius


# True when the recorded stick finger is gone although the lift named another index: the
# lift happened where the stick finger was, or every press the layer has seen is matched by
# a release, so no finger is down at all.
func _stick_is_gone(lift_at: Vector2) -> bool:
	if lift_at.distance_to(_stick_at) <= stick_radius:
		return true
	return _touch_presses - _touch_releases <= 0


# True when a drag whose index is not the recorded stick token's is still the stick finger's:
# an iOS web export can report an index that changes per event (godot#95941), so the drag is
# matched by where it is. Inside the move zone and near the stick's last position it is the
# stick finger's (the leash that rescued #20). Beyond the leash it is still the stick
# finger's when no other finger could be it — a jobless finger that landed in the move zone
# is down, and its drag could be this one — and the origin follows the thumb instead of the
# drag being dropped. A drag anywhere else (the look zone, a button) is never the stick's.
func _stick_claims_drag(at: Vector2) -> bool:
	if not _stick_active or not _in_zone(move_zone, at, true):
		return false
	if at.distance_to(_stick_at) <= stick_radius:
		return true
	return _idle_fingers.is_empty()


# Pulls the ring's origin toward `at` so the thumb sits one radius from it: the ring follows
# the thumb, one radius behind (deadnight's origin-follow), and the thumb never runs out of
# travel — the far first drag of a loaded page (the diagnosis's shape D) attributes instead of
# freezing the ring at the touchdown.
func _anchor_toward(origin: Vector2, at: Vector2) -> Vector2:
	var delta := at - origin
	var overshoot := delta.length() - stick_radius
	if overshoot <= 0.0:
		return origin
	return origin + delta / delta.length() * overshoot


# True while `index` is a finger the layer has a job recorded for (look, button, zone, or the
# jobless move zone): a lift naming it is that finger's lift, never an unattributed one.
func _finger_recorded(index: int) -> bool:
	return (
		_look_fingers.has(index)
		or _button_fingers.has(index)
		or _zone_fingers.has(index)
		or _idle_fingers.has(index)
	)


func _button_at(at: Vector2) -> int:
	var buttons := _buttons()
	for index in buttons.size():
		if at.distance_to(buttons[index].center()) <= buttons[index].reach():
			return index
	return -1


func _apply_stick() -> void:
	var push := Vector2.ZERO
	var sprint := false
	if _stick_active:
		var stick_offset := (_stick_at - _stick_origin) / stick_radius
		var length := minf(stick_offset.length(), 1.0)
		sprint = length >= sprint_ring
		if length > deadzone:
			push = stick_offset.normalized() * ((length - deadzone) / (1.0 - deadzone))
	_stick_push = push
	_press(move_right, maxf(push.x, 0.0))
	_press(move_left, maxf(-push.x, 0.0))
	_press(move_back, maxf(push.y, 0.0))
	_press(move_forward, maxf(-push.y, 0.0))
	if sprint_action != &"":
		_press(sprint_action, 1.0 if sprint else 0.0)
	_show_stick()


func _show_stick() -> void:
	if stick == null:
		return
	if _stick_active:
		stick.touch(_stick_origin, _stick_at)
	else:
		stick.rest()


func _press(action: StringName, strength: float) -> void:
	if not InputMap.has_action(action):
		return
	if strength > 0.0:
		Input.action_press(action, strength)
		_pressed[action] = strength
	elif _pressed.has(action):
		Input.action_release(action)
		_pressed.erase(action)


## Lets go of every finger and every action the layer holds and hides it, for a menu that covers
## the game: a finger may lift where the layer cannot see it, and the buttons would draw over the
## menu. `resume` shows it again if it was showing.
func suspend() -> void:
	_release_all()
	visible = false


## Shows the layer again after `suspend` when the touch controls are in use.
func resume() -> void:
	visible = _shown


func _release_all() -> void:
	for action in _pressed.keys():
		Input.action_release(action)
	_pressed.clear()
	_stick_active = false
	_stick_dragged = false
	_stick_push = Vector2.ZERO
	_stick_silent_s = 0.0
	_look_fingers.clear()
	_button_fingers.clear()
	_zone_fingers.clear()
	_idle_fingers.clear()
	_pending_look = Vector2.ZERO
	for button in _buttons():
		button.held = false
	_show_stick()


func _turn_view(delta: float) -> void:
	if _pending_look.is_zero_approx():
		return
	var share := 1.0 if look_smoothing <= 0.0 else 1.0 - exp(-look_smoothing * delta)
	var turn := _pending_look * share
	_pending_look -= turn
	if _pending_look.length() < 0.001:
		turn += _pending_look
		_pending_look = Vector2.ZERO
	look_turned.emit(turn)
