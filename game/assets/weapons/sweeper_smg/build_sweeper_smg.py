"""Build the Sweeper SMG and export it to glTF.

The game's ~1,500-point wall-buy: an original compact SMG silhouette — a stubby Dark box receiver
with a rust rear plate, a short barrel under a plain step muzzle, a black handguard with a vertical
foregrip hanging below it (the mass rule: a block with bare tube behind it, kit building.md), a
straight box magazine just forward of the guard and a brass floor plate. No stock: the shortest gun
of the set (~0.42 m), the fastest-looking one. It is not any real maker's SMG and not the template
rifle: the three v1 guns read apart at a glance and at phone size. Drawn at the real length with
cross-sections about 1.5 times real (the chunky read of the Toon Shooter kit, kit
`docs/tools/blender/modelling.md`); the grip keeps the template rifle's family size so the solved
two-hand holds carry over (the wiring PR re-solves them anyway).

Run it with the pinned Blender, headless, every path absolute:

    blender -b --factory-startup -P build_sweeper_smg.py -- [--out <folder>] [--scale 1.0] [--chunk 1 1 1]

Axes are the kit's weapon axes (kit `docs/tools/blender/weapons.md#axes-origin-and-the-hold`):
1 unit = 1 m, up +Z, the muzzle along -X, thin across Y; in Godot the muzzle is -X, up +Y and the
gun's left +Z. The file holds:

- `Rifle`: the barrel, receiver, handguard, foregrip, grip and trigger guard (the root, origin at
  the grip);
- `Bolt`: the charging handle at the receiver's right, origin at its centre;
- `Magazine`: the box magazine, drops along the well, origin at the well's mouth;
- `Muzzle`: the step's open end, -Z out of the barrel in Godot; `Eject`: the cover on the right;
- `Grip`: the right hand's handle at the origin, +Y up the handle in Godot and -Z along the barrel;
  `Trigger`: the trigger's front face, -Z the press (backward);
  `Support`: the left hand's handle on the vertical foregrip, +Z up the grip and +Y along the
  barrel (the template rifle's socket contract, kit #886).

The build checks the budget, the material count, the nodes, the muzzle's place and the grip's origin
before it exports, then reads the written file back (a fresh import of the glb: the same checks on
the file Godot will actually load) and fails the run if the read-back disagrees.
"""

import argparse
import itertools
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

NAME = "sweeper_smg"
BUDGET = 1500  # kit docs/tools/blender/weapon-models/building.md#budgets: a held or world weapon
BEVEL = 0.006
ROUGHNESS = 0.415
METALLIC = 0.4

# The game's weapon palette, one 8 px swatch each in a 4 x 4 grid: the three v1 guns share it so the
# set reads as one family at night. Original colours (not the template's Toon Shooter cells).
PALETTE = {
    "Gunmetal": "#6d7078",
    "Steel": "#4a4e57",
    "Dark": "#23262c",
    "Black": "#17191d",
    "Slate": "#82868f",
    "Silver": "#b9bcc2",
    "Olive": "#5f6b52",
    "Tan": "#a3865c",
    "Brass": "#c9a24b",
    "Rust": "#94503c",
    "Brown": "#4d3b2a",
    "Bone": "#d8d2c4",
}
GRID = 4
SWATCH_PX = 8


def hex_rgb(h):
    return tuple(int(h[i : i + 2], 16) / 255 for i in (1, 3, 5))


