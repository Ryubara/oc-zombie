## The round loop end to end on Cinderfield, at the phone's size: round 1's six zombies walk in
## from the four markers, the player puts them down with scripted rifle hits (the weapon's own
## record, 500 wounds a shot, on the bone the hit finds — the way `kill_tour` gives them), the
## beat runs, round 2 starts by itself and its zombies walk in; the HUD's round and points climb
## with it. At the end the player buys the Ridgeway Carbine off the hall's wall-buy for the points
## the kills paid (a top-up guarantees the purse; the spend is the spot's own). The player is
## invulnerable: the loop is the proof, not the surviving.
##
## The rig's camera keeps the spawn's look state (teleport cuts its position but not its
## orientation), so the clip is filmed by a free camera of this script's own: set at the fight
## spot looking west at the windows the horde comes through (facing -PI/2 is -X, the way
## `Character.facing` reads), then behind the player at the buy spot looking south over the
## shoulder at the wall the Carbine hangs on (facing 0 is +Z — the way the interactor's cone reads
## too, which is why the buy stands there).
##
## The beats count in the clock's seconds, not ticks: Movie Maker runs six physics ticks in each
## rendered frame at ten a second, so a tick count would run the clip six times too fast.
##
## Record it with Movie Maker through the kit:
## `gds capture frames --project game --scene res://tools/capture/cinderfield_rounds.tscn`
## with `--seconds 30`.
## It lives in tools/, which the export leaves out, and nothing in the game refers to it.
extends Node

const MAIN := "res://main.tscn"
const PHONE := Vector2i(844, 390)
const SETTLE := 0.8
## Where the player fights, in Cinderfield's metres: the hall's west side, facing the windows.
const STAND := Vector3(-6.0, 0.0, -11.0)
const YAW := -PI / 2.0
## The kill rule: from this second, a live zombie within this many metres of the player goes down
## every `KILL_GAP` seconds (round 1's six, then round 2's first few as they arrive).
const KILL_START := 4.5
const KILL_RANGE := 14.0
const KILL_GAP := 0.8
const KILL_END := 23.0
## The wall-buy: the Carbine spot's own metres (the spot stands at x -5, z -0.65 on the hall's
## south wall); the player stands a stride off it and uses it. Facing 0 is +Z — south, at the
## wall — the way both the model and the interactor's cone read it (the probe settled it: at PI
## the spot sits behind the 75-degree cone).
const BUY_STAND := Vector3(-5.0, 0.0, -1.4)
const BUY_YAW := 0.0
const BUY_AT := 24.0
const BUY_PRESS := 24.6
const BUY_RELEASE := 25.6
const END := 28.0
const RIFLE := "res://gameplay/weapon/rifle.tres"

var _clock := 0.0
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
## the player's head at `spot` (Cinderfield's metres, at the feet), at eye height: the rig is
## third-person and its model always stands there, so a camera at the player would film the
## inside of the head — the camera sits a stride ahead of it instead, looking on.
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
	if _clock >= KILL_START and _clock < KILL_END and _clock - _last_kill >= KILL_GAP:
		var target := _nearest_live()
		if (
			target != null
			and target.global_position.distance_to(_player.global_position) < KILL_RANGE
		):
			_shoot(target)
			_last_kill = _clock
	if _crossed(was, BUY_AT):
		_player.teleport(_cf.to_global(BUY_STAND), BUY_YAW)
		_manager.add_points(500)
		# The buy looks south at a wall a stride off: the camera sets *behind and beside* the
		# player here (ahead of it would land inside the wall, straight behind it would put the
		# player's body over the spot), looking south-southeast at the spot from over the
		# shoulder — the mannequin at the frame's left, the wall-buy at its centre.
		_set_camera(Vector3(-3.4, 0.0, -2.8), -0.64)
	if _crossed(was, BUY_PRESS):
		Input.action_press(&"interact")
	if _crossed(was, BUY_RELEASE):
		Input.action_release(&"interact")
	if _clock >= END:
		_finish.call_deferred()


func _crossed(was: float, at: float) -> bool:
	return was < at and _clock >= at


# The nearest zombie not already down.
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
	return best


## Gives the zombie the record a rifle round makes on its spine, from the player's eye, 500
## wounds in place of the weapon's (the way `kill_tour` gives them).
func _shoot(zombie: AiCharacter) -> void:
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
	zombie.take_hit(HitRecord.shot(500.0, &"", bone, point, along, load(RIFLE).impulse, _player))


## Stops the sounds and gives the mixer a few frames to let go of them before the capture quits.
func _finish() -> void:
	set_physics_process(false)
	# The stop alone is not enough: a brain still ticking (a zombie mid-chew, say) plays its voice
	# again before the quit, and a voice playing at exit is a resource still in use. The drain
	# blocks the main thread, so nothing re-triggers while the mixer lets the stopped voices go.
	AudioSettings.stop_players(get_tree().root)
	# The drain is the wait: it blocks until the mixer has let the stopped voices go, and a tick
	# between the drain and the quit would let a still-ticking brain play one again.
	AudioSettings.drain_mixer()
	get_tree().quit()
