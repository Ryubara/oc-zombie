class_name ZombieDriver
extends Node
## The glue between the run's core loop and the arena's horde: the `RoundManager` (found in the
## group `rounds`) says when a zombie is due, the `ZombieSpawner` (the group `zombie_spawner`)
## releases one, and this node scales it to the round, reports what happens to it, and keeps the
## spawner out of the round economy until the first round starts.
##
## The manager owns the schedule and the quota — `advance(delta)` on the physics tick says a
## zombie is due (the first round's first after its grace, the gap between two),
## `report_zombie_spawned`, `report_zombie_hit` and `report_zombie_killed` report the horde back,
## and the last kill starts the beat and the next round by itself. The driver tracks nothing: it
## reads `round` and `alive_cap`, spawns while fewer than the cap are alive (a due at the cap is
## spent with the tick — the manager's own contract), and scales each zombie to the round: its
## `Health` to `RoundManager.zombie_health(round)` (the maximum and the value, the maximum
## first), its speeds to `RoundManager.zombie_speed(round)`.
##
## The speed scaling writes to the body's own copies: the scene's profile is one shared resource
## every body points at, so the first scale duplicates it for that body (a stale-round zombie
## left walking never accelerates with the round), and the tuning is the body's own already (the
## `Character` makes one per body). The bases the share is taken from live in a dict keyed by the
## body's instance id — int keys hold no reference, and a recycled id is harmless because every
## body starts from the scene's same base values; a reused body rescales from its base, never
## compounding on the round before.
##
## The spawner sits `enabled = false` in the scene so the level load fills nothing — and makes no
## body at all (`ZombieSpawner` holds its pool's prewarm there); the first round turns it on with
## the enable dance, which the driver performs once — when it adopts a round already running, or
## (having kicked off round 1 itself when it adopts a manager sitting at round 0) on the next
## tick. The dance starts the pool too: one body now, one a tick after, so no spawn ever loads
## the scene. A zombie's `died` and `took_hit` are wired to the manager's reports (the spawner's
## own `died` connection is untouched; the pool reuses the body, and the `is_connected` guards
## keep one wiring per character).
##
## A hit pays only if the zombie lived through it (the economy's rule: a blow on a dying zombie
## pays the kill, not the hit): `took_hit` is said before the `Health` applies, so the driver
## marks the hit pending and pays it at a deferred flush; a death erases the mark before the
## flush runs (the death of a lethal blow is synchronous within the same `take_hit`), so a
## killing blow pays the kill alone and a living zombie's hit pays one frame late. The pool's
## bodies are reused across rounds: `died` erases the mark, so a stale one never pays twice.
##
## With no manager or no spawner in the groups the driver is a no-op: it looks again each tick
## (the lead instantiates the `RoundManager` in `world.tscn` at integration — `main.tscn` is
## pinned to its four instances by `test_main_scene.gd`, and the `World` subtree is ready before
## the `Hud`, so the group-bind order holds; a capture without one simply runs no rounds).

## The group the `RoundManager` joins in its `_ready`.
const MANAGER_GROUP := &"rounds"
## The group the `ZombieSpawner` joins in its `_ready`.
const SPAWNER_GROUP := &"zombie_spawner"

var _manager: RoundManager
var _spawner: AiSpawner
var _danced := false
# The hits waiting on the deferred flush, by character: a hit pays only if the zombie lived
# through it, and the death that synchronously follows a lethal blow erases its mark before the
# flush runs (the class doc).
var _pending_hits := {}
var _flush_queued := false
# The scene's base speeds by body instance id: the speed scaling's bases (the class doc) — a
# reused body rescales from its base, never compounding on the round before.
var _speed_bases := {}


func _ready() -> void:
	# Deferred: a sibling the scene adds after this one joins its group a beat later.
	_adopt.call_deferred()


func _physics_process(delta: float) -> void:
	if _manager == null or _spawner == null:
		_adopt()
		return
	if not _danced and _manager.round >= 1:
		_enable_spawner()
	if _danced:
		_top_up_pool()
	if _manager.advance(delta) and _spawner.alive.size() < _manager.alive_cap:
		var character := _spawner.spawn_one()
		if character != null:
			_manager.report_zombie_spawned()
			_scale_to_round(character)
			_scale_speed_to_round(character)
			_wire(character)


## The first node of each group, when both are in the tree: the manager (a `RoundManager`, or the
## stand-in a test plays) and the spawner. Either missing, the driver waits and looks again. A
## manager found sitting at round 0 gets the run's first round started here — nobody else does;
## one already past round 0 (a mid-run adoption) keeps its own round.
## The run's scene check, shared with the arena's navmesh (`world/arena_navigation.gd`): the node
## acts only in the scene the tree runs as its current scene. The game's menu `change_scene`s the
## run there (`main.tscn`, or `online_main.tscn` for the online game) and both nodes are inside it;
## a test that stands a copy of the world up beside the tree (a scene runner, a fixture, the
## soak's in-process runs) never runs that copy as the current scene, and the run's furniture — the
## rounds, the arena's cells — stays out of it. This is the kit's pattern for an active system a
## test is not about (`test_ai_section.gd` opts the AI population out), expressed by the tree
## instead of by an edit in every test that stands the world up — 375 suites and counting would
## forget. The top of the tree is the root's child, not the root.
static func is_run_scene(node: Node) -> bool:
	var tree := node.get_tree()
	if tree == null:
		return false
	var top: Node = node
	while top.get_parent() != null and top.get_parent() != tree.root:
		top = top.get_parent()
	return top == tree.current_scene


