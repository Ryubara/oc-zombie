# Zombies

The zombies are the horde: relentless, melee-only, and endless in number but capped live on the map. They are built on
the template's AI system, not from scratch.

## What a zombie is

The template's `AiProfile` is "the only game-specific part of an AI character: a copy of a file is another kind." A
zombie is therefore `profiles/zombie.tres` on the existing enemy body, set to be relentless:

| Profile value | Zombie | Why |
| --- | --- | --- |
| `courage`, `aggression` | 1.0 | never flees, always seeks the player |
| `flee_below_health` | 0 | a zombie does not break off when hurt |
| combat | melee only | `attack_range` reach, no shooting |
| `faction` | hostile to the player | the hostile faction in the AI relations table makes it an enemy |
| movement | 0.85 m/s shambling in round 1, +0.22 a round to a 5.0 cap at round 20 | the [round speed curve](rounds.md#the-curve) |
| think rate | tuned for a crowd | the `AiBudget`/`AiDirector` tiering keeps 24 bodies cheap |

The body is the prototype-mannequin **male** (the template's enemy body) retextured as a zombie — sickly skin, a
tattered WWII-era silhouette — per the [Cinderfield](cinderfield.md) theme. Original Blender zombie models via the
kit's pipeline come later; the retextured mannequin is the v1 look so the loop is playable fast.

v1 has **one zombie type** (Noah's call, 2026-12-23): the walker above, whose speed and health scale with the round.
Dog rounds and other special zombies are later additions, like the mystery box and the perks.

## Behaviour

A zombie notices the player (its senses), paths to them across the compound (the AI navigation), and swings when in
`attack_range`. Its swing is the unarmed category's blow — 15 damage, about seven of which bring the player's 100
health down — while every melee path the player fights with kills a round-1 zombie in one blow (the anchor,
[economy](economy.md)). It takes damage through the template's `HitZones` (the eleven body parts that follow the
skeleton): a shot to the head is a headshot and pays the [headshot points](economy.md), a body shot pays less. When
its `Health` runs out it dies (the template's ragdoll/death), pays points, and frees a slot under the 24-alive cap so
the spawner releases the next reserve zombie. Its speed scales with the round on the body the driver spawns it from
(the [speed curve](rounds.md#the-curve)); the shared profile never mutates, so a zombie a stale round left walking
keeps its own pace.

Zombies do not open doors or use tools; they come through the [barriers](#barriers) and the open rooms. A barrier the
player has repaired still lets a zombie through once it is chewed open again — the defence is temporary by design.

## Barriers {#barriers}

Barriers are the boardable windows of [Cinderfield](cinderfield.md): the openings zombies enter and the player holds.

- **Planks.** A barrier is a window with a few plank segments (the classic window holds up to six). Each plank is a
  `PhysicsProp`-like part with its own health.
- **The chew-through.** When a zombie's path to the player is blocked by a boarded window, it attacks the barrier: the
  planks lose health over the round and come off one by one. With no planks left the window is open and zombies pour
  through its [spawn point](rounds.md).
- **Repair for points.** The player holds the interact button on a boarded window to hammer a plank back on, earning
  [barrier-repair points](economy.md) (10 a plank, capped per window, the cap rising with the round). Repairing is
  how the player earns early points and buys time.
- **Doors vs barriers.** A [door](economy.md) is a points-gated opening the player spends to open; a barrier is a
  zombie entry the player holds with planks. Both use the template's interact button and `Interactable`/`TriggerZone`
  components.

The barrier's plank health, chew rate and repair cadence are tuning resources, captured on a phone before they ship.
