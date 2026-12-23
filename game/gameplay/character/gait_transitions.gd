class_name GaitTransitions
extends RefCounted
## The starts, stops, reversals, pivots and turns on the spot of `CharacterAnimation` (gdstudio
## #1158), chosen by code from the controller's own numbers and played along their travel.
##
## Every frame on the ground it reads the body: its ground speed, the speed its last command heads
## for (`Character.goal_speed`), the angle between where it moves and where it is asked to go, and,
## aiming while standing, how far its facing is asked to turn. A body that stands and is asked to
## move starts; one that moves and is asked to stop for `STOP_GRACE` stops (a stop is the move asked
## for going to zero, never a change of keys); one asked to go back the way it came reverses, or
## pivots at a smaller angle; one that stands and aims away turns on the spot. Since gdstudio #1565
## every clip gives way to the stick at once: a start, a reversal or a pivot whose wish moves
## `WISH_CHANGE` or more from the way it was drawn for, and any clip of a body that aims, crouches,
## lies down, jumps or acts, is left on that frame (the momentum blend and `TurnLook` ease the cut),
## and a new one may be picked. The clip is the `GaitTransitionSet`'s for the gait (the ground blend
## space's point the body is in, or heads for) and the side: the foot that lands next in the gait's
## phase for a stop, the foot on the side it turns to for a reversal, the way the body turns for a
## pivot and a turn. With no such clip in the libraries nothing happens and the states blend as
## before.
##
## A clip plays in the machine's `gait_transition` state behind a seek and a time scale of 0, so
## only the seek moves it: to the time at which its travel curve (`GaitClips`) has covered the
## ground the body really covered since it began, and for a turn on the spot the time at which its
## turn curve has turned as far as the body. A reversal or a pivot picked here (the default: the
## body steers itself) is a look (gdstudio #1565): the clip from `CharacterTuning.turn_look_lead`
## before its turn begins to its turn's end, sped up to last the tuning's look time for its gait,
## the drawn body turned from where it was drawn to the way asked by the clip's turn curve
## (`TurnLook`, gdstudio #1574). With `CharacterTuning.turn_root_motion` on, the step starts it and
## moves the body by the clip's root (`CharacterTurnMotion`, gdstudio #1442), and the clip is shown
## at the step's time into it. The
## controller stays the authority: a body that is asked to go on, or to do something else, leaves
## the clip at once (the momentum blend smooths the cut), and a clip whose body has finished its
## part plays on to its end at its own pace. Ending,
## it hands over to the gait at the phase its record names (`exit_phase`, or the foot it ends
## on). Nothing here is sent: each machine works it out from the body it draws.

enum Kind { NONE, START, STOP, REVERSAL, PIVOT, TURN }

## The state in the body machine.
const STATE := &"gait_transition"
const CLIP := &"Clip"
const SEEK := &"Seek"
const HOLD := &"Hold"
const _P_SEEK := &"parameters/Locomotion/gait_transition/Seek/seek_request"
const _P_HOLD := &"parameters/Locomotion/gait_transition/Hold/scale"
## Degrees of turn left before a turning body counts as done with its part.
const TURN_DONE := 5.0
## Frames after the body last stood in which a start is still picked: the controller's
## acceleration carries the body past `standing_speed` on the tick it is asked to move, so a start
## read only from the speed now never played (gdstudio #1416).
const START_GRACE := 4
## Below this ground speed a stopping body is at rest and its clip plays on at its own pace (m/s).
const STOP_DONE := 0.02
## The fastest a stop clip is played once its body is slower than `standing_speed`, as a share of
## its own pace, and the furthest behind its ground it may fall for it, in seconds (gdstudio #1525).
const STOP_PACE_MOST := 2.0
const STOP_LAG_MOST := 0.1
## Seconds the move asked for must stay at zero before a stop is picked (gdstudio #1563): a
## let-go between two keys (W up, S down a tick or two later) or a key let go and pressed again
## plays no stop to cut. A stop picked after it is played from the let-go, as if picked then: the
## gait and the foot of that moment, the ground covered since then, so it shows the frame an
## immediate stop would show by now.
const STOP_GRACE := 0.1
## Degrees the way the body is asked to go may move from the way a start was drawn for before the
## clip is left (gdstudio #1565; a reversal's or a pivot's: `CharacterTuning.turn_look_cut_angle`).
const WISH_CHANGE := 40.0
# The cosine of `WISH_CHANGE`: the check reads a dot product, no angle (it runs every frame of a
# clip).
const _WISH_CHANGE_COS := 0.766
# The margin on the dot product under which `_pick_moving()` works the angle out exactly, so the
# shortcut never decides a frame near the angle.
const _NEAR := 0.001
# No transition: one empty dictionary shared, read-only (a moving body asks every frame).
static var _none: Dictionary = _empty()

