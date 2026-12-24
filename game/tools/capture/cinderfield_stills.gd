## Cinderfield's blockout at the phone's size: six views of the new map — the spawn's own view
## down the hall, the boarded west windows, the yard under the bell tower, the paid door, the
## breach, and the beacon from across the yard — each held a few frames for the still. The
## round's alive cap sits at 0 (the driver's spawn gate; `start_round` never resets it), so no
## zombie ever walks and the views are the map alone. The run's furniture is the wiring's: the
## scene stands as the tree's current scene, so the spawns, the night and the arena's cells are
## Cinderfield's.
##
## The rig's camera keeps the spawn's look state — `teleport` cuts its position but not its
## orientation, and the look state only moves with input — so the views are filmed by a free
## camera of this script's own, set at each spot and looking the way the player faces
## (facing 0 is +Z, the way the character model looks).
##
## Record it with Movie Maker through the kit:
## `gds capture frames --project game --scene res://tools/capture/cinderfield_stills.tscn`
## with `--seconds 9` (six views: the settle plus six holds).
## It lives in tools/, which the export leaves out, and nothing in the game refers to it.
extends Node

const MAIN := "res://main.tscn"
## The phone's size: the loop plays at 844 x 390, the size the touch smoke drives.
const PHONE := Vector2i(844, 390)
## Frames the scene settles before the first view (the wiring, the mesh, the spawn, the camera).
const SETTLE := 30
## Frames each view is held: the camera is set outright, so the hold is just dwell.
const HOLD := 8
## The views, in Cinderfield's own metres: where the player stands and the way it faces
## (facing 0 is +Z; -PI/2 is -X, PI/2 is +X, PI is -Z — the way `Character.facing` reads).
## The first view is the spawn itself — the player stands there already, and the view proves
## the wiring put it there.
const VIEWS: Array[Array] = [
	[Vector3(0.0, 0.0, 1.5), PI],
	[Vector3(-4.0, 0.0, -12.0), -PI / 2.0],
	[Vector3(0.0, 0.0, -23.5), 2.13],
	[Vector3(4.0, 0.0, -13.5), PI / 2.0],
	[Vector3(-6.0, 0.0, -22.5), -0.82],
	# The yard's south-west corner, ~25 m from the tower: far enough that the beacon on the
	# spire sits inside the frame (a level view from the yard's middle cuts the tower at ~7 m).
	[Vector3(-12.0, 0.0, -20.0), 1.99],
]

var _frame := 0
var _view := -1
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
	# The views are the map alone. Zeroing the quota here would not hold: the driver adopts the
	# manager deferred (past this ready) and `start_round(1)` resets the quota to the curve's.
	# `alive_cap` is the gate that holds — the driver spawns only under it (`alive.size() <
	# alive_cap`), and `start_round` never touches it. At 0 every due is spent with the tick and
	# no zombie ever walks.
	for node: Node in _main.get_tree().get_nodes_in_group(&"rounds"):
		(node as RoundManager).alive_cap = 0
	_make_camera()


## The free camera of the views: the rig's host stops steering (the rig's camera keeps the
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


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 1:
		# The first frame: the world's transforms are fresh, so the spawn view can be set.
		_set_camera(VIEWS[0][0], VIEWS[0][1])
		return
	var view := (_frame - SETTLE) / HOLD
	if view >= VIEWS.size():
		_finish.call_deferred()
		return
	if view != _view:
		_view = view
		if view > 0:
			# A new view: stand the player at it and set the camera to look with it (the first
			# view is where the wiring left them, and frame 1 set the camera there).
			_player.teleport(_cf.to_global(VIEWS[view][0]), VIEWS[view][1])
			_set_camera(VIEWS[view][0], VIEWS[view][1])


## Stops the sounds and gives the mixer a few frames to let go of them before the capture quits.
func _finish() -> void:
	set_process(false)
	# The stop alone is not enough: a brain still ticking (a zombie mid-chew, say) plays its voice
	# again before the quit, and a voice playing at exit is a resource still in use. The drain
	# blocks the main thread, so nothing re-triggers while the mixer lets the stopped voices go.
	AudioSettings.stop_players(get_tree().root)
	# The drain is the wait: it blocks until the mixer has let the stopped voices go, and a tick
	# between the drain and the quit would let a still-ticking brain play one again.
	AudioSettings.drain_mixer()
	get_tree().quit()