def swatch_uv(colour):
    """UV of the centre of a palette swatch (row 0 at the top of the image)."""
    i = list(PALETTE).index(colour)
    return Vector(((i % GRID + 0.5) / GRID, 1 - (i // GRID + 0.5) / GRID))


def palette_image():
    """The palette atlas as a packed Blender image (the glb embeds it; Godot extracts it beside the glb)."""
    size = GRID * SWATCH_PX
    img = bpy.data.images.new("weapons_palette", size, size, alpha=False)
    px = [0.0] * (size * size * 4)
    for i, h in enumerate(PALETTE.values()):
        r, g, b = hex_rgb(h)
        col, row = i % GRID, i // GRID
        for y in range(SWATCH_PX):
            for x in range(SWATCH_PX):
                py = size - 1 - (row * SWATCH_PX + y)  # Blender's pixel rows start at the bottom
                k = (py * size + col * SWATCH_PX + x) * 4
                px[k : k + 4] = [r, g, b, 1.0]
    img.pixels = px
    img.pack()
    return img


def atlas_material(img):
    """The one weapon material: the palette, nearest-filtered, roughness 0.415, metallic 0.4, backface culling."""
    m = bpy.data.materials.new("Weapons")
    m.use_backface_culling = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = ROUGHNESS
    bsdf.inputs["Metallic"].default_value = METALLIC
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Closest"
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.nodes.active = tex
    return m


class Builder:
    """Collects the parts of one model as separate closed objects, then joins them into one mesh."""

    def __init__(self, name, material, chunk):
        self.name, self.material, self.chunk = name, material, chunk
        self.parts = []

    def _finish(self, bm, colour, bevel):
        bmesh.ops.scale(bm, vec=self.chunk, verts=bm.verts)
        me = bpy.data.meshes.new(f"{self.name}_part")
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new(me.name, me)
        bpy.context.scene.collection.objects.link(o)
        if bevel:
            mod = o.modifiers.new("chamfer", "BEVEL")
            mod.width = bevel
            mod.segments = 1
            mod.limit_method = "ANGLE"
            mod.angle_limit = math.radians(40)
            mod.use_clamp_overlap = True
            dg = bpy.context.evaluated_depsgraph_get()
            new = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
            o.modifiers.clear()
            o.data = new
        uv = o.data.uv_layers.new(name="UVMap")
        s = swatch_uv(colour)
        for loop in uv.data:
            loop.uv = s
        self.parts.append(o)
        return o

    def box(self, center, size, colour, bevel=BEVEL, rot=None):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        m = Matrix.Translation(center)
        if rot:
            m = m @ Matrix.Rotation(rot[2], 4, "Z") @ Matrix.Rotation(rot[1], 4, "Y") @ Matrix.Rotation(rot[0], 4, "X")
        m = m @ Matrix.Diagonal((*size, 1))
        bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
        return self._finish(bm, colour, bevel)

    def cyl(self, p0, p1, radius, colour, segs=12, bevel=0.0):
        p0, p1 = Vector(p0), Vector(p1)
        axis = p1 - p0
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=radius, radius2=radius, depth=axis.length)
        rot = Vector((0, 0, 1)).rotation_difference(axis.normalized()).to_matrix().to_4x4()
        bmesh.ops.transform(bm, matrix=Matrix.Translation((p0 + p1) / 2) @ rot, verts=bm.verts)
        return self._finish(bm, colour, bevel)

    def prism(self, profile, y0, y1, colour, bevel=BEVEL):
        """A side profile [(x, z), ...] (counter-clockwise seen from -Y) extruded from y0 to y1."""
        bm = bmesh.new()
        vs = [bm.verts.new((x, y0, z)) for x, z in profile]
        face = bm.faces.new(vs)
        ext = bmesh.ops.extrude_face_region(bm, geom=[face])
        moved = [g for g in ext["geom"] if isinstance(g, bmesh.types.BMVert)]
        bmesh.ops.translate(bm, vec=(0, y1 - y0, 0), verts=moved)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        return self._finish(bm, colour, bevel)

    def bar(self, points, width, thick, colour, y=0.0, bevel=0.0):
        """A bent bar through side-view points [(x, z), ...]: one box per segment, overlapping at the joints."""
        for (x0, z0), (x1, z1) in itertools.pairwise(points):
            d = Vector((x1 - x0, 0, z1 - z0))
            ang = math.atan2(d.z, d.x)
            self.box(
                ((x0 + x1) / 2, y, (z0 + z1) / 2),
                (d.length + thick * 0.9, width, thick),
                colour,
                bevel=bevel,
                rot=(0, -ang, 0),
            )

    def join(self, name):
        me = bpy.data.meshes.new(name)
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        bm = bmesh.new()
        for p in self.parts:
            bm.from_mesh(p.data)
        bm.to_mesh(me)
        bm.free()
        for p in self.parts:
            bpy.data.objects.remove(p)
        me.materials.append(self.material)
        for poly in me.polygons:
            poly.use_smooth = False
        return o


# ---- the Sweeper SMG, in drawing units (metres, the muzzle along -X) -----------------------------------------------

D, S, K, R, B = "Dark", "Steel", "Black", "Rust", "Brass"  # the Sweeper's cells: dark box, rust marks, brass foot


def body(b):
    """The barrel, receiver, handguard, foregrip, grip and trigger guard — everything that stays."""
    # The plain step muzzle and the short barrel under it.
    b.cyl((-0.3, 0, 0), (-0.28, 0, 0), 0.016, D, segs=8)
    b.cyl((-0.277, 0, 0), (-0.15, 0, 0), 0.013, S, segs=10)
    b.box((-0.26, 0, 0.019), (0.012, 0.014, 0.016), D, bevel=0)  # front sight
    # The stubby box receiver, its top cover and the rust rear plate — the Sweeper's mark.
    b.box((-0.03, 0, 0.008), (0.26, 0.046, 0.072), D, bevel=BEVEL)
    b.box((-0.02, 0, 0.048), (0.2, 0.038, 0.012), S, bevel=0)
    b.box((0.108, 0, 0.004), (0.016, 0.042, 0.06), R, bevel=0)
    b.box((0.03, 0.0245, 0.014), (0.05, 0.005, 0.018), R, bevel=0)  # ejection cover, right
    # The handguard and the vertical foregrip hanging below its front: a block with bare tube
    # behind it, the signature mass at phone size (kit building.md).
    b.box((-0.135, 0, -0.002), (0.07, 0.044, 0.056), K, bevel=0.004)
    b.prism([(-0.148, -0.024), (-0.118, -0.024), (-0.124, -0.092), (-0.154, -0.092)], -0.015, 0.015, K, bevel=0.003)
    # The black grip, raked back about 17 degrees, and the trigger guard and trigger.
    b.prism([(0.014, -0.02), (0.052, -0.02), (0.076, -0.098), (0.038, -0.098)], -0.017, 0.017, K, bevel=0.004)
    b.bar([(-0.016, -0.024), (-0.018, -0.046), (-0.002, -0.06), (0.026, -0.06), (0.038, -0.038)], 0.013, 0.008, D)
    b.bar([(0.008, -0.024), (0.006, -0.036), (0.012, -0.048)], 0.008, 0.007, S)


def bolt(b):
    """The charging handle at the receiver's right: its own node, origin at its centre."""
    b.box((0.085, 0.026, 0.026), (0.026, 0.012, 0.012), S, bevel=0)


def magazine(b):
    """The straight box magazine just forward of the guard; the brass floor plate is its foot."""
    b.prism([(-0.058, -0.024), (-0.018, -0.024), (-0.022, -0.108), (-0.062, -0.108)], -0.013, 0.013, D, bevel=0)
    b.box((-0.042, 0, -0.114), (0.048, 0.03, 0.012), B, bevel=0)


NODES = {
    "Bolt": (bolt, (0.085, 0.026, 0.026)),  # the handle's centre: it runs back along +X at the charge
    "Magazine": (magazine, (-0.038, 0.0, -0.024)),  # the well's mouth: it drops along the well
}
MUZZLE = (-0.3, 0.0, 0.0)  # the step's front face on the bore
EJECT = (0.03, 0.0245, 0.014)
GRIP = ((0.045, 0.0, -0.059), (-0.3, 0.0, 0.95), (-1.0, 0.0, 0.0))  # origin, up the handle, front (the fingers)
TRIGGER = (0.008, 0.0, -0.036)
SUPPORT = (-0.136, 0.0, -0.058)  # the foregrip's middle: 18.1 cm ahead of the grip, the left hand's handle
SUPPORT_AXES = ((0, 0, 1), (-1, 0, 0))  # +Z up the foregrip, +Y along the barrel (the fingers)


# ---- the file -------------------------------------------------------------------------------------


def empty(parent, name, at, rot=None, size=0.03):
    e = bpy.data.objects.new(name, None)
    e.empty_display_type = "ARROWS"
    e.empty_display_size = size
    bpy.context.scene.collection.objects.link(e)
    e.parent = parent
    e.matrix_basis = Matrix.Translation(at) @ (rot or Matrix.Identity(4))
    return e


def frame(up, front):
    """A rotation whose local +Z is `up` and local +Y is `front` (made square to up)."""
    z = Vector(up).normalized()
    y = Vector(front)
    y = (y - z * y.dot(z)).normalized()
    return Matrix((y.cross(z), y, z)).transposed().to_4x4()


def tris(o):
    o.data.calc_loop_triangles()
    return len(o.data.loop_triangles)


def build(scale, chunk):
    img = palette_image()
    mat = atlas_material(img)
    k = Vector(chunk)
    origin = Vector(GRIP[0]) * k  # every point moves by -origin, then scales: the grip is the origin
    place = Matrix.Diagonal((scale, scale, scale, 1)) @ Matrix.Translation(-origin)

    b = Builder("Rifle", mat, chunk)
    body(b)
    root = b.join("Rifle")
    root.data.transform(place)
    nodes = []
    for node, (part, pivot) in NODES.items():
        nb = Builder(node, mat, chunk)
        part(nb)
        o = nb.join(node)
        at = place @ (Vector(pivot) * k)
        o.data.transform(Matrix.Translation(-at) @ place)
        o.parent = root
        o.location = at
        nodes.append(o)
    turn = Matrix.Rotation(math.pi / 2, 4, "Z")  # an empty's +Y (Godot -Z) along -X, out of the barrel
    sockets = [
        empty(root, "Muzzle", place @ (Vector(MUZZLE) * k), turn),
        empty(root, "Eject", place @ (Vector(EJECT) * k)),
        empty(root, "Grip", Vector(), frame(Vector(GRIP[1]) * k, Vector(GRIP[2]) * k)),
        empty(root, "Trigger", place @ (Vector(TRIGGER) * k), frame((0, 0, 1), (1, 0, 0))),
        empty(
            root,
            "Support",
            place @ (Vector(SUPPORT) * k),
            frame(Vector(SUPPORT_AXES[0]) * k, Vector(SUPPORT_AXES[1]) * k),
        ),
    ]
    return root, nodes, sockets


def measure(root, nodes, sockets):
    """The counts and the bounds every check below reads; the same numbers on the build and the read-back."""
    bpy.context.view_layer.update()
    count = tris(root) + sum(tris(o) for o in nodes)
    pts = [root.matrix_world @ v.co for v in root.data.vertices]
    for o in nodes:
        pts += [o.matrix_world @ v.co for v in o.data.vertices]
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    muzzle = next(s for s in sockets if s.name == "Muzzle").location
    grip = next(s for s in sockets if s.name == "Grip").location
    return count, mn, mx, muzzle, grip


def problems(count, mn, mx, muzzle, grip, root, nodes):
    """What this model can get wrong: the budget, the one material, the muzzle, the grip, the origin."""
    errors = []
    if count > BUDGET:
        errors.append(f"{count} triangles, over the budget of {BUDGET}")
    mats = {m.name for o in (root, *nodes) for m in o.data.materials}
    if mats != {"Weapons"}:
        errors.append(f"materials {sorted(mats)}, not the one palette material")
    if abs(muzzle.x - mn.x) > 0.01 or abs(muzzle.y) > 1e-6:
        errors.append(f"Muzzle at x {muzzle.x:.4f}, not within 1 cm of the front face {mn.x:.4f}")
    if grip.length > 1e-6:
        errors.append("Grip is not at the origin")
    if not (mn.x < 0 < mx.x and mn.z < 0 < mx.z):
        errors.append("the origin is outside the model")
    return errors


def check(root, nodes, sockets):
    count, mn, mx, muzzle, grip = measure(root, nodes, sockets)
    errors = problems(count, mn, mx, muzzle, grip, root, nodes)
    if errors:
        raise SystemExit("Sweeper build failed: " + "; ".join(errors))
    return count, mn, mx


def read_back(path):
    """Import the written file as Godot will and re-run the checks on what it holds."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path))
    by_name = {o.name: o for o in bpy.data.objects}
    root = by_name.get("Rifle")
    sockets = [by_name[n] for n in ("Muzzle", "Eject", "Grip", "Trigger", "Support") if n in by_name]
    errors = []
    if root is None or root.type != "MESH":
        errors.append("no Rifle mesh in the file")
        raise SystemExit("Sweeper read-back failed: " + "; ".join(errors))
    nodes = [by_name[n] for n in ("Bolt", "Magazine") if n in by_name]
    if len(nodes) != 2:
        errors.append(f"nodes {[o.name for o in nodes]}, not Bolt and Magazine")
    count, mn, mx, muzzle, grip = measure(root, nodes, sockets)
    errors += problems(count, mn, mx, muzzle, grip, root, nodes)
    if errors:
        raise SystemExit("Sweeper read-back failed: " + "; ".join(errors))
    return count


def export(root, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in (root, *root.children):
        o.select_set(True)
    bpy.context.view_layer.objects.active = root
    bpy.ops.export_scene.gltf(
        filepath=str(path),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
    )


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, default=Path(__file__).resolve().parent)
    ap.add_argument("--scale", type=float, default=1.0, help="uniform size after the drawing (1 = real length)")
    ap.add_argument(
        "--chunk", type=float, nargs=3, default=(1.0, 1.0, 1.0), help="the drawing's x y z, before chamfers"
    )
    ap.add_argument("--name", default=NAME, help="the file's name, without .glb")
    args = ap.parse_args(argv)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    root, nodes, sockets = build(args.scale, tuple(args.chunk))
    count, mn, mx = check(root, nodes, sockets)
    size = [round(mx[i] - mn[i], 4) for i in range(3)]
    at = {s.name: [round(c, 4) for c in s.location] for s in sockets}
    at.update({o.name: [round(c, 4) for c in o.location] for o in nodes})
    args.out.mkdir(parents=True, exist_ok=True)
    path = args.out / f"{args.name}.glb"
    export(root, path)
    back = read_back(path)  # resets the scene: everything above is read before it
    if back != count:
        raise SystemExit(f"Sweeper read-back failed: {back} triangles in the file, {count} in the build")
    print(f"SWEEPER {args.name}: {count} tris, size {size} (x y z, m), min {[round(c, 4) for c in mn]}, nodes {at}")
    print(f"SWEEPER file {path}")


main()
