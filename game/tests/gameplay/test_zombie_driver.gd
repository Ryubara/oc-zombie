# The zombie driver between the round manager and the horde spawner: it is a no-op without a
# manager in the `rounds` group, kicks off the run's first round itself when it adopts a manager
# sitting at round 0 (one already running keeps its round), turns the disabled spawner on when a
# round runs (the enable dance — no flood, the count kept, the pool's first body made), spawns
# one zombie per due the manager says while fewer than the alive cap are alive (a due at the cap
# is spent, not burst), scales each zombie to the round's health and speed (the speed on the
# body's own copies — the shared profile never mutates, a reused body rescales from its base),
# reports the quota back, and wires the deaths and the hits to the manager's reports: a hit pays
# only if the zombie lived through it (a lethal blow's death erases its pending mark before the
# deferred flush pays), so a killing blow pays the kill alone and a reused body pays in both of
# its lives. The kill pays where its lethal hit landed — the headshot, limb and melee values of
# the economy's table, never the torso by default (the kind cases below pin the mapping through
# the manager's own constants). The stand-in plays the manager's surface with a scripted
# `advance`.
extends GdUnitTestSuite

const ZOMBIE := "res://gameplay/ai/characters/zombie.tscn"
const TICKS := 60

var _arena: BehaviourArena
var _director: AiDirector
var _spawner: AiSpawner
var _driver: ZombieDriver
var _previous_scene: Node


## A RoundManager with the schedule scripted: `advance` says a zombie is due at once after each
## `start_round`, then every `gap_seconds`; the rest of the surface (the quota, the points, the
## reports, the signals) is the real manager's.
class StandInManager:
	extends RoundManager
	var gap_seconds := 0.5
	var spawned_reports := 0
	var hit_reports := 0
	var killed_reports := 0
	## Every `report_zombie_killed` call's kind, in order: the tests read it to see the kind the
	## driver reported for each kill.
	var killed_kinds: Array[int] = []
	## Every `start_round` call, whoever made it: the tests read it to see the driver's kickoff.
	var started_rounds := 0
	var _due_first := true
	var _clock := 0.0

	func start_round(n: int) -> void:
		started_rounds += 1
		super(n)
		_due_first = true
		_clock = 0.0

	func advance(delta: float) -> bool:
		if round == 0:
			return false
		if zombies_to_spawn <= 0:
			return false
		if _due_first:
			_due_first = false
			return true
		_clock += delta
		if _clock < gap_seconds:
			return false
		_clock = 0.0
		return true

	func report_zombie_spawned() -> void:
		spawned_reports += 1
		super()

	func report_zombie_hit() -> void:
		hit_reports += 1
		super()

	func report_zombie_killed(kind: KillKind = KillKind.TORSO) -> bool:
		killed_reports += 1
		killed_kinds.append(kind)
		return super(kind)


func before_test() -> void:
	_arena = auto_free(BehaviourArena.new())
	add_child(_arena)
	_arena.build()
	await _arena.settle()
	_director = _arena.add_director()
	_spawner = ZombieSpawner.new()
	_spawner.scene = load(ZOMBIE)
	_spawner.count = 2
	_spawner.markers = [_marker(Vector3(-4, 0, 0)), _marker(Vector3(4, 0, 0))]
	_spawner.respawn_delay = -1.0
	_spawner.wake_range = 0.0
	_spawner.enabled = false
	_arena.add_child(_spawner)
	_driver = ZombieDriver.new()
	_arena.add_child(_driver)
	# The driver acts only in the tree's current scene (the game's change_scene puts the run
	# there); this suite stands its own copy of the world up as the run, and gives it back after.
	_previous_scene = get_tree().current_scene
	get_tree().current_scene = self  # the driver's top of the tree: the arena hangs off the suite


func after_test() -> void:
	get_tree().current_scene = _previous_scene
	AudioDrain.stop_all(_arena)
	for spawner: AiSpawner in _arena.find_children("*", "AiSpawner", false, false):
		spawner.pool().clear()


func _ticks(count: int) -> void:
	for _i in count:
		await get_tree().physics_frame


func _marker(spot: Vector3) -> Marker3D:
	var marker := Marker3D.new()
	marker.position = spot
	_arena.add_child(marker)
	return marker