var settings: GaitSettings
## The drawn turn of a reversal or a pivot played as a look (`TurnLook`).
var look := TurnLook.new()
## What plays now, and its clip.
var kind := Kind.NONE
var clip: StringName = &""
## Rises by one each time a transition begins or ends (the momentum blend starts from it).
var serial := 0

var _node: AnimationNodeAnimation
var _any := false
var _time := 0.0
var _length := 0.0
var _from := Vector3.ZERO
var _along := Vector3.FORWARD
var _facing := 0.0
var _turn_to := 0.0
var _pending := false
# A reversal or a pivot drawn as a look (`TurnLook`): where its time ends, its pace, its curves,
# the cosine of the angle that cuts it, the clip's turn at its first and last time (degrees), the
# yaw it was drawn from and the way it turns to (radians), and the gait it was picked at (#1574).
var _look_end := -1.0
var _look_pace := 1.0
var _look_curves: CharacterTurnMotion.Curves
var _look_cut_cos := 0.766
var _look_yaw_from := 0.0
var _look_yaw_to := 0.0
var _look_from := 0.0
var _look_to := 0.0
var _picked_gait: StringName = &""
# The body's facing seen last frame, and the yaw drawn last frame (the facing and the rig's turn):
# a look starts from what was drawn, however far the facing turned before the tree saw the wish.
var _yaw_seen := 0.0
var _drawn_before := 0.0
# The ground speed of the frame before this one and of this one: a reversal's gait is the faster,
# since the body's brake has slowed it by the frame the tree sees the new wish (gdstudio #1565).
var _speed_before := 0.0
var _speed_now := 0.0
# Whether the body aimed as the clip began: an aim taken during a clip ends it, a stop begun aimed
# (an aimed walk let go, gdstudio #1462) plays on.
var _aimed_at_begin := false
var _motion_serial := 0
var _since_standing := 0
# Seconds since the move asked for went to zero (-1 while a move is asked for), and the body at
# that moment: where it was a tick before (the stop's ground counts from there), its ground speed
# and the ground gait's phase.
var _let_go := -1.0
var _let_go_from := Vector3.ZERO
var _let_go_speed := 0.0
var _let_go_phase := 0.0
# `Character.goal_speed` this frame, read once in `step()` (a read costs about half a microsecond).
var _goal := 0.0
# Whether a running reversal was skipped (`CharacterTuning.run_turn_clips` false) so crossing zero
# speed mid-reversal does not trigger a standing `START` clip.
var _skip_start := false
# The state the body machine was last asked for (`route()`): where it goes from this state when
# it finds itself left there.
var _asked: StringName = CharacterAnimation.GROUND


## The state's node: the clip behind a seek and a time scale of 0.
func build_state() -> AnimationNodeBlendTree:
	var node := AnimationNodeBlendTree.new()
	_node = AnimationNodeAnimation.new()
	_node.loop_mode = Animation.LOOP_NONE
	node.add_node(CLIP, _node, Vector2(0, 0))
	node.add_node(SEEK, AnimationNodeTimeSeek.new(), Vector2(200, 0))
	node.add_node(HOLD, AnimationNodeTimeScale.new(), Vector2(400, 0))
	node.connect_node(SEEK, 0, CLIP)
	node.connect_node(HOLD, 0, SEEK)
	node.connect_node(&"output", 0, HOLD)
	return node


