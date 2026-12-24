class_name RoundManager
extends Node
## The run's core-loop owner: the rounds and the points, in one place. The HUD finds it in
## the group `rounds` and binds its `round` and `points` properties and its signals; the
## zombie driver reads the spawn schedule (`zombies_to_spawn`, `alive_cap`, `advance`,
## `next_spawn_delay`) and reports what happens to its zombies (`report_zombie_spawned`,
## `report_zombie_hit`, `report_zombie_killed`).
##
## A round is one wave of zombies: its health, its count, its speed and its spawn gap come
## from the design's curve (the constants and the static functions below), and the run's
## first round holds its spawns a grace after it starts. The round holds a quota;
## the driver reports each zombie it spawns and each it kills, and the last kill ends the
## round: `round_ended` fires, the inter-round beat runs, and the next round starts by
## itself (`round_started`). Nothing here reads a zombie, a scene or the engine's clock:
## `advance(delta)` takes the caller's seconds (the driver's physics tick, a test by hand)
## and says when a zombie is due — the spawner releases one while fewer than `alive_cap`
## are alive, and a due that goes unspawned is spent with the tick.
##
## Points earn by the design's table (a hit; a kill by where it landed) and spend through
## `can_afford` and `spend_points` (a spend the run cannot pay says `spend_rejected`).
## Save/load is a later PR: the PERSISTENCE HOOK below is where it plugs in.

## The round number changed (the HUD's number updates here).
signal round_changed(round: int)
## A round began (the radio sting plays here).
signal round_started(round: int)
## The last zombie of the round died: the end-of-round beat — the counter and the sound —
## plays here, and the next round starts by itself after the beat.
signal round_ended(round: int)
## The points total changed (the HUD's counter updates here).
signal points_changed(points: int)
## A spend the run cannot pay was asked for (`cost`): the points stayed, and the refusal's
## feedback (a buy prompt's flash) shows here. `spend_points` says it; nothing else does.
signal spend_rejected(cost: int)

## Where a lethal hit landed, and what it pays (`KILL_REWARDS` in this enum's order).
enum KillKind { TORSO, LIMB, HEAD, MELEE }

## The design's curve (docs/design/rounds.md carries the table and the classic sources).
## The health: 150 in round 1, +100 a round to 950 at round 9, then 10% a round.
const HEALTH_FIRST := 150
const HEALTH_STEP := 100
const HEALTH_LINEAR_UNTIL := 9
const HEALTH_LAST := HEALTH_FIRST + HEALTH_STEP * (HEALTH_LINEAR_UNTIL - 1)
const HEALTH_COMPOUND := 1.1
## The count: the table for rounds 1–9, then 24 plus nine hundredths of the round squared.
const COUNT_TABLE := [6, 8, 13, 18, 24, 27, 28, 28, 29]
const COUNT_TABLE_UNTIL := 9
const COUNT_BASE := 24
const COUNT_COEFFICIENT := 0.09
## The spawn cadence: about 2–3 s in round 1, ×0.95 a round, floor 0.08 s near round 64.
## The base puts round 1 at about 2 s and brings the curve to its floor at round 64.
const SPAWN_DELAY_BASE := 2.13
const SPAWN_SHRINK := 0.95
const SPAWN_FLOOR := 0.08
## The speed: round 1 shambles at 0.85 m/s — about half the player's walk — climbing 0.22
## a round to its cap of 5.0 at round 20: above the player's run (4.0), below the sprint
## (6.5). The classic gives no numeric speed table (docs/research/cod-zombies.md), so the
## ramp is designed against the player's speeds, its landmarks pinned in the docs.
const SPEED_BASE := 0.85
const SPEED_STEP := 0.22
const SPEED_CAP := 5.0
## The round-1 grace: the run's first round holds its spawns this many seconds after it
## starts. Cinderfield's markers sit inside the compound, so the horde's slow walk-in and
## a moment to orient come before the first zombie reaches the idle spawn.
const ROUND_ONE_GRACE := 8.0
## The inter-round beat: the counter-and-sound pause between a round ending and the next
## starting. The drafts give it no number; 3 s is a picker's guess to retune on playtest.
const ROUND_BEAT_SECONDS := 3.0
## What fighting pays (the design's earn table; docs/design/economy.md carries it). A hit on
## a zombie that is already dying does not pay: the caller does not report one. Repairing a
## barrier plank pays too (10, capped per window, the cap rising with the round): the
## barriers PR adds that.
const HIT_REWARD := 10
const TORSO_REWARD := 60
const LIMB_REWARD := 50
const HEAD_REWARD := 100
const MELEE_REWARD := 130
const KILL_REWARDS := [TORSO_REWARD, LIMB_REWARD, HEAD_REWARD, MELEE_REWARD]

