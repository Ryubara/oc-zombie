class_name RoundsSubject
extends Node
## A stand-in for the round manager that the HUD's round and points parts read, for the suites:
## `round` and `points` plus the four signals the parts listen to, so the parts can be fed
## before the manager exists in the scene. It joins the `rounds` group like the manager will,
## so a part can also find it by group.

signal round_changed(round: int)
signal round_started(round: int)
signal round_ended(round: int)
signal points_changed(points: int)

# The contract's name is the built-in function's, and the project treats the shadowing
# warning as an error, so this one name is ignored here.
@warning_ignore("shadowed_global_identifier") var round := 0
var points := 0


func _ready() -> void:
	add_to_group(&"rounds")


## Gives it a round and tells the HUD, as the manager will.
func set_round(value: int) -> void:
	round = value
	round_changed.emit(value)


## Gives it points and tells the HUD, as the manager will.
func set_points(value: int) -> void:
	points = value
	points_changed.emit(value)
