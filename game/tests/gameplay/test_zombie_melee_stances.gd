# A zombie's melee against the player's stance: the horde's blow must land on a crouched or a
# prone player as it lands on a standing one — the attack has to consider the body that is
# actually there, not the air at a standing chest's height. The zombie is the shipped
# `zombie.tscn` (fists, the zombie behaviour set, the director's slots); the player is the real
# `player.tscn` in a real physics world, put in its stance with simulated input (crouch held,
# prone toggled). The claim is the player's health going down under the swings of an adjacent
# zombie; the standing case is the control (it landed before the stance fix and must keep
# landing). The reaction tests' melee case (`test_ai_reactions.gd`) proves the same blow on a
# standing target at 1.4 m.
extends GdUnitTestSuite

const ZOMBIE := "res://gameplay/ai/characters/zombie.tscn"
## Metres from the player's axis the zombie stands: within the swing's reach (the fists' 1.1 m
## plus the slack, held at the profile's 1.6 m), so it winds up and swings without walking in.
const ADJACENT := 1.2
## Ticks the fight is given; the melee reaction test allows the same 360 for its walk-in.
const LIMIT := 360

var _arena: BehaviourArena
var _player: Player


func before_test() -> void:
	InputSim.release_all()
	_arena = auto_free(BehaviourArena.new())
	add_child(_arena)
	_arena.add_director()
	# The arena's stand-in viewer steps aside: the real player is the only target.
	_arena.viewer.global_position = Vector3(0.0, 0.0, 40.0)
	_player = _arena.add_player(Vector3.ZERO)
	await InputSim.ticks(get_tree(), 6)


func after_test() -> void:
	InputSim.release_all()
	AudioDrain.stop_all(_arena)
	AiNoise._runs_here = -1


# Ticks until `done` returns true; the ticks it took, or -1 after `limit`.
func _until(done: Callable, limit: int) -> int:
	for tick in limit:
		if done.call():
			return tick
		await get_tree().physics_frame
	return -1 if not done.call() else limit


func _lie_down() -> void:
	InputSim.key(KEY_Z, true)
	await InputSim.ticks(get_tree(), 2)
	InputSim.key(KEY_Z, false)
	await InputSim.ticks(get_tree(), ceili(_player.prone_tuning.enter_time * 60.0) + 10)
	assert_bool(_player.prone).is_true()
	assert_float(_player.prone_amount).is_equal(1.0)


func _crouch_down() -> void:
	InputSim.key(KEY_C, true)
	await InputSim.ticks(get_tree(), ceili(_player.tuning.crouch_time * 60.0) + 10)
	assert_bool(_player.crouching).is_true()


func _adjacent_zombie() -> AiCharacter:
	return _arena.add_kind(ZOMBIE, Vector3(0.0, 0.0, -ADJACENT), 0.0)


func _health() -> float:
	return Health.of(_player).value


# Waits for the zombie's blow to take the player's health; the failure message says what the
# fight was doing instead (its task, its swings), so a miss is told apart from no attack.
func _the_blow_lands(zombie: AiCharacter) -> void:
	var full := _health()
	var hit := await _until(func() -> bool: return _health() < full, LIMIT)
	if hit < 0:
		var task := BehaviourArena.runner_of(zombie).active
		var swings := -1
		if task is AiAttack:
			swings = (task as AiAttack).swings
		var at := BehaviourArena.active_of(zombie)
		(
			assert_int(hit)
			. override_failure_message(
				(
					"no blow landed on the player: task %s, swings %d, health %.1f/%.1f"
					% [at, swings, _health(), full]
				)
			)
			. is_not_negative()
		)


func test_a_zombie_swing_lands_on_a_standing_player() -> void:
	var zombie := _adjacent_zombie()
	await _the_blow_lands(zombie)


func test_a_zombie_swing_lands_on_a_crouching_player() -> void:
	await _crouch_down()
	var zombie := _adjacent_zombie()
	await _the_blow_lands(zombie)


func test_a_zombie_swing_lands_on_a_prone_player() -> void:
	await _lie_down()
	var zombie := _adjacent_zombie()
	await _the_blow_lands(zombie)
