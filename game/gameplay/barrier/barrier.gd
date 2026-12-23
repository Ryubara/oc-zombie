class_name Barrier
extends StaticBody3D
## A window boarded up with planks: each plank is a `StaticBody3D` child with a `Health` child
## that takes the hits. Zombies adjacent to the planks chew them (`AiChewBarrier`, one task per
## adjacent zombie, assigned here); a plank that dies is freed and kept in a graveyard, and when
## the last plank goes the window is open (`opened`). A character boards it up again at the
## `Interactable` ("Board up"): the most recently broken plank comes back at its place, or the
## most damaged one is healed whole, and the repair pays the run's points — capped per window,
## the cap rising with the round — and says the repair's sound at the barrier (the run's audio
## listener).
##
## The chews say their gnaw through the same listener: a hit on a plank that is not the player's
## shot ticks the gnaw's clock — one gnaw per `BITE_SOUND_EVERY` seconds, the first at once — so
## the clock and the group lookup ride here, for the task that deals the chews is a brain script
## and may not name the tree's groups.
##
## The planks are the scene's `StaticBody3D` children with a `Health` child, in order, the first
## the one chewed next (bottom plank first). A player's own shot does not harm a plank (it is
## healed back; a shot that would kill it still breaks it). The root carries no collision: the
## planks are what stands in the way, and the window is passable once they are gone.
##
## Online (its `NetEntity` child): one byte, the plank count, the Target's pattern. The kind byte
## waits for `net_entity.gd` to learn `barrier`, so until then the barrier is dormant online.

## The last plank went: the window is open.
signal opened

## The seconds between two gnaw sounds: the chew clip is a burst of bites about a second long, so
## a gnaw per second keeps the chewing on while the zombie is at the plank.
const BITE_SOUND_EVERY := 1.0

@export_group("Planks")
## What each plank's `Health` holds.
@export_range(1.0, 10000.0, 5.0) var plank_health := 100.0
## One plank's size (thickness, height, length): the scene's planks and a restored one share it.
@export var plank_size := Vector3(0.12, 0.6, 3.0)

@export_group("Chew")
## What a chew takes off a plank each second.
@export_range(1.0, 500.0, 5.0, "suffix:/s") var chew_rate := 25.0
## How close a zombie must be (on the ground plane) to chew.
@export_range(0.5, 10.0, 0.25, "suffix:m") var chew_range := 2.5

@export_group("Repair")
## What one board-up pays, in points.
@export_range(0, 9999, 5, "suffix:points") var repair_reward := 10
## The repairs one window pays before the round: the base, plus `repair_cap_step` a round.
@export_range(0, 999) var repair_cap_base := 6
## How many repairs a window gains per round.
@export_range(0.0, 10.0, 0.1) var repair_cap_step := 0.5
## One repair window, in seconds.
@export_range(1.0, 300.0, 1.0, "suffix:s") var repair_window_seconds := 30.0

## The living planks, in order: the first is the one chewed next.
var _planks: Array[Node3D] = []
## The broken planks, most recent last: `{index, y}` of the place each came from.
var _graveyard: Array[Dictionary] = []
## The zombies near the planks, kept by the sensor's signals (no query a tick).
var _chewers: Array[AiCharacter] = []
var _repair_paid := 0
var _window_left := 0.0
## The clock down to the next gnaw (0: the next chew's bite sounds it).
var _bite_clock := 0.0
# The barrier's place in an online game (its `NetEntity` child), or null.
var _net: NetEntity


func _ready() -> void:
	_collect_planks()
	for plank in _planks:
		_wire_plank(plank)
	_apply_plank_size()
	_update_sensor()
	var usable := _interactable()
	if usable != null:
		usable.interacted.connect(_on_board_up)
	_update_repair_usable()
	_net = NetEntity.of(self)
	if _net != null:
		_net.serve(net_write, net_read, func(_role: NetEntity.Role) -> void: pass)


func _physics_process(delta: float) -> void:
	if _window_left > 0.0:
		_window_left = maxf(_window_left - delta, 0.0)
	_assign_chewers()


## True while the barrier holds planks: the window is boarded.
func is_boarded() -> bool:
	return not _planks.is_empty()


## The plank chewed next (the first in order), or null when the window is open.
func front_plank() -> Node3D:
	return _planks[0] if not _planks.is_empty() else null


## How many planks the barrier holds.
func plank_count() -> int:
	return _planks.size()


# The planks: the `StaticBody3D` children that carry a `Health`, in scene order.
func _collect_planks() -> void:
	_planks.clear()
	for child in get_children():
		var plank := child as StaticBody3D
		if plank != null and Health.of(plank) != null:
			_planks.append(plank)


# Puts the planks' meshes and shapes on `plank_size` (each barrier has its own copies: they are
# local to the scene) and gives a restored plank the same look.
func _apply_plank_size() -> void:
	for plank in _planks:
		_shape_plank(plank)


