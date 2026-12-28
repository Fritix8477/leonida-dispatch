"""Render the hand-held radio (body only, its screen stays black) for scripts/leonida_dispatch/radio/.

    pip install bpy            (Blender as a Python module, 5.x)
    python tools/build-radio.py [--samples 256] [--out FOLDER] [--only police|military]

One unit = one unit of the radio in radio.luau, x to the right and y down from the top left corner of the picture.
The numbers of the screen (SCREEN) are the ones radio.luau draws into: change them together.
"""
import argparse
import math
import pathlib
import sys

import bpy  # first: it makes bmesh and mathutils importable
import bmesh
from mathutils import Matrix, Vector

ROOT = pathlib.Path(__file__).resolve().parents[1]
WIDTH, HEIGHT, PIXELS = 500, 920, 2          # picture in units, pixels per unit
TOP = 196                                    # the body starts here, above it are the antenna and the knobs
SCREEN = (69, TOP + 92, 362, 520)            # x, y, w, h
CX = WIDTH / 2
LOOKS = {
    "police": {"file": "radio.png", "body": (0.030, 0.031, 0.032), "plate": (0.055, 0.057, 0.059), "dark": (0.009, 0.010, 0.012)},
    "military": {"file": "radio_mil.png", "body": (0.075, 0.078, 0.040), "plate": (0.135, 0.138, 0.074), "dark": (0.013, 0.014, 0.009)},
}


def at(x, y, z=0.0):
    return Vector(((x - CX) / 100, (HEIGHT / 2 - y) / 100, z / 100))


