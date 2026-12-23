extends NavigationRegion3D


## The arena's baked navmesh is furniture of the run, like the horde above it: the region stands
## only in the scene the tree runs as its current scene (`ZombieDriver.is_run_scene` — the game's
## `change_scene` puts the run there), so a test's copy of the world stands without the arena's
## cells. The kit's pathing proofs are pinned against the mesh without them: the hash-pinned AI
## soak steps its physics and its routes over the sections and the outer map, and the merged arena
## cells change the topology every agent's path is chosen in — a chase that ends in a stuck
## episode at a pinned seed. The run gets its navmesh; the proofs keep theirs.
##
## Deferred as well as now: `change_scene_to_file` can set the current scene a beat after the
## scene joins the tree, and the second look costs nothing.
func _ready() -> void:
	_apply()
	_apply.call_deferred()


func _apply() -> void:
	enabled = ZombieDriver.is_run_scene(self)
