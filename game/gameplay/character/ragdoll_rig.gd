class_name RagdollRig
extends RefCounted
## Builds, joins, applies materials to, pools and tears down a `CharacterRagdoll`'s
## `PhysicalBoneSimulator3D` and its `PhysicalBone3D` children (docs/engines/godot/ragdoll.md).
## Static: the ragdoll node owns the simulator, bones, neutral poses and braces.


## Takes the bones off the old skeleton (or this one) and makes them again on the model's skeleton.
static func build(ragdoll: CharacterRagdoll) -> void:
	var was_limp := ragdoll._limp
	# A change made while the body lies limp keeps it lying where it is.
	var lying: Dictionary[StringName, Transform3D] = {}
	if was_limp:
		for bone_name: StringName in ragdoll._bones:
			lying[bone_name] = ragdoll._bones[bone_name].global_transform
	clear(ragdoll)
	var skeleton := ragdoll.model.skeleton() if ragdoll.model != null else null
	if not ragdoll._fits(skeleton):
		return
	ragdoll._simulator = PhysicalBoneSimulator3D.new()
	ragdoll._simulator.name = CharacterRagdoll.SIMULATOR
	ragdoll._simulator.active = false
	skeleton.add_child(ragdoll._simulator)
	ragdoll._hold_braces()
	for entry: Dictionary in CharacterRagdoll.BODIES:
		var bone := PhysicalBone3D.new()
		bone.name = String(entry.bone)
		bone.bone_name = entry.bone
		RagdollJoints.fit_bone(skeleton, bone, entry, ragdoll.thickness)
		ragdoll._simulator.add_child(bone)
		ragdoll._bones[entry.bone] = bone
	join(ragdoll, skeleton, true, false)
	if was_limp and not Engine.is_editor_hint():
		ragdoll.start()
		for bone_name: StringName in lying:
			if ragdoll._bones.has(bone_name):
				ragdoll._bones[bone_name].global_transform = lying[bone_name]
				ragdoll._bones[bone_name].reset_physics_interpolation()


## Joins the bodies on `skeleton` (in the tree, with every bone fitted): each joint made with its
## body at the joint's centre, then the materials, the exceptions and the extra joints. `fitted`
## is false for a set made for this rig and these settings before (`set_key`): its offsets and
## materials are kept and `_posed` already holds where its bodies go. `excepted` is true for a set
## from the pool: its bodies keep their exceptions (the server would list them twice).
static func join(
	ragdoll: CharacterRagdoll, skeleton: Skeleton3D, fitted: bool, excepted: bool
) -> void:
	var rest_bodies: Dictionary[StringName, Transform3D] = {}
	if fitted:
		for entry: Dictionary in CharacterRagdoll.BODIES:
			rest_bodies[entry.bone] = RagdollJoints.rest_body(skeleton, entry.bone)
	# The engine (4.7.2) sets a joint up when its type is set, from where the two bodies are then
	# and the joint's offset; setting the offset later only moves the body back onto its bone. So:
	# every offset first, then every body posed at its joint's centre (a cone's `centre`, the
	# middle of a bend's ranges: a limit that is the same each way never wraps past half a turn,
	# where the engine would read it as the other limit), then the types. The limits are then the
	# measured ones, whatever the animation shows.
	for entry: Dictionary in CharacterRagdoll.BODIES:
		if fitted:
			ragdoll._bones[entry.bone].joint_offset = Transform3D(
				RagdollJoints.joint_frame(entry), Vector3.ZERO
			)
	var posed := ragdoll._posed
	for entry: Dictionary in CharacterRagdoll.BODIES:
		if not fitted:
			ragdoll._bones[entry.bone].global_transform = (
				skeleton.global_transform * posed[entry.bone]
			)
			continue
		var place: Transform3D = rest_bodies[entry.bone]
		var parent := RagdollJoints.parent_body(skeleton, ragdoll._bones, entry.bone)
		if parent != &"":
			# The engine puts the joint on the bone's own origin.
			var pivot := Transform3D(Basis.IDENTITY, ragdoll._bones[entry.bone].joint_offset.origin)
			var centre := RagdollJoints.centre(entry)
			place = (
				posed[parent]
				* rest_bodies[parent].affine_inverse()
				* rest_bodies[entry.bone]
				* pivot
				* Transform3D(centre, Vector3.ZERO)
				* pivot.affine_inverse()
			)
		posed[entry.bone] = place
		ragdoll._bones[entry.bone].global_transform = skeleton.global_transform * place
	for entry: Dictionary in CharacterRagdoll.BODIES:
		RagdollJoints.set_joint(ragdoll._bones[entry.bone], entry, ragdoll.joint_range)
	if fitted:
		apply_materials(ragdoll)
	if not excepted:
		RagdollJoints.except_parents(skeleton, ragdoll._bones)
	if not fitted and ragdoll._braces.has_plan():
		# A set from the pool made for this rig: its extra joints again, from their plan.
		ragdoll._braces.remake()
	else:
		brace_joints(ragdoll)
	if not Engine.is_editor_hint():
		ragdoll._drawing = RagdollDrawing.place(ragdoll._drawing, ragdoll)


