# Cinderfield is lit for the Compatibility renderer the way the kit's spike measured: dynamic
# lights, no LightmapGI, and every mesh seeing at most the renderer's limit of lights (kit
# compat-lighting, "Test the cap": a mesh past the limit drops lights from its pool and reads
# dark in patches, which no visual check at the blockout's size catches). The fight keeps two
# slots free on every mesh — effect_emitter's runtime lights (`max_lights = 2`) — so the level's
# own lights may reach a mesh with at most six ("Keep room for the lights of a fight"). The kit
# counts omni spheres and spot cones; a directional light has no sphere to count, so the moon is
# not in the count. The rig's shape is pinned with it: one shadowed light per view (the moon),
# the map's omnis within the kit's whole-map budget, glow and fog on, and no lightmap node.
extends GdUnitTestSuite

const SCENE := "res://world/cinderfield/cinderfield_level.tscn"
## The renderer's limit of lights per mesh (Godot docs: "8 per mesh. Can be increased").
const LIMIT := 8
## The fight's runtime lights keep this many slots free on every mesh.
const FIGHT_RESERVE := 2
## The kit's whole-map budget for unshadowed omni and spot lights.
const MAP_BUDGET := 16

var _scene: Node3D


func before() -> void:
	_scene = auto_free(load(SCENE).instantiate())
	add_child(_scene)
	# The blocks build their meshes in `_ready`; two frames let every instanced scene settle.
	await get_tree().physics_frame
	await get_tree().physics_frame


func test_every_mesh_sees_at_most_the_light_limit() -> void:
	_assert_budget(LIMIT, "over the renderer's per-mesh limit")


func test_the_level_leaves_room_for_a_fight() -> void:
	_assert_budget(LIMIT - FIGHT_RESERVE, "leaves no room for the fight's lights")


func test_the_rig_is_dynamic_lights_and_one_shadowed_moon() -> void:
	var lights: Array[Light3D] = []
	for node: Node in _scene.find_children("*", "Light3D", true, false):
		lights.append(node as Light3D)
	var shadowed: Array[Light3D] = []
	for light: Light3D in lights:
		if light.shadow_enabled:
			shadowed.append(light)
	# One shadowed light per view: the moon's fill, nothing else (kit compat-lighting rec. 2).
	assert_int(shadowed.size()).is_equal(1)
	assert_object(shadowed[0] as DirectionalLight3D).is_not_null()
	var omnis: Array[OmniLight3D] = []
	for node: Node in _scene.find_children("*", "OmniLight3D", true, false):
		omnis.append(node as OmniLight3D)
	assert_int(omnis.size()).is_less_equal(MAP_BUDGET)
	# No lightmap: the kit's spike measured baking as bad and unexplainable until a follow-up
	# makes it right, so the night is dynamic lights (kit compat-lighting rec. 1).
	assert_int(_scene.find_children("*", "LightmapGI", true, false).size()).is_equal(0)
	var world_env := _scene.get_node("Night/WorldEnvironment") as WorldEnvironment
	assert_bool(world_env.environment.glow_enabled).is_true()
	assert_bool(world_env.environment.fog_enabled).is_true()


func _assert_budget(limit: int, why: String) -> void:
	var lights: Array[OmniLight3D] = []
	for node: Node in _scene.find_children("*", "OmniLight3D", true, false):
		lights.append(node as OmniLight3D)
	var faults: Array[String] = []
	for node: Node in _scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		var aabb := _world_aabb(mesh)
		var seen := 0
		for light: OmniLight3D in lights:
			if _sphere_reaches(light.global_position, light.omni_range, aabb):
				seen += 1
		if seen > limit:
			faults.append(
				(
					"%s sees %d level lights (limit %d): %s"
					% [_scene.get_path_to(mesh), seen, limit, why]
				)
			)
	assert_array(faults).override_failure_message("\n".join(faults)).is_empty()


## The mesh's box in world space: the local AABB's corners through the node's transform, which
## carries the scale the bulb and cord fixtures hang on.
func _world_aabb(mesh: MeshInstance3D) -> AABB:
	var local := mesh.get_aabb()
	var t := mesh.global_transform
	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)
	for x: float in [local.position.x, local.end.x]:
		for y: float in [local.position.y, local.end.y]:
			for z: float in [local.position.z, local.end.z]:
				var corner := t * Vector3(x, y, z)
				low = low.min(corner)
				high = high.max(corner)
	return AABB(low, high - low)


## Whether the light's sphere reaches the box: the kit counts a light against a mesh when its
## sphere (omni) touches the mesh's AABB.
func _sphere_reaches(centre: Vector3, radius: float, aabb: AABB) -> bool:
	var closest := Vector3(
		clamp(centre.x, aabb.position.x, aabb.end.x),
		clamp(centre.y, aabb.position.y, aabb.end.y),
		clamp(centre.z, aabb.position.z, aabb.end.z)
	)
	return centre.distance_to(closest) <= radius
