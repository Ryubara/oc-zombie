## The horde walks into Cinderfield the way round 1 sends it: six zombies out of the four
## markers — the two boarded west windows, the yard's north and west corners — across the hall
## and through the gateway to the player standing at the hall's west side, and onto them. The
## player is invulnerable for the clip: the fight is the proof, not the surviving. At the phone's
## size, the size the touch smoke drives.
##
## The rig's camera keeps the spawn's look state (teleport cuts its position but not its
## orientation), so the clip is filmed by a free camera of this script's own: set at the stand
## spot, looking west at the boarded windows the horde comes through (facing -PI/2 is -X, the
## way `Character.facing` reads).
##
## The beats count in the clock's seconds, not ticks: Movie Maker runs six physics ticks in each
## rendered frame at ten a second, so a tick count would run the clip six times too fast.
##
## Record it with Movie Maker through the kit:
## `gds capture frames --project game --scene res://tools/capture/cinderfield_horde.tscn`
## with `--seconds 18`.
## It lives in tools/, which the export leaves out, and nothing in the game refers to it.
extends Node

const MAIN := "res://main.tscn"
const PHONE := Vector2i(844, 390)
## Seconds the scene settles (the wiring, the mesh, the spawn, the camera) before the stand.
const SETTLE := 0.8
## Where the player stands for the walk-in, in Cinderfield's metres: the hall's west side,
## facing the boarded windows the horde comes through (facing -PI/2 is -X).
const STAND := Vector3(-6.0, 0.0, -11.0)
const YAW := -PI / 2.0
## The last second of the clip: the yard's walk is the long one (about 20 m through the gateway).
const END := 17.0

var _clock := 0.0
var _main: Node
var _player: Player
var _cf: Node3D
var _camera: Camera3D


func _ready() -> void:
	get_window().size = PHONE
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	_player = _main.get_node("PlayerRig/Player")
	_cf = _main.get_node("World/Cinderfield")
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
	if _clock >= END:
		_finish.call_deferred()


func _crossed(was: float, at: float) -> bool:
	return was < at and _clock >= at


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
