# Ridgeway Carbine

The game's ~500-point wall-buy (main hall): an original carbine silhouette — a long barrel under a
stepped muzzle brake, a boxy Dark receiver with a rust ejection cover, olive handguard, grip and
fixed stock with a black butt pad. Not the template's rifle (no carry handle, a straight olive
furniture line); it is the long gun of the set, ~0.93 m against the template's 0.82 m. Original
work — no real maker's design, no other game's asset.

**Blockout phase.** The detail pass (after Noah approves the blockouts) adds chamfers, vents and
the far level; the wiring PR (after the fire-feel lane lands) points the weapon scenes at this
file.

## The file

- `ridgeway_carbine.glb` — one mesh family, one material (`Weapons`, the shared 4 x 4 palette atlas
    the build draws), 596 triangles (budget 1500), 0.934 x 0.056 x 0.187 m. Godot extracts the
    palette as `ridgeway_carbine_weapons_palette.png` on import.
- `build_ridgeway_carbine.py` — the build. Kit weapon axes: 1 unit = 1 m, up +Z, the muzzle along
    -X, thin across Y; the origin is the grip.

## Nodes and sockets

- `Rifle` — the barrel, receiver, handguard, stock, grip and guard (the root, origin at the grip).
- `Bolt` — the charging handle at the receiver's right rear, origin at its centre. `Magazine` —
    the box magazine, drops along the well, origin at the well's mouth.
- `Muzzle` — the brake's open end, -Z out of the barrel in Godot. `Eject` — the cover on the right.
- `Grip` — the right hand's handle at the origin (+Y up the handle, -Z along the barrel in Godot).
    `Trigger` — the trigger's front face. `Support` — the handguard's rear, 20.7 cm ahead of the
    grip, +Z up and +Y along the barrel (the template rifle's socket contract, kit #886).

The support sits where the template rifle's solved left hand reaches (the kit moved its support 4 cm
back for the mannequin's arm, gdstudio #886); the wiring PR re-solves the two-hand holds anyway.

## Rebuild

With the pinned Blender, headless, every path absolute:

```text
blender -b --factory-startup -P build_ridgeway_carbine.py -- [--out <folder>] [--scale 1.0] [--chunk 1 1 1]
```

The build checks the budget, the one material, the nodes, the muzzle's place and the grip's origin
before it exports, then reads the written file back and fails if the read-back disagrees. Rebuilds
are geometry-identical (the glTF export's triangle order is not byte-stable — kit building.md).