## Holds the state's clip still but for the seek, and notes whether `player` holds any of the
## set's clips (with none, a frame asks nothing of the body): once, after the tree is built.
func hold(tree: AnimationTree, player: AnimationPlayer) -> void:
	tree.set(_P_HOLD, 0.0)
	_any = false
	var clips := settings.transition_clips if settings != null else null
	if clips == null or player == null:
		return
	var bases: Array[StringName] = [clips.turn_quarter, clips.turn_half]
	for table: Dictionary[StringName, StringName] in [
		clips.starts, clips.stops, clips.reversals, clips.pivots
	]:
		bases.append_array(table.values())
	for base in bases:
		for side in ["", "l", "r"]:
			_any = _any or GaitTransitionSet.pick(player, base, side) != &""


## True while a transition clip plays.
func is_playing() -> bool:
	return kind != Kind.NONE


## The state the machine goes to when `CharacterAnimation` asks for `state`: a transition that
## plays keeps the body while the ground is asked for (it hands over by itself); anything else
## ends it.
func route(state: StringName) -> StringName:
	_asked = state
	if not is_playing():
		return state
	if state == CharacterAnimation.GROUND:
		return STATE
	_end()
	return state


## One frame: goes on with the clip that plays, or starts one the body calls for.
func step(
	animation: CharacterAnimation,
	blend: GaitBlend,
	playback: AnimationNodeStateMachinePlayback,
	delta: float
) -> void:
	_goal = animation.character.goal_speed
	_drawn_before = _yaw_seen + look.offset
	_yaw_seen = animation.character.facing
	_speed_before = _speed_now
	_speed_now = animation.character.ground_speed()
	_count_standing()
	_count_let_go(animation, blend, delta)
	_update_skip_start(animation.character)
	if _began_by_step(animation, playback) or _went_on(animation, blend, playback, delta):
		_draw_turn(animation, delta)
		return
	_draw_turn(animation, delta)
	var current := playback.get_current_node()
	if current == STATE:
		# Left there by a rebuild of the tree, or by a state asked as a clip ended that the machine
		# has not reached yet (a crouch asked during a stop): on to the state last asked, never back
		# to the ground over it (gdstudio #1412: the body stood drawn over its crouched capsule).
		playback.travel(_asked)
		return
	if (
		not _any
		or settings == null
		or not settings.transitions
		or settings.transition_clips == null
	):
		return
	if current != CharacterAnimation.GROUND or not on_foot(animation.character):
		return
	# Most frames pick nothing, so the tree's action parameter is read only once a clip is picked
	# (`pick()` changes nothing, gdstudio #1569).
	var picked := pick(animation, blend)
	if picked.is_empty() or animation.is_acting():
		return
	_begin(animation, picked, playback)
	_start_look(animation)
	if kind == Kind.STOP:
		# Picked `STOP_GRACE` after the let-go: at the time the ground covered since then reads.
		_time = clampf(_progress(animation.character, blend.leg), 0.0, _length)
		animation.tree.set(_P_SEEK, _time)


## The ground speed the gait blend weighs its gaits at while a stop waits out `STOP_GRACE` (the
## let-go's), or -1. The body brakes from the let-go and the gaits play at the ground's pace, but a
## slower gait blended in over those ticks is a pose the stop clip does not begin on: from a jog
## the walk had a quarter of the weight by the pick and a planted foot jumped 10 cm onto the clip's
## (gdstudio #1567).
func held_speed() -> float:
	if kind == Kind.NONE and _let_go >= 0.0 and _let_go < STOP_GRACE:
		return _let_go_speed
	return -1.0


## True while the body stands, walks or runs: a push, a vault or a hit begins on a frame the
## machine is still in the ground state, and a start picked then would take the body from it.
static func on_foot(body: Character) -> bool:
	return (
		body.state == Character.State.IDLE
		or body.state == Character.State.WALK
		or body.state == Character.State.RUN
	)


