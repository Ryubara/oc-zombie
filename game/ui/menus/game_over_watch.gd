class_name GameOverWatch
extends Node
## The run's end, watched: a child of `screen_host.tscn` that listens to the player's `died` —
## the run holds one life, so the first death ends it. The watch stores the run in `BestRun` (the
## best record only gets better) and opens the game-over screen over the paused game
## (`ScreenHost.open`, which releases the mouse and hides the touch controls the way the host
## does for every screen).
##
## It sits under `ui/` because the dependency rule keeps gameplay out of the screens' home, and
## it is inert outside a run: like the zombie driver, it acts only while its scene is the tree's
## `current_scene`, so a test that stands the host up (which the scene runner does without one)
## never sees a screen it did not ask for. The check is at the death, not at the ready: the run's
## scene is settled by then whatever the load order was.

@export_group("Screen")
## The screen the watch opens over the run.
@export var screen_scene: PackedScene = preload("res://ui/menus/game_over_screen.tscn")

var _over := false


func _ready() -> void:
	for player in get_tree().get_nodes_in_group(Player.GROUP):
		var body := player as Node
		if body != null and body.has_signal(&"died"):
			body.connect(&"died", _on_player_died)


# The run's end: store the best, then open the screen over the paused game.
func _on_player_died() -> void:
	if _over or not ZombieDriver.is_run_scene(self):
		return
	_over = true
	var manager := get_tree().get_first_node_in_group(&"rounds") as RoundManager
	var reached := manager.round if manager != null else 0
	var points := manager.points if manager != null else 0
	BestRun.store_best(reached, points, BestRun.default_path())
	var host := ScreenHost.current
	if host != null:
		host.open(screen_scene, UITransition.Kind.FADE, {"round": reached, "points": points})
