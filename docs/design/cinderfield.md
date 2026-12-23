# Cinderfield

Cinderfield is the one map of v1: a small ruined compound on the edge of a burnt-out village, studied for its feel
from classic round-based zombies (a boarded-up building, a night setting, a bell tower on the horizon) but built as an
original layout with original, GDStudio-made assets. It is the whole of the first game — one map, played until the run
ends. It is built after the bare core loop is playable on the template's prototype level (Noah's call, 2026-12-23),
not before: the loop is developed and captured on that level first.

## Theme and mood

A World-War-II-era village at night, half-reduced to rubble: boarded windows, sandbags, a chapel, a field of dead
grass, and a bell tower that catches what light there is. The palette is cold night blues and browns lit by warm
interior lamps and muzzle flash, so the zombies read as dark silhouettes against lit rooms. The look is the
prototype-mannequin and kit surfaces first (retextured, per the [Zombies](zombies.md) page), with original Blender
assets later; nothing is copied from any existing game.

## Layout (concept)

One bounded compound the player circles, opening up as points are spent. A first sketch, to be measured and captured
before it is built (the kit's level-design principles: loops, sightlines, spawns, pacing, landmarks, reach):

- **The start room** — a small boarded-up chapel or farmhouse where the run begins: one wall-buy, one boardable
  window, a door onward. The player is never alone but never overwhelmed here.
- **The main hall** — the circuit's hub: several boardable windows (the zombie entry points), a second wall-buy, a
  door to the back rooms. Sightlines across the hall let the player see a window give way before the horde is in.
- **The back rooms / cellar** — opened with points later in the run; tighter quarters where a barrier failing is
  deadly, rewarding the player who kept the front held.
- **The yard and the tower** — an open stretch outside a window or two, with the bell tower as the landmark that orients
  the player on the phone's small screen.

The loop is a circuit, not a dead end: every room connects back toward the start, so the player can fall back, repair
and re-hold. Spawn points sit at the windows and the yard; the player spawns in the start room.

## Sites

| Site | What it is | System |
| --- | --- | --- |
| Boardable windows | Planked openings zombies chew through; the player repairs them for points | [Barriers](zombies.md#barriers) |
| Wall-buys | Fixed spots selling a named gun for points (and its ammunition) | [Points](economy.md) |
| Doors | Points-gated openings between rooms, on the interact button | [Points](economy.md) |
| Spawn points | Where a round's zombies enter (windows, yard), pooled by the AI spawner | [Rounds](rounds.md) |
| The bell tower | The landmark; orients the player, no gameplay gate | — |

## Building it

Cinderfield is built from the kit's prototype surfaces and modular-kit pipeline (`tools/blender/` build scripts, the
`ProtoBlock` grid for the base, retextured mannequin and kit props for the cast), lit for the web first (Compatibility
renderer, baked lightmaps), and captured with the level tour before it ships. The exact room dimensions, spawn counts
and sightlines are measured and written here once built, not guessed.
