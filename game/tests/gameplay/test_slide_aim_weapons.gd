# Sliding and aiming off-forward works for every armed weapon (gdstudio #1610): one-handed
# weapons riding a `BoneAttachment3D` (`AimLayer`) and two-handed weapons placed by `TwoHandHold`
# (`HoldAim` + `TwoHandStance`). Discovers every armed `WeaponDef` in `gameplay/weapon/` so future
# weapons are checked too: muzzle tracking ahead/left/right/up/down, both hands kept on a two-hand
# weapon, actual shots landing on off-forward targets, hip-fire tracking, and `past_aim_limit`
# parity (`TURN_BODY` and `REFUSE_SHOT`).
extends GdUnitTestSuite

const WEAPON_DIR := "res://gameplay/weapon"
## How far the muzzle may point off the aim point, in degrees (matches `test_aim_layer.gd`).
const TOLERANCE := 3.0
## How far a two-hand hold's hands may drift from their markers on the weapon, in metres.
const HAND_REACH := 0.005
## The slide runs along -Z.
const ALONG := Vector3.FORWARD

var _arena: PlayArena
var _player: Player
var _layer: AimLayer
var _skeleton: Skeleton3D
var _board: StaticBody3D


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_player = _arena.add_player(Vector3(0.0, 0.0, 26.0))
	CommandDriver.take(_player)
	_player.slide_tuning = _player.slide_tuning.duplicate()
	_player.slide_tuning.aim_limits = _player.slide_tuning.aim_limits.duplicate()
	_player.slide_tuning.max_time = 4.0
	_player.slide_tuning.friction = 0.4
	_player.slide_tuning.drag = 0.0
	_layer = _player.get_node("AimLayer")
	_skeleton = _player.model.skeleton()
	_board = StaticBody3D.new()
	_board.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.4, 2.2, 0.3)
	shape.shape = box
	_board.add_child(shape)
	_board.position = Vector3(0.0, -50.0, 0.0)
	_arena.add_child(_board)
	await InputSim.ticks(get_tree(), 6)


func after_test() -> void:
	InputSim.release_all()
	if _arena != null:
		AudioDrain.stop_all(_arena)
	_arena = null


func test_every_armed_weapon_tracks_aim_while_sliding() -> void:
	var weapons := _armed_weapons()
	assert_int(weapons.size()).is_greater_equal(2)
	for base in weapons:
		await _equip(base)
		var label := base.display_name
		for aim: Vector2 in [
			Vector2(0, 0), Vector2(50, 0), Vector2(-50, 0), Vector2(0, 20), Vector2(0, -25)
		]:
			await _reset()
			await _slide_and_aim(aim.x, aim.y)
			var tag := "%s aim %s" % [label, aim]
			assert_bool(_player.sliding).override_failure_message(tag + ": not sliding").is_true()
			var miss := _muzzle_miss()
			(
				assert_float(miss)
				. override_failure_message("%s: muzzle is %.1f deg off" % [tag, miss])
				. is_less(TOLERANCE)
			)
			(
				assert_float(absf(_facing_off()))
				. override_failure_message(
					"%s: body faces %.1f deg off the slide" % [tag, _facing_off()]
				)
				. is_less(3.0)
			)
			await _assert_two_hand_reach(tag)


func test_every_armed_weapon_hits_off_forward_targets_while_sliding() -> void:
	for base in _armed_weapons():
		await _equip(base)
		var label := base.display_name
		for yaw: float in [50.0, -50.0]:
			await _reset()
			var aimed := await _slide_and_aim(yaw, 0.0, 24)
			var ray := _player.aim_ray()
			var origin := ray[0]
			var direction := ray[1].normalized()
			_place_board(origin + direction * 10.0, direction)
			var hit := [false]
			var shots := [0]
			var on_scan := func(info: Dictionary) -> void:
				if info.get("collider") == _board:
					hit[0] = true
			var on_fire := func(projectile: Projectile) -> void:
				shots[0] += 1
				if projectile != null:
					projectile.impacted.connect(
						func(collider: Node, _at: Vector3, _normal: Vector3) -> void:
							if collider == _board:
								hit[0] = true,
						CONNECT_ONE_SHOT
					)
			_player.weapon.hit_scanned.connect(on_scan)
			_player.weapon.fired.connect(on_fire)
			aimed.fire = true
			aimed.fire_pressed = true
			await CommandDriver.run(get_tree(), [_player], aimed, 2)
			aimed.fire = false
			aimed.fire_pressed = false
			await CommandDriver.run(get_tree(), [_player], aimed, 24)
			_player.weapon.hit_scanned.disconnect(on_scan)
			_player.weapon.fired.disconnect(on_fire)
			var tag := "%s yaw %.0f" % [label, yaw]
			assert_int(shots[0]).override_failure_message(tag + ": no shot fired").is_greater(0)
			var heading_off := rad_to_deg(_player.weapon.last_heading.angle_to(direction))
			(
				assert_float(heading_off)
				. override_failure_message("%s: shot heading %.1f deg off" % [tag, heading_off])
				. is_less(5.0)
			)
			assert_bool(hit[0]).override_failure_message(tag + ": shot missed board").is_true()
		_board.position = Vector3(0.0, -50.0, 0.0)


