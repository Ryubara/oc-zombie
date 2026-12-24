class_name HudHitNumbers
extends Control
## The run's combat feedback: a damage number floating where a hit lands, and the points the
## fight pays popping at the kill — the Cold War Zombies feel in the HUD's own look.
##
## It is an overlay, not a region part: a number belongs where its hit is, wherever that falls on
## the screen, so it sits full-screen under the `Hud`'s root (last, over the regions) and every
## control in it ignores the mouse like every other control under the root. It is not a
## `HudWidget` on purpose: the parts the `Hud` stacks, moves for the touch layout and counts are
## the HUD's cards and rows; this is weather — pooled, transient, out of the way.
##
## The wiring is the `RunAudio`'s, adopted the same way (deferred, group-found, run-scene gated,
## `is_connected` guards so a pooled body is wired once per life): the spawner's `spawned` wires
## each zombie's `Health.damaged` and the body's `died`; the manager's `points_changed` reads the
## earn. The feedback mirrors the economy's rules without touching them:
## - a hit that takes health says a damage number at the hit's own point — a blow with no point
##   (a melee) says it at the body's chest;
## - a death erases the zombie's pending hits (the economy's rule: a killing blow pays the kill,
##   not the hit) and sets the kill's place, gated on the manager's own payment window (the round
##   running, zombies left in it) read before the driver reports, so a popup only ever shows what
##   the run was actually paid;
## - the popups show the points the run really gained (`points_changed`'s delta, the hit's reward
##   tick and the kill's reward pop alike), and a spend is silent. The numbers are the economy's,
##   never this layer's: a balance change moves both together.
##
## The rendering is pooled and capped: `POOL_SIZE` labels made once at `_ready` (hidden; no
## per-hit node churn — the web build's Compatibility renderer draws them cheap), each floating
## up and fading over its life, the oldest recycled when the pool is full. World to screen is the
## viewport camera's projection into the HUD's scaled root; a hit behind the camera says no
## number.

## A damage number was said: `amount` the damage the hit took, `at` its world place.
signal damage_shown(amount: float, at: Vector3)
## Points were paid and popped: `amount` the points the run gained, `at` the world place.
signal points_shown(amount: int, at: Vector3)

## The group the round manager joins in its `_ready` (the data contract's name).
const MANAGER_GROUP := &"rounds"
## The group the `ZombieSpawner` joins in its `_ready`.
const SPAWNER_GROUP := &"zombie_spawner"
## The most numbers on screen at once: the pool's size, made once at `_ready`; the oldest is
## recycled when it is full.
const POOL_SIZE := 20
## How long a damage number lives, and a points popup's, in seconds.
const DAMAGE_SECONDS := 0.7
const POINTS_SECONDS := 0.9
## How far a number rises over its life, in HUD-root pixels (the HUD's scale carries it to the
## screen, so the rise reads the same on a phone and a desktop).
const RISE := 26.0
## The points popups' gold: the theme's own buy gold, so the two read as one family.
const POINTS_COLOR := Color(0.98, 0.76, 0.3)
## The most hits waiting on the points their flush pays: a cap on the queue, far above any fight
## (the alive cap is 24); the oldest is dropped past it.
const QUEUE_CAP := 64
## The chest a blow with no point says its number at, metres up the body (the kills' own
## convention).
const CHEST_HEIGHT := 1.3

var _manager: RoundManager
var _spawner: AiSpawner
## The points total the last `points_changed` said: the delta from it is what the run gained.
var _last_points := 0
## The kill's place, waiting on the points the manager pays for it (`Vector3.INF`: none waiting).
var _pending_points := Vector3.INF
## The hits waiting on the points their flush pays: the body and its place, in the order they
## landed (the economy's pending mark, mirrored).
var _hit_who: Array[AiCharacter] = []
var _hit_at: Array[Vector3] = []
var _pool: Array[Label] = []
var _active: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for _i in POOL_SIZE:
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.theme_type_variation = &"HudNumber"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.visible = false
		add_child(label)
		_pool.append(label)
	if Engine.is_editor_hint():
		return
	# Deferred: a sibling the scene adds after this one joins its group a beat later.
	_adopt.call_deferred()
	set_process(false)


func _physics_process(_delta: float) -> void:
	if _manager == null or _spawner == null:
		_adopt()


## The two adoptions, each looked for again while it is missing: the manager's `points_changed`
## and the spawner's per-zombie wiring. Outside the run scene the overlay stays dark, like the
## listener and the driver.
func _adopt() -> void:
	if not ZombieDriver.is_run_scene(self):
		return
	if _manager == null or not is_instance_valid(_manager):
		_manager = null
		for node in get_tree().get_nodes_in_group(MANAGER_GROUP):
			var found := node as RoundManager
			if found != null:
				_manager = found
				_last_points = found.points
				if not found.points_changed.is_connected(_on_points_changed):
					found.points_changed.connect(_on_points_changed)
				break
	if _spawner == null or not is_instance_valid(_spawner):
		_spawner = null
		var found_spawners := get_tree().get_nodes_in_group(SPAWNER_GROUP)
		_spawner = found_spawners[0] as AiSpawner if not found_spawners.is_empty() else null
		if _spawner != null and not _spawner.spawned.is_connected(_on_zombie_spawned):
			_spawner.spawned.connect(_on_zombie_spawned)


## Wires one zombie's feedback (the spawner's `spawned` calls it; a capture or a test that stands
## a character up itself calls it too). A pooled body is wired once per life: the `is_connected`
## guards, the listener's own pattern.
func wire(character: AiCharacter) -> void:
	var health := Health.of(character)
	if health == null:
		return
	if not health.damaged.is_connected(_on_zombie_damaged.bind(character)):
		health.damaged.connect(_on_zombie_damaged.bind(character))
	if not character.died.is_connected(_on_zombie_died.bind(character)):
		character.died.connect(_on_zombie_died.bind(character))