func _shape_plank(plank: Node3D) -> void:
	var mesh := plank.get_node_or_null("Mesh") as MeshInstance3D
	var shape := plank.get_node_or_null("Shape") as CollisionShape3D
	if mesh != null:
		var box := mesh.mesh as BoxMesh
		if box != null:
			box.size = plank_size
	if shape != null:
		var box_shape := shape.shape as BoxShape3D
		if box_shape != null:
			box_shape.size = plank_size


# --- Chewing ---


# The sensor's watch: a zombie in, a zombie out.
func _update_sensor() -> void:
	var sensor := get_node_or_null("ChewSensor") as Area3D
	if sensor == null:
		return
	sensor.collision_mask = PhysicsLayers.CHARACTER_SENSOR_MASK
	sensor.monitoring = true
	var ball := sensor.get_node_or_null("SensorShape") as CollisionShape3D
	if ball != null:
		(ball.shape as SphereShape3D).radius = maxf(chew_range, 0.01)
	if not sensor.body_entered.is_connected(_on_chewer_entered):
		sensor.body_entered.connect(_on_chewer_entered)
	if not sensor.body_exited.is_connected(_on_chewer_exited):
		sensor.body_exited.connect(_on_chewer_exited)


func _on_chewer_entered(body: Node3D) -> void:
	var zombie := body as AiCharacter
	if zombie != null and not _chewers.has(zombie):
		_chewers.append(zombie)


func _on_chewer_exited(body: Node3D) -> void:
	var zombie := body as AiCharacter
	_chewers.erase(zombie)


# One chew task per nearby zombie: the barrier assigns it, and the runner keeps one (the task's
# id merges), so the scan looks for the zombie's own runner before assigning again.
func _assign_chewers() -> void:
	if _planks.is_empty():
		return
	for zombie in _chewers:
		if not is_instance_valid(zombie):
			continue
		var body := zombie as Node3D
		if body == null:
			continue
		var here := body.global_position - global_position
		here.y = 0.0
		if here.length() > chew_range:
			continue
		var runner := _runner_of(zombie)
		if runner == null or _has_chew_task(runner):
			continue
		var task := AiChewBarrier.new()
		task.target = self
		runner.assign(task, self)


# The zombie's task runner, or null (a character without tasks chews nothing).
static func _runner_of(zombie: AiCharacter) -> AiTaskRunner:
	var tasks := zombie.task_runner as AiTasks
	return tasks.runner if tasks != null else null


# True when the runner already holds (running, queued or deferred) a chew task for this
# barrier: assigning again would merge into it (or churn a copy), so the scan is the guard.
func _has_chew_task(runner: AiTaskRunner) -> bool:
	var every: Array[AiTask] = []
	if runner.active != null:
		every.append(runner.active)
	every.append_array(runner.queued(AiTask.Layer.ROUTINE))
	every.append_array(runner.deferred())
	for task in every:
		if task.id == &"chew_barrier" and task.target == self:
			return true
	return false


# --- Repair ---


# One "Board up": a broken plank comes back at its place, or the most damaged one is healed
# whole; the repair pays while the window's cap (base plus step a round) holds.
func _on_board_up(_by: Node3D) -> void:
	if _graveyard.is_empty() and not _any_hurt():
		return
	if _window_left <= 0.0:
		_window_left = repair_window_seconds
		_repair_paid = 0
	if _graveyard.is_empty():
		var hurt := _most_damaged()
		if hurt != null:
			var health := Health.of(hurt)
			if health != null:
				health.heal(health.max_value)
	else:
		_restore(_graveyard.pop_back())
	var manager := _manager()
	if manager != null and _repair_paid < _repair_cap(manager.round):
		_repair_paid += 1
		manager.add_points(repair_reward)
	_update_repair_usable()
	_report()
	_sound_the_repair()


# Makes the broken plank at the graveyard entry come back, at its place in the stack: the order
# is by height again, so the plank chewed next is the one that stands lowest.
func _restore(entry: Dictionary) -> void:
	var plank := _make_plank(float(entry["y"]))
	if plank == null:
		return
	var index := clampi(int(entry["index"]), 0, _planks.size())
	_planks.insert(index, plank)
	_planks.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.position.y < b.position.y)
	_shape_plank(plank)
	_wire_plank(plank)


# A plank node in code: the body, its mesh and shape, and the `Health` that takes the hits.
func _make_plank(at_y: float) -> Node3D:
	var plank := StaticBody3D.new()
	plank.name = "RestoredPlank%d" % plank.get_instance_id()
	plank.collision_layer = PhysicsLayers.WORLD
	plank.position = Vector3(0.0, at_y, 0.0)
	add_child(plank)
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.mesh = BoxMesh.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.55, 0.38, 0.22, 1)
	mesh.material_override = material
	plank.add_child(mesh)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	shape.shape = BoxShape3D.new()
	plank.add_child(shape)
	plank.add_child(Health.new())
	return plank


