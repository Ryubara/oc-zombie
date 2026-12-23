class_name GameOverScreen
extends UIScreen
## The run is over — the player died, and the run holds one life: the round reached, the points
## held and the best run so far (`BestRun`, stored before the screen opens). `Restart` begins the
## run again — the tree's scene reload, so every part of it starts clean — and `Main menu` leaves
## for the menu. Esc does not close it (`allow_back` off): there is no going back into a run that
## ended; the two buttons are the way out.
##
## The round and the points arrive in `params` (what `ScreenHost.open` was given); with no params
## the run's manager (`rounds` group) is read instead, so the screen also stands on its own.

## What `Restart` starts over with: the tree's own scene reload by default. A test points this at
## its own counter, as `ScreenHost`'s `scene_changer` does for leaving to the menu.
var reloader := Callable()

@onready var _round_label: UILabel = %RoundLabel
@onready var _points_label: UILabel = %PointsLabel
@onready var _best_label: UILabel = %BestLabel
@onready var _restart: Button = %RestartButton
@onready var _main_menu: Button = %MainMenuButton


func _ready() -> void:
	super._ready()
	_restart.pressed.connect(_on_restart)
	_main_menu.pressed.connect(_on_main_menu)
	initial_focus = _restart.get_path()
	_fill()


## The words the screen shows: the round and points it was given (or the run's own), and the best.
func _fill() -> void:
	var reached := int(params.get("round", -1))
	var points := int(params.get("points", -1))
	if reached < 0 or points < 0:
		var manager := get_tree().get_first_node_in_group(&"rounds") as RoundManager
		if manager != null:
			reached = manager.round
			points = manager.points
	reached = maxi(reached, 0)
	points = maxi(points, 0)
	if _round_label != null:
		_round_label.text = "Round reached: %d" % reached
	if _points_label != null:
		_points_label.text = "Points held: %d" % points
	if _best_label != null:
		var best := BestRun.load_best(BestRun.default_path())
		if best.is_empty():
			_best_label.text = "Best run: none yet"
		else:
			_best_label.text = (
				"Best run: round %d, %d points" % [int(best["round"]), int(best["points"])]
			)


func _on_restart() -> void:
	var host := ScreenHost.current
	if host != null:
		# The host unpauses the tree when the stack empties; the run starts over after that.
		host.closed.connect(_start_over, CONNECT_ONE_SHOT)
		host.close(UITransition.Kind.CUT)
	else:
		_start_over()


func _on_main_menu() -> void:
	if ScreenHost.current != null:
		ScreenHost.current.go_to_menu()


func _start_over() -> void:
	if reloader.is_valid():
		reloader.call()
	else:
		get_tree().reload_current_scene()
