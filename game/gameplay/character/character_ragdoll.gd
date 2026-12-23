@tool
class_name CharacterRagdoll
extends Node
## The character's ragdoll: physical bones on the skeleton of the model in the `Model` slot, limp
## while the `Character` is dead and idle (no collision, no cost) while it is alive.
##
## The bones come onto the skeleton on the character's first death (or when something asks for
## one: `body()`, `body_count()`), and are made again each time the model changes after that,
## because a model swap deletes the old model and everything inside it. A character that never
## dies never pays for them: 16 bodies and 33 nodes it would carry from its spawn. The first death
## takes a set the `RagdollPool` made in the frames after the level loaded, rather than making it
## then, and a character freed while it holds bones gives them back to the pool. In the editor
## they are made at once while `editor_preview` is on, so their shapes show in the viewport (with
## Visible Collision Shapes on in the Debug menu), but they are never saved in a scene. `BODIES`
## lists them for the Quaternius universal rig (both mannequins).
##
## The `Character` calls `start()` when it dies and `stop()` when it gets up; the rest of the game
## listens to the player's `died` and `revived`.
##
## What makes it look like a body: every joint has the range of its human joint (hinges for the
## elbows and knees, cones for the rest; the death pose is pushed inside them at once), the
## bones collide with each other except with the one they hang from, each bone leaves with the
## velocity the animation gave it (so a death in the air goes on moving where the clip did) and
## the limbs are let drop for a third of a second. What it costs, and how it stays cheap on the
## web (a cap on how many lie limp at once, settling to sleep), is on the Ragdoll node's exports.

## The ragdoll took over the skeleton.
signal started
## The skeleton is the animation's again (the get-up blend finished).
signal stopped
## Every bone fell asleep after `settle_time` seconds: the body costs the physics engine nothing
## from here (Jolt; Godot Physics never puts a jointed body to sleep).
signal settled

## Each physical bone, its capsule, its share of the mass and its joint (the table and what each
## field means are in `RagdollBodies`, a file of its own).
const BODIES := RagdollBodies.BODIES

## The name of the node that holds the bones, under the skeleton.
const SIMULATOR := &"RagdollBones"

## The limbs pulled down by `relax_gravity`, and how much of it each takes (the ends of a limb
## most, its root half).
const RELAXED := {
	&"upperarm_l": 0.5,
	&"upperarm_r": 0.5,
	&"lowerarm_l": 1.0,
	&"lowerarm_r": 1.0,
	&"hand_l": 1.0,
	&"hand_r": 1.0,
	&"thigh_l": 0.5,
	&"thigh_r": 0.5,
	&"calf_l": 1.0,
	&"calf_r": 1.0,
	&"foot_l": 1.0,
	&"foot_r": 1.0,
	&"Head": 0.6,
}

## A pose that moved faster than this between two ticks was a jump of the character, not a motion.
const MAX_POSE_SPEED := 40.0

## Ragdolls limp now, in the whole game (what `max_active` caps).
static var _counted := 0

@export_group("Nodes")
## The slot that holds the character's model; the bones go on its skeleton.
@export var model: CharacterModel:
	set(value):
		if model != null and model.rig_changed.is_connected(_on_rig_changed):
			model.rig_changed.disconnect(_on_rig_changed)
		model = value
		if model != null and is_inside_tree():
			model.rig_changed.connect(_on_rig_changed)
		_rebuild()

@export_group("Body")
## The weight of the whole body, shared out between the bones by their size.
@export_range(5.0, 300.0, 0.5, "suffix:kg") var mass := 70.0:
	set(value):
		mass = value
		_apply_materials()
## How thick the bones' capsules are: 1 fits the mannequins, more for a heavier model.
@export_range(0.25, 3.0, 0.01) var thickness := 1.0:
	set(value):
		thickness = value
		_rebuild()
## How far the joints let the limbs swing, as a share of a person's range: under 1 is stiffer,
## over 1 floppier.
@export_range(0.1, 2.0, 0.01) var joint_range := 1.0:
	set(value):
		joint_range = value
		_rebuild()
