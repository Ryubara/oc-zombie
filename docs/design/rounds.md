# Rounds

A round is one wave of zombies. The wave spawns over a few seconds; when every zombie of the round is dead the round
ends, a short beat plays, and the next round begins harder. The run ends when the player goes down (see
[index](index.md#game-over-and-restart)).

## The curve

Health, count and the spawn cadence are the classic figures, kept as-is for v1; the speed ramp is designed against the
player's speeds, because the classic has no numeric speed table (its tiers are qualitative —
[research](../research/cod-zombies.md)). The climb is retuned only after a phone playtest says it slogs. Every number
is a script constant on `RoundManager` (`gameplay/rounds/round_manager.gd`), pinned by value in `test_round_manager`
and `test_balance_curve` — not an `@export` on a curve resource.

**Health.** A zombie's health climbs steeply and then compounds:

- Round 1 is 150 health, and each round adds 100 until round 9 (950).
- From round 10 the health grows by 10% per round instead: `950 × 1.1^(round − 9)`.

So round 10 is ~1,045, round 20 ~2,710, round 30 ~7,030, round 50 ~47,300. (Classic games hit a 32-bit overflow near
round 163; we cap the curve well before that so a round stays killable.)

**Count.** How many zombies the round holds, solo:

| Round | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Zombies | 6 | 8 | 13 | 18 | 24 | 27 | 28 | 28 | 29 |

From round 10 the count grows with the square of the round: `24 + ⌊0.09 × round²⌋` (round 10 is 33, round 20 is 60,
round 30 is 105, round 50 ~249). A round therefore takes longer each time, which is the climb.

**Alive cap.** No more than **24** zombies are on the map at once, whatever the round's count. The spawner holds a
reserve and releases the next zombie as one dies, so a big round trickles in rather than flooding the frame.

**Spawn cadence.** The gap between two spawns starts at ~2–3 s in round 1 and shrinks by 5% each round
(`× 0.95`), bottoming out near 0.08 s around round 64. Early rounds give the player room; later rounds come almost
continuously.

**Speed.** `min(5.0, 0.85 + 0.22 × (round − 1))` m/s: round 1 shambles at 0.85 — about half the player's walk (1.7)
— climbing 0.22 a round past the player's walk at round 5 (1.73) and the player's run (4.0) at round 15 (3.93), to
its cap of 5.0 at round 20: above the run, below the sprint (6.5). The driver scales each spawned body's profile and
tuning by the round's share of the scene's base (a body the pool reuses rescales from its base, never compounding);
the last steps under 3 m ask for a walk share, so the close-in crawl runs at about half the chase speed.

**The curve at a glance** — health, count, speed (m/s), spawn gap (s):

| Round | 1 | 5 | 9 | 10 | 15 | 20 | 30 | 50 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Health | 150 | 550 | 950 | 1,045 | 1,682 | 2,710 | 7,030 | 47,295 |
| Count | 6 | 27 | 29 | 33 | 44 | 60 | 105 | 249 |
| Speed | 0.85 | 1.73 | 2.61 | 2.83 | 3.93 | 5.0 | 5.0 | 5.0 |
| Gap | 2.02 | 1.65 | 1.34 | 1.28 | 0.99 | 0.76 | 0.46 | 0.16 |

## Spawning

Zombies enter at the map's [spawn points](cinderfield.md) (boardable windows and the yard) through the template's
`ai/spawner/` (`ai_spawner.gd` + `ai_pool.gd`), which already pools bodies and caps how many are live — that cap is the
24-alive rule above. A round's spawn list is drawn from the count curve; each spawn picks an entry point that is open
(a barrier the player has not fully repaired still lets zombies through, see [Zombies → Barriers](zombies.md#barriers)).

**Round-1 grace.** The run's first round holds its spawns 8 s (`ROUND_ONE_GRACE`) after it starts: Cinderfield's
markers sit inside the compound, so the horde's walk-in at its slow round-1 speed and a moment to orient come before
the first zombie reaches the idle spawn (first contact ~76–80 s in, where the bare schedule put it at ~17 s). Later
rounds hold nothing — their first zombie is due at once, as the cadence above says.

## Round transition

When the last zombie of a round dies, the round ends: a short beat (a counter and a sound) marks the change, then the
next round's spawn list begins. The HUD's round number updates here. There is no inter-round shop in v1 — the player
spends points between and during rounds at the wall-buys and doors.