## The transition the body calls for now, as `{kind, clip}`, or empty: what `step()` would start
## (from the goal speed `step()` read this frame).
func pick(animation: CharacterAnimation, blend: GaitBlend) -> Dictionary:
	var standing := settings.standing_speed
	if _speed_now < standing or (_since_standing <= START_GRACE and _goal > standing):
		return _pick_standing(animation, blend)
	return _pick_moving(animation, blend)


# Frames since the body's ground speed was last under `standing_speed` (0 while it stands).
func _count_standing() -> void:
	if settings != null and _speed_now < settings.standing_speed:
		_since_standing = 0
	else:
		_since_standing += 1


# Clears `_skip_start` once the body stops asking to move or has accelerated past the reversal.
func _update_skip_start(body: Character) -> void:
	if not _skip_start or settings == null:
		return
	if _goal <= settings.standing_speed:
		_skip_start = false
		return
	if _speed_now >= settings.standing_speed and _since_standing > START_GRACE:
		var wish := body.move_goal.direction(body)
		var moving := Vector3(body.velocity.x, 0.0, body.velocity.z)
		if moving.dot(wish) > 0.0:
			_skip_start = false


# Notes the moment the move asked for goes to zero, and counts the seconds since: the stop waits
# `STOP_GRACE` for the body to be asked to move again (one tree read, on the frame it goes).
func _count_let_go(animation: CharacterAnimation, blend: GaitBlend, delta: float) -> void:
	if settings == null or not _any:
		return
	var body := animation.character
	if _goal > settings.standing_speed:
		_let_go = -1.0
		return
	if _let_go >= 0.0:
		_let_go += delta
		return
	_let_go = 0.0
	# The stick was let go a tick before the tree saw it: the stop's ground counts from there.
	# From the velocity, not `get_position_delta()`: a puppet is placed, never stepped, and
	# its delta is from wherever it was last stepped, so its stop seeked to the end at once.
	var tick := 1.0 / Engine.physics_ticks_per_second
	_let_go_from = body.global_position - Vector3(body.velocity.x, 0.0, body.velocity.z) * tick
	_let_go_speed = _speed_now
	_let_go_phase = blend.phase(animation.tree, CharacterAnimation.GROUND)


# A start, or aiming away while standing, a turn on the spot.
func _pick_standing(animation: CharacterAnimation, blend: GaitBlend) -> Dictionary:
	var body := animation.character
	var clips := settings.transition_clips
	var player := animation.animation_player
	var goal := _goal
	var picked := {}
	# An aimed walk faces the view and strafes; a start faces the way it moves, so none plays.
	if goal > settings.standing_speed and not body.aiming and not _skip_start:
		var wish := body.move_goal.direction(body)
		var forward := Vector3.BACK.rotated(Vector3.UP, body.facing)
		var gait := blend.main_point(CharacterAnimation.GROUND, goal)
		var side := "r" if forward.cross(wish).y < 0.0 else "l"
		picked = _found(Kind.START, GaitTransitionSet.pick_in(player, clips.starts, gait, side))
	elif body.aiming:
		var turn := rad_to_deg(wrapf(body.view_yaw + PI - body.facing, -PI, PI))
		if absf(turn) >= settings.turn_angle:
			var base := clips.turn_half if absf(turn) >= 135.0 else clips.turn_quarter
			var side := "l" if turn > 0.0 else "r"
			picked = _found(Kind.TURN, GaitTransitionSet.pick(player, base, side))
	return picked