# One plank's health: its maximum, and the wires the barrier reads (a hit, a change, the death).
func _wire_plank(plank: Node3D) -> void:
	var health := Health.of(plank)
	if health == null:
		return
	health.max_value = plank_health
	health.hit_taken.connect(_on_plank_hit.bind(plank))
	health.changed.connect(_on_plank_changed)
	health.died.connect(_on_plank_died.bind(plank))


# A plank's health moved: the "Board up" comes and goes with whether anything needs boarding.
func _on_plank_changed(_value: float, _max_value: float) -> void:
	_update_repair_usable()


# The plank with the least health left (null: none is carried).
func _most_damaged() -> Node3D:
	var worst: Node3D = null
	var worst_share := 2.0
	for plank in _planks:
		var health := Health.of(plank)
		if health == null:
			continue
		var share := health.fraction()
		if share < worst_share:
			worst_share = share
			worst = plank
	return worst


func _any_hurt() -> bool:
	for plank in _planks:
		var health := Health.of(plank)
		if health != null and health.value < health.max_value:
			return true
	return false


# The repairs one window pays at `round_number`: the base, plus step a round, floored.
func _repair_cap(round_number: int) -> int:
	return repair_cap_base + floori(repair_cap_step * round_number)


# The "Board up" is on while there is something to board: a broken plank to bring back, or a
# hurt plank to heal. An open window with nothing in the graveyard stays shut.
func _update_repair_usable() -> void:
	var usable := _interactable()
	if usable == null:
		return
	usable.enabled = (not _graveyard.is_empty()) or _any_hurt()


# --- Hits ---


# A plank's health was hit: a player's own shot does not harm the board-up (it is healed back);
# a shot that would kill it still breaks it (the death said before the heal could). A hit that
# is not the player's shot — a chew — ticks the gnaw's clock: its bite is the damage over the
# chew rate, the task's own share of a second.
func _on_plank_hit(hit: HitRecord, plank: Node3D) -> void:
	var source := hit.source
	if source == null:
		return
	if not source.is_in_group(Player.GROUP):
		_gnaw(hit.damage / chew_rate)
		return
	var health := Health.of(plank)
	if health != null and not health.is_dead():
		health.heal(hit.damage)


# A plank died (its `Health` says `died(hit)`): it is freed and its place kept, for the next
# board-up to bring it back.
func _on_plank_died(_hit: HitRecord, plank: Node3D) -> void:
	var index := _planks.find(plank)
	if index < 0:
		return
	_planks.remove_at(index)
	_graveyard.append({"index": index, "y": plank.position.y})
	plank.queue_free()
	_update_repair_usable()
	if _planks.is_empty():
		opened.emit()
	_report()


# --- Online (NetEntity) ---


## The state: u8 the plank count. 1 byte; the planks' health is each peer's own (a chew is local).
func net_write(_at_tick: int) -> PackedByteArray:
	return PackedByteArray([clampi(_planks.size(), 0, 255)])


## On a client: the server's barrier holds `state`'s planks — break from the front, or bring the
## graveyard's back, to match (false for a state that is not a barrier's).
func net_read(state: PackedByteArray, _at_tick: int) -> bool:
	if state.size() != 1:
		return false
	var count := state[0]
	while _planks.size() > count:
		_on_plank_died(null, _planks[0])
	while _planks.size() < count:
		if not _graveyard.is_empty():
			_restore(_graveyard.pop_back())
		else:
			var top := 0.0
			for plank in _planks:
				top = maxf(top, plank.position.y)
			_restore({"index": _planks.size(), "y": top + plank_size.y})
	return true


# The server's barrier says each change; a client's and an offline one say nothing.
func _report() -> void:
	if _net != null:
		_net.report()


func _interactable() -> Interactable:
	return get_node_or_null("Interactable") as Interactable


# The run's economy, found by its group; null when no run owns points yet.
func _manager() -> RoundManager:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group(&"rounds") as RoundManager


# The repair's sound at the barrier: the run's listener, found by its group the way the economy
# above is. One burst per board-up that boards; null in a test arena, and the listener stays
# silent outside the run scene, so the sound rides the run alone.
func _sound_the_repair() -> void:
	if not is_inside_tree():
		return
	var audio := get_tree().get_first_node_in_group(RunAudio.LISTENER_GROUP) as RunAudio
	if audio != null:
		audio.play_repair(global_position)


# One gnaw per bite interval, the first at once: the clock only ticks with the bites, so a chew
# that stops is silent again, and the listener stays dark outside the run scene (its gate lives
# in `_play_at`, however the feature calls it).
func _gnaw(bite: float) -> void:
	if _bite_clock > 0.0:
		_bite_clock -= bite
		return
	_bite_clock = BITE_SOUND_EVERY
	_sound_the_chew()


# The gnaw at the barrier: the run's listener, found by its group the way the repair's is.
func _sound_the_chew() -> void:
	if not is_inside_tree():
		return
	var audio := get_tree().get_first_node_in_group(RunAudio.LISTENER_GROUP) as RunAudio
	if audio != null:
		audio.play_chew(global_position)
