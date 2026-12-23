# Switching weapons while jogging or sprinting must neither pop the arms outward nor reset the
# locomotion stride (gdstudio #1607).
#
# Before the fix, two defects compounded on moving switches:
# 1. `WeaponLoadout.tick()` left a ~5e-17 float remainder on `pistol.holster_time = 0.2` at 60 Hz,
#    keeping `HoldArmSteady` active at sub-epsilon `influence` while downstream inactive finger
#    modifiers sat at `influence = 0.0`, triggering Godot 4.7.2's `Skeleton3D` stale pose-backup
#    restore (hand_l jumped 56-64 cm and upperarm_l 88.7 deg for one frame on Pistol -> Rifle).
# 2. `CharacterAnimation._on_definition_changed()` rebuilt the entire `AnimationTree` and restarted
#    `GROUND` at t=0 mid-stride, teleporting both feet 54-80 cm in one frame in both directions.
extends GdUnitTestSuite

const RIFLE := "res://gameplay/weapon/rifle.tres"

## Upper bounds per drawn update through a full moving weapon switch.
const MAX_HAND_L_STEP := 0.14
const MAX_HAND_R_STEP := 0.12
const MAX_UPPERARM_TURN := 25.0
const MAX_FOOT_STEP := 0.25

var _arena: PlayArena
var _player: Player
var _skeleton: Skeleton3D
var _animation: CharacterAnimation
var _recording := false
var _prev: Dictionary = {}
var _peaks: Dictionary = {}
var _bad_modifiers: PackedStringArray = []


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(PlayArena.new())
	add_child(_arena)
	_arena.add_block(Vector2.ZERO, Vector3(400.0, 1.0, 400.0), 0.0)
	_player = _arena.add_player(Vector3.ZERO)
	await InputSim.ticks(get_tree(), 10)
	_player.loadout.give(load(RIFLE) as WeaponDef, 60)
	await InputSim.ticks(get_tree(), 35)
	_skeleton = _player.model.skeleton()
	_animation = _player.get_node("Animation") as CharacterAnimation
	_skeleton.skeleton_updated.connect(_sample)


func after_test() -> void:
	_recording = false
	InputSim.release_all()
	if _arena != null:
		AudioDrain.stop_all(_arena)
	_arena = null


func test_moving_switches_keep_arms_and_stride_continuous_on_jog_and_sprint() -> void:
	var root_id := _animation.tree.tree_root.get_instance_id()
	var cases: Array = [
		["jog_rifle_to_pistol", false, KEY_1, "P-1 Sidearm"],
		["jog_pistol_to_rifle", false, KEY_2, "Rifle"],
		["sprint_rifle_to_pistol", true, KEY_1, "P-1 Sidearm"],
		["sprint_pistol_to_rifle", true, KEY_2, "Rifle"],
	]
	for item: Array in cases:
		var label: String = item[0]
		var sprinting: bool = item[1]
		var switch_key: Key = item[2]
		var expected: String = item[3]
		var result := await _run_switch(sprinting, switch_key)
		(
			assert_str(_player.loadout.held_definition().display_name)
			. override_failure_message("%s did not finish on %s" % [label, expected])
			. is_equal(expected)
		)
		(
			assert_int(_animation.tree.tree_root.get_instance_id())
			. override_failure_message("%s rebuilt the AnimationTree root on weapon swap" % label)
			. is_equal(root_id)
		)
		(
			assert_int((result.bad_modifiers as PackedStringArray).size())
			. override_failure_message(
				(
					"%s left active sub-epsilon modifier(s): %s"
					% [label, ", ".join(result.bad_modifiers as PackedStringArray)]
				)
			)
			. is_equal(0)
		)
		var summary := (
			"%s: dHL=%.3f m dHR=%.3f m dUL=%.1f deg dUR=%.1f deg dFL=%.3f m dFR=%.3f m"
			% [
				label,
				float(result.d_hl),
				float(result.d_hr),
				float(result.d_ul),
				float(result.d_ur),
				float(result.d_fl),
				float(result.d_fr),
			]
		)
		print("SWITCH_MOVING ", summary)
		assert_float(float(result.d_hl)).override_failure_message(summary).is_less_equal(
			MAX_HAND_L_STEP
		)
		assert_float(float(result.d_hr)).override_failure_message(summary).is_less_equal(
			MAX_HAND_R_STEP
		)
		assert_float(float(result.d_ul)).override_failure_message(summary).is_less_equal(
			MAX_UPPERARM_TURN
		)
		assert_float(float(result.d_ur)).override_failure_message(summary).is_less_equal(
			MAX_UPPERARM_TURN
		)
		assert_float(float(result.d_fl)).override_failure_message(summary).is_less_equal(
			MAX_FOOT_STEP
		)
		assert_float(float(result.d_fr)).override_failure_message(summary).is_less_equal(
			MAX_FOOT_STEP
		)


