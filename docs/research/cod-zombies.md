# Research: classic round-based zombies

What the classic round-based zombie mode does, and the numbers OC Zombie keeps or adapts. This is design reference,
gathered before building; the game's own numbers live on the [design](../design/index.md) pages.

## The loop

Round-based survival: the player holds a bounded map against waves of zombies. Points are earned by fighting and
repairing and spent on guns, ammunition, doors and (in the full game) perks and upgrades. Each round is thicker,
faster and tougher than the last; zombies enter through boarded windows, holes and dirt mounds. The run ends when the
player goes down. Solo, one down ends it; co-op adds revives. *(Sources: the mode's general design, e.g. the Call of
Duty wiki's "Zombies (Treyarch)" and beginner guides.)*

## The numbers we kept

- **Health.** Round 1 is 150; +100 per round to 950 at round 9; then +10% per round (round 10 ~1,045, round 20
  ~2,710, round 30 ~7,030, round 50 ~47,300). Classic engines overflow a 32-bit health near round 163 (the
  "insta-kill rounds"); we cap the curve earlier. *(Source: the zombies' health curve, community-measured; e.g. Jack
  Hanke, "The Math of COD Zombies", and the ZFRR round write-ups.)*
- **Count (solo).** Rounds 1–9 are 6, 8, 13, 18, 24, 27, 28, 28, 29; from round 10 it is `24 + ⌊0.09 × round²⌋`
  (round 10 = 33, round 20 = 60, round 30 = 105). *(Source: the per-round zombie-count formulas, e.g. Jack Hanke and
  the denkirson forum spreadsheet; the Call of Duty wiki "Zombies (Treyarch)" amount section.)*
- **Alive cap.** 24 zombies on the map at once (25 on one classic map); the reserve trickles in as they die.
  *(Source: the concurrent-max rule in the wiki and community guides.)*
- **Spawn cadence.** ~2–3 s between spawns in round 1, ×0.95 per round, floor ~0.08 s near round 64. *(Source: the
  spawn-delay curve, community-measured.)*
- **Points.** Non-lethal hit 10, torso 60, limb 50, headshot 100, melee 130; a barrier plank 10 (capped, rising with
  the round). *(Source: the Call of Duty wiki "Points (Zombies)" earn table.)*
- **Costs.** Wall-gun 100–6,000; ammunition half the gun's price; doors 750–3,000; (box 950, upgrade 5,000, perks
  500–3,000 — out of v1). *(Source: the wiki "Points (Zombies)" cost table.)*

## What we adapt rather than copy

- **Speed.** The classic walk→run→sprint mapping is fiddly (a per-zombie draw from a round value); v1 uses a simple
  three-step ramp as a tuning resource instead.
- **Names and map.** "Points" and "zombies" are universal and stay; the map (Cinderfield), the guns and the art are
  original. Nacht der Untoten and the other classic maps are visual reference only — their layouts, names and assets
  are never reproduced.
- **Scope.** v1 is the core loop only; the box, power-ups, perks and the upgrade machine are later.

## Sources

- Call of Duty wiki — "Zombies (Treyarch)", "Points (Zombies)".
- Jack Hanke — "The Math of COD Zombies" (the count and health formulas).
- ZFRR — round write-ups (spawn cadence, speed, the health overflow).
- denkirson forum — "Zombie Stats" (the per-round count spreadsheet, spawn times).
- Community beginner guides (the loop, barriers, power-ups).

These informed the design and the numbers above; nothing was copied beyond short quotes with their links.