# A stop, a reversal or a pivot of a moving body. A body going on its way (most frames of a
# walking crowd) asks for none, so the gait and the foot are looked up only once one is called for
# (gdstudio #1360: looked up first, they were a third of a walking character's animation script).
func _pick_moving(animation: CharacterAnimation, blend: GaitBlend) -> Dictionary:
	var body := animation.character
	var clips := settings.transition_clips
	var player := animation.animation_player
	var speed := _speed_now
	if _goal <= settings.standing_speed:
		if _let_go < STOP_GRACE:
			return {}  # Maybe a let-go between two keys: no stop yet (gdstudio #1563).
		# The gait and the foot of the let-go, the moment the stop is played from.
		var stop_point := blend.main_point(CharacterAnimation.GROUND, _let_go_speed)
		var stop_gait := blend.main_gait(CharacterAnimation.GROUND, _let_go_speed)
		var stop_phase := _let_go_phase
		return _found(
			Kind.STOP,
			GaitTransitionSet.pick_entry(
				player,
				clips.stops.get(stop_point, &""),
				next_foot(stop_gait, stop_phase),
				stop_gait,
				stop_phase
			)
		)
	var wish := body.move_goal.direction(body)
	var moving := Vector3(body.velocity.x, 0.0, body.velocity.z).normalized()
	# Most frames of a moving body: it goes about the way it is asked, well under both angles, read
	# from a dot product; the angle itself is worked out only near or past one (gdstudio #1569).
	# With `CharacterTuning.turn_root_motion` the step starts its reversals and pivots (`step()`
	# follows them).
	var tuning := body.tuning
	var least := minf(tuning.look_reversal_angle, tuning.look_pivot_angle)
	if (
		not tuning.run_turn_clips
		or least > 180.0
		or moving.dot(wish) > cos(deg_to_rad(least)) * wish.length() + _NEAR
		or body.turn_motion.follows(body)
	):
		if not tuning.run_turn_clips and moving.dot(wish) < 0.0:
			_skip_start = true
		return _none
	var angle := rad_to_deg(moving.angle_to(wish))
	if angle < tuning.look_reversal_angle and angle < tuning.look_pivot_angle:
		return _none
	var point := blend.main_point(CharacterAnimation.GROUND, maxf(speed, _speed_before))
	_picked_gait = point
	if angle >= tuning.look_reversal_angle:
		# A reversal turns over the foot it plants (#1157: planting the left foot it turns to the
		# left), so the clip that turns the body's way is the one for the foot on that side.
		var plant := "r" if moving.cross(wish).y < 0.0 else "l"
		return _found(
			Kind.REVERSAL, GaitTransitionSet.pick_in(player, clips.reversals, point, plant)
		)
	var side := "r" if moving.cross(wish).y < 0.0 else "l"
	return _found(Kind.PIVOT, GaitTransitionSet.pick_in(player, clips.pivots, point, side))


# The foot that lands next in the ground gait that weighs most at `speed` (a reversal's side; a
# stop picks the entry nearest the phase, `GaitTransitionSet.pick_entry`).
func _foot(animation: CharacterAnimation, blend: GaitBlend, speed: float) -> String:
	var gait_clip := blend.main_gait(CharacterAnimation.GROUND, speed)
	return next_foot(gait_clip, blend.phase(animation.tree, CharacterAnimation.GROUND))


## The foot that lands next at `phase` (0 to 1) of `gait`'s cycle: the one whose contact begins
## soonest after it. `"l"` without a record.
static func next_foot(gait: StringName, phase: float) -> String:
	var best := "l"
	var soonest := INF
	for foot: String in ["l", "r"]:
		for window: Array in GaitClips.contacts(gait, foot):
			var ahead := fposmod(float(window[0]) - phase, 1.0)
			if ahead > 0.0001 and ahead < soonest:
				soonest = ahead
				best = foot
	return best


## Where the clip is now, in seconds.
func time() -> float:
	return _time


static func _empty() -> Dictionary:
	var none := {}
	none.make_read_only()
	return none


func _found(found: Kind, picked: StringName) -> Dictionary:
	return {} if picked == &"" else {"kind": found, "clip": picked}


func _begin(
	animation: CharacterAnimation, picked: Dictionary, playback: AnimationNodeStateMachinePlayback
) -> void:
	var body := animation.character
	kind = picked.kind
	clip = picked.clip
	serial += 1
	_node.animation = clip
	_length = animation.animation_player.get_animation(clip).length
	_time = 0.0
	_from = _let_go_from if kind == Kind.STOP else body.global_position
	_facing = body.facing
	_aimed_at_begin = body.aiming
	var moving := Vector3(body.velocity.x, 0.0, body.velocity.z)
	var wish := body.move_goal.direction(body)
	_along = moving.normalized() if kind == Kind.STOP else wish.normalized()
	if _along.is_zero_approx():
		_along = Vector3.BACK.rotated(Vector3.UP, body.facing)
	_turn_to = _turn_asked(body)
	animation.tree.set(_P_SEEK, 0.0)
	playback.travel(STATE)