## The most zombies on the map at once, whatever the round's count: the spawner holds its
## living count below this.
var alive_cap := 24
## The round being played (0 before the first one starts). The name is the integration
## contract's (the HUD binds `round`): it shadows the built-in `round()` on purpose, and
## nothing in this class calls that function.
@warning_ignore("shadowed_global_identifier") var round := 0
## The round's remaining quota: the zombies not yet spawned. `report_zombie_spawned`
## shrinks it; at 0 no more spawn this round.
var zombies_to_spawn := 0
## The zombies the round still holds: those not yet killed, the alive plus the unspawned.
## `report_zombie_killed` shrinks it; the last one ends the round.
var zombies_remaining := 0
## The seconds between two spawns of the current round (`RoundManager.spawn_delay` of it).
## Only the manager writes it.
var spawn_interval := 0.0
## The run's points (the HUD's counter reads this; fighting grows it, spending shrinks it).
var points := 0

var _spawn_clock := 0.0
var _next_spawn_at := 0.0
var _beat_remaining := 0.0
var _grace_remaining := 0.0


func _ready() -> void:
	add_to_group(&"rounds")


## The health a round's zombies have: 150 in round 1 and +100 a round to 950 at round 9,
## then the design's 10% a round compounding, floored to whole health.
static func zombie_health(round_number: int) -> int:
	if round_number <= HEALTH_LINEAR_UNTIL:
		return HEALTH_FIRST + HEALTH_STEP * (round_number - 1)
	return floori(HEALTH_LAST * pow(HEALTH_COMPOUND, round_number - HEALTH_LINEAR_UNTIL))


## The zombies a round holds (solo): the table for rounds 1–9, then the design's
## `24 + floor(0.09 × round²)`. The round is squared first: `(0.09 × 30) × 30` falls just
## under 81 in floating point, and round 30 must hold 105.
static func zombie_count(round_number: int) -> int:
	if round_number <= COUNT_TABLE_UNTIL:
		return COUNT_TABLE[round_number - 1]
	return COUNT_BASE + floori(COUNT_COEFFICIENT * (round_number * round_number))


## The seconds between two spawns in `round_number`: the base delay times the shrink
## raised to the round, never below the floor.
static func spawn_delay(round_number: int) -> float:
	return maxf(SPAWN_FLOOR, SPAWN_DELAY_BASE * pow(SPAWN_SHRINK, round_number))


## The speed a round's zombies move at, in m/s: the base shamble plus the step a round,
## to the cap. Round 1 shambles at about half the player's walk; the cap (reached at
## round 20) sits above the player's run and below the sprint.
static func zombie_speed(round_number: int) -> float:
	return minf(SPEED_CAP, SPEED_BASE + SPEED_STEP * (round_number - 1))


## What a lethal hit in `kind` pays.
static func kill_reward(kind: KillKind) -> int:
	return KILL_REWARDS[kind]


## Starts round `n` (1 and up): its quota, its spawn gap, its speed and its clock come from
## the curve, and `round_changed` and `round_started` fire. The run's first round holds its
## spawns a grace (`ROUND_ONE_GRACE`) after it starts; later rounds hold nothing. Starting a
## round replaces the one running (the beat included): the reserve and the schedule reset.
func start_round(n: int) -> void:
	if n < 1:
		return
	var was := round
	round = n
	zombies_to_spawn = zombie_count(n)
	zombies_remaining = zombie_count(n)
	spawn_interval = spawn_delay(n)
	_spawn_clock = 0.0
	_next_spawn_at = 0.0
	_beat_remaining = 0.0
	_grace_remaining = ROUND_ONE_GRACE if n == 1 else 0.0
	if was != round:
		round_changed.emit(round)
	round_started.emit(round)


