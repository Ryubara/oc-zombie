# The wave points must see the player's spawn, and the arena's mesh must carry the horde from them
# to it: the v1 contract is sight-notice — the zombie set's default guard "holds the spawn place
# until the zombie sees the player", and noise and orders are waived (zombie.tres) — so a wave
# point whose eye line is blocked leaves the horde guarding its marker forever. Both south markers
# failed this on main (2026-12-23, the walk-in bug): Landings/BridgeEnd and Steps/Block3 blocked
# the ray at head height and no zombie ever formed a belief about the player. The eye line is
# judged the way the senses judge it — PhysicsLayers.CAMERA_MASK (the world and props, never
# characters) from the kit's eye height to the target's head share — and the path is judged on the
# baked arena mesh. The markers are read from the spawner's own list, so a moved or added marker
# is judged too.
#
# The markers are Cinderfield's and the run's spawn is there: the wiring that moves the spawns
# (`world/run_wiring.gd`) is gated on the run scene, and a scene runner's copy of main stands
# beside the tree, so the test asks the wiring for the furniture itself — the swap the run scene
# gets on its own — and the player is moved to Cinderfield's spawn before the markers are judged
# (`test_run_wiring.gd` pins the wiring itself).
extends GdUnitTestSuite

const MAIN := "res://main.tscn"
## The kit's default eye: an empty `eye` node sees from 1.55 m above the character's feet.
const EYE := 1.55
## The senses aim the ray at this share of a target's height (AiSenses.target_height_share).
const HEAD_SHARE := 0.85

var _runner: GdUnitSceneRunner
var _main: Node


func before_test() -> void:
	_runner = scene_runner(MAIN)
	_main = _runner.scene()
	await InputSim.ticks(get_tree(), 10)
	# The run's furniture: the spawns move to Cinderfield and the player stands at its spawn, the
	# way the run scene does on its own.
	(_main.get_node("World/RunWiring") as RunWiring).apply_run_furniture()
	await InputSim.ticks(get_tree(), 8)


func after_test() -> void:
	AudioDrain.stop_all(_main)


func test_each_wave_marker_sees_the_player_spawn_and_the_mesh_reaches_it() -> void:
	var player := _main.get_node("PlayerRig/Player") as Node3D
	var world := player.get_world_3d()
	var map := world.navigation_map
	var spawner: ZombieSpawner = null
	for node: Node in _main.get_tree().get_nodes_in_group(&"zombie_spawner"):
		spawner = node as ZombieSpawner
	assert_object(spawner).is_not_null()
	var markers: Array = spawner.markers
	assert_int(markers.size()).is_greater(0)
	# The mesh syncs a beat after the load (test_ai_nav_course waits the same way): the ground
	# under the first marker must be on it before any path is judged.
	var stand0 := (markers[0] as Node3D).global_position + Vector3.UP * 0.5
	for _frame in 300:
		if NavigationServer3D.map_get_closest_point(map, stand0).distance_to(stand0) < 0.75:
			break
		await get_tree().physics_frame
	var height := (player as Character).body_height() if player is Character else 1.8
	var head := player.global_position + Vector3.UP * (height * HEAD_SHARE)
	var faults: Array[String] = []
	for marker: Node3D in markers:
		var q := PhysicsRayQueryParameters3D.create(
			marker.global_position + Vector3.UP * EYE, head, PhysicsLayers.CAMERA_MASK
		)
		# From inside a body the default query ignores it — a marker sitting inside cover would
		# read CLEAR (the (−10, 2) spot did, inside Cover/Crate2m, and the spawned body was pushed
		# into the crate's shadow). hit_from_inside judges the spot a body actually stands on.
		q.hit_from_inside = true
		var hit := world.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var col: Node = hit.get("collider")
			faults.append(
				(
					"%s: the eye line to the spawn is blocked by %s"
					% [marker.name, _main.get_path_to(col)]
				)
			)
		var stand := marker.global_position + Vector3.UP * 0.5
		var to_spawn := NavigationServer3D.map_get_path(map, stand, head, true)
		if to_spawn.is_empty():
			faults.append("%s: the arena mesh carries no path to the spawn" % marker.name)
	assert_array(faults).override_failure_message("\n".join(faults)).is_empty()
