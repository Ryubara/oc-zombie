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

## Layout (as built)

One bounded compound the player circles, opening up as points are spent. Measured off the built blockout (2026-12-23),
in Cinderfield's own metres — the prototype level stands at the world's origin and Cinderfield 300 m south of it, so
every figure is local to the map:

- The compound is 28 × 42 m (x −14..14, z −34..8) behind 5 m walls. The building — start room, hall and back rooms —
  carries a roof slab (y 5.0..5.4); the yard is open to the sky.
- **The start room** — 13 × 8 m south of the hall (between the start walls at x ±6.25, z −0.5..7.5); the player spawns
  at (0, 1.5) facing the hall through the 5 m doorway. Rubble pockets flank it west and east. The sketch's start-room
  wall-buy and boardable window are not built: the two wall-buys and the four windows carry the economy and the horde,
  and the start room stays the safe fallback (flagged for the record; the layout is frozen).
- **The main hall** — 27.5 × 18.5 m (x −13.75..13.75, z −18.75..−0.25), the circuit's hub. Boardable windows: west ×2
  (3 m wide, centres z −15 and −9, heads at 2.9 m), east ×1 (z −5), and the back rooms' south window (3 m, x 10,
  z −8.75). The north wall carries a 3 m gateway (x −1.5..1.5) and a 3 m breach (x −11.5..−8.5), both lintelled to
  3 m, leading to the yard.
- **The back rooms** — x 6.25..13.75, z −18.75..−8.75 behind the paid door (a 2.5 m opening, z −14.75..−12.25, in the
  wall at x 6.25; 750 points). Tighter quarters where a barrier failing is deadly; the Sweeper wall-buy stands on
  their east wall.
- **The yard and the tower** — 27.5 × 15 m north of the hall (z −33.75..−18.75), open sky, the well, sandbags and
  rubble. The bell tower (4 × 4 × 12 m at (10.5, −30), with cap, spire and beacon to 14.4 m) is the landmark that
  orients the player on the phone's small screen.

The loop is a circuit, not a dead end: every room connects back toward the start, so the player can fall back, repair
and re-hold.

- **Spawn markers** stand inside the compound at the windows' and yard's eye line — (−12, −15) and (−12, −9) at the
  west windows, (0, −26) and (−12.5, −27) in the yard — so each marker's eye line to the spawn is clear (the v1
  sight-notice contract) and the horde's walk-in is its walk from marker to player. The chew economy is unchanged:
  the markers sit a stride and a half from the planks and the chew sensor reaches them.
- **Wall-buys**: the Ridgeway Carbine (500) on the hall's south wall at (−5, −0.65); the Sweeper SMG (1,500) on the
  back rooms' east wall at (13.35, −11) — the economy page's two prices at the hall and back-room placements.
- The paid door's cell is baked into the arena navmesh as an opened route: the door is an `AnimatableBody3D` and never
  blocks a bake; the route opens when the door opens.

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
renderer) and captured at the phone's size before it ships. The night is dynamic lights — a shadowed moon, five room
and tower lamps with emissive bulbs, glow and exponential fog — not baked lightmaps: the kit's spike measured baking
as bad and unexplainable until a follow-up makes it right (kit `compat-lighting`), so a lightmap bake stays a
follow-up, and the light-cap suite (`tests/world/test_cinderfield_lighting.gd`) guards the rig. The exact room
dimensions, spawn counts and sightlines are measured and written above (2026-12-23), not guessed.
