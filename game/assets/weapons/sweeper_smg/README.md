# Sweeper SMG

The game's ~1,500-point wall-buy (back rooms): an original compact SMG silhouette — a stubby Dark
box receiver with a rust rear plate, a short barrel under a plain step muzzle, a black handguard
with a vertical foregrip hanging below it, a straight box magazine just forward of the guard and a
brass floor plate. No stock: the shortest gun of the set (~0.42 m). Original work — no real maker's
design, no other game's asset.

**Blockout phase.** The detail pass (after Noah approves the blockouts) adds chamfers and the far
level; the wiring PR (after the fire-feel lane lands) points the weapon scenes at this file.

## The file

- `sweeper_smg.glb` — one mesh family, one material (`Weapons`, the shared 4 x 4 palette atlas the
    build draws), 396 triangles (budget 1500), 0.416 x 0.055 x 0.174 m. Godot extracts the palette
    as `sweeper_smg_weapons_palette.png` on import.
- `build_sweeper_smg.py` — the build. Kit weapon axes: 1 unit = 1 m, up +Z, the muzzle along -X,
    thin across Y; the origin is the grip.

## Nodes and sockets

- `Rifle` — the barrel, receiver, handguard, foregrip, grip and guard (the root, origin at the grip).
- `Bolt` — the charging handle at the receiver's right, origin at its centre. `Magazine` — the box
    magazine, drops along the well, origin at the well's mouth.
- `Muzzle` — the step's open end, -Z out of the barrel in Godot. `Eject` — the cover on the right.
- `Grip` — the right hand's handle at the origin (+Y up the handle, -Z along the barrel in Godot).
    `Trigger` — the trigger's front face. `Support` — the vertical foregrip's middle, 18.1 cm ahead
    of the grip, +Z up the foregrip and +Y along the barrel (the template rifle's socket contract,
    kit #886 — the kit lists a vertical foregrip as a support socket).

The foregrip is the signature mass: a block hanging 6 cm below the handguard with bare tube behind
it, the read that survives 42 px/m (kit building.md). The wiring PR re-solves the two-hand holds
anyway.

## Rebuild

With the pinned Blender, headless, every path absolute:

```text
blender -b --factory-startup -P build_sweeper_smg.py -- [--out <folder>] [--scale 1.0] [--chunk 1 1 1]
```

The build checks the budget, the one material, the nodes, the muzzle's place and the grip's origin
before it exports, then reads the written file back and fails if the read-back disagrees. Rebuilds
are geometry-identical (the glTF export's triangle order is not byte-stable — kit building.md).