func _add_manager() -> StandInManager:
	var manager := StandInManager.new()
	_arena.add_child(manager)
	return manager


func test_it_is_a_no_op_without_a_manager() -> void:
	await _ticks(TICKS)
	assert_bool(_spawner.enabled).is_false()
	assert_int(_spawner.alive.size()).is_equal(0)
	# The level load makes no body at all (the spawner holds its prewarm): nothing waits, and
	# the driver never touched the spawner.
	assert_int(_spawner.pool().parked()).is_equal(0)


func test_it_enables_the_spawner_when_the_first_round_starts() -> void:
	var manager := _add_manager()
	await _ticks(3)
	# The driver kicked off round 1 when it adopted (the stand-in sat at round 0) and the dance
	# followed on the next tick: on, the count kept, the round's first due at once.
	assert_bool(_spawner.enabled).is_true()
	assert_int(manager.round).is_equal(1)
	assert_int(_spawner.count).is_equal(2)  # The dance kept the count.
	assert_int(_spawner.alive.size()).is_equal(1)  # The round's first is due at once.


func test_it_kicks_off_the_first_round_when_it_adopts() -> void:
	var manager := _add_manager()
	assert_int(manager.round).is_equal(0)
	assert_int(manager.started_rounds).is_equal(0)
	await _ticks(3)
	assert_int(manager.round).is_equal(1)
	assert_int(manager.started_rounds).is_equal(1)  # One start_round, the driver's kickoff.


func test_it_does_not_kick_off_a_manager_past_the_first_round() -> void:
	var manager := _add_manager()
	manager.round = 4  # A mid-run adoption: the manager keeps its own round.
	await _ticks(3)
	assert_int(manager.round).is_equal(4)
	assert_int(manager.started_rounds).is_equal(0)


func test_it_spawns_and_reports_the_rounds_first_zombie() -> void:
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	assert_int(_spawner.alive.size()).is_equal(1)
	assert_int(manager.spawned_reports).is_equal(1)
	assert_int(manager.zombies_to_spawn).is_equal(5)  # Round 1 holds six.
	var zombie := _spawner.alive[0]
	assert_float(zombie.max_health).is_equal(150.0)
	assert_float(zombie.health).is_equal(150.0)
	assert_str(String(zombie.profile.faction)).is_equal("zombie")
	# The round-1 speed on the body's own copies (the driver's scale: the share of the scene's
	# base the curve asks for — the profile's run 3.6 and walk 1.4, the body's tuning run 4.0).
	var share := RoundManager.zombie_speed(1) / 3.6
	assert_float(zombie.profile.run_speed).is_equal_approx(RoundManager.zombie_speed(1), 0.000001)
	assert_float(zombie.profile.walk_speed).is_equal_approx(1.4 * share, 0.000001)
	assert_float(zombie.tuning.run_speed).is_equal_approx(4.0 * share, 0.000001)
	# The scene's shared profile untouched by the scale: a stale-round zombie never accelerates.
	var shared := load("res://gameplay/ai/profiles/zombie.tres") as AiProfile
	assert_float(shared.walk_speed).is_equal(1.4)
	assert_float(shared.run_speed).is_equal(3.6)


func test_it_scales_the_health_to_a_later_round() -> void:
	var manager := _add_manager()
	manager.start_round(3)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	assert_float(zombie.max_health).is_equal(350.0)  # 150 + 100 a round to round 9.
	assert_float(zombie.health).is_equal(350.0)


func test_it_scales_the_speed_to_a_later_round() -> void:
	var manager := _add_manager()
	manager.start_round(3)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	# Round 3 walks at 0.85 + 0.22 × 2 = 1.29: the profile's run at it, the walk and the
	# tuning's run at their shares of the base.
	var share := RoundManager.zombie_speed(3) / 3.6
	assert_float(zombie.profile.run_speed).is_equal_approx(1.29, 0.000001)
	assert_float(zombie.profile.walk_speed).is_equal_approx(1.4 * share, 0.000001)
	assert_float(zombie.tuning.run_speed).is_equal_approx(4.0 * share, 0.000001)


