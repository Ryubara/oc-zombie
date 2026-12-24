## The barriers get chewed: the player stands at the yard's west corner, out of the west
## windows' sight (the hall's north wall breaks every ray from them), so the round-1 zombies
## the markers give the west windows hold their spawn place — a stride and a half from the
## planks — and the barrier's chew sensor (2.5 m at the root) takes them: they gnaw the boards
## while the free camera, set in the hall where the windows are, films it. The yard's own
## markers send theirs at the player, off camera; the player is invulnerable (the chewing is
## the proof, not the surviving). At the phone's size.
##
## The beats count in the clock's seconds, not ticks: Movie Maker runs six physics ticks in each
## rendered frame at ten a second, so a tick count would run the clip six times too fast.
##
## Record it with Movie Maker through the kit:
## `gds capture frames --project game --scene res://tools/capture/cinderfield_chew.tscn`
## with `--seconds 25`.
## It lives in tools/, which the export leaves out, and nothing in the game refers to it.
extends Node

const MAIN := "res://main.tscn"
const PHONE := Vector2i(844, 390)
## Seconds the scene settles (the wiring, the mesh, the spawn, the camera) before the stand.
const SETTLE := 0.8
## Where the player stands for the chew: the yard's west corner, in Cinderfield's metres, facing
## the yard's west marker (yaw 0 is -Z). Out of sight of the west windows' markers — the hall's
## north wall (x -13.5..-11.5) breaks the ray from both — and out of sight of anything wandering
## the hall: every ray from the hall back to this corner crosses the wall's mid or west segment.
## The gateway and the breach would let a hall wanderer peek at a player stood nearer them.
const STAND := Vector3(-12.0, 0.0, -30.0)
const YAW := 0.0
## The free camera's place and look (Cinderfield's metres): in the hall's west side, at the
## boarded windows — WestA at z -16.5..-13.5, WestB at z -10.5..-7.5 — and their markers 1.5 m
## inside them.
const CAMERA_AT := Vector3(-8.5, 1.7, -12.0)
const CAMERA_LOOK := Vector3(-13.75, 1.2, -9.0)
const END := 24.0

var _clock := 0.0
var _main: Node
var _player: Player
var _cf: Node3D


func _ready() -> void:
	get_window().size = PHONE
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	_player = _main.get_node("PlayerRig/Player")
	_cf = _main.get_node("World/Cinderfield")


func _physics_process(delta: float) -> void:
	var was := _clock
	_clock += delta
	if was < SETTLE and _clock >= SETTLE:
		_player.teleport(_cf.to_global(STAND), YAW)
		Health.of(_player).invulnerable = true
		# The free camera takes the view: the Phantom Camera host stops steering it, and this
		# one — set in the hall, at the windows — becomes current.
		var host := _main.get_node_or_null("PlayerRig/Camera/PhantomCameraHost")
		if host != null:
			host.process_mode = Node.PROCESS_MODE_DISABLED
		var camera := Camera3D.new()
		camera.name = "ChewCamera"
		camera.position = _cf.to_global(CAMERA_AT)
		camera.fov = 70.0
		add_child(camera)
		camera.look_at(_cf.to_global(CAMERA_LOOK))
		camera.make_current()
	if _clock >= END:
		_finish.call_deferred()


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