func test_switch_between_gun_and_unarmed_preserves_tree_and_stride() -> void:
	# Start on Pistol (additive shot recoil), switch to Fists (non-additive melee), and back.
	await _run_switch(false, KEY_1)
	var root_id := _animation.tree.tree_root.get_instance_id()
	var to_fists := await _run_switch(false, KEY_H)
	assert_str(_player.loadout.held_definition().display_name).is_equal("Fists")
	assert_int(_animation.tree.tree_root.get_instance_id()).is_equal(root_id)
	assert_float(float(to_fists.d_fl)).is_less_equal(MAX_FOOT_STEP)
	assert_float(float(to_fists.d_fr)).is_less_equal(MAX_FOOT_STEP)

	var back_to_pistol := await _run_switch(false, KEY_H)
	assert_str(_player.loadout.held_definition().display_name).is_equal("P-1 Sidearm")
	assert_int(_animation.tree.tree_root.get_instance_id()).is_equal(root_id)
	assert_float(float(back_to_pistol.d_fl)).is_less_equal(MAX_FOOT_STEP)
	assert_float(float(back_to_pistol.d_fr)).is_less_equal(MAX_FOOT_STEP)


func _run_switch(sprinting: bool, switch_key: Key) -> Dictionary:
	InputSim.release_all()
	_player.teleport(Vector3.ZERO, PI)
	await InputSim.ticks(get_tree(), 10)
	InputSim.key(KEY_W, true)
	if sprinting:
		InputSim.key(KEY_SHIFT, true)
	await InputSim.ticks(get_tree(), 45)
	_prev.clear()
	_peaks = {
		"d_hl": 0.0,
		"d_hr": 0.0,
		"d_ul": 0.0,
		"d_ur": 0.0,
		"d_fl": 0.0,
		"d_fr": 0.0,
	}
	_bad_modifiers.clear()
	_recording = true
	for tick in range(-3, 45):
		if tick == 0:
			InputSim.key(switch_key, true)
		elif tick == 2:
			InputSim.key(switch_key, false)
		await get_tree().physics_frame
		await get_tree().process_frame
	_recording = false
	InputSim.release_all()
	await InputSim.ticks(get_tree(), 8)
	var out := _peaks.duplicate()
	out["bad_modifiers"] = _bad_modifiers.duplicate()
	return out


func _sample() -> void:
	if not _recording:
		return
	var sk := _skeleton
	for child in sk.get_children():
		if child is SkeletonModifier3D:
			var modifier := child as SkeletonModifier3D
			if modifier.active and is_zero_approx(modifier.influence):
				var entry := "%s(%s)" % [modifier.name, str(modifier.influence)]
				if not _bad_modifiers.has(entry):
					_bad_modifiers.append(entry)
	var hl := sk.get_bone_global_pose(sk.find_bone(&"hand_l")).origin
	var hr := sk.get_bone_global_pose(sk.find_bone(&"hand_r")).origin
	var fl := sk.get_bone_global_pose(sk.find_bone(&"foot_l")).origin
	var fr := sk.get_bone_global_pose(sk.find_bone(&"foot_r")).origin
	var ul := (
		sk
		. get_bone_global_pose(sk.find_bone(&"upperarm_l"))
		. basis
		. orthonormalized()
		. get_rotation_quaternion()
	)
	var ur := (
		sk
		. get_bone_global_pose(sk.find_bone(&"upperarm_r"))
		. basis
		. orthonormalized()
		. get_rotation_quaternion()
	)
	if not _prev.is_empty():
		_peaks["d_hl"] = maxf(float(_peaks["d_hl"]), (_prev.hl as Vector3).distance_to(hl))
		_peaks["d_hr"] = maxf(float(_peaks["d_hr"]), (_prev.hr as Vector3).distance_to(hr))
		_peaks["d_fl"] = maxf(float(_peaks["d_fl"]), (_prev.fl as Vector3).distance_to(fl))
		_peaks["d_fr"] = maxf(float(_peaks["d_fr"]), (_prev.fr as Vector3).distance_to(fr))
		_peaks["d_ul"] = maxf(
			float(_peaks["d_ul"]), rad_to_deg((_prev.ul as Quaternion).angle_to(ul))
		)
		_peaks["d_ur"] = maxf(
			float(_peaks["d_ur"]), rad_to_deg((_prev.ur as Quaternion).angle_to(ur))
		)
	_prev = {"hl": hl, "hr": hr, "fl": fl, "fr": fr, "ul": ul, "ur": ur}