func test_hip_fire_while_sliding_aims_every_armed_weapon_off_forward() -> void:
	for base in _armed_weapons():
		await _equip(base)
		# Its own copy, single shot: the pistol is an automatic now (Noah's directive, 2026-12-23)
		# and a held automatic never lets the shot hold expire; this test reads the arm's pose
		# after it, and the fire mode is not what it pins.
		_player.weapon.definition = _player.weapon.definition.duplicate()
		_player.weapon.definition.fire_mode = WeaponDef.FireMode.SINGLE
		var label := base.display_name
		await _reset()
		await CommandDriver.run(get_tree(), [_player], _command(0.0, 0.0), 40)
		var slide := _command(0.0, 0.0)
		slide.crouch = true
		await CommandDriver.run(get_tree(), [_player], slide, 4)
		assert_bool(_player.sliding).is_true()
		var shots := [0]
		var on_fire := func(_projectile: Projectile) -> void: shots[0] += 1
		_player.weapon.fired.connect(on_fire)
		var hip := _command(50.0, 0.0)
		hip.crouch = true
		hip.fire = true
		hip.fire_pressed = true
		await CommandDriver.run(get_tree(), [_player], hip, 40)
		_player.weapon.fired.disconnect(on_fire)
		await _settle()
		(
			assert_int(shots[0])
			. override_failure_message(label + ": hip-fire did not shoot")
			. is_greater(0)
		)
		assert_float(absf(_facing_off())).is_less(3.0)
		var miss := _muzzle_miss()
		(
			assert_float(miss)
			. override_failure_message("%s hip-fire: muzzle is %.1f deg off" % [label, miss])
			. is_less(TOLERANCE)
		)


func test_past_slide_aim_limit_matches_across_all_armed_weapons() -> void:
	for base in _armed_weapons():
		var label := base.display_name
		await _equip(base)
		await _reset()
		var reach_left := _player.slide_tuning.aim_limits.yaw_left
		await _slide_and_aim(reach_left + 40.0, 0.0, 40)
		(
			assert_float(_facing_off())
			. override_failure_message("%s TURN_BODY: facing %.1f" % [label, _facing_off()])
			. is_equal_approx(40.0, 3.0)
		)
		(
			assert_float(_muzzle_miss())
			. override_failure_message("%s TURN_BODY: miss %.1f" % [label, _muzzle_miss()])
			. is_less(TOLERANCE)
		)
		# REFUSE_SHOT keeps the body along the slide and refuses shots past the limit.
		_player.weapon.definition.past_aim_limit = WeaponDef.PastAimLimit.REFUSE_SHOT
		await _reset()
		var reach_right := _player.slide_tuning.aim_limits.yaw_right
		var aimed := await _slide_and_aim(-(reach_right + 30.0), 0.0, 24)
		assert_float(absf(_facing_off())).is_less(3.0)
		var shots := [0]
		var on_fire := func(_projectile: Projectile) -> void: shots[0] += 1
		_player.weapon.fired.connect(on_fire)
		aimed.fire_pressed = true
		await CommandDriver.run(get_tree(), [_player], aimed, 6)
		assert_int(shots[0]).override_failure_message(label + ": fired past limit").is_equal(0)
		var within := _command(-(reach_right - 20.0), 0.0)
		within.crouch = true
		within.aim = true
		within.fire_pressed = true
		await CommandDriver.run(get_tree(), [_player], within, 6)
		_player.weapon.fired.disconnect(on_fire)
		assert_int(shots[0]).override_failure_message(label + ": did not fire in reach").is_equal(1)


# Discovers every ranged `WeaponDef` in `WEAPON_DIR` that can aim and has a muzzle.
func _armed_weapons() -> Array[WeaponDef]:
	var found: Array[WeaponDef] = []
	var dir := DirAccess.open(WEAPON_DIR)
	if dir == null:
		return found
	var names := Array(dir.get_files())
	names.sort()
	for file: String in names:
		if not file.ends_with(".tres"):
			continue
		var res := load(WEAPON_DIR.path_join(file))
		if res is WeaponDef:
			var def := res as WeaponDef
			if def.can_aim and not String(def.muzzle).is_empty():
				found.append(def)
	return found


