# Design

**OC Zombie** is a round-based zombie survival shooter for the browser and the phone, made with Godot on the GDStudio
kit. You hold a small ruined compound against waves of the undead: every corpse is points, every point buys a plank of
wood, a gun off the wall, a round of ammunition or another room, and every round the dead come faster, thicker and
tougher. It is an original game studied from classic round-based zombies for its loop and numbers, never a copy of any
one game's map, names or assets.

## Pillars

- **The loop is the game.** Kill, earn, spend, survive one more round. Every system exists to feed that loop; nothing
  ships that does not serve it.
- **Readable on a phone first.** The build is judged at the narrowest phone held sideways: HUD, prompts and touch
  controls are sized and captured there, not in a desktop window.
- **Original work.** Classic zombies is studied for design and numbers; its content, layouts, names and assets are
  never copied. The map, the guns and the art are GDStudio's own.
- **Proof, not claims.** Every system lands with a GdUnit test and a capture (a browser probe for the web build), and
  sound lands with a clip to listen to.

## The loop

**The first minute.** You wake in a boarded-up room of Cinderfield with a pistol and a few rounds. The first zombies
shamble through the windows; you shoot them for points, hammer the boards back down, and find the next room. The
round counter ticks up as you clear each wave.

**The tenth minute.** You are running a circuit of the compound: buying guns off the walls and ammunition at a press
of a button, spending points to open the next door, repairing the barriers the horde is chewing through, and dumping a
magazine into the sprinters for headshot points. The round is thick and fast; you die when the boards give and the
room fills, and the run ends on a game-over screen that offers the next one.

## Scope (v1: the core loop)

In v1 the game is the core loop and nothing else:

| System | What it is | Page |
| --- | --- | --- |
| Rounds | Wave count, health and speed scaling, spawn cadence, the alive cap, round transitions | [Rounds](rounds.md) |
| Points | The economy: what earns points, what they buy, the caps | [Points](economy.md) |
| Cinderfield | The one map: layout, barriers, spawn points, wall-buy and door sites, theme | [Cinderfield](cinderfield.md) |
| Zombies | The enemy: look, AI profile, movement, attack, how they enter | [Zombies](zombies.md) |
| Barriers | Boardable windows: planks, the chew-through, repair-for-points | [Zombies](zombies.md#barriers) |
| Game over | Down means the run ends: the game-over screen and restart | (below) |

Deliberately **out of v1** (later, if the loop is fun): the mystery box, power-up drops (Max Ammo, Insta-Kill, Double
Points, Nuke, Carpenter), perk machines, the weapon-upgrade machine, multiplayer, more than one map, and dog rounds or
other special zombies — v1 has the one walker type ([Zombies](zombies.md)).

## Game over and restart

Solo: one down ends the run. A game-over screen shows the round reached and the points earned, offers a restart that
rebuilds the run from round one, and shows the run's best — the highest round and points reached — saved on the
device (Noah's call, 2026-12-23). The screen is a menu the router hosts, sized for the phone and reachable by tap.

## What the template gave us

OC Zombie started from the kit's 3D Third Person template. It brings the character controller and its rigs
([The character](character.md)), the weapon system (WeaponDef, Weapon, WeaponLoadout), hit zones, surface impacts and
the pooled effect emitter, the audio buses and first sounds ([Sound](sound.md)), the menus and pause ([Menus and
settings](menus.md)), the touch-controls layer, the minimap ([The minimap](minimap.md)), the bag and weapons
([Inventory](inventory.md)), and the web export. The round manager, the points economy, the barrier chew-and-repair,
the zombie spawn cadence and the game-over screen are built fresh on top. The template's own prototype level
([Prototype level](prototype-level.md), with its [map sections](map-sections.md)) is where the bare core loop lands
first, so it is playable and captured on a phone before the map is built; [Cinderfield](cinderfield.md) replaces it
once the loop is (Noah's call, 2026-12-23).

## The camera

OC Zombie keeps the template's **third-person Phantom Camera** (Noah's call, 2026-12-23) — not first person, despite
the genre's convention. The character work and the touch layout build on the template's camera as it ships.

## Open questions

- The proposals flagged in [Rounds](rounds.md) (the speed ramp) and [Points](economy.md) (the gun roster and prices)
  are confirmed on a phone playtest, not now.
