# Track A sprint feel (gdstudio #1606): steady sprinting leans clearly farther forward than jogging
# across unarmed, pistol and rifle on both bodies; standing starts (`Idle -> Sprint`) avoid both
# the acceleration-lean double-count lurch and the rifle's post-start upright overshoot; sprinting
# footsteps punch louder and weightier; and `sprint_acceleration` governs the jog-to-sprint ramp.
extends GdUnitTestSuite

const RIFLE := "res://gameplay/weapon/rifle.tres"
const TUNING := "res://gameplay/player/player_tuning.tres"
const GAIT := "res://gameplay/character/gait_settings.tres"

var _arena: PlayArena
var _player: Player
var _animation: CharacterAnimation
var _skeleton: Skeleton3D
var _samples: Array[float] = []
var _recording := false


func before_test() -> void:
	InputSim.release_all()
	_samples.clear()
	_recording = false


func after_test() -> void:
	InputSim.release_all()
	if _arena != null:
		AudioDrain.stop_all(_arena)
	_arena = null


func _setup_player(body: String) -> void:
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_arena.add_block(Vector2.ZERO, Vector3(400.0, 1.0, 400.0), 0.0)
	_player = _arena.add_player(Vector3.ZERO)
	_player.tuning = (load(TUNING) as CharacterTuning).duplicate()
	if body == "male":
		var slot := _player.model
		var old := slot.rig()
		slot.remove_child(old)
		old.free()
		slot.add_child((load(CharacterBodies.MALE) as PackedScene).instantiate())
	var view := Camera3D.new()
	view.position = Vector3(0.0, 1.3, 3.0)
	_arena.add_child(view)
	view.make_current()
	await InputSim.ticks(get_tree(), 10)
	_animation = _player.find_children("*", "CharacterAnimation", true, false)[0]
	_animation.gait_settings = (load(GAIT) as GaitSettings).duplicate(true)
	_skeleton = _player.model.skeleton()
	_skeleton.skeleton_updated.connect(_on_skeleton_updated)


func _on_skeleton_updated() -> void:
	if not _recording:
		return
	var pelvis := _skeleton.get_bone_global_pose(_skeleton.find_bone(&"pelvis")).origin
	var neck := _skeleton.get_bone_global_pose(_skeleton.find_bone(&"neck_01")).origin
	var trunk := (neck - pelvis).normalized()
	_samples.append(rad_to_deg(atan2(trunk.z, trunk.y)))


func _mean_trunk(sprint: bool) -> float:
	_player.position.x = 0.0
	_player.position.z = 0.0
	InputSim.key(KEY_W, true)
	InputSim.key(KEY_SHIFT, sprint)
	await InputSim.ticks(get_tree(), 90)
	for _tick in 120:
		if _animation.body_state() == CharacterAnimation.GROUND:
			break
		await InputSim.ticks(get_tree(), 1)
	_samples.clear()
	_recording = true
	await InputSim.ticks(get_tree(), 45)
	_recording = false
	assert_int(_samples.size()).is_greater(10)
	var total := 0.0
	for angle in _samples:
		total += angle
	return total / _samples.size()


func _select_weapon(weapon_name: String) -> void:
	if weapon_name == "Unarmed":
		if _player.weapon != null and _player.weapon.definition != null:
			if _player.weapon.definition.display_name != "Fists":
				_player.loadout.toggle_unarmed()
				await InputSim.ticks(get_tree(), 60)
		return
	for slot in _player.loadout.slots.size():
		var def := _player.loadout.slots[slot]
		if def != null and def.display_name == weapon_name:
			_player.loadout.select(slot)
			await InputSim.ticks(get_tree(), 60)
			return


func test_sprint_leans_more_forward_than_jog_across_all_weapons_and_bodies(
	body: String, _test_parameters := [["female"], ["male"]]
) -> void:
	await _setup_player(body)
	_player.loadout.give(load(RIFLE) as WeaponDef, 60)
	await InputSim.ticks(get_tree(), 40)
	for weapon: String in ["Unarmed", "P-1 Sidearm", "Rifle"]:
		await _select_weapon(weapon)
		var jog := await _mean_trunk(false)
		var sprint := await _mean_trunk(true)
		var label := "%s %s: jog %.1f deg -> sprint %.1f deg" % [body, weapon, jog, sprint]
		print("SPRINT FEEL ", label)
		assert_float(sprint).override_failure_message(label).is_greater(jog + 5.0)
		assert_float(sprint).override_failure_message(label).is_greater(15.0)
	# Live tuning: zeroing `sprint_lean` drops unarmed sprint back near the clip's own lean.
	await _select_weapon("Unarmed")
	var with_lean := await _mean_trunk(true)
	_animation.gait_settings.sprint_lean = 0.0
	var without_lean := await _mean_trunk(true)
	assert_float(with_lean - without_lean).is_greater(4.0)