def material(name, color, rough, metal=0.0, grain=0.0, coat=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nodes, links = m.node_tree.nodes, m.node_tree.links
    p = nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    p.inputs["Coat Weight"].default_value = coat
    p.inputs["Coat Roughness"].default_value = 0.08
    if grain:                                # fine moulded plastic
        noise, bump = nodes.new("ShaderNodeTexNoise"), nodes.new("ShaderNodeBump")
        noise.inputs["Scale"].default_value = 34
        noise.inputs["Detail"].default_value = 3
        bump.inputs["Strength"].default_value = grain
        bump.inputs["Distance"].default_value = 0.01
        links.new(noise.outputs["Fac"], bump.inputs["Height"])
        links.new(bump.outputs["Normal"], p.inputs["Normal"])
    return m


def finish(bm, name, mat, bevel=0.0, segments=4, smooth=40):
    mesh = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(ob)
    if mat:
        mesh.materials.append(mat)
    if bevel:
        mod = ob.modifiers.new("bevel", "BEVEL")
        mod.width, mod.segments, mod.limit_method, mod.angle_limit = bevel / 100, segments, "ANGLE", math.radians(35)
        mod.harden_normals = False
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    edge = ob.modifiers.new("split", "EDGE_SPLIT")
    edge.split_angle = math.radians(smooth)
    return ob


def rounded(points, radii, steps=8):
    """Outline with every corner rounded by its own radius."""
    out, n = [], len(points)
    for i, p in enumerate(points):
        r = radii[i] if isinstance(radii, (list, tuple)) else radii
        p, a, b = Vector(p), Vector(points[i - 1]), Vector(points[(i + 1) % n])
        u, v = (a - p).normalized(), (b - p).normalized()
        half = u.angle(v) / 2
        cut = min(r / math.tan(half), (a - p).length * 0.49, (b - p).length * 0.49) if r else 0
        if cut < 0.01:
            out.append(p)
            continue
        s, e = p + u * cut, p + v * cut
        for k in range(steps + 1):
            t = k / steps
            out.append(s * (1 - t) ** 2 + p * (2 * t * (1 - t)) + e * t ** 2)
    return out


def box(x, y, w, h):
    return [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]


def disc(x, y, r, steps=72):
    return [(x + r * math.cos(2 * math.pi * k / steps), y + r * math.sin(2 * math.pi * k / steps)) for k in range(steps)]


def slab(name, outline, z0, z1, mat, bevel=0.0, taper=1.0, segments=4):
    """Outline pulled from z0 to z1; taper scales the far end around its middle (a sloped edge)."""
    bm = bmesh.new()
    mid = Vector((sum(p[0] for p in outline) / len(outline), sum(p[1] for p in outline) / len(outline)))
    low = [bm.verts.new(at(p[0], p[1], z0)) for p in outline]
    high = [bm.verts.new(at(*(mid + (Vector(p) - mid) * taper), z1)) for p in outline]
    bm.faces.new(low)
    bm.faces.new(high)
    for i in range(len(low)):
        j = (i + 1) % len(low)
        bm.faces.new((low[i], low[j], high[j], high[i]))
    return finish(bm, name, mat, bevel, segments)


def cut(ob, tool, after_bevel=True):
    mod = ob.modifiers.new("cut", "BOOLEAN")
    mod.object, mod.operation, mod.solver = tool, "DIFFERENCE", "EXACT"
    tool.hide_render = True
    if not after_bevel:
        ob.modifiers.move(len(ob.modifiers) - 1, 0)
    else:
        ob.modifiers.move(len(ob.modifiers) - 1, len(ob.modifiers) - 2)   # before the edge split


def turned(name, x, y, profile, mat, ribs=0, depth=0.0, rib_range=(0, 0), z=0.0, tilt=0.0, steps=144):
    """Turned part standing on (x, y): profile = (radius, height above y); ribs = grooves of a grip."""
    bm = bmesh.new()
    rings = []
    for r, up in profile:
        ring = []
        for k in range(steps):
            a = 2 * math.pi * k / steps
            rr = r
            if ribs and rib_range[0] <= up <= rib_range[1]:
                rr -= depth * max(0.0, math.cos(a * ribs)) ** 0.6
            ring.append(bm.verts.new(Vector((rr * math.cos(a) / 100, up / 100, rr * math.sin(a) / 100))))
        rings.append(ring)
    for low, high in zip(rings, rings[1:]):
        for k in range(steps):
            j = (k + 1) % steps
            bm.faces.new((low[k], low[j], high[j], high[k]))
    bm.faces.new(rings[-1])
    ob = finish(bm, name, mat, smooth=32)
    ob.matrix_world = Matrix.Translation(at(x, y, z)) @ Matrix.Rotation(math.radians(tilt), 4, "Z")
    return ob


def letters(text, x, y, z, size, mat):
    curve = bpy.data.curves.new("badge", "FONT")
    curve.body, curve.size, curve.extrude, curve.bevel_depth = text, size / 100, 0.012, 0.003
    curve.align_x, curve.align_y, curve.space_character = "CENTER", "CENTER", 0.92
    curve.offset = 0.006                     # bolder
    ob = bpy.data.objects.new("badge", curve)
    ob.location = at(x, y, z)
    curve.materials.append(mat)
    bpy.context.collection.objects.link(ob)


def lamp(x, y, z, w, h, power, color=(1, 1, 1), target=(CX, HEIGHT / 2, 0)):
    data = bpy.data.lights.new("lamp", "AREA")
    data.shape, data.size, data.size_y, data.energy, data.color = "RECTANGLE", w / 100, h / 100, power, color
    ob = bpy.data.objects.new("lamp", data)
    ob.location = at(x, y, z)
    ob.rotation_euler = (at(*target) - ob.location).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(ob)


def radio(look):
    body = material("body", look["body"], 0.40, grain=0.45)
    plate = material("plate", look["plate"], 0.33, grain=0.30)
    dark = material("dark", look["dark"], 0.55, grain=0.2)
    rubber = material("rubber", tuple(c * 0.7 for c in look["body"]), 0.62, grain=0.25)
    metal = material("metal", (0.33, 0.34, 0.36), 0.28, metal=1.0)
    glass = material("glass", (0.0012, 0.0016, 0.0024), 0.12, coat=1.0)
    y = TOP
    left, right = 12, WIDTH - 12

    # wide shoulders, narrower grip below them
    outline = rounded([(left + 30, y), (right - 30, y), (right - 4, y + 26), (right, y + 128), (right - 32, y + 186),
                       (right - 32, y + 716), (left + 32, y + 716), (left + 32, y + 186), (left, y + 128), (left + 4, y + 26)],
                      [16, 16, 26, 40, 40, 34, 34, 40, 40, 26])
    shell = slab("shell", outline, -60, 26, body, bevel=16, segments=6)

    # front plate, its middle opens in slopes down to the glass
    front = slab("front", rounded([(56, y + 13), (WIDTH - 56, y + 13), (WIDTH - 40, y + 32), (WIDTH - 40, y + 134), (WIDTH - 54, y + 190),
                                   (WIDTH - 54, y + 628), (54, y + 628), (54, y + 190), (40, y + 134), (40, y + 32)],
                                  [10, 10, 14, 26, 26, 12, 12, 26, 26, 14]), 18, 46, plate, bevel=4)
    sx, sy, sw, sh = SCREEN
    grow = 11
    opening = rounded([(sx - grow + 12, sy - 26), (sx + sw + grow - 12, sy - 26), (sx + sw + grow, sy - 4), (sx + sw + grow, sy + sh + grow),
                       (sx - grow, sy + sh + grow), (sx - grow, sy - 4)], [6, 6, 8, 12, 12, 8])
    cut(front, slab("opening", opening, 60, 10, None, taper=0.90))
    slab("well", rounded(box(sx - 12, sy - 28, sw + 24, sh + 40), 8), 20, 28, dark)
    slab("glass", rounded(box(sx, sy, sw, sh), 9), 24, 31, glass, bevel=1.5)
    slab("lip", rounded(box(sx + sw / 2 - 34, sy - 15, 68, 5), 2.5), 24, 29.5, body)      # ear piece slot

    # badge
    slab("badge_ring", disc(CX, y + 38, 27), 38, 50, body, bevel=2.5)
    slab("badge_metal", disc(CX, y + 38, 23.5), 44, 51.2, metal, bevel=1.2)
    slab("badge_disc", disc(CX, y + 38, 21.5), 44, 52, dark, bevel=0.8)
    letters("LD", CX, y + 38, 52.2, 27, metal)

    # battery foot with its latch
    foot = slab("foot", rounded([(48, y + 639), (CX - 84, y + 639), (CX - 60, y + 639), (CX + 60, y + 639), (CX + 84, y + 639), (WIDTH - 48, y + 639),
                                 (WIDTH - 50, y + 708), (50, y + 708)], [8, 0, 0, 0, 0, 8, 26, 26]), 14, 36, plate, bevel=5)
    dip = rounded([(CX - 86, y + 622), (CX + 86, y + 622), (CX + 66, y + 696), (CX - 66, y + 696)], [4, 4, 22, 22])
    cut(foot, slab("dip", dip, 27, 60, None))
    slab("latch_ring", rounded(box(CX - 56, y + 647, 112, 42), 21, steps=16), 22, 32, dark, bevel=3)
    slab("latch", rounded(box(CX - 50, y + 652, 100, 32), 16, steps=16), 26, 38, body, bevel=5)

    # sides: push-to-talk on the left with its grip, two small keys, rail on the right
    slab("ptt", rounded(box(left + 21, y + 214, 22, 128), 8), -26, 16, rubber, bevel=5)
    for i in range(7):
        slab("ptt_rib", rounded(box(left + 18.5, y + 232 + i * 14, 14, 6), 3), -20, 10, rubber, bevel=2)
    for i in range(2):
        slab("key", rounded(box(left + 23, y + 364 + i * 56, 20, 42), 7), -22, 12, rubber, bevel=4)
    for i in range(3):
        slab("rail", rounded(box(right - 41, y + 230 + i * 62, 14, 46), 5), -20, 12, rubber, bevel=4)
    slab("mic", rounded(box(right - 38, y + 74, 24, 8), 4), 20, 27, dark, bevel=1)
    for x in (left + 24, right - 24):                                                     # shoulder screws
        slab("screw", rounded(box(x - 5, y + 120, 10, 10), 5), 18, 28, metal, bevel=1)

    # antenna with ribbed foot
    foot_rings = [(35, -8), (35, 6), (33, 8)]
    for i in range(3):
        up = 9 + i * 9
        foot_rings += [(30.5, up), (30.5, up + 2), (33.5, up + 3), (33.5, up + 7), (30.5, up + 8)]
    tip = [(26 * math.cos(math.radians(a)) + 1, 164 + 19 * math.sin(math.radians(a))) for a in range(0, 90, 8)]
    turned("antenna", 78, y + 4, foot_rings + [(31.5, 39), (31.5, 44), (30, 50)] + tip, rubber, z=-14)

    # channel knob and volume knob
    slab("collar", rounded(box(CX - 74, y - 9, 148, 24), 8), -44, 8, body, bevel=5)
    turned("knob_foot", CX, y - 4, [(38, 0), (38, 6), (35, 9), (30, 10), (30, 20)], dark, ribs=24, depth=1.4, rib_range=(0, 7), z=-16)
    grip = [(26, 16), (30, 19), (30.5, 28), (29, 78), (27.5, 88), (25, 93), (18, 96), (8, 97)]
    turned("knob", CX, y - 4, grip, rubber, ribs=12, depth=4.2, rib_range=(19, 88), z=-16)
    turned("volume_foot", right - 47, y + 5, [(36, 2), (36, 6), (33, 10), (28, 11)], dark, z=-34, tilt=-6)
    turned("volume", right - 47, y + 5, [(27, 9), (31, 12), (31, 20), (29.5, 48), (27, 54), (20, 57), (9, 58)], rubber, ribs=14, depth=4,
           rib_range=(12, 48), z=-34, tilt=-6)
    # orange mark of the emergency key between them
    slab("alert", rounded(box(CX + 92, y - 9, 34, 18), 7), -30, 2, material("alert", (0.62, 0.10, 0.015), 0.4), bevel=4)
    return shell


def render(name, folder, samples):
    look = LOOKS[name]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    radio(look)
    lamp(-420, -260, 620, 420, 900, 700, (0.97, 0.98, 1.0))              # key, from the upper left
    lamp(1050, 200, 260, 160, 1100, 520, (0.90, 0.95, 1.0))              # edge on the right
    lamp(CX, -520, 180, 900, 160, 380)                                   # tops
    lamp(CX, 1500, 500, 900, 300, 60, (1.0, 0.93, 0.86))
    lamp(-260, 420, 70, 60, 1000, 260, (0.92, 0.96, 1.0), (CX, 460, 40))   # grazing light: the bevels stand out
    lamp(760, 420, 70, 60, 1000, 200, (0.88, 0.94, 1.0), (CX, 460, 40))
    world = bpy.data.worlds.new("world")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.57, 0.6, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.16
    camera = bpy.data.cameras.new("camera")
    camera.type, camera.ortho_scale = "ORTHO", HEIGHT / 100
    eye = bpy.data.objects.new("camera", camera)
    eye.location = (0, 0, 20)
    scene.collection.objects.link(eye)
    scene.camera = eye
    r = scene.render
    r.engine, r.film_transparent = "CYCLES", True
    r.resolution_x, r.resolution_y, r.resolution_percentage = WIDTH * PIXELS, HEIGHT * PIXELS, 100
    r.image_settings.file_format, r.image_settings.color_mode, r.image_settings.compression = "PNG", "RGBA", 100
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.cycles.samples, scene.cycles.use_denoising = samples, True
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for kind in ("OPTIX", "CUDA"):
        try:
            prefs.compute_device_type = kind
            prefs.get_devices()
            if any(d.type == kind for d in prefs.devices):
                scene.cycles.device = "GPU"
                break
        except TypeError:
            pass
    folder.mkdir(parents=True, exist_ok=True)
    r.filepath = str(folder / look["file"])
    bpy.ops.render.render(write_still=True)
    print(name, r.filepath, scene.cycles.device)


if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("--samples", type=int, default=256)
    args.add_argument("--out", type=pathlib.Path, default=ROOT / "scripts" / "leonida_dispatch" / "radio")
    args.add_argument("--only", choices=LOOKS)
    args = args.parse_args(sys.argv[1:])
    for name in [args.only] if args.only else LOOKS:
        render(name, args.out, args.samples)