## A zombie is out (the pool reuses bodies): wire its feedback.
func _on_zombie_spawned(character: AiCharacter) -> void:
	wire(character)


## A hit took health off the zombie: the damage number at the hit's place, and the hit waiting on
## the points its flush pays — the economy's pending mark, mirrored (a death erases it).
func _on_zombie_damaged(amount: float, hit: HitRecord, character: AiCharacter) -> void:
	var at := _hit_spot(hit, character)
	_hit_who.append(character)
	_hit_at.append(at)
	while _hit_who.size() > QUEUE_CAP:
		_hit_who.pop_front()
		_hit_at.pop_front()
	spawn_damage(at, amount)


## The zombie died: the economy's rule mirrored — the death erases its pending hits (a killing
## blow pays the kill, not the hit), and the erased hit's place is the kill's place. The manager's
## payment window is read here, before the driver reports (its own `died` wiring lands last), so
## the popup waits on the points the run is actually paid.
func _on_zombie_died(character: AiCharacter) -> void:
	var at := character.global_position + Vector3.UP * CHEST_HEIGHT
	for index in range(_hit_who.size() - 1, -1, -1):
		if _hit_who[index] == character:
			at = _hit_at[index]
			_hit_who.remove_at(index)
			_hit_at.remove_at(index)
	if _manager != null and is_instance_valid(_manager):
		if _manager.round >= 1 and _manager.zombies_remaining > 0:
			_pending_points = at


## The points total changed: the delta from the last one is what the run gained (a spend is a
## delta down — silent). A gain pops where the fight said: the waiting kill's place, else the
## oldest hit still waiting on its flush.
func _on_points_changed(total: int) -> void:
	var delta := total - _last_points
	_last_points = total
	if delta <= 0:
		return
	if _pending_points.is_finite():
		var at := _pending_points
		_pending_points = Vector3.INF
		spawn_points(at, delta)
	elif not _hit_at.is_empty():
		# The oldest hit waiting on its flush says the tick; its mark goes with it (the two
		# queues are one queue: they are appended and taken in step).
		_hit_who.pop_front()
		spawn_points(_hit_at.pop_front(), delta)


## Where a hit's number belongs: the hit's own point, or — a blow with no point, or one the
## network could not carry — the body's chest.
func _hit_spot(hit: HitRecord, character: AiCharacter) -> Vector3:
	if hit != null and hit.point.is_finite():
		return hit.point
	return character.global_position + Vector3.UP * CHEST_HEIGHT


## Says a damage number at `at` (world metres): the damage the hit took, floating and fading.
func spawn_damage(at: Vector3, amount: float) -> void:
	damage_shown.emit(amount, at)
	_spawn(at, str(roundi(amount)), DAMAGE_SECONDS, Color.WHITE)


## Says a points popup at `at` (world metres): the points the run gained, in the theme's gold.
func spawn_points(at: Vector3, amount: int) -> void:
	points_shown.emit(amount, at)
	_spawn(at, "+%d" % amount, POINTS_SECONDS, POINTS_COLOR)


## Takes a label from the pool (recycling the oldest when it is full) and sets it floating from
## the hit's place. A place with no screen projection (behind the camera) says no number.
func _spawn(at: Vector3, text: String, life: float, color: Color) -> void:
	var center := _project(at)
	if not center.is_finite():
		return
	var label := _take()
	if label == null:
		return
	label.text = text
	label.visible = true
	label.reset_size()
	label.position = (
		center - label.size * 0.5 + Vector2(randf_range(-8.0, 8.0), randf_range(-4.0, 0.0))
	)
	var entry := {"label": label, "age": 0.0, "life": life, "from": label.position, "color": color}
	_active.append(entry)
	set_process(true)


## A free label of the pool: the oldest active one when the pool is full (the newest numbers are
## the ones worth watching), else the first hidden one.
func _take() -> Label:
	if _active.size() >= POOL_SIZE:
		var oldest: Dictionary = _active.pop_front()
		(oldest["label"] as Label).visible = false
	for label in _pool:
		if not label.visible:
			return label
	return null


func _process(delta: float) -> void:
	for index in range(_active.size() - 1, -1, -1):
		var entry: Dictionary = _active[index]
		var age := float(entry["age"]) + delta
		entry["age"] = age
		var share := age / float(entry["life"])
		var label: Label = entry["label"]
		if share >= 1.0:
			label.visible = false
			_active.remove_at(index)
			continue
		var from: Vector2 = entry["from"]
		label.position = from + Vector2.UP * RISE * _ease_out(share)
		var color: Color = entry["color"]
		color.a = 1.0 if share < 0.55 else 1.0 - (share - 0.55) / 0.45
		label.modulate = color
	if _active.is_empty():
		set_process(false)


## The hit's place in the HUD root's own pixels, or `Vector2(INF, INF)` when there is no place
## for it (no camera yet, or the hit behind the camera). The root is scaled for the phone's text
## (the `Hud`'s `fit()`), so the screen's pixels are divided by the scale.
func _project(at: Vector3) -> Vector2:
	var grow := 1.0
	var parent := get_parent() as Control
	if parent != null:
		grow = maxf(parent.scale.x, 0.001)
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.is_position_behind(at):
		return Vector2.INF
	return camera.unproject_position(at) / grow


## The rise's easing: quick off the mark, settling at the end of the life.
static func _ease_out(share: float) -> float:
	return 1.0 - (1.0 - share) * (1.0 - share)