func test_idle_to_sprint_avoids_double_count_lurch_and_rifle_upright_overshoot() -> void:
	await _setup_player("female")
	_player.loadout.give(load(RIFLE) as WeaponDef, 60)
	await InputSim.ticks(get_tree(), 40)
	# Unarmed standing start: damped acceleration lean keeps peak below 30 deg (was 36.4 deg).
	await _select_weapon("Unarmed")
	InputSim.release_all()
	await InputSim.ticks(get_tree(), 40)
	_samples.clear()
	_recording = true
	InputSim.key(KEY_W, true)
	InputSim.key(KEY_SHIFT, true)
	await InputSim.ticks(get_tree(), 90)
	_recording = false
	var unarmed_peak: float = _samples.max()
	print("SPRINT FEEL idle->sprint unarmed peak: %.1f deg" % unarmed_peak)
	assert_float(unarmed_peak).is_less(30.0)
	# Rifle standing start: faster downward release prevents post-start dip to 4.9 deg.
	InputSim.release_all()
	await InputSim.ticks(get_tree(), 60)
	await _select_weapon("Rifle")
	await InputSim.ticks(get_tree(), 40)
	_samples.clear()
	_recording = true
	InputSim.key(KEY_W, true)
	InputSim.key(KEY_SHIFT, true)
	await InputSim.ticks(get_tree(), 90)
	_recording = false
	var settled := _samples.slice(20)
	var rifle_min: float = settled.min()
	var rifle_peak: float = _samples.max()
	print("SPRINT FEEL idle->sprint rifle min/peak: %.1f / %.1f deg" % [rifle_min, rifle_peak])
	assert_float(rifle_min).is_greater(10.0)
	assert_float(rifle_peak).is_less(30.0)


func test_footsteps_boost_volume_and_weight_while_sprinting() -> void:
	await _setup_player("female")
	var steps := _player.get_node("Footsteps") as Footsteps
	var sound := steps.get_node("%Step") as AudioStreamPlayer3D
	steps.pitch_variation = 0.0
	InputSim.key(KEY_W, true)
	await InputSim.ticks(get_tree(), 45)
	assert_bool(_player.is_sprinting()).is_false()
	steps.play_step(&"foot_l")
	var jog_db := sound.volume_db
	var jog_pitch := sound.pitch_scale
	InputSim.key(KEY_SHIFT, true)
	await InputSim.ticks(get_tree(), 45)
	assert_bool(_player.is_sprinting()).is_true()
	steps.play_step(&"foot_r")
	var sprint_db := sound.volume_db
	var sprint_pitch := sound.pitch_scale
	assert_float(sprint_db).is_equal_approx(jog_db + steps.sprint_volume_db, 0.01)
	assert_float(sprint_pitch).is_equal_approx(steps.sprint_pitch_scale, 0.001)
	assert_float(jog_pitch).is_equal_approx(1.0, 0.001)
	# Dropping back to jog restores base step volume and pitch.
	InputSim.key(KEY_SHIFT, false)
	await InputSim.ticks(get_tree(), 45)
	steps.play_step(&"foot_l")
	assert_float(sound.volume_db).is_equal_approx(jog_db, 0.01)
	assert_float(sound.pitch_scale).is_equal_approx(1.0, 0.001)


func test_sprint_acceleration_controls_the_jog_to_sprint_ramp() -> void:
	await _setup_player("female")
	var tuning := _player.tuning
	# Reach steady jog, then measure 6 ticks (0.10 s) of sprint acceleration at 5.0 vs 28.0 m/s².
	InputSim.key(KEY_W, true)
	await InputSim.ticks(get_tree(), 40)
	assert_float(_player.ground_speed()).is_equal_approx(tuning.run_speed, 0.05)
	tuning.sprint_acceleration = 5.0
	InputSim.key(KEY_SHIFT, true)
	await InputSim.ticks(get_tree(), 6)
	var slow := _player.ground_speed()
	InputSim.key(KEY_SHIFT, false)
	await InputSim.ticks(get_tree(), 40)
	tuning.sprint_acceleration = 0.0  # falls back to `acceleration` (28.0 m/s²)
	InputSim.key(KEY_SHIFT, true)
	await InputSim.ticks(get_tree(), 6)
	var fast := _player.ground_speed()
	assert_float(slow).is_equal_approx(tuning.run_speed + 0.5, 0.15)
	assert_float(fast).is_equal_approx(tuning.sprint_speed, 0.15)


func test_rifle_sprint_bob_is_active_and_live() -> void:
	var carry := HoldCarry.new()
	carry.sprint = 1.0
	carry.phase = 0.125  # sin(TAU/8) and sin(TAU/4) are both non-zero
	assert_float(carry.bob_offset(0.006, 1.0).length()).is_greater(0.001)
	assert_float(carry.bob_turn(1.5, 1.0).get_angle()).is_greater(0.005)
	assert_vector(carry.bob_offset(0.0, 1.0)).is_equal(Vector3.ZERO)
	assert_float(carry.bob_turn(0.0, 1.0).get_angle()).is_equal_approx(0.0, 1e-6)
