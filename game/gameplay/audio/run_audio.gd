class_name RunAudio
extends Node
## The run's sounds: one listener that plays the v1 SFX set (`assets/audio/zombie`, `player`,
## `rounds`, `economy`, `barrier` — each folder's `LICENSE.md` carries its entry) through the
## players of this scene, all on the `SFX` bus at their shipped volumes.
##
## It wires the run's existing events the way the `ZombieDriver` does: deferred adoption of the
## manager (the group `rounds`), the spawner (the group `zombie_spawner`) and the player (the
## group `player`), each found by group and connected with an `is_connected` guard, and it acts
## only in the scene the tree runs as its current scene (`ZombieDriver.is_run_scene`), so a test
## copy of the world stays silent:
## - `RoundManager.round_started` plays the round-start radio sting (`Sting`, one signature file).
## - The spawner's `spawned` wires each zombie once (the pool reuses bodies): the rise itself says
##   the spawn's groan (`ZombieSpawn`), its `took_hit` its pained groan (`ZombieHurt`) and its
##   `died` its death rattle (`ZombieDeath`), at the zombie's place.
## - The player's `took_hit` plays its damage grunt (`PlayerHurt`) and its `died` the death cry
##   (`PlayerDeath`), at the player's place: the cry runs to its end under the game-over screen's
##   pause (`PROCESS_MODE_ALWAYS`, the menu service's pattern), so the run's end is not cut short.
##
## The three later-event sounds — a wall-buy or door purchase, a barrier repair, a zombie chewing
## a barrier — have their players here (`WallbuyPurchase`, `BarrierRepair`, `ZombieChew`) and the
## methods below; the economy features fire them: a wall-buy or paid-door purchase confirm calls
## `play_purchase(at)`, the barrier's board-up calls `play_repair(at)`, and the barrier's gnaw
## for a zombie's chew calls `play_chew(at)`, each after its event succeeds. The features find
## the listener in the group below (the way the economy finds the manager), and the listener
## stays dark outside the run scene however it is called. The fire sounds are the template's
## `ShotSound`); this set joins them, it does not replace them.
##
## Its node sits BEFORE the `ZombieDriver` in `world.tscn` on purpose: the deferred adoptions run
## in `_ready` order, so this listener connects `round_started` before the driver kicks off the
## run's first round — the first sting is not missed.

## The group the `RoundManager` joins in its `_ready`.
const MANAGER_GROUP := &"rounds"
## The group the `ZombieSpawner` joins in its `_ready`.
const SPAWNER_GROUP := &"zombie_spawner"
## The group the listener joins in its `_ready`: the economy features (the wall-buys, the paid
## door and the barrier) find it here and call its `play_*` at the spot's place.
const LISTENER_GROUP := &"run_audio"

var _manager: RoundManager
var _spawner: AiSpawner
var _player: Player

@onready var _sting: AudioStreamPlayer = %Sting
@onready var _zombie_spawn: AudioStreamPlayer3D = %ZombieSpawn
@onready var _zombie_hurt: AudioStreamPlayer3D = %ZombieHurt
@onready var _zombie_death: AudioStreamPlayer3D = %ZombieDeath
@onready var _player_hurt: AudioStreamPlayer3D = %PlayerHurt
@onready var _player_death: AudioStreamPlayer3D = %PlayerDeath
@onready var _purchase: AudioStreamPlayer3D = %WallbuyPurchase
@onready var _repair: AudioStreamPlayer3D = %BarrierRepair
@onready var _chew: AudioStreamPlayer3D = %ZombieChew


func _ready() -> void:
	add_to_group(LISTENER_GROUP)
	# Deferred: a sibling the scene adds after this one joins its group a beat later.
	_adopt.call_deferred()


func _physics_process(_delta: float) -> void:
	if _manager == null or _spawner == null or _player == null:
		_adopt()


## The three adoptions, each looked for again while it is missing (the player's rig is ready a
## beat after the world's): the manager's round-start signal, the spawner's per-zombie wiring and
## the player's damage and death signals. Outside the run scene the listener stays dark, like the
## driver.
func _adopt() -> void:
	if not ZombieDriver.is_run_scene(self):
		return
	if _manager == null:
		var found := get_tree().get_nodes_in_group(MANAGER_GROUP)
		_manager = found[0] as RoundManager if not found.is_empty() else null
		if _manager != null and not _manager.round_started.is_connected(_on_round_started):
			_manager.round_started.connect(_on_round_started)
	if _spawner == null:
		var found_spawners := get_tree().get_nodes_in_group(SPAWNER_GROUP)
		_spawner = found_spawners[0] as AiSpawner if not found_spawners.is_empty() else null
		if _spawner != null and not _spawner.spawned.is_connected(_on_zombie_spawned):
			_spawner.spawned.connect(_on_zombie_spawned)
	if _player == null:
		var found_players := get_tree().get_nodes_in_group(Player.GROUP)
		_player = found_players[0] as Player if not found_players.is_empty() else null
		if _player != null and not _player.took_hit.is_connected(_on_player_took_hit):
			_player.took_hit.connect(_on_player_took_hit)
		if _player != null and not _player.died.is_connected(_on_player_died):
			_player.died.connect(_on_player_died)


## The round-start radio sting: the run's one signature cue, played as it was generated.
func _on_round_started(_round: int) -> void:
	_sting.play()


## A zombie is out (the pool reuses bodies): the rise says the spawn's groan, the hit the pained
## groan and the death the rattle, at the zombie's place.
func _on_zombie_spawned(character: AiCharacter) -> void:
	if not character.took_hit.is_connected(_on_zombie_took_hit.bind(character)):
		character.took_hit.connect(_on_zombie_took_hit.bind(character))
	if not character.died.is_connected(_on_zombie_died.bind(character)):
		character.died.connect(_on_zombie_died.bind(character))
	_zombie_spawn.global_position = character.global_position
	_zombie_spawn.play()


func _on_zombie_took_hit(_amount: float, _source: Node3D, character: AiCharacter) -> void:
	_zombie_hurt.global_position = character.global_position
	_zombie_hurt.play()


func _on_zombie_died(character: AiCharacter) -> void:
	_zombie_death.global_position = character.global_position
	_zombie_death.play()


func _on_player_took_hit(_amount: float, _source: Node3D) -> void:
	_player_hurt.global_position = _player.global_position
	_player_hurt.play()


## The run's end: the death cry at the player. The game-over screen pauses the tree as it fades
## in; this player runs while paused (`PROCESS_MODE_ALWAYS` in the scene), so the cry finishes
## under the screen rather than being cut where the pause falls.
func _on_player_died() -> void:
	_player_death.global_position = _player.global_position
	_player_death.play()


## A wall-buy or a door purchase confirm, at `at` (the spot's place): the feature that spends the
## points calls it after the spend succeeds.
func play_purchase(at: Vector3) -> void:
	_play_at(_purchase, at)


## Planks nailed back on, at `at`: the barrier's repair calls it per repair burst.
func play_repair(at: Vector3) -> void:
	_play_at(_repair, at)


## A zombie gnawing the barrier, at `at`: the barrier calls it per bite (its clock, its place).
func play_chew(at: Vector3) -> void:
	_play_at(_chew, at)


func _play_at(player: AudioStreamPlayer3D, at: Vector3) -> void:
	# The gate the whole listener keeps, adoption or feature call alike: it acts only in the scene
	# the tree runs as its current scene, so a test copy of the world stays silent.
	if not ZombieDriver.is_run_scene(self):
		return
	player.global_position = at
	player.play()