## How many times the physics solver holds each elbow and knee in its range per step: 1 is the
## joint alone, more keeps a straight or bent limb from giving way when the body lands on it (an
## elbow folded 30 degrees past its range, or bent 50 backwards, in 10 deaths of 70 with 1). Each
## one past the first is another hinge between the same two bones, held for `brace_time`.
@export_range(1, 8, 1) var hinge_passes := 6:
	set(value):
		hinge_passes = value
		_rebuild()
## The same for every cone (shoulders, hips, spine, neck, wrists, ankles): with 1 a shoulder the
## body lands on twists 50 to 115 degrees past its range, and a hip or a wrist 30 to 70 past.
@export_range(1, 8, 1) var cone_passes := 6:
	set(value):
		cone_passes = value
		_rebuild()
## Seconds after the death the extra joints of `hinge_passes` and `cone_passes` hold, through the
## landing; then the body lies on its own joints, which do not spin a limb pressed between the trunk
## and a wall at the engine's limit, as six of each did (gdstudio #1372). Each death has them again.
@export_range(0.0, 10.0, 0.1, "suffix:s") var brace_time := 1.5
## How much the bones slow down moving through the air (0 keeps their speed).
@export_range(0.0, 10.0, 0.01) var linear_damp := 0.1:
	set(value):
		linear_damp = value
		_apply_materials()
## How fast the limbs stop turning: low flails, high settles quickly.
@export_range(0.0, 20.0, 0.01) var angular_damp := 2.0:
	set(value):
		angular_damp = value
		_apply_materials()
## How much the bones grip the ground (0 slides like ice).
@export_range(0.0, 1.0, 0.01) var friction := 0.8:
	set(value):
		friction = value
		_apply_materials()
## How much the bones bounce off the ground.
@export_range(0.0, 1.0, 0.01) var bounce := 0.0:
	set(value):
		bounce = value
		_apply_materials()

@export_group("Death and getting up")
## The share of the velocity (the character's, or with `pose_velocity` each bone's own, spin
## included) the body keeps when it goes limp: 1 keeps a run's momentum, 0 drops on the spot.
@export_range(0.0, 2.0, 0.01) var carry_velocity := 1.0
## Every bone leaves with the velocity the animation gave it over the last physics tick (a limb
## swinging in a stride goes on swinging), not all with the character's. Off: one velocity for
## the whole body, and no per-tick cost while alive.
@export var pose_velocity := true
## How hard the limbs are pulled down (m/s squared, on top of gravity) for `relax_time` after the
## death, so a body that dies in the air goes limp there: a body in free fall with every bone
## at one velocity keeps its pose until it lands. 0 turns it off.
@export_range(0.0, 40.0, 0.1, "suffix:m/s²") var relax_gravity := 12.0
## Seconds the limbs are pulled down after the death.
@export_range(0.0, 1.0, 0.01, "suffix:s") var relax_time := 0.35
## Seconds the pose takes to blend from lying to the animation when the character gets up.
@export_range(0.0, 2.0, 0.01, "suffix:s") var get_up_time := 0.4

@export_group("Cost")
## Draws the skin between the last two physics ticks, as interpolation draws the rest
## (`RagdollDrawing`). Off, a moving body steps at a frame rate over the 60 ticks.
@export var draw_between_ticks := true
## How many ragdolls may lie limp at once in the whole game (one that has settled, or got up,
## stops counting); a death over the cap is not a ragdoll (`can_start()` is false, the `Character`
## plays its death clip). 0: no cap.
@export_range(0, 32, 1) var max_active := 4
## Seconds after which a body whose bones are all asleep is `settled` (the signal, `is_settled()`),
## and stops counting toward `max_active`. A game with many bodies lying about frees them there.
@export_range(1.0, 60.0, 0.5, "suffix:s") var settle_time := 8.0
## A death farther than this from whoever watches (metres; the local camera, which the character
## passes to `can_start()`) is not a ragdoll but the death clip: nobody sees the difference and
## the physics is saved. 0, or nobody watching (a server's body): any distance.
@export_range(0.0, 200.0, 1.0, "suffix:m") var ragdoll_range := 0.0

