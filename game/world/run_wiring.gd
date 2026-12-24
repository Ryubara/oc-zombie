class_name RunWiring
extends Node
## The run's furniture for Cinderfield, gated the way the arena's navmesh is
## (`world/arena_navigation.gd`): the run scene gets Cinderfield — the player's spawns move there
## and the prototype's daylight gives way to the night — and a test's copy of the world stands
## without it, the prototype's spawns and its sun intact.
##
## The swap happens here and now rather than deferred: Godot sets `current_scene` before the new
## scene joins the tree (`SceneTree::_flush_scene_change`), so the run-scene check already says yes
## when this node reads it — and World's subtree (Level, Cinderfield, this node) is ready before
## PlayerRig's, so the player's own `start_at_spawn` pick finds Cinderfield's points and nowhere
## else, with no frame spent at the prototype's. The deferred second look is the arena region's
## own belt-and-braces: a scene stood up another road may learn it is the run a beat later, and
## then the player already standing at the prototype's spawn is moved.

## Whether the furniture has been applied (the swap is asked for at most once).
var _done := false


func _ready() -> void:
	_apply_if_run()
	_apply_if_run.call_deferred()


func _apply_if_run() -> void:
	if not _done and ZombieDriver.is_run_scene(self):
		apply_run_furniture()


## The swap itself: the prototype's player spawn points off, Cinderfield's on, the prototype's
## daylight retired so Cinderfield's night is the run's sky, and a player already standing moved
## to the new spawn. Idempotent. `test_wave_points` asks for it directly: a scene runner's copy of
## the world stands beside the tree, so the gate above says no there.
##
## The levels stand beside this node under the world's root, so they are reached through the
## parent, not from under this node's own name.
func apply_run_furniture() -> void:
	if _done:
		return
	var world := get_parent()
	if world == null:
		return
	_done = true
	for point in _player_points(world, "Level"):
		point.enabled = false
	for point in _player_points(world, "Cinderfield"):
		point.enabled = true
	# The profile aims at the daylight's environment and sun; let go of both before they go.
	var profile := world.get_node_or_null("Level/GraphicsProfile")
	if profile != null:
		profile.world_environment = null
		profile.sun = null
	var daylight := world.get_node_or_null("Level/Daylight")
	if daylight != null:
		daylight.get_parent().remove_child(daylight)
		daylight.queue_free()
	# In the run scene the player has not entered the tree yet and picks Cinderfield's points at
	# its own start; stood up another road, the player standing at the prototype's is moved.
	var player := get_tree().get_first_node_in_group(&"player")
	if player != null:
		(player as Player).respawn()


## The player spawn points under one of the world's levels.
func _player_points(world: Node, level_name: String) -> Array[SpawnPoint]:
	var found: Array[SpawnPoint] = []
	var level := world.get_node_or_null(level_name)
	if level == null:
		return found
	for node: Node in level.find_children("*", "SpawnPoint", true, false):
		var point := node as SpawnPoint
		if point != null and point.spawn_group == &"player":
			found.append(point)
	return found
