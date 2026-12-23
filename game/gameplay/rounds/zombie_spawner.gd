class_name ZombieSpawner
extends AiSpawner
## The arena's horde spawner: an `AiSpawner` of `characters/zombie.tscn` that the
## `ZombieDriver` finds in the group `zombie_spawner` and enables when the first round starts.
##
## It sits `enabled = false` in `world.tscn` with `wake_range = 0`: the level load fills nothing
## — and makes no body either, the pool's prewarm being held there (below). The driver's enable
## dance turns it on without a flood — `count` down to 0, `enabled` on (the setter's `_fill`
## finds nothing to do at 0), `count` back — and the dance makes the pool's first body, the
## driver's tick one more a tick after, so no spawn ever loads the scene. `respawn_delay = -1`:
## the dead are not replaced on a timer; the next round's due spawns them.
##
## Leaving the tree releases the pool: a parked body is out of the tree, so the tree's freeing
## never reaches it — `_exit_tree` frees them, and a world teardown leaves nothing behind.
##
## Two holds keep every zombie the driver's `spawn_one()`, one per due the `RoundManager` says —
## never the kit's own paths. The prewarm hold: `AiSpawner._ready` prewarms the pool at once when
## `wake_range` is 0 (awake), and a parked body is an orphan node to every test that watches the
## tree while the level stands (Godot's own orphan list — `test_map_reach` flagged 420 of them:
## 28 characters of ~15 nodes); the hold reads `wake_range` far during `super._ready()` so the
## pool stays empty at the load. The awake hold: `awake` is set once the load is past, so the
## kit's proximity wake never runs — a body within `wake_range` 0 m (the arenas' viewer can stand
## on the spawner's own spot) would wake the spawner mid-round and let its count-keeping `_fill`
## spawn outside the rounds — and the `_fill` never runs again (the dance's fill finds nothing at
## 0, the dead are not replaced on a timer).

## The group the driver reads to find this spawner.
const GROUP := &"zombie_spawner"
## Far enough that `AiSpawner._ready` reads the spawner as asleep at the level load.
const HELD_AWAKE := 100000.0


func _ready() -> void:
	add_to_group(GROUP)
	var held := wake_range
	wake_range = HELD_AWAKE
	super._ready()
	wake_range = held
	awake = true


func _exit_tree() -> void:
	# Leaving the tree releases the pool: a parked body is out of the tree, so the tree's freeing
	# never reaches it, and it would outlive the world (an orphan node to every watcher, a leak
	# at the process exit). `AiPool.clear` frees every parked character.
	pool().clear()
