# Rounds

A round is one wave of zombies. The wave spawns over a few seconds; when every zombie of the round is dead the round
ends, a short beat plays, and the next round begins harder. The run ends when the player goes down (see
[index](index.md#game-over-and-restart)).

## The curve

The numbers below are the classic figures, kept as-is for v1 and retuned only after a phone playtest says the climb
slogs. Each is a designer-tunable `@export` on a round-curve resource, not a script constant.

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

**Speed.** Zombies move walk → run → sprint as the rounds climb. The classic mapping is fiddly (each zombie draws a
speed from a round value); for v1 we propose a simple three-step ramp — early rounds walk, mid rounds run, and from
about round 10 most sprint — as a tuning resource, not a copied formula. *(Proposed; confirm on playtest.)*

## Spawning

Zombies enter at the map's [spawn points](cinderfield.md) (boardable windows and the yard) through the template's
`ai/spawner/` (`ai_spawner.gd` + `ai_pool.gd`), which already pools bodies and caps how many are live — that cap is the
24-alive rule above. A round's spawn list is drawn from the count curve; each spawn picks an entry point that is open
(a barrier the player has not fully repaired still lets zombies through, see [Zombies → Barriers](zombies.md#barriers)).

## Round transition

When the last zombie of a round dies, the round ends: a short beat (a counter and a sound) marks the change, then the
next round's spawn list begins. The HUD's round number updates here. There is no inter-round shop in v1 — the player
spends points between and during rounds at the wall-buys and doors.
