class_name RagdollJoints
extends RefCounted
## The body geometry, capsule fitting, joint setup, limit clamping and parent collision exceptions
## of `CharacterRagdoll`: every pure calculation over `CharacterRagdoll.BODIES` and a `Skeleton3D`.
## Static: it keeps nothing.


## The entry of `CharacterRagdoll.BODIES` for `bone_name`, or empty.
static func entry_for(bone_name: StringName) -> Dictionary:
	for entry: Dictionary in CharacterRagdoll.BODIES:
		if entry.bone == bone_name:
			return entry
	return {}


## True when `skeleton` has every bone `CharacterRagdoll.BODIES` names.
static func fits(skeleton: Skeleton3D) -> bool:
	if skeleton == null or not skeleton.is_inside_tree():
		return false
	for entry: Dictionary in CharacterRagdoll.BODIES:
		if skeleton.find_bone(entry.bone) < 0 or skeleton.find_bone(entry.from) < 0:
			return false
	return true


## Where the body of `bone_name` is in the rest pose, in `skeleton`'s space: its X axis along the
## bone (the twist axis of a cone joint), its Z axis on the bend axis (a hinge's axis), its middle
## halfway along its capsule.
static func rest_body(skeleton: Skeleton3D, bone_name: StringName) -> Transform3D:
	var entry := entry_for(bone_name)
	var head := skeleton.get_bone_global_rest(skeleton.find_bone(entry.from)).origin
	var tail_at := _tail(skeleton, entry)
	var along := (tail_at - head).normalized()
	var side: Vector3 = entry.get("side", Vector3.UP if absf(along.y) < 0.7 else Vector3.RIGHT)
	side = (side - along * side.dot(along)).normalized()
	var basis := Basis(along, side.cross(along), side)
	return Transform3D(basis, (head + tail_at) / 2.0)


## Fits `bone` to `skeleton`'s rest: where its body sits on the bone and its capsule.
static func fit_bone(
	skeleton: Skeleton3D, bone: PhysicalBone3D, entry: Dictionary, thickness: float
) -> void:
	var rest_bone := skeleton.get_bone_global_rest(skeleton.find_bone(entry.bone))
	var body_rest := rest_body(skeleton, entry.bone)
	bone.body_offset = rest_bone.affine_inverse() * body_rest
	var length := (
		(
			_tail(skeleton, entry)
			- skeleton.get_bone_global_rest(skeleton.find_bone(entry.from)).origin
		)
		. length()
	)
	var radius: float = entry.radius * thickness
	var shape := bone.get_node_or_null(^"Shape") as CollisionShape3D
	if shape == null:
		shape = CollisionShape3D.new()
		shape.name = "Shape"
		shape.shape = CapsuleShape3D.new()
		# A capsule stands on its Y axis; lay it along the body's X axis, the bone.
		shape.basis = Basis(Vector3.BACK, -PI / 2.0)
		bone.add_child(shape)
	var capsule := shape.shape as CapsuleShape3D
	capsule.radius = radius
	capsule.height = maxf(length + radius, radius * 2.0 + 0.01)


## The frame of a knee or an elbow in its body's frame: Z on `axis` (the bend, what a hinge turns
## about) and X along the bone (the body's X, made square to the axis), where its angle is zero.
static func hinge_frame(axis: Vector3) -> Basis:
	var bend := axis.normalized()
	var along := (Vector3.RIGHT - bend * bend.dot(Vector3.RIGHT)).normalized()
	return Basis(along, bend.cross(along), bend)


## The joint's frame in the body's: the body's own (X along the bone: a cone's twist axis), or for
## a hinge, Z on its bend axis and X along the bone.
static func joint_frame(entry: Dictionary) -> Basis:
	if entry.joint != &"hinge":
		return Basis.IDENTITY
	return hinge_frame(entry.axis)


## Sets `bone`'s joint type and limits from `entry` scaled by `joint_range`.
static func set_joint(bone: PhysicalBone3D, entry: Dictionary, joint_range: float) -> void:
	match entry.joint:
		&"cone":
			bone.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
			bone.set(&"joint_constraints/swing_span", minf(entry.swing * joint_range, 175.0))
			bone.set(&"joint_constraints/twist_span", minf(entry.twist * joint_range, 175.0))
		&"hinge":
			# The joint is made at the middle of its range, so the limits are the same each way.
			bone.joint_type = PhysicalBone3D.JOINT_TYPE_HINGE
			var half := minf((entry.range.y - entry.range.x) / 2.0 * joint_range, 170.0)
			bone.set(&"joint_constraints/angular_limit_enabled", true)
			bone.set(&"joint_constraints/angular_limit_upper", half)
			bone.set(&"joint_constraints/angular_limit_lower", -half)
		_:
			bone.joint_type = PhysicalBone3D.JOINT_TYPE_NONE


## The turn from the rest pose (in the body's frame) at which a joint is made: a cone's `centre`,
## or the middle of a hinge's range (turned about the hinge axis).
static func centre(entry: Dictionary) -> Basis:
	if entry.joint == &"cone":
		return Basis.from_euler(_degrees(entry.centre))
	if entry.joint != &"hinge":
		return Basis.IDENTITY
	var frame := joint_frame(entry)
	var middle: float = (entry.range.x + entry.range.y) / 2.0
	return frame * Basis(Vector3.BACK, deg_to_rad(middle)) * frame.inverse()


