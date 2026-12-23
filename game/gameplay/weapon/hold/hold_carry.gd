class_name HoldCarry
extends RefCounted
## How far a `TwoHandHold` carries the trunk upright at the low ready (kit #1348): the rifle's run
## leaned the trunk 13 degrees and the sprint 14, so while the character runs on its feet the
## stance raises a trunk that leans more than the hold's `carry_lean_limit` toward it
## (`TwoHandStance`). This is the share it does so by, eased over the hold's `carry_time`; the hold
## takes it off as the gun comes up, by its weight and under a melee blow
## (`TwoHandHold.carry_amount()`).

## The states the trunk is carried upright in.
const STATES: Array[Character.State] = [
	Character.State.IDLE,
	Character.State.WALK,
	Character.State.RUN,
	Character.State.JUMP,
	Character.State.FALL,
	Character.State.LAND,
]
## Ground covered by one full sprint stride (two footfalls), in metres (`gds/Sprint` at 6.5 m/s).
const SPRINT_STRIDE := 3.9

## How far the trunk is carried upright now, 0 to 1, before the hold's own shares.
var amount := 0.0
## How far into a sprint the carry is, 0 at or below `run_speed` to 1 at `sprint_speed`.
var sprint := 0.0
## Stride phase while sprinting, 0 to 1 (two footfalls a cycle).
var phase := 0.0
var _animation: CharacterAnimation
var _animation_looked := false


## Eases `amount` and `sprint` toward what `body` wants over `seconds`, by `delta` seconds;
## `freed` is how far the left hand is let go (`FreeHand.amount()`) and `shown` whether the gun is
## in sight. A hand let go takes the carry off as fast as it leaves (a vault frees it by the hand
## plant, quicker than `seconds`: a carry still on put the planted wrists 2 to 7 cm off the top,
## `test_vault_rifle.gd`), and it stays off until the hand is back, the gun put away included.
func step(body: Character, freed: float, shown: bool, seconds: float, delta: float) -> void:
	var wants := wanted(body, freed) if shown else 0.0
	var rate := delta / maxf(seconds, 0.001)
	amount = move_toward(amount, wants, rate)
	amount = minf(amount, 1.0 - smoothstep(0.0, 1.0, freed))
	var sprint_wants := wanted_sprint(body, freed) if shown else 0.0
	sprint = move_toward(sprint, sprint_wants, rate)
	sprint = minf(sprint, 1.0 - smoothstep(0.0, 1.0, freed))
	if sprint > 0.0 and body != null:
		if not _animation_looked:
			_animation_looked = true
			_animation = body.get_node_or_null(^"Animation") as CharacterAnimation
		if is_instance_valid(_animation) and _animation.tree != null:
			phase = _animation.gait.blend.phase(_animation.tree, CharacterAnimation.GROUND)
		else:
			phase = wrapf(phase + delta * body.ground_speed() / SPRINT_STRIDE, 0.0, 1.0)
	else:
		phase = 0.0


## The trunk lean limit now, in degrees: `carry_limit` up to `run_speed`, blended to `sprint_limit`
## at `sprint_speed`.
func lean_limit(carry_limit: float, sprint_limit: float) -> float:
	return lerpf(carry_limit, sprint_limit, sprint)


## Zero-mean pocket bob in the chest frame while sprinting: twice a stride vertically (once per
## footfall) and once a stride laterally.
func bob_offset(position_amount: float, share: float) -> Vector3:
	var weight := sprint * share
	if weight <= 0.0 or position_amount <= 0.0:
		return Vector3.ZERO
	var angle := phase * TAU
	return Vector3(sin(angle) * 0.5, sin(angle * 2.0), 0.0) * position_amount * weight


## Zero-mean pocket roll and yaw rhythm while sprinting.
func bob_turn(degrees_amount: float, share: float) -> Quaternion:
	var weight := sprint * share
	if weight <= 0.0 or degrees_amount <= 0.0:
		return Quaternion.IDENTITY
	var wave := sin(phase * TAU) * degrees_amount * weight
	return (
		(Basis(Vector3.BACK, deg_to_rad(wave)) * Basis(Vector3.UP, deg_to_rad(wave * 0.5)))
		. get_rotation_quaternion()
	)


## How far `body`'s trunk is to be carried upright: in `STATES`, from none at the walk's speed to
## all of it at the run's (standing, the rifle's idle leans 10 degrees by itself, and that stays),
## never with the left hand away (`freed` above 0).
static func wanted(body: Character, freed: float) -> float:
	var tuning := body.tuning
	if tuning == null or freed > 0.0 or not body.state in STATES:
		return 0.0
	var walk := tuning.walk_speed
	return clampf((body.ground_speed() - walk) / maxf(tuning.run_speed - walk, 0.01), 0.0, 1.0)


## How far `body` is sprinting above `run_speed`: 0 up to `run_speed`, 1 at `sprint_speed`, in
## `STATES` with both hands on the gun.
static func wanted_sprint(body: Character, freed: float) -> float:
	var tuning := body.tuning
	if tuning == null or freed > 0.0 or not body.state in STATES or not body.is_sprinting():
		return 0.0
	var run := tuning.run_speed
	return clampf((body.ground_speed() - run) / maxf(tuning.sprint_speed - run, 0.01), 0.0, 1.0)