## Starts the round after the current one (round 1 when no round has run).
func next_round() -> void:
	start_round(round + 1)


## Reports one zombie spawned (the driver calls it after a successful spawn): the round's
## quota shrinks. A report while no round runs or the quota is spent is ignored.
func report_zombie_spawned() -> void:
	if round == 0 or zombies_to_spawn <= 0:
		return
	zombies_to_spawn -= 1


## Reports a hit on a zombie that did not die: it pays the hit reward.
func report_zombie_hit() -> void:
	add_points(HIT_REWARD)


## Reports a zombie dead: it pays its kill reward (`kind`, the torso by default). True when
## that was the round's last zombie: `round_ended` fires, the beat runs, and the next round
## starts by itself when the beat ends. A report while no round runs or the round is already
## finished is ignored (false, nothing paid).
func report_zombie_killed(kind: KillKind = KillKind.TORSO) -> bool:
	if round == 0 or zombies_remaining <= 0:
		return false
	add_points(kill_reward(kind))
	zombies_remaining -= 1
	if zombies_remaining > 0:
		return false
	round_ended.emit(round)
	_beat_remaining = ROUND_BEAT_SECONDS
	return true


## Advances the round's clocks by `delta` seconds (the caller's: the driver passes its
## physics tick, a test steps it by hand) and reports whether a zombie is due to spawn now:
## the round holds quota and the schedule is due. The run's first round holds its spawns a
## grace (`ROUND_ONE_GRACE`); a later round's first zombie is due at once; the gap is
## between two spawns. A due that goes unspawned (the map at `alive_cap`) is spent with
## the tick: the next one comes a gap later. While the inter-round beat runs the beat
## counts down and no zombie is due; when it ends the next round starts by itself.
func advance(delta: float) -> bool:
	if round == 0:
		return false
	if _beat_remaining > 0.0:
		_beat_remaining -= delta
		if _beat_remaining <= 0.0:
			_beat_remaining = 0.0
			next_round()
		return false
	if _grace_remaining > 0.0:
		_grace_remaining = maxf(0.0, _grace_remaining - delta)
		if _grace_remaining > 0.0:
			return false
	if zombies_to_spawn <= 0:
		return false
	_spawn_clock += delta
	if _spawn_clock < _next_spawn_at:
		return false
	_spawn_clock = 0.0
	_next_spawn_at = spawn_interval
	return true


## The seconds until the next zombie is due (the driver and the HUD read it): 0 while none
## is scheduled (no round, the quota spent) or one is due now; the beat's remaining seconds
## while the inter-round beat runs (a round that ended inside its grace owes the beat, not
## the grace); the grace's remaining seconds while the first round holds its spawns.
## `advance` is what releases a spawn.
func next_spawn_delay() -> float:
	if round == 0:
		return 0.0
	if _beat_remaining > 0.0:
		return _beat_remaining
	if _grace_remaining > 0.0:
		return _grace_remaining
	if zombies_to_spawn <= 0:
		return 0.0
	return maxf(0.0, _next_spawn_at - _spawn_clock)


# PERSISTENCE HOOK (a later PR): save/load plugs in here — the best run is saved locally
# and the game-over screen shows it. Until then the points live and die with the run:
# nothing here reads or writes a file. A save reads `points` (and the round, for the best
# run); a load gives the saved total back.


## Adds `amount` points (a fight paid). A non-positive `amount` is ignored: there is
## nothing to add.
func add_points(amount: int) -> void:
	if amount <= 0:
		return
	points += amount
	points_changed.emit(points)


## True when the run can pay `amount`: enough points and a cost that is a cost (the HUD's
## buy prompts read it).
func can_afford(amount: int) -> bool:
	return amount >= 0 and points >= amount


## Spends `amount` points: true and the points gone when the run can pay; false, nothing
## changed and `spend_rejected` said when it cannot. Spending nothing succeeds and changes
## nothing.
func spend_points(amount: int) -> bool:
	if not can_afford(amount):
		spend_rejected.emit(amount)
		return false
	if amount > 0:
		points -= amount
		points_changed.emit(points)
	return true
