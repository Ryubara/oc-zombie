"""The game's zombie body: the prototype mannequin's `form` male in the zombie palette.

Run it with the pinned Blender, headless, every path absolute (the kit's build command, kit #1149):

    blender -b --factory-startup -P build_zombie.py

It is the kit's `build_mannequins.py` on one look of its own: the prototype look `form` — the same
body numbers, the same skin, the same rig — patched with `ZOMBIE_PALETTE` below and named `zombie`,
then built for the `male` body only. The kit's build does the work and its `check_file` reads the
written file back before it is kept (the library's rest rotations to 1e-4, the 82 bones, the
triangle budgets, the feet on the floor, four influences a vertex with weights that sum to one,
the mirror); a rebuild writes the same bytes. What differs from `form_male.glb` is the nine
palette cells and nothing else — the body, the rig and the clips are the prototype's (the kit's
`docs/tools/blender/mannequin-rig.md`), so every library clip plays on it unchanged.

The file lands beside this script as `zombie_male.glb`; `zombie.tscn` wears it as the
`CharacterModel.variant`, so every zombie the horde spawns is drawn in the palette. The palette is
drawn by the build (the kit's `make_palette`), never downloaded: original work.
"""

import shutil
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROTOTYPE = HERE.parent / "prototype"
sys.path.insert(0, str(PROTOTYPE))

import styles  # noqa: E402

## The nine cells of the zombie palette, in the palette's order: main, panel, joint, left accent,
## right accent, visor, palm, sole, chest mark. The skin reads sickly at a distance and at night;
## the clothes and the eyes go darker than the form's; the two limb stripes keep the form's hues,
## decayed, so which limb is which still reads in a horde (the kit's readability rule); the chest
## mark stays a marker, faded.
ZOMBIE_PALETTE = [
    "#87a05e",  # main — the sickly skin green
    "#4e5947",  # panel — darker, mossy clothes
    "#242b22",  # joint — the near-black green bands at the joints
    "#b06a28",  # left accent — the form's orange stripe, rusted
    "#2f7f8f",  # right accent — the form's cyan stripe, muted to a teal
    "#0c110b",  # visor — near-black eyes, green-dark
    "#a8b183",  # palm — a pale, sickly green
    "#191e17",  # sole — dark
    "#a3923f",  # chest mark — faded mustard, still a front-from-back marker
]

styles.STYLES["zombie"] = {**styles.STYLES["form"], "palette": ZOMBIE_PALETTE}

# The build takes this process's arguments after `--` (its `main()` runs on import): the zombie
# look, the male body, and a scratch folder to build into — only the `.glb` is kept from it,
# beside this script. A failed check exits here before anything lands in the folder.
if "--" not in sys.argv:
    sys.argv.append("--")
if "--look" not in sys.argv:
    sys.argv += ["--look", "zombie"]
if "--body" not in sys.argv:
    sys.argv += ["--body", "male"]
_scratch: str | None = None
if "--out" not in sys.argv:
    _scratch = tempfile.mkdtemp(prefix="zombie_build_")
    sys.argv += ["--out", _scratch]

import build_mannequins  # noqa: E402,F401  (runs the kit's main() with the arguments above)

built = Path(sys.argv[sys.argv.index("--out") + 1]) / "zombie_male.glb"
shutil.move(str(built), str(HERE / "zombie_male.glb"))
if _scratch is not None:
    shutil.rmtree(_scratch, ignore_errors=True)
print(f"ZOMBIE {HERE / 'zombie_male.glb'}")