func _equip(base: WeaponDef) -> void:
	var copy := base.duplicate() as WeaponDef
	var slot := -1
	for index in _player.loadout.slots.size():
		var existing := _player.loadout.slots[index]
		if existing != null and existing.display_name == copy.display_name:
			_player.loadout.slots[index] = copy
			slot = index
			break
	if slot < 0:
		_player.loadout.give(copy, copy.max_reserve)
		for index in _player.loadout.slots.size():
			if _player.loadout.slots[index] == copy:
				slot = index
				break
	_player.loadout.select(slot)
	# Switch runs on ticks; give enough ticks for holster + draw.
	await CommandDriver.run(get_tree(), [_player], PlayerCommand.new(), 60)
	_player.weapon.definition = copy
	_player.weapon.make_ready()
	assert_str(_player.weapon.definition.display_name).is_equal(copy.display_name)
	assert_object(_player.weapon.muzzle).is_not_null()


func _command(yaw: float, pitch: float) -> PlayerCommand:
	var look := CommandCodec.direction_from_angles(deg_to_rad(yaw), deg_to_rad(pitch))
	var command := CommandDriver.walking(ALONG, look)
	command.sprint = true
	return command


func _slide_and_aim(yaw: float, pitch: float, ticks: int = 24) -> PlayerCommand:
	await CommandDriver.run(get_tree(), [_player], _command(0.0, 0.0), 40)
	var slide := _command(0.0, 0.0)
	slide.crouch = true
	await CommandDriver.run(get_tree(), [_player], slide, 4)
	assert_bool(_player.sliding).is_true()
	var aimed := _command(yaw, pitch)
	aimed.crouch = true
	aimed.aim = true
	await CommandDriver.run(get_tree(), [_player], aimed, ticks)
	await _settle()
	return aimed


func _reset() -> void:
	var idle := PlayerCommand.new()
	idle.yaw = 0.0
	_player.teleport(Vector3(0.0, 0.0, 26.0), PI)
	await CommandDriver.run(get_tree(), [_player], idle, 30)


func _settle() -> void:
	for _frame in 2:
		await get_tree().process_frame


func _muzzle_miss() -> float:
	var muzzle := _player.weapon.muzzle
	var toward := _layer.aim_point(1.0) - muzzle.global_position
	return rad_to_deg((-muzzle.global_basis.z).angle_to(toward))


func _facing_off() -> float:
	return rad_to_deg(wrapf(_player.facing - PI, -PI, PI))


func _place_board(at: Vector3, direction: Vector3) -> void:
	_board.global_position = at
	_board.look_at(at - direction, Vector3.UP)


func _assert_two_hand_reach(tag: String) -> void:
	var view := _player.model.get_node_or_null(_player.weapon.definition.view)
	if not (view is TwoHandHold):
		return
	var right_target := view.find_child("RightHandTarget", true, false) as Node3D
	var left_target := view.find_child("LeftHandTarget", true, false) as Node3D
	var gaps: Array[float] = [-1.0, -1.0]
	var sample := func() -> void:
		if right_target != null:
			var right_hand := (
				_skeleton.global_transform
				* _skeleton.get_bone_global_pose(_skeleton.find_bone(&"hand_r"))
			)
			gaps[0] = right_hand.origin.distance_to(right_target.global_position)
		if left_target != null:
			var left_hand := (
				_skeleton.global_transform
				* _skeleton.get_bone_global_pose(_skeleton.find_bone(&"hand_l"))
			)
			gaps[1] = left_hand.origin.distance_to(left_target.global_position)
	_skeleton.skeleton_updated.connect(sample, CONNECT_ONE_SHOT)
	await _settle()
	if right_target != null:
		(
			assert_float(gaps[0])
			. override_failure_message(tag + ": skeleton did not update")
			. is_greater_equal(0.0)
		)
		(
			assert_float(gaps[0])
			. override_failure_message("%s: right hand %.1f mm off" % [tag, gaps[0] * 1e3])
			. is_less(HAND_REACH)
		)
	if left_target != null:
		(
			assert_float(gaps[1])
			. override_failure_message(tag + ": skeleton did not update")
			. is_greater_equal(0.0)
		)
		(
			assert_float(gaps[1])
			. override_failure_message("%s: left hand %.1f mm off" % [tag, gaps[1] * 1e3])
			. is_less(HAND_REACH)
		)