## Applies mass, damping, friction, bounce and collision layers to every bone of `ragdoll`.
static func apply_materials(ragdoll: CharacterRagdoll) -> void:
	if ragdoll._bones.is_empty():
		return
	var total := 0.0
	for entry: Dictionary in CharacterRagdoll.BODIES:
		total += float(entry.share)
	for entry: Dictionary in CharacterRagdoll.BODIES:
		var bone: PhysicalBone3D = ragdoll._bones[entry.bone]
		bone.mass = maxf(ragdoll.mass * float(entry.share) / total, 0.05)
		bone.linear_damp = ragdoll.linear_damp
		bone.angular_damp = ragdoll.angular_damp
		bone.friction = ragdoll.friction
		bone.bounce = ragdoll.bounce
		bone.collision_layer = ragdoll.collision_layer
		bone.collision_mask = ragdoll.collision_mask
		if not bone.is_simulating_physics():
			# Out of the world until it simulates, as the engine leaves a bone that stopped: a
			# bone never limp kept its layer, so shots and the aim ray met a living body's head
			# (#876).
			PhysicsServer3D.body_set_collision_layer(bone.get_rid(), 0)
			PhysicsServer3D.body_set_collision_mask(bone.get_rid(), 0)


## Builds the extra joints (`hinge_passes`, `cone_passes`) for `ragdoll`.
static func brace_joints(ragdoll: CharacterRagdoll) -> void:
	var skeleton := ragdoll.model.skeleton() if ragdoll.model != null else null
	if skeleton == null or not ragdoll._braces.is_empty() or ragdoll._posed.is_empty():
		return
	var parents: Dictionary[StringName, StringName] = {}
	for key: StringName in ragdoll._bones:
		parents[key] = RagdollJoints.parent_body(skeleton, ragdoll._bones, key)
	ragdoll._braces.build(
		ragdoll._bones,
		ragdoll._posed,
		parents,
		ragdoll.hinge_passes,
		ragdoll.cone_passes,
		ragdoll.joint_range
	)


## Takes a set from the `RagdollPool` onto `ragdoll`'s skeleton and joins it as `build` does.
## False when the pool has none (or the skeleton lacks the rig's bones).
static func adopt(ragdoll: CharacterRagdoll) -> bool:
	var skeleton := ragdoll.model.skeleton() if ragdoll.model != null else null
	var pool := RagdollPool.instance(ragdoll.get_tree())
	if pool == null or not ragdoll._fits(skeleton):
		return false
	var spare := pool.take()
	if spare == null or not is_instance_valid(spare.simulator):
		return false
	clear(ragdoll)
	ragdoll._simulator = spare.simulator
	ragdoll._bones = spare.bones
	var fitted := spare.fit != set_key(ragdoll)
	if not fitted:
		ragdoll._posed = spare.posed
		ragdoll._braces = spare.braces
	ragdoll._simulator.get_parent().remove_child(ragdoll._simulator)
	skeleton.add_child(ragdoll._simulator)
	ragdoll._hold_braces()
	if fitted:
		for entry: Dictionary in CharacterRagdoll.BODIES:
			RagdollJoints.fit_bone(skeleton, ragdoll._bones[entry.bone], entry, ragdoll.thickness)
	join(ragdoll, skeleton, fitted, true)
	return true


