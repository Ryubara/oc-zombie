# P-1 Sidearm

The game's starting pistol (free, wall-buy at the side of the spawn): an original compact
striker-fired silhouette — an angular slide with a sloped nose, no hammer, a blocky grip with proud
panels and a brass floor plate hanging below it. Not the template's 1911-type pistol; the two read
apart at a glance and at phone size. Original work — no real maker's design, no other game's asset.

**Blockout phase.** The detail pass (after Noah approves the blockouts) adds chamfers, slide
serrations and the far level; the wiring PR (after the fire-feel lane lands) points the weapon
scenes at this file.

## The file

- `p1_sidearm.glb` — one mesh family, one material (`Weapons`, the shared 4 x 4 palette atlas the
    build draws), 584 triangles (budget 1500), 0.183 x 0.044 x 0.187 m. Godot extracts the palette
    as `p1_sidearm_weapons_palette.png` on import.
- `build_p1_sidearm.py` — the build. Kit weapon axes: 1 unit = 1 m, up +Z, the muzzle along -X,
    thin across Y; the origin is the grip (the centre of the handle where the middle finger wraps).

## Nodes and sockets

- `Pistol` — the frame, grip, guard and tang (the root, origin at the grip).
- `Slide` — runs back along +X at the shot, origin at its rear. `Magazine` — drops along the grip,
    origin at the well's mouth.
- `Muzzle` — the barrel's open end, -Z out of the barrel in Godot. `Eject` — the port on the right.
- `Grip` — the right hand's handle at the origin (+Y up the handle, -Z along the barrel in Godot).
    `Trigger` — the trigger's front face. `Support` — over the right hand's fingers on the front
    strap, the `Grip`'s axes (the template pistol's socket contract, kit #1001).

The grip keeps the template pistol's family size (the chunky cross-section the kit's clips' fist
was made for) so the solved hand holds carry over; the wiring PR re-solves them anyway.

## Rebuild

With the pinned Blender, headless, every path absolute:

```text
blender -b --factory-startup -P build_p1_sidearm.py -- [--out <folder>] [--scale 1.0] [--chunk 1 1 1]
```

The build checks the budget, the one material, the nodes, the muzzle's place and the grip's origin
before it exports, then reads the written file back and fails if the read-back disagrees. Rebuilds
are geometry-identical (the glTF export's triangle order is not byte-stable — kit building.md).