@export_group("Editor")
## Makes the bones in the editor, so their capsules show in the viewport (Debug, Visible Collision
## Shapes). The running game makes them on the first death whatever this says.
@export var editor_preview := true:
	set(value):
		editor_preview = value
		if Engine.is_editor_hint() and is_node_ready() and not value:
			_clear()
		_rebuild()

@export_group("Collision")
## The physics layers the bones are on while limp. Their own layer by default (Ragdoll, 5), so
## what looks for the level or the characters (the camera's walls, a door, the player's capsule and
## its ground probes, trigger areas) never finds them; shots list Ragdoll in their mask, so a dead
## body takes shots. Adding World here makes all of those see the bones.
@export_flags_3d_physics var collision_layer := PhysicsLayers.RAGDOLL:
	set(value):
		collision_layer = value
		_apply_materials()
## The layers the bones fall onto and collide with: the level, props and their own
## (`PhysicsLayers.RAGDOLL_MASK`), so the limbs rest on the floor, on a crate and on each other
## (never on the bone they hang from, which is excepted). Take Ragdoll out and the limbs pass
## through each other.
@export_flags_3d_physics var collision_mask := PhysicsLayers.RAGDOLL_MASK:
	set(value):
		collision_mask = value
		_apply_materials()

var _simulator: PhysicalBoneSimulator3D
var _drawing: RagdollDrawing
var _bones: Dictionary[StringName, PhysicalBone3D] = {}
var _blend := 0.0
var _limp := false
var _ignored: Array[CollisionObject3D] = []
# Where each body is in the skeleton's space when its joint is made: the neutral pose.
var _posed: Dictionary[StringName, Transform3D] = {}
# Where each bone was in the animated pose, this physics tick and the one before.
var _pose := RagdollPose.new(BODIES)
var _since_start := 0.0
var _counts := false
var _settled := false
# The extra joints beside each bone's own (`hinge_passes`, `cone_passes`).
var _braces := RagdollBraces.new()
# The instance id of the last skeleton found to have every bone `BODIES` names.
var _fitting := 0


func _ready() -> void:
	if model != null and not model.rig_changed.is_connected(_on_rig_changed):
		model.rig_changed.connect(_on_rig_changed)
	if Engine.is_editor_hint() and editor_preview:
		_build()
	if not Engine.is_editor_hint():
		var pool := RagdollPool.instance(get_tree())
		if pool != null:
			pool.ask(self)


func _notification(what: int) -> void:
	# The bones live under the skeleton, not under this node: take them away with it, back to the
	# pool when the character is being freed.
	if what == NOTIFICATION_EXIT_TREE and RagdollRig.being_freed(self):
		RagdollRig.release(self)
	elif what == NOTIFICATION_PREDELETE:
		RagdollRig.clear(self)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _limp:
		_while_limp(delta)
	elif _blend <= 0.0 and pose_velocity:
		_sample_pose()


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _simulator == null or _limp or _blend <= 0.0:
		return
	_blend = maxf(_blend - delta / maxf(get_up_time, 0.001), 0.0)
	_simulator.influence = _blend
	if _blend <= 0.0:
		_end()


## True while the bones hold the skeleton (limp, or blending back to the animation).
func is_active() -> bool:
	return _simulator != null and _simulator.is_simulating_physics()


## True while the body is limp (from `start()` to `stop()`).
func is_limp() -> bool:
	return _limp


## The physical bone that moves `bone` (`&"pelvis"`, `&"Head"`, ...), or null. Asking makes the
## bones if they are not made yet.
func body(bone: StringName) -> PhysicalBone3D:
	_ensure_bones()
	return _bones.get(bone)


## How many physical bones the skeleton has (asking makes them if they are not made yet).
func body_count() -> int:
	_ensure_bones()
	return _bones.size()


## True once the bones are made (the first death, or something asked for one); asks for nothing.
func has_bones() -> bool:
	return not _bones.is_empty()


## The simulator that holds the bones (asking makes them if they are not made yet; null when the
## skeleton lacks the bones): `HitReaction` runs a flinch on some of them while the body lives and
## nothing else holds the skeleton.
func simulator() -> PhysicalBoneSimulator3D:
	_ensure_bones()
	return _simulator


