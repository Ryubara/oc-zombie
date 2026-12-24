# The fire feel (Noah's directive, 2026-12-23): the P-1 Sidearm is a hitscan automatic — every
# pull is one instant ray from the aim, no projectile node is made, and holding the fire button
# fires the weapon's rate for as long as it is held, with nothing after the release. And aiming
# down sights on a hostile auto-fires the weapon in the hands: the trigger the aim holds pulls at
# the weapon's own rate, for any weapon whose fire mode lets a held trigger shoot (an automatic
# one). A single-shot definition keeps its press: aiming on a zombie fires nothing without a press
# (the Ridgeway Carbine is automatic now — Noah's decision, 2026-12-23 — so the single-shot case
# runs on a stub). The trigger wants a hostile on the aim ray (a wall or a friendly is no
# trigger), the arm up, and the aim held; it stops the moment the aim leaves. The lean tick (an
# AI's body) pulls the same trigger.
extends GdUnitTestSuite

const PISTOL := "res://gameplay/weapon/pistol.tres"
const CARBINE := "res://gameplay/weapon/ridgeway_carbine.tres"
const ZOMBIE := "res://gameplay/ai/profiles/zombie.tres"
const CIVILIAN := "res://gameplay/ai/profiles/civilian.tres"
const RELATIONS := "res://gameplay/ai/relations/ai_relations.tres"
## Where the zombie stands (the player stands at the origin, facing it) and the camera behind.
const ZOMBIE_AT := Vector3(0.0, 0.0, -6.0)
## Seconds the fire (or the aim) is held in the rate checks.
const HOLD_SECONDS := 2.0
## Ticks waited after a release: past the fire buffer and several shot intervals.
const SETTLE_TICKS := 60
## Ticks the aim is held before a shot is counted, so the arm is up.
const AIM_TICKS := 40

var _arena: AiArena
var _player: Player
var _shots := 0


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(AiArena.new())
	add_child(_arena)
	var factions := AiFactions.new()
	factions.name = "AiFactions"
	factions.relations = load(RELATIONS) as AiRelations
	_arena.add_child(factions)
	_player = _arena.add_player(Vector3.ZERO)
	var camera := Camera3D.new()
	camera.position = Vector3(0.0, 1.3, 3.0)
	_arena.add_child(camera)
	camera.make_current()
	_player.weapon.fired.connect(func(_shot: Projectile) -> void: _shots += 1)
	await InputSim.ticks(get_tree(), 4)


func after_test() -> void:
	InputSim.release_all()
	AudioDrain.stop_all(_arena)


func test_the_pistol_is_hitscan_and_a_shot_makes_no_projectile() -> void:
	var pistol := load(PISTOL) as WeaponDef
	assert_int(pistol.kind).is_equal(WeaponDef.Kind.HITSCAN)
	assert_int(pistol.shot_kind()).is_equal(WeaponDef.Kind.HITSCAN)
	assert_bool(pistol.shoots_rays()).is_true()
	assert_object(pistol.projectile_scene).is_null()
	# Fired through the player's weapon: the hit is a record on the tick and no body flies.
	var wall := _arena.add_block(Vector2(0.0, -8.0), Vector3(6.0, 4.0, 0.4), 2.0)
	await InputSim.ticks(get_tree(), 2)
	var in_tree := _projectiles_in_tree()
	var hits: Array[Dictionary] = []
	_player.weapon.hit_scanned.connect(func(hit: Dictionary) -> void: hits.append(hit))
	_player.weapon.make_ready()
	assert_int(_player.weapon.pull(Vector3(0.0, 1.3, 0.0), Vector3.FORWARD)).is_equal(
		Weapon.Pull.FIRED
	)
	assert_int(hits.size()).override_failure_message("no hitscan hit").is_equal(1)
	if hits.is_empty():
		return
	assert_object(hits[0]["collider"]).is_same(wall)
	assert_array(_player.weapon.live_projectiles()).is_empty()
	# No node made for the shot: the tree holds the projectiles it held before.
	assert_int(_projectiles_in_tree()).is_equal(in_tree)