func _go_on(
	animation: CharacterAnimation,
	blend: GaitBlend,
	playback: AnimationNodeStateMachinePlayback,
	delta: float
) -> void:
	var body := animation.character
	if (
		playback.get_current_node() != STATE
		and playback.get_travel_path().is_empty()
		and _time > 0.0
	):
		_end()  # Something else took the body (a jump, a hit's state).
		return
	if not on_foot(body):
		_hand_over(animation, blend, playback, true)  # A state the machine has no node for (a vault).
		return
	var goal := _goal
	var standing := settings.standing_speed
	var turn_disabled := (
		(kind == Kind.REVERSAL or kind == Kind.PIVOT) and not body.tuning.run_turn_clips
	)
	if turn_disabled:
		_skip_start = true
	var cancelled := (
		(kind == Kind.START and goal <= standing)
		or (kind == Kind.STOP and goal > standing)
		or (kind == Kind.TURN and goal > standing)
		or ((kind == Kind.REVERSAL or kind == Kind.PIVOT) and goal <= standing)
		or turn_disabled
		or (kind == Kind.START and _wish_moved(body, _WISH_CHANGE_COS))
		or ((kind == Kind.REVERSAL or kind == Kind.PIVOT) and _wish_moved(body, _cut_cos()))
		or _acted(animation)
	)
	if _look_end >= 0.0:
		# A look: on from its plant at its pace, to its turn's end (gdstudio #1565).
		_time = minf(_time + delta * _look_pace, _look_end)
		animation.tree.set(_P_SEEK, _time)
		if cancelled or _time >= _look_end:
			_hand_over(animation, blend, playback, true)
		return
	if kind == Kind.REVERSAL or kind == Kind.PIVOT:
		# At the step's time into the clip while the step follows it, then at its own pace: the
		# body moves by the clip's root, so its feet hold the floor (gdstudio #1442).
		var motion := body.turn_motion
		var at := motion.elapsed if motion.clip == clip and motion.is_active() else _time + delta
		_time = minf(maxf(at, _time), _length)
	else:
		var progress := _progress(body, blend.leg)
		if progress >= 0.0 and kind == Kind.TURN:
			progress = minf(progress, _time + delta * settings.transition_pace)
		# A clip at the end of its travel plays on at its own pace: held there until the body's last
		# millimetres were covered, it stood still for a few ticks and went on with a jump.
		var done := (
			_body_done(body) or (kind == Kind.STOP and progress >= GaitClips.travel_end(clip))
		)
		var next := maxf(progress, _time + (delta if done or progress < 0.0 else 0.0))
		if kind == Kind.STOP and _speed_now < standing:
			# The body's last braking is harder than the clip's ease to rest: read by the ground alone,
			# a jog stop's last step played at four times its pace, a hand 16 cm in a tick.
			next = minf(next, maxf(_time + delta * STOP_PACE_MOST, progress - STOP_LAG_MOST))
		_time = minf(next, _length)
	animation.tree.set(_P_SEEK, _time)
	if cancelled or _time >= _length:
		_hand_over(animation, blend, playback, cancelled)


# True when the way the body is asked to go has moved from the way the clip was drawn for by the
# angle whose cosine is `cut` or more (a new direction: the clip gives way).
func _wish_moved(body: Character, cut: float) -> bool:
	var wish := body.move_goal.direction(body)
	var length := wish.length()
	return length > 0.0001 and wish.dot(_along) <= cut * length


# The cosine of the angle that cuts a reversal or a pivot: the look's, or `WISH_CHANGE` on the
# clip's root.
func _cut_cos() -> float:
	return _look_cut_cos if _look_end >= 0.0 else _WISH_CHANGE_COS