## The nearest bone above `bone` in `skeleton` that has a body in `bones`, or empty for the root.
static func parent_body(
	skeleton: Skeleton3D, bones: Dictionary[StringName, PhysicalBone3D], bone: StringName
) -> StringName:
	var index := skeleton.get_bone_parent(skeleton.find_bone(bone))
	while index >= 0:
		var found := StringName(skeleton.get_bone_name(index))
		if bones.has(found):
			return found
		index = skeleton.get_bone_parent(index)
	return &""


## Godot 4.7.2 gives a `PhysicalBone3D` no exception for the bone it hangs from (godot PR 70945
## is open), and their capsules overlap at the joint: without this they push each other apart.
static func except_parents(
	skeleton: Skeleton3D, bones: Dictionary[StringName, PhysicalBone3D]
) -> void:
	if skeleton == null:
		return
	for key: StringName in bones:
		var up := parent_body(skeleton, bones, key)
		if up == &"":
			continue
		var below := bones[key].get_rid()
		var above := bones[up].get_rid()
		PhysicsServer3D.body_add_collision_exception(below, above)
		PhysicsServer3D.body_add_collision_exception(above, below)


## Where the body of `key` is in the animated pose now, world space.
static func animated_body(
	skeleton: Skeleton3D, bones: Dictionary[StringName, PhysicalBone3D], key: StringName
) -> Transform3D:
	return (
		skeleton.global_transform
		* skeleton.get_bone_global_pose(skeleton.find_bone(key))
		* bones[key].body_offset
	)


## The animated pose with every joint turned inside its limits, as world transforms, chained from
## the pelvis: what the bodies are put at when the character goes limp.
static func clamped_world(
	skeleton: Skeleton3D,
	bones: Dictionary[StringName, PhysicalBone3D],
	posed: Dictionary[StringName, Transform3D],
	joint_range: float
) -> Dictionary:
	var placed := {}
	if skeleton == null or posed.is_empty():
		return placed
	for entry: Dictionary in CharacterRagdoll.BODIES:
		var key: StringName = entry.bone
		var animated := animated_body(skeleton, bones, key)
		var parent := parent_body(skeleton, bones, key)
		if parent == &"":
			placed[key] = animated
			continue
		var parent_animated := animated_body(skeleton, bones, parent)
		var creation: Transform3D = posed[parent].affine_inverse() * posed[key]
		var frame := joint_frame(entry)
		# The turn from the pose the joint was made in, in the joint's frame.
		var delta := creation.basis.inverse() * (parent_animated.affine_inverse() * animated).basis
		var turn := inside_limits(entry, frame.inverse() * delta * frame, joint_range)
		var pivot := Transform3D(Basis.IDENTITY, bones[key].joint_offset.origin)
		var about := Transform3D(frame * turn * frame.inverse(), Vector3.ZERO)
		var relative := creation * pivot * about * pivot.affine_inverse()
		placed[key] = (placed[parent] as Transform3D) * relative
	return placed


## `turn` (a turn from the pose a joint was made in, in its frame) held inside the joint's limits:
## a cone's swing and twist cut to their spans, a hinge's turn kept to its axis and its range.
static func inside_limits(entry: Dictionary, turn: Basis, joint_range: float) -> Basis:
	var q := turn.get_rotation_quaternion()
	if q.w < 0.0:
		q = -q
	match entry.joint:
		&"cone":
			var twist := Quaternion(q.x, 0.0, 0.0, q.w)
			twist = twist.normalized() if twist.length() > 0.0001 else Quaternion.IDENTITY
			var swing := q * twist.inverse()
			var twist_angle := 2.0 * atan2(twist.x, twist.w)
			var most := deg_to_rad(entry.twist * joint_range)
			twist_angle = clampf(twist_angle, -most, most)
			var widest := deg_to_rad(entry.swing * joint_range)
			if swing.get_angle() > widest:
				swing = Quaternion(swing.get_axis(), widest)
			return Basis(swing * Quaternion(Vector3.RIGHT, twist_angle))
		&"hinge":
			var half := deg_to_rad((entry.range.y - entry.range.x) / 2.0 * joint_range)
			return Basis(Vector3.BACK, clampf(2.0 * atan2(q.z, q.w), -half, half))
	return turn


## How many bones in `bones` carry a joint of `kind` (`&"hinge"` or `&"cone"`).
static func joint_count(bones: Dictionary[StringName, PhysicalBone3D], kind: StringName) -> int:
	var own := 0
	for entry: Dictionary in CharacterRagdoll.BODIES:
		if entry.joint == kind and bones.has(entry.bone):
			own += 1
	return own


static func _tail(skeleton: Skeleton3D, entry: Dictionary) -> Vector3:
	if entry.to is float:
		var rest := skeleton.get_bone_global_rest(skeleton.find_bone(entry.bone))
		return rest.origin + rest.basis.y.normalized() * float(entry.to)
	return skeleton.get_bone_global_rest(skeleton.find_bone(entry.to)).origin


static func _degrees(euler: Vector3) -> Vector3:
	return euler * (PI / 180.0)