func test_holding_the_fire_button_fires_the_pistols_rate_and_nothing_after() -> void:
	_big_magazine()
	await _aim_up()
	var held := await _hold_fire(HOLD_SECONDS)
	var expected := HOLD_SECONDS * (load(PISTOL) as WeaponDef).fire_rate
	var span := "%d shots in %.1f s" % [held, HOLD_SECONDS]
	assert_float(float(held)).override_failure_message(span).is_between(
		expected - 1.0, expected + 1.0
	)
	assert_int(_shots).is_equal(held)


func test_holding_fire_from_the_hip_fires_the_rate_once_the_arm_is_up() -> void:
	_big_magazine()
	_shots = 0
	var held := await _hold_fire(HOLD_SECONDS)
	# The arm comes up over `aim_pose_time` before the first shot; the rest is the rate.
	assert_int(held).is_between(4, 9)


func test_aiming_on_a_zombie_auto_fires_it_at_its_rate() -> void:
	_big_magazine()
	_zombie()
	await InputSim.ticks(get_tree(), 2)
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, true)
	await InputSim.ticks(get_tree(), AIM_TICKS)
	_shots = 0
	# The aim held, the fire button never pressed: the shots are the trigger's.
	await InputSim.ticks(get_tree(), roundi(HOLD_SECONDS * Engine.physics_ticks_per_second))
	var climbed := _shots
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, false)
	await InputSim.ticks(get_tree(), SETTLE_TICKS)
	var expected := HOLD_SECONDS * (load(PISTOL) as WeaponDef).fire_rate
	var span := "%d shots in %.1f s" % [climbed, HOLD_SECONDS]
	assert_float(float(climbed)).override_failure_message(span).is_between(
		expected - 1.5, expected + 1.5
	)
	assert_int(_shots).is_equal(climbed)


func test_the_auto_fire_stops_when_the_aim_leaves_the_zombie() -> void:
	_big_magazine()
	var zombie := _zombie()
	await InputSim.ticks(get_tree(), 2)
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, true)
	await InputSim.ticks(get_tree(), AIM_TICKS)
	_shots = 0
	await InputSim.ticks(get_tree(), 30)
	assert_int(_shots).is_greater(0)
	# The aim leaves: the trigger is up and the shots stop where they are.
	zombie.teleport(Vector3(5.0, 0.0, -6.0), 0.0)
	await InputSim.ticks(get_tree(), SETTLE_TICKS)
	var left := _shots
	await InputSim.ticks(get_tree(), 30)
	assert_int(_shots).is_equal(left)
	# Back on the aim: the trigger pulls again.
	zombie.teleport(ZOMBIE_AT, 0.0)
	await InputSim.ticks(get_tree(), 30)
	assert_int(_shots).is_greater(left)
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, false)


func test_a_single_mode_weapon_holds_its_press_on_a_zombie() -> void:
	# A single-shot stub: the roster's guns are automatic now (Noah made the Ridgeway Carbine's
	# mode his decision, 2026-12-23), so the mode gate is pinned on a copy set to SINGLE: aiming
	# on a zombie fires nothing without a press, and one press fires one shot.
	var own := (load(CARBINE) as WeaponDef).duplicate() as WeaponDef
	own.fire_mode = WeaponDef.FireMode.SINGLE
	own.magazine_size = 200
	own.auto_reload = false
	_player.weapon.definition = own
	_player.weapon.make_ready()
	_zombie()
	await InputSim.ticks(get_tree(), 2)
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, true)
	await InputSim.ticks(get_tree(), AIM_TICKS)
	_shots = 0
	await InputSim.ticks(get_tree(), 90)
	assert_int(_shots).is_equal(0)
	InputSim.mouse_button(MOUSE_BUTTON_LEFT, true)
	await InputSim.ticks(get_tree(), 2)
	InputSim.mouse_button(MOUSE_BUTTON_LEFT, false)
	await InputSim.ticks(get_tree(), SETTLE_TICKS)
	assert_int(_shots).is_equal(1)
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, false)