## Where the body of `bone` is in the animated pose now, world space; and the nearest bone above
## it with a body (empty for the pelvis).
func animated_body(bone: StringName) -> Transform3D:
	return RagdollJoints.animated_body(model.skeleton(), _bones, bone)


func parent_body(bone: StringName) -> StringName:
	return _parent_body(model.skeleton(), bone) if model != null else &""


## The bones never collide with `other` (the player's own capsule, a vehicle it sits in).
func add_collision_exception(other: CollisionObject3D) -> void:
	if other != null and not _ignored.has(other):
		_ignored.append(other)


## True when a death may be a ragdoll now: there are bones, fewer than `max_active` lie limp and
## `viewer` (where the local camera is; `Vector3.INF` when nobody watches) is not farther than
## `ragdoll_range` from the hips. When it is false the character plays its death clip. It reads
## no camera itself: the range is a local level of detail, and the caller knows who watches.
func can_start(viewer := Vector3.INF) -> bool:
	if not _fits(model.skeleton() if model != null else null):
		return false
	if max_active > 0 and _counted >= max_active and not _counts:
		return false
	if ragdoll_range > 0.0 and viewer.is_finite() and is_inside_tree():
		if viewer.distance_to(hips()) > ragdoll_range:
			return false
	return true


## The ragdoll takes over from the pose on screen: each bone leaves with the velocity the
## animation gave it (or, with `pose_velocity` off, all with `velocity`), times `carry_velocity`.
## Returns false, and does nothing, when `can_start(viewer)` is false.
func start(velocity: Vector3 = Vector3.ZERO, viewer := Vector3.INF) -> bool:
	if not can_start(viewer):
		return false
	_ensure_bones()
	if _simulator == null:
		return false
	var clamped := RagdollJoints.clamped_world(
		model.skeleton() if model != null else null, _bones, _posed, joint_range
	)
	if _simulator.is_simulating_physics():
		_simulator.physical_bones_stop_simulation()
	if _braces.is_empty() and _braces.has_plan():
		_braces.remake()
	_simulator.influence = 1.0
	_simulator.active = true
	_simulator.physical_bones_start_simulation()
	for ignored in _ignored:
		if is_instance_valid(ignored):
			_simulator.physical_bones_add_collision_exception(ignored.get_rid())
	var from_pose := pose_velocity and _pose_ready()
	for key: StringName in _bones:
		var bone: PhysicalBone3D = _bones[key]
		# The animated pose, pushed inside the joints' limits.
		if clamped.has(key):
			bone.global_transform = clamped[key]
		bone.reset_physics_interpolation()
		bone.linear_velocity = velocity * carry_velocity
		bone.angular_velocity = Vector3.ZERO
		if from_pose:
			_give_pose_velocity(key, bone, velocity)
	_limp = true
	_blend = 1.0
	_since_start = 0.0
	_settled = false
	_count(true)
	_drawing = RagdollDrawing.place(_drawing, self)
	started.emit()
	return true


## The body stops being limp: the animation takes the skeleton back over `get_up_time` (at once
## with `blend` false, or with no get-up time).
func stop(blend: bool = true) -> void:
	if not _limp:
		return
	_limp = false
	_count(false)
	_pose.clear()
	if blend and get_up_time > 0.0:
		_blend = 1.0
	else:
		_end()


## Where the hips lie, in world space (the pelvis bone's body; before the bones are made, the
## skeleton's pelvis).
func hips() -> Vector3:
	var pelvis: PhysicalBone3D = _bones.get(&"pelvis")
	if pelvis != null:
		return pelvis.global_position
	var skeleton := model.skeleton() if model != null else null
	var index := skeleton.find_bone(&"pelvis") if skeleton != null else -1
	if index < 0:
		return Vector3.ZERO
	return (skeleton.global_transform * skeleton.get_bone_global_pose(index)).origin


