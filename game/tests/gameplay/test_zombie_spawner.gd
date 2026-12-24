# The arena's horde spawner: the zombie scene spawns at the wave markers with the zombie profile
# (relentless, fists for a weapon), the spawner as `world.tscn` leaves it (disabled, no waking,
# no respawn timer) fills nothing at the level load, and the driver's enable dance turns it on
# without a flood. The world's own node is checked where the rounds find it: the group
# `zombie_spawner`, Cinderfield's four wave markers, the count and the network flag.
extends GdUnitTestSuite

const ZOMBIE := "res://gameplay/ai/characters/zombie.tscn"
const WORLD := "res://world/world.tscn"
const TICKS := 60

var _arena: BehaviourArena
var _director: AiDirector
var _world: Node


func before_test() -> void:
	_arena = auto_free(BehaviourArena.new())
	add_child(_arena)
	_arena.build()
	await _arena.settle()
	_director = _arena.add_director()


func after_test() -> void:
	AudioDrain.stop_all(_arena)
	# The parked characters are out of the tree: freed here, before the orphan count, with the
	# world's spawner (the world goes with them).
	for spawner: AiSpawner in _arena.find_children("*", "AiSpawner", false, false):
		spawner.pool().clear()
	if _world != null:
		var world_spawner := _world.get_node_or_null("ZombieSpawner") as AiSpawner
		if world_spawner != null:
			world_spawner.pool().clear()
		_world.free()
		_world = null


func _ticks(count: int) -> void:
	for _i in count:
		await get_tree().physics_frame


func _marker(spot: Vector3) -> Marker3D:
	var marker := Marker3D.new()
	marker.position = spot
	_arena.add_child(marker)
	return marker


# A spawner of the zombie scene set up the way `world.tscn` sets it (the small count keeps the
# test cheap), disabled as the scene leaves it.
func _zombie_spawner(count := 2) -> AiSpawner:
	var spawner := ZombieSpawner.new()
	spawner.scene = load(ZOMBIE)
	spawner.count = count
	spawner.markers = [_marker(Vector3(-4, 0, 0)), _marker(Vector3(4, 0, 0))]
	spawner.respawn_delay = -1.0
	spawner.wake_range = 0.0
	spawner.enabled = false
	_arena.add_child(spawner)
	return spawner


func test_the_disabled_spawner_fills_nothing_at_the_level_load() -> void:
	var spawner := _zombie_spawner()
	await _ticks(2)
	assert_int(spawner.alive.size()).is_equal(0)
	# The level load makes no body at all: the spawner holds its pool's prewarm there (a parked
	# body would be an orphan node to every suite that watches the tree while the level stands).
	assert_int(spawner.pool().parked()).is_equal(0)


func test_the_enable_dance_turns_it_on_without_a_flood() -> void:
	var spawner := _zombie_spawner()
	await _ticks(2)
	# The dance the driver performs: `count` to 0, `enabled` on (the setter's fill finds
	# nothing to do at 0), `count` back — no zombie walks in on its own.
	var held := spawner.count
	spawner.count = 0
	spawner.enabled = true
	spawner.count = held
	await _ticks(2)
	assert_bool(spawner.enabled).is_true()
	assert_int(spawner.alive.size()).is_equal(0)
	assert_object(spawner.spawn_one()).is_not_null()
	await _ticks(2)
	assert_int(spawner.alive.size()).is_equal(1)


func test_it_spawns_zombies_at_the_markers_with_the_zombie_profile() -> void:
	var spawner := _zombie_spawner()
	spawner.enabled = true
	await _ticks(2)
	# Enabling fills to the count (the kit's path, awake from the load): two zombies, one per
	# marker. The rounds themselves drive `spawn_one()` one per due — the dance's fill finds
	# nothing to do at 0 — but the scene, the markers and the profile are what this pins.
	await _ticks(2)
	assert_int(spawner.alive.size()).is_equal(2)
	var at := [spawner.alive[0].global_position, spawner.alive[1].global_position]
	assert_vector(at[0]).is_equal_approx(Vector3(-4, 0, 0), Vector3.ONE * 0.05)
	assert_vector(at[1]).is_equal_approx(Vector3(4, 0, 0), Vector3.ONE * 0.05)
	for zombie: AiCharacter in spawner.alive:
		assert_str(String(zombie.profile.faction)).is_equal("zombie")
		assert_float(zombie.profile.courage).is_equal(1.0)
		assert_float(zombie.profile.flee_below_health).is_equal(0.0)
		assert_object(zombie.brain.behaviour).is_not_null()


func test_the_zombie_fights_with_its_fists() -> void:
	var spawner := _zombie_spawner(1)
	spawner.enabled = true
	await _ticks(2)
	var zombie := spawner.alive[0]
	assert_object(zombie.weapon).is_not_null()
	assert_int(int(zombie.weapon.definition.kind)).is_equal(int(WeaponDef.Kind.MELEE))


func test_the_world_spawner_is_placed_for_the_rounds() -> void:
	_world = (load(WORLD) as PackedScene).instantiate()
	add_child(_world)
	# The world's rounds stay out of this test on their own: the driver acts only in the tree's
	# current scene (the game's change_scene puts the run there), and a test's copy of the world
	# never is — so the spawner sits as the scene places it. The rounds' own behaviour is pinned
	# by `test_zombie_driver.gd`, which stands its copy up as the run.
	await _ticks(2)
	var spawner := _world.get_node("ZombieSpawner") as AiSpawner
	assert_object(spawner).is_not_null()
	assert_bool(spawner.is_in_group(&"zombie_spawner")).is_true()
	assert_str(spawner.scene.resource_path).is_equal("res://gameplay/ai/characters/zombie.tscn")
	assert_int(spawner.count).is_equal(24)
	assert_float(spawner.respawn_delay).is_equal(-1.0)
	assert_bool(spawner.enabled).is_false()
	assert_float(spawner.wake_range).is_equal(0.0)
	assert_bool(spawner.on_server).is_true()
	assert_int(spawner.alive.size()).is_equal(0)
	assert_int(spawner.markers.size()).is_equal(4)
	assert_str(String(spawner.markers[0].name)).is_equal("WaveHallWestA")
	assert_str(String(spawner.markers[1].name)).is_equal("WaveHallWestB")
	assert_str(String(spawner.markers[2].name)).is_equal("WaveYardNorth")
	assert_str(String(spawner.markers[3].name)).is_equal("WaveYardWest")
	assert_str(String(spawner.markers[0].get_parent().name)).is_equal("Spawns")
	assert_str(String(spawner.markers[0].get_parent().get_parent().name)).is_equal("Cinderfield")
	assert_object(_world.get_node("ZombieDriver") as ZombieDriver).is_not_null()