# True when the body does something the clip must give way to on this frame: it takes the aim (a
# turn on the spot is the aim's own; a clip begun aimed keeps it), crouches, lies down or slides.
# A jump, a hit, a use or a vault leaves the body's walking states (`on_foot()` hands over), and
# the tree's action parameter (the dearest read here) is not read every frame of every clip.
func _acted(animation: CharacterAnimation) -> bool:
	var body := animation.character
	return (
		(body.aiming and not _aimed_at_begin and kind != Kind.TURN)
		or body.crouching
		or body._wants_crouch
		or body._prone.is_prone()
		or body._slide.active
	)


# Makes the reversal or the pivot just begun a look when the step does not move the body by it
# (gdstudio #1565): from `CharacterTuning.turn_look_lead` before its turn begins to its turn's
# end, at the pace that takes the tuning's look time for its kind and gait, drawn from the yaw
# drawn last frame (gdstudio #1574). Every value is read here, so a change in the inspector shows
# on the next turn.
func _start_look(animation: CharacterAnimation) -> void:
	_look_end = -1.0
	if kind != Kind.REVERSAL and kind != Kind.PIVOT:
		return
	var body := animation.character
	if body.turn_motion.follows(body):
		return
	var curves := CharacterTurnMotion.curves_of(clip)
	if curves == null:
		return
	var tuning := body.tuning
	_look_curves = curves
	var entry := maxf(curves.turn_from - tuning.turn_look_lead, 0.0)
	_look_end = minf(curves.release, _length)
	var seconds := tuning.turn_look_time(kind == Kind.REVERSAL, _picked_gait)
	_look_pace = maxf(_look_end - entry, 0.01) / maxf(seconds, 0.01)
	_look_cut_cos = cos(deg_to_rad(tuning.turn_look_cut_angle))
	_look_yaw_from = CharacterTurnMotion.yaw_at(curves, entry)
	_look_yaw_to = CharacterTurnMotion.yaw_at(curves, _look_end)
	_look_from = _drawn_before
	_look_to = _look_from + deg_to_rad(_look_yaw_to - _look_yaw_from)
	_time = entry
	animation.tree.set(_P_SEEK, _time)


# The rig turned so the drawn body goes from the yaw it was drawn at to the way asked, along the
# clip's turn curve, against the body's facing (`TurnLook`), or eased back (gdstudio #1574: the
# clip's own 90 or 180 degrees added to a facing already turned overshot the way asked).
func _draw_turn(animation: CharacterAnimation, delta: float) -> void:
	if _look_end < 0.0 and look.offset == 0.0:
		return  # Most frames of most characters: no look and nothing to ease back.
	var body := animation.character
	var rig := animation.model.rig() if is_instance_valid(animation.model) else null
	var wanted := NAN
	if _look_end >= 0.0 and is_playing() and _look_curves != null:
		var whole := _look_yaw_to - _look_yaw_from
		var share := 1.0
		if absf(whole) > 0.01:
			share = (CharacterTurnMotion.yaw_at(_look_curves, _time) - _look_yaw_from) / whole
		var wish := body.move_goal.direction(body)
		if not wish.is_zero_approx():
			# The way asked now, on the side the clip turns to (straight back reads either side).
			var asked := _look_from + angle_difference(_look_from, atan2(wish.x, wish.z))
			if (asked - _look_from) * whole < 0.0 and absf(asked - _look_from) > PI * 0.5:
				asked += TAU * signf(whole)
			_look_to = asked
		wanted = wrapf(lerpf(_look_from, _look_to, share) - body.facing, -PI, PI)
	look.follow(rig, wanted, delta, body.tuning.turn_look_settle)


# The clip's time for what the body has done since it began: the ground covered along the way it
# set off, or the turn made, through the record's curves. -1 when the clip has neither curve.
func _progress(body: Character, leg: float) -> float:
	if kind == Kind.START or kind == Kind.STOP:
		var covered := (body.global_position - _from).dot(_along) / maxf(leg, 0.01)
		return GaitClips.time_at_travel(clip, covered)
	var turned := rad_to_deg(absf(wrapf(body.facing - _facing, -PI, PI)))
	return GaitClips.time_at_turn(clip, turned)


