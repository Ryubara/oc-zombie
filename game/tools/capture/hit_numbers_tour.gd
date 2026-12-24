## Films the combat feedback mid-combat on Cinderfield, at the phone's size: round 1's horde walks
## in from the four markers and the player puts it down with scripted rifle hits (the weapon's own
## record, the way `cinderfield_rounds` gives them) — every hit that does not kill says a damage
## number at the bone it landed on and ticks the points the hit pays when the flush runs; every
## killing blow says the number and pops the points the kill paid at the place it landed. The
## HUD's points counter climbs with it. The player is invulnerable: the feedback is the proof,
## not the surviving.
##
## The beats count in the clock's seconds, not ticks (Movie Maker runs six physics ticks in each
## rendered frame at ten a second). A non-lethal beat every `HIT_GAP` seconds, a killing one every
## `KILL_EVERY` seconds, from `ACTION_START` to `ACTION_END`: the damage under a non-lethal hit is
## read off the zombie's health (a slice of what is left), the killing one over it — the clip shows
## the same numbers whatever the balance sweep sets the health to.
##
## The window opens after round 1's grace (the manager holds the first round's spawns
## `ROUND_ONE_GRACE` seconds after it starts) and reaches past it: the round's horde shambles in
## at the round's speed, so the beats wait for the walk-in and the reach covers the markers' band.
##
## The rig's camera keeps the spawn's look state, so the clip is filmed by a free camera of this
## script's own (the `cinderfield_rounds` rig): set at the fight spot looking west at the windows
## the horde comes through.
##
## Record it with Movie Maker through the kit:
## `gds capture frames --project game --scene res://tools/capture/hit_numbers_tour.tscn`
## with `--seconds 30`.
## It lives in tools/, which the export leaves out, and nothing in the game refers to it.
extends Node

const MAIN := "res://main.tscn"
const PHONE := Vector2i(844, 390)
const SETTLE := 0.8
## Where the player fights, in Cinderfield's metres: the hall's west side, facing the windows
## (the `cinderfield_rounds` fight spot, proven to have the horde in range).
const STAND := Vector3(-6.0, 0.0, -11.0)
const YAW := -PI / 2.0
## The action window and its cadence. The window opens after the grace holds round 1's spawns.
const ACTION_START := 8.5
const ACTION_END := 26.0
const HIT_GAP := 0.7
const KILL_EVERY := 2.8
## The reach a hit takes: the nearest live zombie within this many metres of the player — wide
## enough to catch the horde as it shambles in from the markers at the round's slow speed.
const RANGE := 22.0
const END := 30.0
const RIFLE := "res://gameplay/weapon/rifle.tres"

var _clock := 0.0
var _last_hit := -999.0
var _last_kill := -999.0
var _main: Node
var _player: Player
var _cf: Node3D
var _spawner: AiSpawner
var _manager: RoundManager
var _camera: Camera3D


func _ready() -> void:
	get_window().size = PHONE
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	_player = _main.get_node("PlayerRig/Player")
	_cf = _main.get_node("World/Cinderfield")
	for node: Node in _main.get_tree().get_nodes_in_group(&"zombie_spawner"):
		_spawner = node as AiSpawner
	for node: Node in _main.get_tree().get_nodes_in_group(&"rounds"):
		_manager = node as RoundManager
	_make_camera()


## The free camera of the clip: the rig's host stops steering (the rig's camera keeps the
## spawn's frozen look state otherwise) and this one becomes current.
func _make_camera() -> void:
	var host: Node = _main.get_node_or_null("PlayerRig/Camera/PhantomCameraHost")
	if host != null:
		host.process_mode = Node.PROCESS_MODE_DISABLED
	_camera = Camera3D.new()
	_camera.name = "ViewCamera"
	_camera.fov = 70.0
	add_child(_camera)


## Sets the camera looking `facing` radians (0 is +Z, the way the model looks) from in front of
## the player's head at `spot`, at eye height: a camera at the player would film the inside of
## the head — it sits a stride ahead of it instead, looking on.
func _set_camera(spot: Vector3, facing: float) -> void:
	var forward := Vector3(sin(facing), 0.0, cos(facing))
	_camera.global_position = (_cf.to_global(spot) + Vector3.UP * 1.6 + forward * 0.6)
	_camera.look_at(_camera.global_position + forward * 5.0, Vector3.UP)
	_camera.make_current()


func _physics_process(delta: float) -> void:
	var was := _clock
	_clock += delta
	if _crossed(was, SETTLE):
		_player.teleport(_cf.to_global(STAND), YAW)
		Health.of(_player).invulnerable = true
		_set_camera(STAND, YAW)
	if _clock >= ACTION_START and _clock < ACTION_END:
		if _clock - _last_kill >= KILL_EVERY:
			if _shoot_nearest(true):
				_last_kill = _clock
		elif _clock - _last_hit >= HIT_GAP:
			if _shoot_nearest(false):
				_last_hit = _clock
	if _clock >= END:
		_finish.call_deferred()


func _crossed(was: float, at: float) -> bool:
	return was < at and _clock >= at


## The nearest zombie not already down, within the reach.
func _nearest_live() -> AiCharacter:
	var best: AiCharacter = null
	var best_distance := INF
	for zombie: AiCharacter in _spawner.alive:
		if zombie.is_dead():
			continue
		var distance := zombie.global_position.distance_to(_player.global_position)
		if distance < best_distance:
			best = zombie
			best_distance = distance
	if best != null and best_distance <= RANGE:
		return best
	return null


## Gives the nearest zombie the record a rifle round makes on its spine, from the player's eye:
## `lethal` over its health, a slice of what is left under it (never more than 30) — so the clip
## shows damage numbers and points popups whatever the balance sets the health to. False when
## there is nothing in reach to hit.
func _shoot_nearest(lethal: bool) -> bool:
	var zombie := _nearest_live()
	if zombie == null:
		return false
	var health := Health.of(zombie)
	var damage := 500.0
	if health != null:
		damage = health.value + 50.0 if lethal else minf(30.0, health.value - 5.0)
		if damage <= 0.0:
			return false
	var skeleton := zombie.model.skeleton() if zombie.model != null else null
	var bone := &"spine_03"
	var point := zombie.global_position + Vector3.UP * 1.3
	if skeleton != null:
		point = (
			skeleton.global_transform
			* skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin
		)
	var eye := _player.global_position + Vector3.UP * 1.5
	var along := (point - eye).normalized()
	zombie.take_hit(HitRecord.shot(damage, &"", bone, point, along, load(RIFLE).impulse, _player))
	return true


## Stops the sounds and gives the mixer a few frames to let go of them before the capture quits
## (a voice still playing at exit is reported as a leak).
func _finish() -> void:
	set_physics_process(false)
	AudioSettings.stop_players(get_tree().root)
	AudioSettings.drain_mixer()
	get_tree().quit()