## The way the ragdoll's chest faces, flat on the ground (a unit vector), or, lying face up or
## face down, the way its head points: the way a person getting up would face.
func facing() -> Vector3:
	var chest := body(&"spine_03")
	var pelvis := body(&"pelvis")
	if chest == null or pelvis == null or model == null or model.skeleton() == null:
		return Vector3.BACK
	var skeleton := model.skeleton()
	# The chest's forward: the model's forward (+Z) turned as the chest body turned from its rest.
	var rest := skeleton.global_basis * rest_body(&"spine_03").basis
	var forward := chest.global_basis * rest.inverse() * (skeleton.global_basis * Vector3.BACK)
	var flat := Vector3(forward.x, 0.0, forward.z)
	if flat.length() > 0.35:
		return flat.normalized()
	var along := chest.global_position - pelvis.global_position
	along.y = 0.0
	if along.length_squared() < 0.0001:
		return Vector3.BACK
	return along.normalized()


func _end() -> void:
	_blend = 0.0
	_count(false)
	if _simulator == null:
		return
	_simulator.physical_bones_stop_simulation()
	_simulator.active = false
	_simulator.influence = 1.0
	stopped.emit()


func _on_rig_changed(_rig: Node3D) -> void:
	_rebuild()


# Makes the bones again after a change, if they are made (in the editor, if they are shown).
func _rebuild() -> void:
	if not is_node_ready():
		return
	if _simulator != null or (Engine.is_editor_hint() and editor_preview):
		_build()


# Brings the bones the first time the game needs them, a set from the pool or else new ones (never
# in the editor: `editor_preview`).
func _ensure_bones() -> void:
	if _simulator == null and is_node_ready() and not Engine.is_editor_hint():
		if not RagdollRig.adopt(self):
			_build()


## Makes a set of bones on this skeleton for the `RagdollPool` and parks it there at once (the pool
## calls it in the frames after the level loads). False when it cannot: the character holds bones
## already, the skeleton lacks the rig's bones, or the pool keeps no more.
func make_spare() -> bool:
	if _simulator != null or Engine.is_editor_hint() or not is_node_ready():
		return false
	var pool := RagdollPool.instance(get_tree())
	if pool == null or not pool.has_room() or not _fits(model.skeleton() if model else null):
		return false
	_build()
	if pool.warmed:
		return RagdollRig.release(self)
	# The first set of the game also goes limp for no time and is taken back once, so the engine's
	# first-time work (the bodies' first simulation, a set's first move) is paid here, behind the
	# level's loading, and not by the first death: 1.3 ms of a browser's 2.5 (gdstudio #1022).
	pool.warmed = true
	_simulator.active = true
	_simulator.physical_bones_start_simulation()
	_simulator.physical_bones_stop_simulation()
	_simulator.active = false
	return RagdollRig.release(self) and RagdollRig.adopt(self) and RagdollRig.release(self)


# True when `skeleton` has every bone `BODIES` names.
func _fits(skeleton: Skeleton3D) -> bool:
	if skeleton == null or not skeleton.is_inside_tree():
		return false
	# Asked at every death (and twice at a first one): a skeleton that fitted once is not looked
	# through again.
	if skeleton.get_instance_id() == _fitting:
		return true
	if not RagdollJoints.fits(skeleton):
		return false
	_fitting = skeleton.get_instance_id()
	return true


# Takes the bones off the old skeleton (or this one) and makes them again on the model's skeleton.
func _build() -> void:
	RagdollRig.build(self)


# The extra joints are server joints between the bones' bodies: they go before the bodies do (a
# model swap deletes the skeleton and the bones with it), and come back with them.
func _hold_braces() -> void:
	_simulator.tree_exiting.connect(_free_braces)
	_simulator.tree_entered.connect(_brace_joints)


func _clear() -> void:
	RagdollRig.clear(self)


## Where the body of `bone_name` is in the rest pose, in the skeleton's space: its X axis along
## the bone (the twist axis of a cone joint), its Z axis on the bend axis (a hinge's axis), its
## middle halfway along its capsule.
func rest_body(bone_name: StringName) -> Transform3D:
	return RagdollJoints.rest_body(model.skeleton(), bone_name)


## The frame of a knee or an elbow in its body's frame: Z on `axis` (the bend, what a hinge turns
## about) and X along the bone (the body's X, made square to the axis), where its angle is zero.
static func hinge_frame(axis: Vector3) -> Basis:
	return RagdollJoints.hinge_frame(axis)


