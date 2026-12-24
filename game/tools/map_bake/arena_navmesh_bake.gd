extends SceneTree
## Bakes the arena's navmesh (`world/prototype/arena_navmesh.tres`) the way the map bake tool and
## the section tests bake it — parse the world's static colliders into a fresh mesh and bake — and
## then proves the run's contracts on the fresh mesh: every wave marker stands on it, carries a
## path to the player's spawn, and sees the spawn's head from its eye. The two sections keep
## their own regions and are out of the arena's bake; the prototype level and Cinderfield are in.
##
##     godot --headless --path game -s res://tools/map_bake/arena_navmesh_bake.gd
##
## Positions are tuned against this run: it exits 1 naming every fault. The proof judges the way
## `tests/world/test_wave_points.gd` judges (the kit's eye height, the senses' head share, the
## hardened ray, the mesh's path) — but on the mesh the run actually walks: the region's run-scene
## gate says no in a tool's tree, so the proof turns the region on and asks the wiring for the
## run's furniture.

const WORLD := "res://world/world.tscn"
const OUT := "res://world/prototype/arena_navmesh.tres"
const SECTIONS := ["AISection", "PathingSection"]
## The kit's default eye and the senses' head share, and the character's height
## (`test_wave_points`).
const EYE := 1.55
const HEAD_SHARE := 0.85
const BODY_HEIGHT := 1.8


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	var world: Node = load(WORLD).instantiate()
	root.add_child(world)
	for section: String in SECTIONS:
		world.get_node(section).free()
	var mesh := load(OUT) as NavigationMesh
	mesh.clear()
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, world)
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	ResourceSaver.save(mesh, OUT)
	prints("arena bake: polygons=", mesh.get_polygon_count(), " vertices=", mesh.vertices.size())
	var faults := await _prove(world, mesh)
	world.free()
	quit(1 if not faults.is_empty() else 0)


## The run's contracts on the fresh mesh: the ground under the first marker, then every marker's
## eye line to the spawn and its path on the mesh. Answers the faults (empty when green).
func _prove(world: Node, mesh: NavigationMesh) -> Array[String]:
	var region := world.get_node("ArenaNavigation") as NavigationRegion3D
	region.enabled = true
	region.navigation_mesh = mesh
	(world.get_node("RunWiring") as RunWiring).apply_run_furniture()
	# The world's root is a plain Node; the map and the space come from a body in it.
	var world3d := (world.get_node("Level") as Node3D).get_world_3d()
	var map: RID = world3d.navigation_map
	NavigationServer3D.map_force_update(map)
	var markers: Array = (world.get_node("ZombieSpawner") as Node).get("markers")
	assert(not markers.is_empty())
	# The mesh syncs a beat after the force update: the ground under the first marker is on it
	# before any path is judged (the wave-point test waits the same way).
	var stand0: Vector3 = (markers[0] as Node3D).global_position + Vector3.UP * 0.5
	for _frame in 300:
		if NavigationServer3D.map_get_closest_point(map, stand0).distance_to(stand0) < 0.75:
			break
		await physics_frame
	# The spawn the run starts at: the wiring's Cinderfield point, at the head share the senses
	# aim for.
	var head := (
		(world.get_node("Cinderfield/Spawns/PlayerStart") as Node3D).global_position
		+ Vector3.UP * (BODY_HEIGHT * HEAD_SHARE)
	)
	var faults: Array[String] = []
	for marker: Node3D in markers:
		var q := PhysicsRayQueryParameters3D.create(
			marker.global_position + Vector3.UP * EYE, head, PhysicsLayers.CAMERA_MASK
		)
		# From inside a body the default query ignores it; hit_from_inside judges the spot a body
		# actually stands on (the wave-point test's own hardened query).
		q.hit_from_inside = true
		var hit: Dictionary = world3d.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			faults.append(
				(
					"%s: the eye line to the spawn is blocked by %s"
					% [marker.name, world.get_path_to(hit.get("collider"))]
				)
			)
		var stand := marker.global_position + Vector3.UP * 0.5
		if NavigationServer3D.map_get_path(map, stand, head, true).is_empty():
			faults.append("%s: the arena mesh carries no path to the spawn" % marker.name)
	for fault in faults:
		print("PROVE FAULT ", fault)
	prints("arena prove: markers=", markers.size(), " faults=", faults.size())
	return faults