func _is_run_scene() -> bool:
	return ZombieDriver.is_run_scene(self)


func _adopt() -> void:
	if not _is_run_scene():
		return
	if _manager == null:
		var found := get_tree().get_nodes_in_group(MANAGER_GROUP)
		_manager = found[0] as RoundManager if not found.is_empty() else null
		if _manager != null and _manager.round == 0:
			_manager.start_round(1)
	if _spawner == null:
		var found_spawners := get_tree().get_nodes_in_group(SPAWNER_GROUP)
		_spawner = found_spawners[0] as AiSpawner if not found_spawners.is_empty() else null


## The pool fills one body a tick (the dance makes the first): a spawn never loads the scene,
## and the level load makes nothing (`ZombieSpawner` holds its prewarm there).
func _top_up_pool() -> void:
	var out := _spawner.alive.size() + _spawner.corpses.size()
	if _spawner.pool().parked() + out < _spawner.count + _spawner.max_corpses:
		_spawner.pool().prewarm(_spawner.count + _spawner.max_corpses, out, _spawner, 1)


## The enable dance, once: `count` down to 0 so the `enabled` setter's `_fill` finds nothing to
## do, `enabled` on (so `spawn_one` may run), `count` back to what the scene authored. The pool
## makes its first body now — the round's first due may spawn this very tick — one a tick after.
func _enable_spawner() -> void:
	_danced = true
	var held := _spawner.count
	_spawner.count = 0
	_spawner.enabled = true
	_spawner.pool().prewarm(held + _spawner.max_corpses, 0, _spawner, 1)
	_spawner.count = held


## The round's health on the zombie: the maximum first (its setter lowers the value past it),
## then the value — a zombie of round 3 comes with 350 of 350, whatever the scene's default was.
func _scale_to_round(character: AiCharacter) -> void:
	var health := Health.of(character)
	if health == null:
		return
	var target := float(RoundManager.zombie_health(_manager.round))
	health.max_value = target
	health.value = target


## The round's speed on the zombie: the profile's walk and run and the tuning's run scaled by the
## share of the base the round asks for — `RoundManager.zombie_speed(round)` over the base run.
## The profile is the scene's shared resource: the first scale duplicates it for this body, so
## the zombies a stale round left walking never accelerate with the round. The tuning is the
## body's own (the `Character` makes one per body when the scene holds none). The walk and the
## sprint stay unscaled: the shares the tasks ask for are ratios of these numbers, so the
## round's speed lands on the run at every round.
func _scale_speed_to_round(character: AiCharacter) -> void:
	var tuning := character.tuning
	if tuning == null or character.profile == null:
		return
	var id := character.get_instance_id()
	if not _speed_bases.has(id):
		var fresh := character.profile.duplicate() as AiProfile
		character.profile = fresh
		_speed_bases[id] = {
			&"profile_walk": fresh.walk_speed,
			&"profile_run": fresh.run_speed,
			&"tuning_run": tuning.run_speed,
		}
	var base: Dictionary = _speed_bases[id]
	var share := RoundManager.zombie_speed(_manager.round) / maxf(base[&"profile_run"], 0.01)
	character.profile.walk_speed = base[&"profile_walk"] * share
	character.profile.run_speed = base[&"profile_run"] * share
	tuning.run_speed = base[&"tuning_run"] * share


## The reports: a zombie that dies pays its kill; a hit pays only if the zombie lived through it
## — `took_hit` is said before the `Health` applies, so the hit waits as pending and the death of
## a lethal blow (synchronous within the same `take_hit`) erases the mark before the deferred
## flush pays (the class doc). The pool reuses the bodies: the marks die with them.
func _wire(character: AiCharacter) -> void:
	if not character.died.is_connected(_on_zombie_died.bind(character)):
		character.died.connect(_on_zombie_died.bind(character))
	if not character.took_hit.is_connected(_on_zombie_took_hit.bind(character)):
		character.took_hit.connect(_on_zombie_took_hit.bind(character))


func _on_zombie_died(character: AiCharacter) -> void:
	# The death erases the zombie's pending hit: a killing blow (or any death) pays the kill,
	# and the flush finds nothing for a body that will not answer it.
	_pending_hits.erase(character)
	_manager.report_zombie_killed()


func _on_zombie_took_hit(_amount: float, _source: Node3D, character: AiCharacter) -> void:
	_pending_hits[character] = _pending_hits.get(character, 0) + 1
	if not _flush_queued:
		_flush_queued = true
		_flush_pending_hits.call_deferred()


# The deferred flush: the hits of the zombies that lived through them pay now, one frame late.
func _flush_pending_hits() -> void:
	_flush_queued = false
	for character: AiCharacter in _pending_hits.keys():
		for _i in _pending_hits[character]:
			_manager.report_zombie_hit()
		_pending_hits.erase(character)