# The nearest bone above `bone` in the skeleton that has a body, or empty for the root.
func _parent_body(skeleton: Skeleton3D, bone: StringName) -> StringName:
	return RagdollJoints.parent_body(skeleton, _bones, bone)


func _apply_materials() -> void:
	RagdollRig.apply_materials(self)


# The extra joints (`hinge_passes`, `cone_passes`): Jolt's project-wide solver steps are too few
# for a light limb under a falling trunk, so each joint is made again between the same bones
# (`RagdollBraces`, docs/engines/godot/ragdoll.md#limits).
func _brace_joints() -> void:
	RagdollRig.brace_joints(self)


func _free_braces() -> void:
	_braces.free_all()


## How many hinges hold the elbows and knees now, the bones' own and the extra ones.
func hinge_count() -> int:
	_ensure_bones()
	return RagdollJoints.joint_count(_bones, &"hinge") + _braces.hinges


## How many cones hold the shoulders, hips, spine, neck, wrists and ankles now, the bones' own and
## the extra ones.
func cone_count() -> int:
	_ensure_bones()
	return RagdollJoints.joint_count(_bones, &"cone") + _braces.cones


# --- the animated pose: its velocity and its place inside the limits ---


func _pose_ready() -> bool:
	return _pose.is_ready()


# Reads where every bone is in the pose the animation has now (the bodies need not exist yet).
func _sample_pose() -> void:
	var skeleton := model.skeleton() if model != null else null
	if skeleton != null and skeleton.is_inside_tree():
		_pose.sample(skeleton)


# The velocity of the body: its motion in the pose over the last tick plus the character's
# `velocity` (#1343); past 40 m/s the sample is a jump of the pose and the character's stays.
func _give_pose_velocity(key: StringName, bone: PhysicalBone3D, velocity: Vector3) -> void:
	var step := 1.0 / maxf(float(Engine.physics_ticks_per_second), 1.0)
	var moved := _pose.body_velocity(key, bone.body_offset, step, MAX_POSE_SPEED)
	if not moved.is_empty():
		bone.linear_velocity = (moved[0] + velocity) * carry_velocity
		if moved[1] != Vector3.ZERO:
			bone.angular_velocity = moved[1] * carry_velocity


## `turn` (a turn from the pose a joint was made in, in its frame) held inside the joint's limits:
## a cone's swing and twist cut to their spans, a hinge's turn kept to its axis and its range.
func inside_limits(entry: Dictionary, turn: Basis) -> Basis:
	return RagdollJoints.inside_limits(entry, turn, joint_range)


# --- while limp ---


func _while_limp(delta: float) -> void:
	_since_start += delta
	if _since_start <= relax_time and relax_gravity > 0.0:
		for key: StringName in RELAXED:
			var bone: PhysicalBone3D = _bones[key]
			bone.apply_central_impulse(
				Vector3.DOWN * bone.mass * relax_gravity * float(RELAXED[key]) * delta
			)
	if _since_start >= brace_time and not _braces.is_empty():
		_free_braces()
	if not _settled and _since_start >= settle_time and _all_asleep():
		_settled = true
		_count(false)
		settled.emit()


func _all_asleep() -> bool:
	for bone: PhysicalBone3D in _bones.values():
		if not PhysicsServer3D.body_get_state(bone.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING):
			return false
	return true


## True when every bone fell asleep `settle_time` seconds after the death (Jolt).
func is_settled() -> bool:
	return _settled


# Keeps `_counted` right: this ragdoll counts toward `max_active` from `start()` until it stops,
# settles or is taken away.
func _count(on: bool) -> void:
	if on and not _counts:
		_counts = true
		_counted += 1
	elif not on and _counts:
		_counts = false
		_counted -= 1


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if model == null:
		warnings.append("Set `model` to the CharacterModel that holds the character.")
	elif model.skeleton() != null and not _fits(model.skeleton()):
		warnings.append("The model's skeleton lacks the universal rig's bones the ragdoll needs.")
	return warnings