func test_a_due_at_the_alive_cap_is_spent_not_burst() -> void:
	var manager := _add_manager()
	manager.alive_cap = 1
	manager.gap_seconds = 0.2
	manager.start_round(1)
	await _ticks(6)
	assert_int(_spawner.alive.size()).is_equal(1)
	assert_int(manager.spawned_reports).is_equal(1)
	# Two seconds of dues at the cap: each is spent with its tick, none bursts.
	await _ticks(TICKS * 2)
	assert_int(_spawner.alive.size()).is_equal(1)
	assert_int(manager.spawned_reports).is_equal(1)
	# The one alive dies: the next due spawns again.
	_spawner.alive[0].die()
	await _ticks(TICKS * 2)
	assert_int(_spawner.alive.size()).is_equal(1)
	assert_int(manager.spawned_reports).is_equal(2)


func test_it_reports_hits_and_kills() -> void:
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	zombie.hit(10.0)
	await _ticks(2)
	assert_int(manager.hit_reports).is_equal(1)
	assert_int(manager.points).is_equal(10)
	assert_float(zombie.health).is_equal(140.0)
	zombie.die()
	await _ticks(2)
	assert_int(manager.killed_reports).is_equal(1)
	assert_int(manager.points).is_equal(70)  # The flush paid the hit 10, the kill 60.
	assert_int(manager.zombies_remaining).is_equal(5)


func test_a_killing_blow_pays_the_kill_only() -> void:
	# `took_hit` is said before the `Health` applies: the blow's death (synchronous within the
	# same `take_hit`) erases the pending hit before the deferred flush runs — the economy's rule
	# for a blow on a dying zombie: the kill pays, the hit does not.
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	zombie.hit(500.0)
	await _ticks(2)
	assert_int(manager.hit_reports).is_equal(0)  # The pending hit never paid.
	assert_int(manager.killed_reports).is_equal(1)
	# The kill pays its kind: a blow with no zone is the game's melee shape, so the melee value.
	assert_int(manager.points).is_equal(RoundManager.MELEE_REWARD)
	assert_bool(zombie.is_dead()).is_true()


func test_a_headshot_kill_pays_the_headshot_value() -> void:
	# The kill pays where its lethal hit landed: a shot on the head zone reports HEAD, and the
	# economy's own head value pays (never the torso by default).
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	var spot := zombie.global_position + Vector3.UP * 1.4
	zombie.take_hit(HitRecord.shot(500.0, &"head", &"Head", spot, Vector3.FORWARD, 0.0))
	await _ticks(2)
	assert_int(manager.hit_reports).is_equal(0)  # The killing blow pays the kill alone.
	assert_array(manager.killed_kinds).is_equal([RoundManager.KillKind.HEAD])
	assert_int(manager.points).is_equal(RoundManager.HEAD_REWARD)


func test_a_limb_kill_pays_the_limb_value() -> void:
	# A shot on an arm or a leg zone reports LIMB, and the economy's limb value pays.
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	var spot := zombie.global_position + Vector3.UP * 0.9
	zombie.take_hit(HitRecord.shot(500.0, &"arm_l", &"upperarm_l", spot, Vector3.FORWARD, 0.0))
	await _ticks(2)
	assert_array(manager.killed_kinds).is_equal([RoundManager.KillKind.LIMB])
	assert_int(manager.points).is_equal(RoundManager.LIMB_REWARD)


func test_a_melee_kill_pays_the_melee_value() -> void:
	# A blow with no zone is the game's melee shape (`Character.hit()` — it stops and throws):
	# the kill reports MELEE, and the economy's melee value pays.
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	zombie.hit(500.0)
	await _ticks(2)
	assert_array(manager.killed_kinds).is_equal([RoundManager.KillKind.MELEE])
	assert_int(manager.points).is_equal(RoundManager.MELEE_REWARD)


func test_a_torso_kill_pays_the_torso_value() -> void:
	# A shot on the body (the chest zone, or any zone the mapping does not name) reports TORSO,
	# and the economy's torso value pays.
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	var spot := zombie.global_position + Vector3.UP * 1.2
	zombie.take_hit(HitRecord.shot(500.0, &"chest", &"spine_03", spot, Vector3.FORWARD, 0.0))
	await _ticks(2)
	assert_array(manager.killed_kinds).is_equal([RoundManager.KillKind.TORSO])
	assert_int(manager.points).is_equal(RoundManager.TORSO_REWARD)