## Hands `ragdoll`'s bones to the `RagdollPool`: off the skeleton, out of the physics world, with
## nothing of this character left on them. False, keeping them, when no pool has room.
static func release(ragdoll: CharacterRagdoll) -> bool:
	if (
		ragdoll._simulator == null
		or not is_instance_valid(ragdoll._simulator)
		or Engine.is_editor_hint()
	):
		return false
	var pool := (
		RagdollPool.instance(ragdoll.get_tree()) if ragdoll.is_inside_tree() else RagdollPool._pool
	)
	if pool == null or not is_instance_valid(pool) or not pool.has_room():
		return false
	ragdoll._count(false)
	ragdoll._simulator.tree_exiting.disconnect(ragdoll._free_braces)
	ragdoll._simulator.tree_entered.disconnect(ragdoll._brace_joints)
	var spare := RagdollPool.Spare.new()
	spare.simulator = ragdoll._simulator
	spare.bones = ragdoll._bones
	spare.posed = ragdoll._posed
	spare.braces = ragdoll._braces
	spare.fit = set_key(ragdoll)
	spare.detach(ragdoll._ignored)
	pool.park(spare)
	ragdoll._drawing = RagdollDrawing.drop(ragdoll._drawing)
	ragdoll._simulator = null
	ragdoll._bones = {}
	ragdoll._posed = {}
	ragdoll._braces = RagdollBraces.new()
	ragdoll._limp = false
	ragdoll._blend = 0.0
	return true


## Removes and frees `ragdoll`'s simulator and extra joints; keeps the pose sampler.
static func clear(ragdoll: CharacterRagdoll) -> void:
	ragdoll._free_braces()
	ragdoll._count(false)
	ragdoll._posed.clear()
	# The sampled pose stays: the first death makes the bones and then reads it (a new skeleton
	# starts the sampler again by itself).
	if ragdoll._simulator != null and is_instance_valid(ragdoll._simulator):
		if ragdoll._simulator.is_inside_tree() and ragdoll._simulator.is_simulating_physics():
			ragdoll._simulator.physical_bones_stop_simulation()
		ragdoll._simulator.get_parent().remove_child(ragdoll._simulator)
		ragdoll._simulator.free()
	ragdoll._simulator = null
	ragdoll._bones.clear()
	ragdoll._limp = false
	ragdoll._blend = 0.0


## What a set's bodies, materials and extra joints were made for: the model's scene (a model made
## in code fits no other) and every setting of the Body and Collision groups.
static func set_key(ragdoll: CharacterRagdoll) -> int:
	var rig := ragdoll.model.rig() if ragdoll.model != null else null
	var path := rig.scene_file_path if rig != null else ""
	if path.is_empty():
		path = str(ragdoll.get_instance_id())
	var joints := [
		ragdoll.thickness, ragdoll.joint_range, ragdoll.hinge_passes, ragdoll.cone_passes
	]
	var materials := [
		ragdoll.mass, ragdoll.linear_damp, ragdoll.angular_damp, ragdoll.friction, ragdoll.bounce
	]
	return [path, joints, materials, ragdoll.collision_layer, ragdoll.collision_mask].hash()


## True when `node` leaves the tree because it, or an ancestor above it, is being freed.
static func being_freed(node: Node) -> bool:
	var cursor: Node = node
	while cursor != null:
		if cursor.is_queued_for_deletion():
			return true
		cursor = cursor.get_parent()
	return false
