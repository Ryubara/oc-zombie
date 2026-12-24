# Points

Points are the run's only currency: earned by fighting and repairing, spent to arm and open the compound. They are
shown on the HUD and on the buy prompts. (Classic games call the same thing "essence" in later entries; we keep the
universal word **points**.)

## Earning

Points come from acting on the zombies and the barriers. The classic rates, kept for v1:

| Action | Points |
| --- | --- |
| A non-lethal hit | 10 |
| A lethal torso hit | 60 |
| A lethal limb hit | 50 |
| A lethal headshot | 100 |
| A melee kill | 130 |
| Repairing a barrier plank | 10 (capped per window; the cap rises with the round) |

Headshots and melee pay more than body hits, so the loop rewards aim and courage. Hits on a zombie that is already
dying do not pay (no farming a corpse). The exact per-hit split and the barrier cap are tuning resources.

Melee is also the safest way to open a round: the balance sweep's anchor is that a round-1 zombie dies to ONE blow
from every melee path — fists, pistol whip, rifle butt — in every hit zone. Each path's blow counts 300 before the
zone's share, and the weakest zone (the arms, ×0.6) still kills the 150 health; the classic BO1 combat knife worked
the same way (150 a hit, one-shot on round 1). The zombie's own blow stays 15: the player's 100 health survives
about seven of them.

## Spending

| Buy | Cost (classic range) | Notes |
| --- | --- | --- |
| A wall-gun | 100 – 6,000 | A fixed spot sells a named gun; price scales with the gun's power |
| Ammunition | half the gun's wall price | Refills the reserve of the gun being bought |
| A door | 750 – 3,000 | On the interact button; opens the next room of [Cinderfield](cinderfield.md) |
| A barrier plank | (earns points, see above) | Repairs are paid, not bought |

Ammo costs half what the gun cost off the wall. A wall-bought gun arrives with its magazine full and its whole reserve
with it, so the ammo sale is no companion purchase at the moment of the buy — it tops the reserve up once the fighting
has spent it down. Doors are one-time per opening. *(Costs are proposals within the classic ranges; confirm the roster
below.)*

## The v1 gun roster

Two wall-buys and the starting pistol keep v1 tight; the prices sit in the classic ranges. The names are **original** —
invented designators that fit [Cinderfield](cinderfield.md)'s theme, not any game's roster and not real-world arms:

| Gun | Where | Price | Kind | Damage per shot |
| --- | --- | --- | --- | --- |
| "P-1 Sidearm" | starting weapon | free | hitscan, small magazine | 34 — five body hits kill a round-1 zombie, two head hits |
| "Ridgeway Carbine" | wall-buy, main hall | ~500 | full-auto rifle | 50 — three body hits, one head hit |
| "Sweeper SMG" | wall-buy, back rooms | ~1,500 | automatic, close range | 55 at 13 shots a second |

The damage numbers are the balance sweep's (2026-12-24): the pistol stays viable from the start — a round-1 to
round-3 zombie dies within one magazine, as the classic M1911 managed its round 1; the Carbine is the wall-gun
upgrade that feels like one (2.4× the pistol's damage per second); the Sweeper buys the Carbine's rate of fire at
close range for triple the price.

The template's `weapon/` already ships a pistol and an automatic rifle as `WeaponDef`s, so the roster is mostly new
`WeaponDef` resources (numbers, magazine, sounds) at the prices above, plus the wall-buy sites and prompts. Ammo
refills reuse the weapon's reserve. *(Noah confirmed this three-gun roster for v1, 2026-12-23; the Carbine is
full-auto — his call the same day, the Sweeper keeping the late-game slot — and names and prices stay tuning
resources, not lore.)*

## Out of v1

The mystery box (950), power-up drops, perk machines and the weapon-upgrade machine (5,000) are classic spend sinks but
are deliberately out of the core-loop scope; they are later additions if the loop needs them.