func test_the_trigger_wants_a_hostile_and_not_a_wall_or_a_friendly() -> void:
	var wall := _arena.add_block(Vector2(0.0, -6.0), Vector3(4.0, 3.0, 0.4), 1.5)
	await InputSim.ticks(get_tree(), 2)
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, true)
	await InputSim.ticks(get_tree(), AIM_TICKS)
	_shots = 0
	# The aim held on a wall: no trigger, however long it is held.
	await InputSim.ticks(get_tree(), 60)
	assert_int(_shots).is_equal(0)
	# The wall out of the way and a friendly in its place on the aim: no trigger either.
	wall.queue_free()
	await InputSim.ticks(get_tree(), 2)
	_arena.add_character(Vector3(0.0, 0.0, -6.0), load(CIVILIAN) as AiProfile)
	await InputSim.ticks(get_tree(), 60)
	assert_int(_shots).is_equal(0)
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, false)


# A fighting AI's body (the lean tick, gdstudio #1059/#1104) pulls the same trigger: a grunt aims
# at a zombie without pressing the fire button and its shots are the trigger's.
func test_the_lean_tick_fires_the_trigger_too() -> void:
	var zombie := _zombie()
	var grunt := _arena.add_character(Vector3(0.0, 0.0, 2.0))
	var ai := grunt.ai_controller()
	assert_object(ai).is_not_null()
	var grunt_shots := [0]
	grunt.weapon.fired.connect(func(_shot: Projectile) -> void: grunt_shots[0] += 1)
	await InputSim.ticks(get_tree(), 4)
	# Level at the zombie: the ray leaves the eye point (1.55 m up) and meets the hull (to 2.05).
	var toward := zombie.global_position - grunt.global_position
	toward.y = 0.0
	ai.look_direction = toward.normalized()
	ai.aim = true
	await InputSim.ticks(get_tree(), roundi(HOLD_SECONDS * Engine.physics_ticks_per_second))
	ai.aim = false
	await InputSim.ticks(get_tree(), SETTLE_TICKS)
	# The fire button was never pressed: the shots are the lean tick's trigger, at the rate.
	assert_int(grunt_shots[0]).override_failure_message("%d shots" % grunt_shots[0]).is_between(
		3, 9
	)


# --- Helpers ---


# The player's weapon on a copy of the pistol with rounds enough for the hold (the shared file
# is never touched).
func _big_magazine() -> void:
	var own := (load(PISTOL) as WeaponDef).duplicate() as WeaponDef
	own.magazine_size = 200
	own.auto_reload = false
	_player.weapon.definition = own
	_player.weapon.make_ready()


func _zombie() -> AiCharacter:
	var zombie := _arena.add_character(ZOMBIE_AT, load(ZOMBIE) as AiProfile)
	var health := Health.of(zombie)
	health.max_value = 100000.0
	health.reset()
	return zombie


func _aim_up() -> void:
	InputSim.mouse_button(MOUSE_BUTTON_RIGHT, true)
	await InputSim.ticks(get_tree(), AIM_TICKS)
	_shots = 0


# Holds the fire button for `seconds` of the game's ticks, lets go and waits out anything buffered;
# answers the shots the hold fired.
func _hold_fire(seconds: float) -> int:
	InputSim.mouse_button(MOUSE_BUTTON_LEFT, true)
	await InputSim.ticks(get_tree(), roundi(seconds * Engine.physics_ticks_per_second))
	var held := _shots
	InputSim.mouse_button(MOUSE_BUTTON_LEFT, false)
	await InputSim.ticks(get_tree(), SETTLE_TICKS)
	return held


func _projectiles_in_tree() -> int:
	return get_tree().root.find_children("*", "Projectile", true, false).size()