# True when the body has finished its part of the move: stopped for a stop, at its speed for a
# start, turned for a turn.
func _body_done(body: Character) -> bool:
	match kind:
		Kind.STOP:
			# At rest: the clip is played by the ground the body covers until the body stands
			# (the stop decelerations of `CharacterTuning` cover the clip's travel), never on by
			# itself under a body that still slides.
			return _speed_now < STOP_DONE
		Kind.START:
			return _speed_now >= _goal * 0.95
		_:
			return (
				absf(rad_to_deg(wrapf(body.facing - _facing, -PI, PI)))
				>= absf(_turn_to) - TURN_DONE
			)


# Goes on with the clip that plays: true when one plays.
func _went_on(
	animation: CharacterAnimation,
	blend: GaitBlend,
	playback: AnimationNodeStateMachinePlayback,
	delta: float
) -> bool:
	if not is_playing():
		return false
	_go_on(animation, blend, playback, delta)
	return true


# Starts the clip the body's step just started (`CharacterTurnMotion`), once: true when it did.
func _began_by_step(
	animation: CharacterAnimation, playback: AnimationNodeStateMachinePlayback
) -> bool:
	var motion := animation.character.turn_motion
	if motion.serial == _motion_serial:
		return false
	_motion_serial = motion.serial
	if not _follows(animation, playback):
		return false
	_begin(animation, {"kind": _kind_of(motion.clip), "clip": motion.clip}, playback)
	return true


# True when the clip the step just started can be shown: the machine is on the ground or in a
# transition, no action holds the body, and the player holds the clip.
func _follows(animation: CharacterAnimation, playback: AnimationNodeStateMachinePlayback) -> bool:
	var motion := animation.character.turn_motion
	if not motion.is_active() or settings == null or not settings.transitions:
		return false
	var current := playback.get_current_node()
	if current != CharacterAnimation.GROUND and current != STATE:
		return false
	return not animation.is_acting() and animation.animation_player.has_animation(motion.clip)


# A reversal for a clip that turns the body half round or more, a pivot otherwise.
static func _kind_of(picked: StringName) -> Kind:
	var curve: Array = GaitClips.record(picked).get("turn", [])
	var turned: float = absf(curve[-1][1]) if not curve.is_empty() else 0.0
	return Kind.REVERSAL if turned >= 135.0 else Kind.PIVOT


func _turn_asked(body: Character) -> float:
	if kind == Kind.TURN:
		return rad_to_deg(wrapf(body.view_yaw + PI - body.facing, -PI, PI))
	var wish := body.move_goal.direction(body)
	if wish.is_zero_approx():
		return 0.0
	return rad_to_deg(wrapf(atan2(wish.x, wish.z) - body.facing, -PI, PI))


# Back to the ground state, at the gait phase the clip ends on when it ran to its end.
func _hand_over(
	animation: CharacterAnimation,
	blend: GaitBlend,
	playback: AnimationNodeStateMachinePlayback,
	cancelled: bool
) -> void:
	var record := GaitClips.record(clip)
	var phase := -1.0
	if not cancelled:
		phase = float(record.get("exit_phase", -1.0))
		if phase < 0.0 and kind != Kind.STOP and kind != Kind.TURN:
			match String(record.get("end_foot", "")):
				"l":
					phase = 0.0
				"r":
					phase = 0.5
	_end()
	_asked = CharacterAnimation.GROUND
	playback.travel(CharacterAnimation.GROUND)
	if phase >= 0.0:
		blend.seek_phase(animation.tree, CharacterAnimation.GROUND, phase)


## Ends what plays, without a hand-over (the tree is built again, the body died).
func stop() -> void:
	_skip_start = false
	_end()


func _end() -> void:
	_look_end = -1.0
	if kind == Kind.NONE:
		return
	kind = Kind.NONE
	clip = &""
	serial += 1