func test_a_death_without_a_lethal_hit_pays_the_torso() -> void:
	# The remembered hit was not the killer (its `killed` flag says so): a death with no lethal
	# recorded hit pays the manager's default, not the remembered hit's zone — a stale mark never
	# pays a kind it did not land.
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	var spot := zombie.global_position + Vector3.UP * 1.4
	zombie.take_hit(HitRecord.shot(10.0, &"head", &"Head", spot, Vector3.FORWARD, 0.0))
	await _ticks(2)  # The zombie lives: the flush pays the hit.
	assert_int(manager.points).is_equal(RoundManager.HIT_REWARD)
	zombie.die()  # A death with no lethal recorded hit behind it.
	await _ticks(2)
	assert_array(manager.killed_kinds).is_equal([RoundManager.KillKind.TORSO])
	assert_int(manager.points).is_equal(RoundManager.HIT_REWARD + RoundManager.TORSO_REWARD)


func test_a_non_lethal_hit_pays_after_the_flush() -> void:
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var zombie := _spawner.alive[0]
	zombie.hit(10.0)
	assert_int(manager.hit_reports).is_equal(0)  # Pending: the flush has not run yet.
	zombie.hit(10.0)
	await _ticks(3)
	assert_int(manager.hit_reports).is_equal(2)  # The one flush paid both hits.
	assert_int(manager.points).is_equal(20)
	assert_bool(zombie.is_dead()).is_false()


func test_a_reused_character_pays_in_its_second_life() -> void:
	# The pool gives the body back (max_corpses 0: the corpse releases at once, parked last —
	# the pool takes LIFO): the driver wires the body again without wiring it twice, scales it to
	# the round again, and both lives pay their own hit and kill — no stale mark pays twice.
	_spawner.max_corpses = 0
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var first := _spawner.alive[0]
	first.hit(10.0)
	await _ticks(3)
	assert_int(manager.points).is_equal(10)  # The first life's hit paid.
	first.die()
	await _ticks(2)
	assert_int(manager.points).is_equal(70)  # ... and its kill.
	# The next due brings the body back (the pool holds two — count 2 — and takes the last
	# parked, the body just released; the one after would take an older body).
	await _ticks(40)
	var second := _spawner.alive[0]
	assert_int(second.get_instance_id()).is_equal(first.get_instance_id())
	assert_float(second.max_health).is_equal(150.0)  # Scaled to the round again.
	second.hit(10.0)
	await _ticks(3)
	assert_int(manager.hit_reports).is_equal(2)  # The second life's hit pays once: no stale
	# mark from the first life, no double wiring.
	assert_int(manager.points).is_equal(80)
	second.die()
	await _ticks(2)
	assert_int(manager.killed_reports).is_equal(2)
	assert_int(manager.points).is_equal(140)
	assert_int(manager.zombies_remaining).is_equal(4)


func test_a_reused_body_rescales_from_its_base_not_the_round_before() -> void:
	# The pool gives the body back in a later round: its speed scales from the scene's base
	# again — the round-1 share never compounds on the round-5 share.
	_spawner.max_corpses = 0
	var manager := _add_manager()
	manager.start_round(1)
	await _ticks(3)
	var first := _spawner.alive[0]
	assert_float(first.profile.run_speed).is_equal_approx(0.85, 0.000001)
	first.die()
	await _ticks(2)
	# A later round starts: the body comes back at the next due, scaled from the base again.
	manager.start_round(5)
	await _ticks(40)
	var second := _spawner.alive[0]
	assert_int(second.get_instance_id()).is_equal(first.get_instance_id())
	# Round 5 walks at 0.85 + 0.22 × 4 = 1.73 — the base share again, not 0.85 compounded.
	var share := RoundManager.zombie_speed(5) / 3.6
	assert_float(second.profile.run_speed).is_equal_approx(1.73, 0.000001)
	assert_float(second.profile.walk_speed).is_equal_approx(1.4 * share, 0.000001)
	assert_float(second.tuning.run_speed).is_equal_approx(4.0 * share, 0.000001)
