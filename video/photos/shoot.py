"""Photographs the toys. Run with Blender:

    Blender -b --factory-startup --python shoot.py -- <scene> <out.png> [width] [samples] [key=value ...]
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import toys
from toys import TAU, lin, material


def studio(w, h, samples, exposure=0.0, look="AgX - Medium High Contrast", ambient=0x243056, level=0.35, clear=False):
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    p = bpy.context.preferences.addons["cycles"].preferences
    p.compute_device_type = "METAL"; p.get_devices()
    for d in p.devices: d.use = d.type == "METAL"
    c = s.cycles
    c.device = "GPU"; c.samples = samples; c.use_adaptive_sampling = True; c.adaptive_threshold = 0.015
    c.use_denoising = True
    try: c.denoiser = "OPENIMAGEDENOISE"
    except TypeError as e: print("denoiser", e)
    c.max_bounces = 8; c.diffuse_bounces = 4; c.glossy_bounces = 4; c.transmission_bounces = 6; c.sample_clamp_indirect = 8; c.caustics_reflective = c.caustics_refractive = False
    r = s.render
    r.resolution_x, r.resolution_y, r.resolution_percentage = w, h, 100
    r.film_transparent = clear
    r.use_persistent_data = True
    r.image_settings.file_format = "PNG"; r.image_settings.color_mode = "RGBA" if clear else "RGB"; r.image_settings.compression = 40
    s.view_settings.view_transform = "AgX"
    try: s.view_settings.look = look
    except TypeError as e: print("look", e)
    s.view_settings.exposure = exposure
    wd = bpy.data.worlds.new("room"); s.world = wd; wd.use_nodes = True
    bg = next(n for n in wd.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = lin(ambient); bg.inputs[1].default_value = level
    return s


def aim(o, to): o.rotation_euler = (Vector(to) - o.location).to_track_quat("-Z", "Y").to_euler()


def camera(at, to, lens=50, fstop=2.8, focus=None, tilt=0.0, shift=(0, 0)):
    c = bpy.data.cameras.new("camera"); o = bpy.data.objects.new("camera", c); bpy.context.scene.collection.objects.link(o)
    o.location = at; aim(o, to); o.rotation_euler.rotate_axis("Z", tilt)
    c.lens = lens; c.sensor_width = 36; c.shift_x, c.shift_y = shift; c.clip_end = 500
    c.dof.use_dof = fstop is not None
    if fstop: c.dof.aperture_fstop = fstop; c.dof.focus_distance = (Vector(focus if focus is not None else to) - Vector(at)).length; c.dof.aperture_blades = 9
    bpy.context.scene.camera = o
    return o


def area(at, to, size, power, color=0xFFFFFF, spread=math.pi):
    l = bpy.data.lights.new("area", "AREA"); l.shape = "DISK"; l.size = size; l.energy = power; l.color = lin(color)[:3]; l.spread = spread
    o = bpy.data.objects.new("area", l); bpy.context.scene.collection.objects.link(o); o.location = at; aim(o, to)
    return o


def spot(at, to, power, color=0xFFFFFF, angle=0.8, soft=0.6, radius=0.5):
    l = bpy.data.lights.new("spot", "SPOT"); l.energy = power; l.color = lin(color)[:3]; l.spot_size = angle; l.spot_blend = soft; l.shadow_soft_size = radius
    o = bpy.data.objects.new("spot", l); bpy.context.scene.collection.objects.link(o); o.location = at; aim(o, to)
    return o


def point(at, power, color=0xFFFFFF, radius=0.3):
    l = bpy.data.lights.new("point", "POINT"); l.energy = power; l.color = lin(color)[:3]; l.shadow_soft_size = radius
    o = bpy.data.objects.new("point", l); bpy.context.scene.collection.objects.link(o); o.location = at
    return o


def floor(z, color, y=0):
    v = [(-60, -60, z), (60, -60, z), (60, 60, z), (-60, 60, z)]
    return toys.put("floor", toys.mesh("floor", v, [(0, 1, 2, 3)]), material(f"floor{color:06x}", color, rough=0.7, bump=0.2, grain=4, vary=0.1), smooth=False)


# MARK: Scenes

def lineup(o):
    """Everybody against the wall."""
    floor(0, 0x9A8F80); toys.backdrop(9, 0x7C8FA6, 0xB9C4CC, height=60, horizon=0)
    toys.cat((-5.4, 0, 0), 0.2, mood="bored", look=(0.5, 0))
    toys.cat((-1.8, 0, 0), 0, mood="wide")
    toys.robot((2.6, 0.4, 0), -0.12, right=[(1.12, 0, -1.5), (1.9, -0.2, -1.2), (1.95, -0.4, -0.2)])
    toys.lighthouse((7.6, 3, 0), 0.95, lit=0)
    area((-9, -12, 13), (0, 0, 2), 7, 2600, 0xFFF1DC); area((13, -9, 7), (0, 0, 2), 9, 900, 0xCFE2FF); area((2, 7, 13), (0, 0, 3), 5, 900)
    camera((0.8, -25, 5), (0.8, 0, 3.6), 55, 5.6)


def cats(o):
    """The cat's four moods, close up."""
    floor(0, 0x9A8F80); toys.backdrop(9, 0x7C8FA6, 0xB9C4CC, height=60, horizon=0)
    for i, m in enumerate(("bored", "wide", "narrow", "soft")): toys.cat((-4.8 + i * 3.2, 0, 0), 0.0, mood=m, look=(0.35 if i == 0 else 0, 0))
    area((-9, -12, 13), (0, 0, 2), 7, 2600, 0xFFF1DC); area((13, -9, 7), (0, 0, 2), 9, 900, 0xCFE2FF); area((2, 7, 13), (0, 0, 3), 5, 900)
    camera((0, -20, 4), (0, 0, 2.35), 55, 8)


def sea(rows, phase=0.0):
    """Strips of painted board, one behind the other, darkest in front."""
    out = []
    for k, (y, z, color) in enumerate(rows):
        out.append(toys.wave(y, z, color, phase=(k * 0.37) % 1, pitch=2.3 - k * 0.12, amp=0.44 - k * 0.03))
    return out


def sky(dice_seed=4, count=22, y=12.5, x=(-14, 14), z=(5.2, 14), avoid=()):
    import random
    dice = random.Random(dice_seed)
    gold, thread = material("star", 0xFFE9A8, rough=0.6, glow=0.55, vary=0.05), material("thread.white", 0x9FB2D8, rough=0.8)
    made = 0
    while made < count:
        px, pz = dice.uniform(*x), dice.uniform(*z)
        if any(math.hypot(px - a, pz - b) < r for a, b, r in avoid): continue
        toys.star((px, y + dice.uniform(-1.5, 0.5), pz), dice.uniform(0.09, 0.24), gold, dice.uniform(-0.4, 0.4)); made += 1


def night(o):
    """A dark lighthouse, a cat on a wall, and nothing to eat."""
    lit = float(o.get("lit", 0))
    seen, groups = set(), {}

    def group(name):
        # Everything made since the last call belongs to this layer.
        groups[name] = [x for x in bpy.data.objects if x.name not in seen]
        seen.update(x.name for x in groups[name])

    toys.backdrop(14, 0x14226A, 0x4F86C6, glow=0.05, height=60, horizon=3.2)
    strips = sea([(0.6, 0.55, 0x17336F), (2.4, 1.0, 0x1E4488), (4.3, 1.42, 0x2A5CA4), (6.6, 1.85, 0x3C78BC), (9.4, 2.25, 0x5794CE)])
    paper = material("moon", 0xFFEFB4, rough=0.6, glow=1.1, vary=0.06, bump=0.15, grain=5)
    # Where the moon and the clouds hang can be told, for a picture with words in it: moon=x,z clouds=x,z/x,z/x,z
    mx, mz = (float(v) for v in o.get("moon", "-0.6,9.4").split(","))
    clouds = [tuple(float(v) for v in c.split(",")) for c in o.get("clouds", "-6.4,8.2/2.9,6.6/9.6,9.4").split("/")]
    hook = toys._empty("hook", None, (mx + 0.15, 10.6, mz + 10.6), (0, 0, 0), 1)
    toys.moon((-0.15, 0, -10.6), 1.35, paper).parent = hook
    toys.tube("string", [(0, 0, -9.3), (0, 0, 0)], 0.012, material("thread.white", 0x9FB2D8, rough=0.8), hook, k=1)
    for (cx, cz), y, size, c in zip(clouds, (11.5, 11.8, 11.2), (0.95, 0.7, 1.05), (0x3C62A8, 0x4570B4, 0x3C62A8)): toys.cloud((cx, y, cz), size, material(f"cloud{c:x}", c, rough=0.7, bump=0.25, grain=4, vary=0.1))
    sky(avoid=((mx, mz, 2.4), (5.3, 9, 1.6), (clouds[0][0], clouds[0][1] + 0.2, 2.2), (clouds[2][0], clouds[2][1] + 0.2, 2.4), (-6.6, 6.2, 1.6)))
    group("sky")
    groups["near"], groups["far"] = ([x for w in some for x in (w, *w.children_recursive)] for some in (strips[:2], strips[2:]))
    groups["sky"] = [x for x in groups["sky"] if x not in groups["near"] and x not in groups["far"]]
    groups["things"] = [x for x in groups["sky"] if not x.name.startswith("backdrop")]
    # The rock and the lighthouse.
    for at, size, seed in (((5.3, 5.6, 0.9), (3.3, 2.3, 2.3), 2), ((3.0, 4.9, 0.7), (1.9, 1.5, 1.6), 5), ((8.0, 5.2, 0.8), (2.2, 1.6, 1.8), 9), ((6.7, 4.0, 0.5), (1.5, 1.1, 1.2), 13)): toys.rock(at, size, seed)
    both = o.get("both")
    dark = None if lit else toys.lighthouse((5.3, 5.6, 2.35), 0.80, lit=0, turn=0.1)
    bright = toys.lighthouse((5.3, 5.6, 2.35), 0.80, lit=14, turn=0.1) if lit or both else None
    group("light")
    # The wall and the cat.
    toys.bricks(-13.5, -0.75, -2.5, 1.12, y=-2.2, w=1.75, h=0.724, seed=5)
    for k in range(5):
        toys.put("cap", toys.mesh("cap", *toys.ball((1.24, 0.92, 0.15), e1=0.15, e2=0.12, nu=12, nv=20)), material("coping", 0x98A1CB, rough=0.85, bump=0.5, grain=5, vary=0.14), None, (-2.0 - k * 2.52, -2.2, 1.26), (0, 0, 0.01 * (k % 2)))
    spotted = (-4.7, -2.2, 1.40)
    bored = None if lit else toys.cat(spotted, 0.12, 1.0, mood="bored", look=(0.35, -0.1), head=(0.03, 0.02, 0.10))
    wide = toys.cat(spotted, 0.12, 1.0, mood="wide", look=(0.9, 0.35), head=(0, 0, 0.42)) if lit or both else None
    group("cat")
    # Moonlight, a cool edge from behind, and very little else.
    area((-9, -13, 15), (-2, 0, 4), 5, 1900, 0xC9DAFF); area((11, 8, 13), (-2, -1, 3), 4, 1500, 0x9DBBFF); area((9, -15, 6), (4, 4, 4), 8, 520, 0xAFC4FF)
    spot((-0.6, 4.5, 14), (-0.6, 13, 6), 1500, 0x86AEFF, 1.5, 1, 2)
    glow = []
    if lit or both:
        x, y, z = 5.3, 5.6, 2.35 + 8.0 * 0.80
        glow.append(point((x, y - 0.1, z), 1700, 0xFFC45A, 0.5))
        beam = material("beam", 0xFFD24A, rough=0.8, glow=2.2, vary=0.05)
        for ring in ([(0, 0.32), (0, -0.32), (-26, -4.6), (-26, 1.2)], [(0, 0.32), (0, -0.32), (16, 0.4), (16, 5.4)]): glow.append(toys.board("beam", ring, 0.06, beam, None, 0.02, at=(x, y + 0.75, z)))
        glow.append(spot((3.0, -7, 9.5), (-4.6, -2.2, 4), 900, 0xFFC765, 0.6, 1, 0.6))
    camera((0.35, -21.5, 4.5), (0.35, 0, float(o.get("aim", 4.85))), float(o.get("lens", 47)), float(o.get("f", 2.2)), focus=(-4.7, -3.0, 4.4))
    return {"bored": bored, "wide": wide, "dark": dark, "bright": bright, "glow": glow, "hook": hook, "strips": strips, "groups": groups}


def layer(o):
    """One layer of the night by itself, for a picture whose parts can move."""
    toy = night(o)
    keep = set(x.name for x in toy["groups"][o["layer"]])
    for x in bpy.data.objects:
        if x.type == "LIGHT" or x.name in keep: continue
        # The beams still shine on the cat and the tower.
        if x.name.startswith("beam") and o["layer"] in ("cat", "light"): x.visible_camera = False
        else: x.hide_render = True
    if o.get("pupils") == "0":
        # Whoever shows the picture draws them, and can move them.
        for x in bpy.data.objects:
            if x.name.startswith("pupil"): x.hide_render = True
    return toy


def lamp(o):
    """The great lamp bursts into life."""
    toys.backdrop(9, 0xFF9A1F, 0xFFC42E, glow=0.25, height=80, horizon=-6)
    toys.rays((0, 6.4, 1.2), 1, (0xFFE15A, 0xFFF0A0, 0xFFD02E), n=24, seed=5, hole=0.4)
    toys.rays((0, 5.6, 1.2), 1, (0xF5791F, 0xFF9A2E), n=13, seed=9, turn=0.1, hole=0.4, uneven=0.5)
    toys.lighthouse((0, 0, -6.55), 1.0, lit=20, turn=0.2)
    point((0, -0.1, 1.4), 260, 0xFFD070, 0.5)
    area((-7, -11, 7), (0, 0, 1), 6, 1500, 0xFFF0D8); area((9, -7, 0), (0, 0, 1), 6, 700, 0xFFB45A); area((0, -4, -9), (0, 0, 1), 6, 500, 0xFFC27A)
    spot((0, 1.0, 1.4), (0, 9, 1.4), 2600, 0xFFE9A8, 2.6, 1, 1.5)
    camera((-1.5, -11.0, -1.9), (0.0, 0, 1.55), 50, 3.2, focus=(0, -1, 1.2), tilt=-0.10)
    return {}


def startled(o):
    """Every hair on end."""
    toys.backdrop(6, 0xE8401E, 0xE8401E, glow=0.05, height=60)
    toys.rays((0, 4.6, 3.1), 1, (0xFFC52E, 0xFFD85A), n=17, seed=3, hole=1.8, uneven=0.6)
    toys.rays((0, 5.2, 3.1), 1, (0xF57A24,), n=15, seed=8, turn=0.09, hole=1.8, uneven=0.4)
    toys.cat((0, 0, 0), 0.0, 1.0, mood="wide", look=(0.0, 0.1), head=(-0.05, 0.05, 0.0))
    area((-6, -9, 8), (0, 0, 3), 5, 1100, 0xFFF3E2); area((7, -6, 4), (0, 0, 3), 5, 420, 0xFFC890); area((0, 3.4, 9), (0, 0, 3), 3, 500, 0xFFE2A8)
    camera((0.2, -10.5, 2.9), (0.05, 0, 3.05), 58, 4.0, focus=(0, -0.95, 3))
    return {}


def door(o):
    """Good evening."""
    m = -2.1  # the middle of the doorway
    toys.backdrop(7, 0xFFC83A, 0xFFDB6A, glow=1.1, height=60)

    def gate(z):
        r = 3.12
        half = r if z < 5.3 else math.sqrt(max(0, r * r - (z - 5.3) ** 2))
        return (m - half, m + half) if half > 0.2 else None
    toys.bricks(-17, 15, 0, 13.5, y=1.6, w=1.7, h=0.75, seed=8, gate=gate)
    arch = [(m + 2.85 * math.cos(a), 5.3 + 2.85 * math.sin(a)) for a in [math.pi * k / 40 for k in range(41)]]
    toys.board("mortar", [(-17, -0.2), (m - 2.85, -0.2)] + arch[::-1] + [(m + 2.85, -0.2), (15, -0.2), (15, 13.6), (-17, 13.6)], 0.9, material("mortar", 0x2E3356, rough=0.95, bump=0.4, grain=8), None, 0.02, at=(0, 1.6, 0))
    stone = material("arch", 0xA9B1D6, rough=0.85, bump=0.5, grain=5, vary=0.14)
    for k in range(9):
        a = math.pi * (k + 0.5) / 9
        toys.put("stone", toys.mesh("stone", *toys.ball((0.34, 0.95, 0.49), e1=0.16, e2=0.14, nu=12, nv=20)), stone, None, (m + 2.92 * math.cos(a), 1.45, 5.3 + 2.92 * math.sin(a)), (0, -a, 0))
    for e in (-1, 1):
        for k in range(5): toys.put("stone", toys.mesh("stone", *toys.ball((0.34, 0.95, 0.51), e1=0.16, e2=0.14, nu=12, nv=20)), stone, None, (m + e * 2.92, 1.45, 0.53 + k * 1.05))
    wood = material("planks", 0x6B4A3A, rough=0.7, bump=0.5, grain=3, vary=0.25)
    for k in range(13): toys.put("plank", toys.mesh("plank", *toys.ball((16, 0.62, 0.1), e1=0.1, e2=0.05, nu=8, nv=12)), wood, None, (0, -7.5 + k * 1.28, -0.1))
    toys.robot((m, 0.6, 0), 0.20, 1.16, look=(0.9, -0.7), head=(0.10, -0.03, 0.22), left=[(-1.12, 0, -1.5), (-1.86, -0.25, -1.15), (-1.88, -0.45, -0.15)], right=[(1.12, 0, -1.5), (1.62, -0.15, -2.1), (1.48, -0.35, -2.9)])
    toys.cat((3.5, -3.4, 0), math.pi + 0.62, 1.0, mood="soft", head=(-0.16, 0, -0.12), tail=0.2)
    # Light pours out around him.
    area((m, 6.0, 5), (0, -6, 0.5), 4.5, 3000, 0xFFC65A); area((m, 4.5, 9), (-1.5, -4, 0), 3, 1200, 0xFFD27A)
    area((8, -12, 11), (0, 0, 3.5), 7, 1250, 0xAFC2FF); area((-9, -10, 6), (-2, 0, 4), 6, 620, 0xFFE4C4)
    camera((0.6, -19.5, 3.7), (0.55, 0, float(o.get("aim", 3.62))), float(o.get("lens", 41)), 3.2, focus=(m, -0.5, 4.8))
    return {}


def bowl(o):
    """An empty bowl, and two ways of looking at it."""
    toys.backdrop(9, 0x2F6F86, 0x7FC0C4, glow=0.08, height=60, horizon=2)
    wood = material("table", 0x9A6238, rough=0.55, bump=0.4, grain=3, vary=0.2, coat=0.15)
    for k in range(9): toys.put("plank", toys.mesh("plank", *toys.ball((12, 0.62, 0.12), e1=0.1, e2=0.05, nu=8, nv=12)), wood, None, (0, -4.2 + k * 1.28, -0.12))
    toys.robot((-3.1, 0.6, 0), 0.62, 1.0, look=(0.9, -0.8), head=(0.12, 0, 0.10))
    toys.cat((2.9, 0, 0), -0.55, 1.08, mood="bored", look=(-0.5, 0.35), head=(-0.06, 0, -0.18))
    dish = [(0.0, 0.05), (0.62, 0.05), (0.66, 0.0), (0.72, 0.03), (1.02, 0.42), (1.06, 0.60), (1.0, 0.62), (0.94, 0.46), (0.66, 0.16), (0, 0.13)]
    toys.put("dish", toys.mesh("dish", *toys.lathe(dish)), material("dish", 0x2F8FD0, rough=0.25, coat=0.8, vary=0.04), None, (0.15, -1.9, 0))
    area((-8, -11, 11), (0, 0, 3), 6, 1900, 0xFFF0DA); area((10, -8, 6), (0, 0, 3), 7, 700, 0xCFE4FF); area((0, 7, 11), (0, 0, 3), 4, 900, 0xBFEFFF)
    camera((0, -20, 4.3), (0, 0, 3.0), 50, 3.4, focus=(0.6, -1, 3))
    return {}


def solo(o):
    """One of the two on a plain ground, for the app to cut out."""
    toys.backdrop(8, 0xE9ECEF, 0xE9ECEF, glow=0.25, height=60, horizon=1)
    if o.get("who") == "cat":
        toys.cat((0, 0, 0), 0.22, 1.0, mood="bored", look=(-0.5, 0.25), head=(-0.05, 0.05, -0.25), tail=0.15)
        camera((0, -19.5, 3.4), (0.45, 0, 2.35), 118, 8, focus=(0, -1.0, 3))
    else:
        toys.robot((0, 0, 0), 0.16, 1.0, look=(0.2, 0.15), head=(-0.08, 0.10, 0.10), left=[(-1.12, 0, -1.5), (-1.95, -0.25, -1.35), (-2.35, -0.35, -0.25)], right=[(1.12, 0, -1.5), (1.95, -0.25, -1.35), (2.35, -0.35, -0.25)])
        camera((0, -21.5, 4.2), (0, 0, 2.75), 104, 8, focus=(0, -1.0, 4))
    area((-7, -11, 11), (0, 0, 2.5), 5, 1900, 0xFFF1DC); area((9, -9, 7), (0, 0, 3), 7, 900, 0xDDE8FF); area((0, 7, 11), (0, 0, 3), 5, 1300, 0xFFFFFF)
    return {}


def fish(at, turn, size, color):
    """Dinner."""
    paint, dark = material(f"fish{color:06x}", color, rough=0.3, coat=0.7, vary=0.12, bump=0.1), material("pupil", 0x050407, rough=0.1, coat=1.0, vary=0)
    root = toys._empty("fish", None, at, turn, size)
    toys.put("body", toys.mesh("body", *toys.ball((0.62, 0.16, 0.27), nu=24, nv=40)), paint, root)
    toys.board("tail", [(0.50, 0.0), (0.86, 0.26), (0.80, 0.0), (0.86, -0.26)], 0.07, paint, root, 0.02)
    toys.board("fin", [(-0.12, 0.22), (0.14, 0.42), (0.22, 0.18)], 0.06, paint, root, 0.02)
    for e in (-1, 1):
        toys.put("eye", toys.mesh("eye", *toys.ball((0.07, 0.03, 0.07), nu=12, nv=18)), material("eyewhite", 0xF7F4EA, rough=0.2, coat=1.0, vary=0), root, (-0.38, e * 0.115, 0.06))
        toys.put("pupil", toys.mesh("pupil", *toys.ball((0.035, 0.02, 0.035), nu=10, nv=14)), dark, root, (-0.39, e * 0.14, 0.06))
    return root


def book(parent, at, front, spread=0.42, size=1.0, tilt=0.0):
    """An open comic, seen from outside. Its cover is a picture."""
    root = toys._empty("book", parent, at, (tilt, 0, 0), size)
    w, h = 1.42, 2.2
    def paper(name, image=None, color=0xFFFFFF):
        m = bpy.data.materials.new(name); m.use_nodes = True
        b = next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED"); b.inputs["Roughness"].default_value = 0.32; b.inputs["Base Color"].default_value = lin(color)
        if image:
            t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(image); t.extension = "EXTEND"; m.node_tree.links.new(t.outputs[0], b.inputs["Base Color"])
        return m
    n = 16
    for side, mat, lift in ((-1, paper("back", None, 0xD8281E), 0), (1, paper("front", front), 0), (-1, paper("pages", None, 0xF4EDDC), 0.03), (1, paper("pages", None, 0xF4EDDC), 0.03)):
        # Paper bows a little on its way out from the spine.
        verts, faces = [], []
        k = 0.97 if lift else 1
        for i in range(n + 1):
            t = i / n; x = t * w * k
            bow = 0.10 * math.sin(math.pi * t)
            px, py = x * math.cos(spread) - bow * math.sin(spread) * 0.5, x * math.sin(spread) * 1.0 + bow
            for z in (-h / 2 * k, h / 2 * k): verts.append((side * px, py + lift, z))
        for i in range(n):
            a = i * 2; faces.append((a, a + 2, a + 3, a + 1) if side > 0 else (a, a + 1, a + 3, a + 2))
        m = toys.mesh("sheet", verts, faces); uv = m.uv_layers.new(name="uv")
        for q in m.loops:
            i, top = divmod(q.vertex_index, 2); uv.data[q.index].uv = (i / n, top)
        s = toys.put("sheet", m, mat, root).modifiers.new("t", "SOLIDIFY"); s.thickness = 0.018 if not lift else 0.05; s.offset = 0
    return root


def reading(o):
    """Afterwards. The bowl is full."""
    toys.backdrop(8, 0x274B63, 0x3F7C86, glow=0.03, height=60, horizon=1)
    wood = material("table", 0x9A6238, rough=0.55, bump=0.4, grain=3, vary=0.2, coat=0.15)
    for k in range(10): toys.put("plank", toys.mesh("plank", *toys.ball((14, 0.62, 0.12), e1=0.1, e2=0.05, nu=8, nv=12)), wood, None, (0, -5.4 + k * 1.28, -0.12))
    tin = toys.robot((-2.35, 0.4, 0), 0.10, 1.0, look=(0.25, -0.75), head=(0.16, 0.02, 0.05), left=[(-1.12, 0, -1.5), (-1.72, -0.75, -2.05), (-1.32, -1.42, -2.45)], right=[(1.12, 0, -1.5), (1.72, -0.75, -2.05), (1.32, -1.42, -2.45)])
    mid = next(x for x in tin.children_recursive if x.name.startswith("robot.mid"))
    book(mid, (0, -1.98, -2.0), o.get("cover", ""), 0.36, 1.0, tilt=-0.20)
    puss = toys.cat((2.55, -0.5, 0), -0.12, 1.12, mood="bored", look=(-0.95, 0.0), head=(0.02, 0.03, -0.62))
    dish = [(0.0, 0.05), (0.62, 0.05), (0.66, 0.0), (0.72, 0.03), (1.02, 0.42), (1.06, 0.60), (1.0, 0.62), (0.94, 0.46), (0.66, 0.16), (0, 0.13)]
    toys.put("dish", toys.mesh("dish", *toys.lathe(dish)), material("dish", 0x2F8FD0, rough=0.25, coat=0.8, vary=0.04), None, (5.15, -1.7, 0), size=1.12)
    for at, turn, c in (((4.95, -1.75, 0.58), (0.2, 0.25, 0.3), 0x5FB2D8), ((5.4, -1.6, 0.66), (-0.3, -0.35, -0.5), 0xF08A3C), ((5.15, -1.95, 0.80), (0.1, 0.12, 2.8), 0x8FCDE4), ((5.1, -1.45, 0.92), (0.2, -0.6, 0.9), 0x5FB2D8)): fish(at, turn, 0.92, c)
    area((-7, -11, 10), (0, 0, 2.5), 5, 1500, 0xFFE2B4); area((9, -9, 6), (0, 0, 3), 7, 620, 0xBBD4FF); area((-1, 6.5, 10), (0, 0, 3), 4, 1100, 0xFFD9A0); area((6, 6, 7), (2, 0, 3), 3, 600, 0x9FD8FF)
    camera((0.9, -19.5, 4.3), (0.9, 0, 2.98), 51, 2.8, focus=(1.2, -1.2, 3.2))

    def frame(t):
        # Both read; then the cat turns to you.
        if t < 11: head, look = (0.02, 0.03, -0.62), (-0.95, 0.0)
        elif t < 12: head, look = (0.02, 0.0, -0.30), (-0.5, 0.0)
        elif t < 13: head, look = (0.04, 0.0, 0.0), (0.1, 0.0)
        else: head, look = (0.03, 0.03, 0.10), (-0.05, 0.04)
        lids = {5: 0.8, 6: 1.0, 7: 0.75, 28: 0.8, 29: 1.0, 30: 1.0, 31: 0.7}.get(t, 0.44 if t < 12 else 0.50)
        toys.pose(puss, head=head, look=look, lids=lids, tail={2: 0.1, 3: 0.2, 4: 0.1, 20: 0.12, 21: 0.22, 22: 0.1}.get(t, 0.0))
        for x in tin.children_recursive:
            if x.name.startswith("robot.head"): x.rotation_euler = (0.16, 0.02, 0.05 + 0.05 * (1 if t % 8 < 4 else -1)) if t < 12 else (0.10, 0.02, 0.22)

    return {"frame": frame}


def opening(o):
    """The film's first seconds, moved by hand twelve times a second. The word arrives at frame 38, the light at 58."""
    toy = night({**o, "both": 1})

    def at(t, *keys):
        # Poses are held, with one frame in between, the way hands would do it.
        out = keys[0][1]
        for k, v in keys:
            if t >= k: out = v
            elif t == k - 1: out = tuple((a + b) / 2 for a, b in zip(out, v))
        return out

    def frame(t):
        calm = min(t, 38)
        for k, w in enumerate(toy["strips"]): w.location.x = 0.30 * math.sin(calm * 0.21 + k * 1.9) * (1 - k * 0.1); w.location.z = w.get("z", w.location.z)
        toy["hook"].rotation_euler = (0, 0.022 * math.sin(calm * 0.17), 0)
        seen = t >= 39
        toys.show(toy["bored"], not seen); toys.show(toy["wide"], seen)
        on = t in (52, 55) or t >= 58
        toys.show(toy["dark"], not on); toys.show(toy["bright"], on)
        for g in toy["glow"]: g.hide_render = not on
        blink = {9: 0.75, 10: 1.0, 11: 1.0, 12: 0.7, 33: 0.8, 34: 1.0, 35: 0.7}
        toys.pose(toy["bored"],
                  head=at(t, (0, (0.03, 0.02, 0.10)), (17, (0.0, -0.03, 0.62)), (27, (0.05, 0.05, 0.02)), (31, (0.09, 0.06, 0.0))),
                  look=at(t, (0, (0.35, -0.1)), (16, (0.95, 0.15)), (26, (0.1, 0.0)), (30, (0.0, 0.05))),
                  lids=blink.get(t, 0.46 if t < 30 else 0.50),
                  tail=at(t, (0, (0.0,)), (6, (0.16,)), (8, (-0.05,)), (21, (0.2,)), (23, (-0.08,)), (29, (0.12,)))[0])
        toys.pose(toy["wide"], head=at(t, (39, (-0.22, 0.0, 0.06)), (49, (-0.05, 0.0, 0.42))), look=at(t, (39, (0.12, 0.95)), (48, (0.9, 0.35))), tail=0.25 if t < 41 else 0.05)

    return {"frame": frame}


def wedges(name, profile, colors, n=12, parent=None, **kw):
    """A turned shape with stripes running down it: a parasol, a party hat."""
    root = toys._empty(name, parent, kw.get("at", (0, 0, 0)), kw.get("turn", (0, 0, 0)), kw.get("size", 1))
    for k in range(n):
        verts, faces, m = [], [], 8
        for i in range(m + 1):
            a = TAU * (k + i / m) / n
            verts += [(r * math.sin(a), -r * math.cos(a), z) for r, z in profile]
        q = len(profile)
        for i in range(m):
            for j in range(q - 1): a = i * q + j; faces.append((a, a + q, a + q + 1, a + 1))
        o = toys.put(name, toys.mesh(name, verts, faces), colors[k % len(colors)], root)
        d = o.modifiers.new("t", "SOLIDIFY"); d.thickness = 0.05; d.offset = 0
    return root


def part_of(toy, name): return next(x for x in toy.children_recursive if x.name.startswith(name))


def shades(puss):
    """Sunglasses, for a cat."""
    hd, dark = part_of(puss, "cat.head"), material("shades", 0x101018, rough=0.08, coat=1.0, vary=0)
    for e in (-1, 1):
        ring = [(0.40 * math.copysign(abs(math.cos(a)) ** 0.75, math.cos(a)), 0.30 * math.copysign(abs(math.sin(a)) ** 0.75, math.sin(a)) - 0.03 * (1 if math.sin(a) < 0 else 0)) for a in [TAU * k / 40 for k in range(40)]]
        toys.board("lens", ring, 0.09, dark, hd, 0.03, at=(e * 0.44, -0.99, 0.12), turn=(0.04, 0, e * 0.22))
        toys.tube("arm", [(e * 0.80, -0.90, 0.20), (e * 1.02, -0.2, 0.22)], 0.035, dark, hd, k=1)
    toys.tube("bridge", [(-0.10, -1.05, 0.20), (0, -1.07, 0.24), (0.10, -1.05, 0.20)], 0.045, dark, hd, k=4)


def beach(o):
    """Day three of the holiday."""
    toys.backdrop(17, 0x1E96E0, 0xC9F2EE, glow=0.35, height=70, horizon=3.0)
    gold = material("sun", 0xFFC928, rough=0.6, glow=0.9, vary=0.04)
    ring = [((1.0 if k % 2 == 0 else 0.72) * math.sin(TAU * k / 32), (1.0 if k % 2 == 0 else 0.72) * math.cos(TAU * k / 32)) for k in range(32)]
    toys.board("sun", ring, 0.2, gold, None, 0.02, at=(-3.4, 14, 10.6), size=2.3)
    for at, size in (((3.6, 14.5, 10.8), 1.15), ((-10.4, 14.2, 8.4), 0.95), ((10.8, 13.8, 8.8), 1.0)): toys.cloud(at, size, material("cloud.white", 0xFFFFFF, rough=0.7, bump=0.25, grain=4, vary=0.04, glow=0.15))
    sea([(6.2, 1.15, 0x159FB4), (8.4, 1.75, 0x22B5C8), (10.8, 2.3, 0x4FD0D8)])
    sand = material("sand", 0xF3CF86, rough=0.95, bump=0.9, grain=30, vary=0.1)
    toys.put("dune", toys.mesh("dune", *toys.ball((26, 9.5, 1.1), nu=30, nv=80)), sand, None, (0, -1.8, -1.05))
    # The parasol, over the cat.
    red, white, wood = material("cloth.red", 0xE8362A, rough=0.8, bump=0.3, grain=20, weave=9), material("cloth.white", 0xFFF8EA, rough=0.8, bump=0.3, grain=20, weave=9), material("pole", 0xC98B4E, rough=0.5, bump=0.3, grain=6)
    toys.tube("pole", [(-6.0, 1.5, -0.4), (-5.35, 1.35, 7.5)], 0.10, wood, k=1)
    dome = [(3.6 * math.sin(a), 1.75 * math.cos(a) - 1.75) for a in [math.pi / 2 * k / 12 for k in range(13)]]
    wedges("parasol", dome, (red, white), 12, at=(-5.35, 1.35, 7.55), turn=(0.10, 0.08, 0.2))
    toys.put("knob", toys.mesh("knob", *toys.ball(0.17)), wood, None, (-5.33, 1.33, 7.62))
    # A castle with a flag on it.
    for x, y, r, h in ((5.9, -2.0, 0.62, 1.25), (7.3, -2.2, 0.56, 1.05), (6.6, -1.1, 0.72, 1.9)):
        toys.put("tower", toys.mesh("tower", *toys.lathe([(0, 0), (r * 1.1, 0), (r, h), (r * 1.12, h + 0.02), (r * 1.12, h + 0.24), (0, h + 0.24)], 40)), sand, None, (x, y, -0.08))
        for k in range(6): a = TAU * k / 6; toys.put("merlon", toys.mesh("merlon", *toys.ball((0.13, 0.13, 0.14), e1=0.3, e2=0.3, nu=10, nv=16)), sand, None, (x + r * 0.95 * math.cos(a), y + r * 0.95 * math.sin(a), h + 0.26), (0, 0, a))
    toys.tube("mast", [(6.6, -1.1, 1.9), (6.6, -1.1, 3.35)], 0.035, wood, k=1)
    toys.board("flag", [(0, 0), (0.95, -0.24), (0, -0.5)], 0.05, red, None, 0.01, at=(6.63, -1.1, 3.33))
    puss = toys.cat((-3.5, -1.2, -0.02), 0.10, 1.0, mood="bored", look=(0.4, 0), head=(-0.02, 0.05, 0.14))
    shades(puss)
    tin = toys.robot((2.1, -0.4, -0.1), -0.12, 1.0, look=(-0.7, -0.2), head=(0.05, 0.05, -0.30), left=[(-1.12, 0, -1.5), (-1.95, -0.15, -1.6), (-2.05, -0.35, -2.25)], right=[(1.12, 0, -1.5), (1.95, -0.15, -1.6), (2.05, -0.35, -2.25)])
    # He floats, in theory.
    mid = part_of(tin, "robot.mid")
    for k in range(10):
        a, b = TAU * k / 10, TAU * (k + 1) / 10
        toys.tube("float", [(1.62 * math.cos(a + (b - a) * t / 8), 1.36 * math.sin(a + (b - a) * t / 8), -2.72) for t in range(9)], 0.44, red if k % 2 else white, mid, k=1)
    area((-8, -12, 14), (0, 0, 2), 4.5, 3000, 0xFFF0CF); area((11, -11, 7), (0, 0, 3), 8, 1100, 0xD6F2FF); area((0, 8, 13), (0, 0, 3), 6, 1300, 0xFFF6DC)
    camera((0.3, -20.5, 4.2), (0.3, 0, float(o.get("aim", 4.0))), float(o.get("lens", 43)), 4.0, focus=(-2, -1.8, 3.4))
    return {}


def cake(o):
    """Somebody is seven today."""
    toys.backdrop(8, 0xE5247F, 0xE5247F, glow=0.12, height=70)
    toys.rays((0, 6.6, 3.4), 1, (0xF968A8, 0xFF86B8), n=18, seed=4, hole=0.5, uneven=0.4)
    toys.rays((0, 7.2, 3.4), 1, (0xC4186A,), n=13, seed=9, turn=0.12, hole=0.5, uneven=0.4)
    cream, pink, cloth = material("cream", 0xFFF3DC, rough=0.45, coat=0.3, bump=0.1, sss=0.2), material("icing", 0x36B7E8, rough=0.35, coat=0.5, sss=0.15), material("tablecloth", 0xFFD62E, rough=0.85, bump=0.3, grain=20, weave=9)
    toys.put("table", toys.mesh("table", *toys.lathe([(0, 0.0), (7.6, 0.0), (7.7, -0.12), (7.4, -3.4), (0, -3.4)], 128)), cloth, None, (0, 0.4, 0))
    toys.put("plate", toys.mesh("plate", *toys.lathe([(0, 0.0), (2.25, 0.0), (2.5, 0.12), (2.5, 0.17), (2.2, 0.08), (0, 0.08)], 96)), material("plate", 0xFFFFFF, rough=0.2, coat=0.8), None, (0, -1.6, 0.0))
    for r, z, h in ((1.95, 0.08, 1.15), (1.25, 1.23, 0.95)):
        toys.put("tier", toys.mesh("tier", *toys.lathe([(0, 0), (r - 0.04, 0), (r, 0.05), (r, h - 0.08), (r - 0.08, h), (0, h)], 96)), cream, None, (0, -1.6, z))
        # Icing that ran a little.
        verts, faces, n = [], [], 120
        for j in range(n):
            a = TAU * j / n; low = h - 0.26 - 0.20 * (0.5 + 0.5 * math.sin(a * (9 if r > 1.5 else 7))) ** 1.5 - 0.05 * math.sin(a * 3)
            verts += [(0.0, 0.0, h + 0.05), ((r - 0.1) * math.cos(a), (r - 0.1) * math.sin(a), h + 0.06), ((r + 0.055) * math.cos(a), (r + 0.055) * math.sin(a), h - 0.05), ((r + 0.06) * math.cos(a), (r + 0.06) * math.sin(a), low), ((r - 0.02) * math.cos(a), (r - 0.02) * math.sin(a), low - 0.05)]
        for j in range(n):
            for q in range(4): a, b = j * 5 + q, ((j + 1) % n) * 5 + q; faces.append((a, b, b + 1, a + 1))
        toys.put("icing", toys.mesh("icing", verts, faces), pink, None, (0, -1.6, z))
        for k in range(14 if r > 1.5 else 9):
            a = TAU * (k + 0.5) / (14 if r > 1.5 else 9); toys.put("berry", toys.mesh("berry", *toys.ball(0.115, nu=14, nv=20)), material("berry", 0xE8231C, rough=0.2, coat=0.8), None, ((r - 0.16) * math.cos(a), -1.6 + (r - 0.16) * math.sin(a), z + h + 0.12))
    flame = material("flame", 0xFFC63A, rough=0.4, glow=9, vary=0)
    for k in range(7):
        a = TAU * k / 7 + 0.2; x, y = 0.72 * math.cos(a), -1.6 + 0.72 * math.sin(a)
        toys.tube("candle", [(x, y, 2.2), (x, y, 3.0)], 0.06, material(f"wax{k % 3}", (0xFFFFFF, 0xFFD62E, 0xEE3524)[k % 3], rough=0.4, sss=0.3), k=1)
        toys.put("flame", toys.mesh("flame", *toys.ball((0.07, 0.07, 0.15), nu=14, nv=18)), flame, None, (x, y, 3.17)); point((x, y - 0.1, 3.2), 14, 0xFFB64A, 0.08)
    fish((0, -1.6, 2.42), (0.0, 0.1, 0.25), 1.05, 0x5FB2D8)
    hats = (material("paper.a", 0xFFD62E, rough=0.6), material("paper.b", 0x17A9E1, rough=0.6))
    for e, toy, up in ((-1, toys.cat((-4.05, 0.7, -0.9), 0.42, 1.10, mood="wide", look=(0.65, -0.35), head=(0.06, 0.04, 0.16)), "cat.head"), (1, toys.robot((4.1, 1.0, -1.0), -0.38, 1.0, look=(-0.8, -0.5), head=(0.08, -0.08, -0.12), left=[(-1.12, 0, -1.5), (-1.9, -0.3, -1.4), (-2.05, -0.5, -0.5)], right=[(1.12, 0, -1.5), (1.95, -0.25, -1.35), (2.2, -0.35, -0.35)]), "robot.head")):
        h = part_of(toy, up)
        hat = wedges("hat", [(0.62, 0), (0.42, 0.62), (0.2, 1.24), (0.02, 1.74)], hats, 10, h, at=(0, -0.02, 0.62) if e < 0 else (0, -0.05, 1.50), turn=(0.02, e * 0.14, 0), size=1.0)
        toys.put("pompom", toys.mesh("pompom", *toys.ball(0.17)), material("pompom", 0xFFFFFF, rough=0.95, bump=0.8, grain=20), hat, (0, 0, 1.76))
    import random
    dice = random.Random(11)
    for k in range(64):
        c = dice.choice((0xFFD62E, 0x17A9E1, 0xFFFFFF, 0x3DAF4A, 0xF7892B)); x, z = dice.uniform(-9, 9), dice.uniform(1.2, 9.4)
        if math.hypot(x, z - 3) < 2.6 or math.hypot(x + 4, z - 3.2) < 2.6 or math.hypot(x - 4.1, z - 3.2) < 2.6: continue
        toys.board("confetti", [(-0.16, -0.07), (0.16, -0.07), (0.16, 0.07), (-0.16, 0.07)], 0.03, material(f"confetti{c:x}", c, rough=0.6), None, 0.005, at=(x, dice.uniform(-1.5, 3.5), z), turn=(dice.uniform(-0.6, 0.6), dice.uniform(0, 3), dice.uniform(-0.6, 0.6)))
    area((-7, -12, 12), (0, 0, 2.5), 5, 2300, 0xFFF2DC); area((9, -10, 6), (0, 0, 3), 7, 900, 0xFFD6EA); area((0, 6, 12), (0, 0, 3), 5, 1200, 0xFFFFFF)
    camera((0, -19.5, 4.6), (0, 0, float(o.get("aim", 3.35))), float(o.get("lens", 46)), 4.5, focus=(0, -1.6, 2.6))
    return {}


def space(o):
    """One small step for a cat."""
    toys.backdrop(16, 0x0C0F38, 0x2B2C86, glow=0.10, height=70, horizon=2)
    sky(7, 34, 14.5, (-15, 15), (3.6, 13.5), avoid=((-7.2, 9.6, 2.6), (5.6, 6, 3.0)))
    # Home, far away.
    blue, green = material("home.sea", 0x1F8FE0, rough=0.4, coat=0.4, glow=0.12), material("home.land", 0x46B84E, rough=0.7, bump=0.5, glow=0.08)
    toys.put("home", toys.mesh("home", *toys.ball(1.75, nu=48, nv=72)), blue, None, (-7.2, 13, 9.4))
    for x, z, a, b, t in ((-0.55, 0.55, 0.62, 0.42, 0.5), (0.62, 0.15, 0.44, 0.66, 0.2), (-0.35, -0.72, 0.55, 0.3, -0.3)):
        y = math.sqrt(1.75 ** 2 - x * x - z * z); toys.put("land", toys.mesh("land", *toys.ball((a, 0.12, b))), green, None, (-7.2 + x, 13 - y, 9.4 + z), (z * 0.5, t, x * 0.5))
    dust = material("dust", 0xB9BBD2, rough=0.95, bump=0.8, grain=9, vary=0.14)
    toys.put("moonground", toys.mesh("moonground", *toys.ball((30, 15, 3.2), nu=40, nv=120)), dust, None, (0, 1, -3.12))
    for x, y, r in ((-7.2, -1.5, 1.2), (6.9, -3.4, 0.95), (0.6, 3.6, 1.35), (-3.0, -5.4, 0.7), (3.1, -5.8, 0.5)):
        toys.put("crater", toys.mesh("crater", *toys.lathe([(r * 0.62, -0.34), (r * 0.86, 0.02), (r * 0.98, 0.10), (r * 1.12, 0.03), (r * 1.3, -0.14)], 60)), dust, None, (x, y, -0.02 - (x * x / 900 + (y - 1) ** 2 / 225) * 1.6))
    # The way here.
    red, white, dark, gold = material("wood.red", 0xC62A20, rough=0.5, bump=0.25, grain=9, coat=0.15), material("wood.white", 0xF2EBDD, rough=0.55, bump=0.25, grain=9), material("iron", 0x1B1C2A, rough=0.5), material("brass", 0xD79A2B, rough=0.28, metal=1.0, bump=0.08, grain=14)
    ship = toys._empty("rocket", None, (6.1, 5.2, 0.55), (0, 0.10, 0), 1.12)
    shape = lambda t: 1.42 * math.sin(math.pi * (0.20 + 0.80 * t)) ** 0.75 * (1 - 0.12 * t)
    for k in range(6): a, b = k / 6, (k + 1) / 6; toys.put("hull", toys.mesh("hull", *toys.lathe([(shape(a + (b - a) * i / 8), 7.6 * (a + (b - a) * i / 8)) for i in range(9)], 80)), red if k in (0, 2, 5) else white, ship, (0, 0, 0.55))
    for k in range(3): a = -math.pi / 2 + TAU * k / 3 + 0.5; toys.board("fin", [(0.9, 2.5), (2.35, 0.7), (2.45, -0.55), (1.9, -0.1), (1.0, 0.55)], 0.22, red, ship, 0.05, turn=(0, 0, a))
    toys.put("port", toys.mesh("port", *toys.lathe([(0, 0), (0.56, 0), (0.56, 0.12), (0, 0.12)], 48)), dark, ship, (-0.1, -1.36, 4.2), (math.pi / 2, 0, 0)); toys.put("rim", toys.mesh("rim", *toys.lathe([(0.55 + 0.10 * math.cos(a), 0.10 * math.sin(a)) for a in [k * TAU / 16 for k in range(17)]], 48)), gold, ship, (-0.1, -1.46, 4.2), (math.pi / 2, 0, 0))
    # The explorer, in a bowl.
    puss = toys.cat((-1.5, -1.6, 0.0), 0.06, 1.12, mood="wide", look=(-0.35, 0.5), head=(-0.08, 0.05, -0.12))
    seat = part_of(puss, "cat.head").parent
    glass = material("bowl.glass", 0xF2FBFF, rough=0.02, clear=1.0, coat=1.0, vary=0)
    next(x for x in glass.node_tree.nodes if x.type == "BSDF_PRINCIPLED").inputs["IOR"].default_value = 1.04
    helmet = toys.put("helmet", toys.mesh("helmet", *toys.ball(1.80, nu=64, nv=96)), glass, seat, (0, 0.0, 0.16))
    helmet.visible_shadow = helmet.visible_diffuse = False
    toys.put("collar", toys.mesh("collar", *toys.lathe([(0.98 + 0.15 * math.cos(a), 0.15 * math.sin(a)) for a in [k * TAU / 16 for k in range(17)]], 72)), gold, seat, (0, 0.02, -1.36))
    toys.tube("flagpole", [(1.75, -2.4, -0.2), (1.75, -2.4, 5.6)], 0.07, gold, k=1)
    toys.board("banner", [(0, 0), (1.3, 0.06), (2.55, -0.05), (2.55, -1.65), (1.3, -1.55), (0, -1.62)], 0.07, material("banner", 0xFFD62E, rough=0.8, weave=9, bump=0.2), None, 0.01, at=(1.80, -2.4, 5.5))
    fish((3.02, -2.52, 4.70), (0, 0, 0), 0.92, 0xEE3524)
    area((-10, -11, 12), (0, 0, 2.5), 3.5, 2700, 0xFFF3E0); area((9, -8, 5), (0, 0, 3), 7, 480, 0x9FB4FF); area((4, 9, 10), (-1, 0, 3), 4, 1700, 0xA9B8FF)
    camera((0.6, -20.5, 3.9), (0.6, 0, float(o.get("aim", 4.15))), float(o.get("lens", 44)), 5.6, focus=(-1.5, -2.4, 3.6))
    return {}


def novel(o):
    """Somebody on a wall, seen from behind, and a light far away. The sky has room for a title."""
    toys.backdrop(16, 0x0B1440, 0x3F74B8, glow=0.04, height=70, horizon=2.6)
    sea([(0.6, 0.55, 0x12295C), (2.4, 1.0, 0x183A78), (4.3, 1.42, 0x23508F), (6.6, 1.85, 0x356DAA), (9.4, 2.25, 0x4F8AC0), (11.5, 2.6, 0x6BA0CE)])
    sky(7, 19, 14.5, (-9, 9), (8.3, 15.2)); sky(12, 5, 14.5, (-9.5, 9.5), (22.6, 24.4), avoid=((0.2, 22.2, 5.2),))
    x, y, z, k = 2.35, 7.2, 2.5, 0.78
    for at, size, seed in (((x, y, 1.0), (3.2, 2.3, 2.3), 2), ((x - 2.3, y - 0.7, 0.8), (1.9, 1.5, 1.6), 5), ((x + 2.6, y - 0.4, 0.8), (2.2, 1.6, 1.8), 9)): toys.rock(at, size, seed)
    toys.lighthouse((x, y, z), k, lit=14, turn=0.1)
    lamp = z + 8.0 * k
    beam = material("beam", 0xFFD98A, rough=0.8, glow=1.5, vary=0.05)
    for ring in ([(0, 0.26), (0, -0.26), (-26, -1.2), (-26, 5.4)], [(0, 0.26), (0, -0.26), (16, -3.6), (16, 0.2)]): toys.board("beam", ring, 0.06, beam, None, 0.02, at=(x, y + 0.75, lamp))
    point((x, y - 0.1, lamp), 1500, 0xFFC45A, 0.5)
    # The wall goes all the way across.
    toys.bricks(-9, 9, -3.5, 1.12, y=-2.2, w=1.75, h=0.724, seed=5)
    for n in range(7): toys.put("cap", toys.mesh("cap", *toys.ball((1.24, 0.92, 0.15), e1=0.15, e2=0.12, nu=12, nv=20)), material("coping", 0x98A1CB, rough=0.85, bump=0.5, grain=5, vary=0.14), None, (-7.2 + n * 2.52, -2.2, 1.26), (0, 0, 0.01 * (n % 2)))
    toys.cat((-1.75, -2.2, 1.40), math.pi - 0.30, 0.92, mood="soft", head=(-0.20, 0.06, -0.22), tail=-0.35)
    area((-9, -11, 13), (-1, 0, 4), 5, 1100, 0xBFD3FF); area((-7, 6, 12), (-2, -2, 3), 4, 1200, 0x9DBBFF); area((9, -15, 6), (2, 2, 4), 8, 360, 0xAFC4FF)
    spot((2.0, 3.2, 8.4), (-1.9, -2.2, 3.4), 1500, 0xFFC765, 0.7, 1, 0.5)
    camera((0.2, -25, 3.6), (0.2, 0, 7.3), 46, 5.6, focus=(-1.7, -2.4, 3.6))


def hungry(o):
    """An empty bowl, somebody who has noticed, and a shadow twice as large. Made to be inked in black and white: what is dark is all dark."""
    v = [(-40, 5.2, -2), (40, 5.2, -2), (40, 5.2, 40), (-40, 5.2, 40)]
    toys.put("wall", toys.mesh("wall", v, [(0, 1, 2, 3)]), material("plaster", 0xB9C3D6, rough=0.95, bump=0.25, grain=3, vary=0.06), smooth=False)
    wood = material("boards", 0x2A2F3C, rough=0.8, bump=0.25, grain=3, vary=0.15)
    for k in range(13): toys.put("plank", toys.mesh("plank", *toys.ball((24, 0.62, 0.1), e1=0.1, e2=0.05, nu=8, nv=12)), wood, None, (0, -9.5 + k * 1.28, -0.1))
    toys.cat((0.45, 0.2, 0), -0.32, 1.0, mood="bored", look=(-0.1, -0.05), head=(0.02, 0.0, 0.16), tail=0.35)
    dish = [(0.0, 0.05), (0.62, 0.05), (0.66, 0.0), (0.72, 0.03), (1.02, 0.42), (1.06, 0.60), (1.0, 0.62), (0.94, 0.46), (0.66, 0.16), (0, 0.13)]
    toys.put("dish", toys.mesh("dish", *toys.lathe(dish)), material("dish.white", 0xE9EEF6, rough=0.25, coat=0.8, vary=0.04), None, (-2.05, -1.2, 0), size=1.1)
    # A torch on the floor, so the shadow stands up behind whoever it belongs to.
    spot((0.1, -3.5, 0.6), (0.3, 5.2, 4.3), 3000, 0xFFFFFF, 1.0, 0.10, 0.05)
    area((6, -9, 9), (1, 0, 2), 4, 14, 0xFFFFFF)
    camera((0.0, -27, 5.2), (0.0, 0, 8.35), 42, 8, focus=(1.1, -0.6, 3))


def printed(name, picture=None, color=0xFFFFFF):
    """Card with a picture on it. It keeps the picture's own colors: hardly any shine, and a little light of its own."""
    m = bpy.data.materials.new(name); m.use_nodes = True
    links, b = m.node_tree.links, next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Roughness"].default_value = 0.5; b.inputs["Coat Weight"].default_value = 0.06; b.inputs["Coat Roughness"].default_value = 0.22; b.inputs["Base Color"].default_value = lin(color)
    if picture:
        t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.abspath(picture)); t.extension = "EXTEND"
        links.new(t.outputs[0], b.inputs["Base Color"]); links.new(t.outputs[0], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = 0.5; b.inputs["Specular IOR Level"].default_value = 0.22
    return m


def paperback(at, turn, h, front, spine, size=(5.5, 8.5), thick=0.885, back=0x0B1436):
    """A printed book that stands on its lower edge, `h` high. Its measures are in inches, and its spine is at the left, as on any book that faces us."""
    w, d, t = h * size[0] / size[1], h * thick / size[1], h * 0.0045
    root = toys._empty("paperback", None, at, (0, 0, turn), 1)
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2

    def side(name, corners, mat):
        # The corners go around from the lower left one.
        m = toys.mesh(name, corners, [(0, 1, 2, 3)]); uv = m.uv_layers.new(name="uv")
        for q in m.loops: uv.data[q.index].uv = ((0, 0), (1, 0), (1, 1), (0, 1))[q.vertex_index]
        toys.put(name, m, mat, root, smooth=False)

    side("front", [(x0, y0, 0), (x1, y0, 0), (x1, y0, h), (x0, y0, h)], printed("front", front))
    side("spine", [(x0, y1, 0), (x0, y0, 0), (x0, y0, h), (x0, y1, h)], printed("spine", spine))
    side("back", [(x1, y1, 0), (x0, y1, 0), (x0, y1, h), (x1, y1, h)], printed("back", None, back))
    # The pages end a little before the cover does.
    v = [(a, b, c) for c in (0.0, h - 2 * t) for a, b in ((x0 + t, y0 + t), (x1 - 2 * t, y0 + t), (x1 - 2 * t, y1 - t), (x0 + t, y1 - t))]
    toys.put("leaves", toys.mesh("leaves", v, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]), material("leaves", 0xEFE3C8, rough=0.9, bump=0.25, grain=30, vary=0.08), root, smooth=False)


def shelf(o):
    """The cat's place on the wall, now with a book on it: front=<picture> spine=<picture>. Everything else is hidden, so the page can move it by itself."""
    toy = night({**o, "lit": "1"})
    keep = set(x.name for x in toy["groups"]["cat"])
    for x in bpy.data.objects:
        if x.type == "LIGHT" or x.name in keep: continue
        if x.name.startswith("beam"): x.visible_camera = False
        else: x.hide_render = True
    for x in (toy["wide"], *toy["wide"].children_recursive): x.hide_render = True
    paperback((-3.95, -2.3, 1.405), 0.66, 4.35, o["front"], o["spine"])
    toys.cat((-6.75, -2.0, 1.40), 0.35, 0.86, mood="wide", look=(0.9, 0.25), head=(-0.05, 0.02, 0.55))
    return toy


SCENES = {k: globals()[k] for k in ("lineup", "cats", "night", "layer", "lamp", "startled", "door", "bowl", "opening", "reading", "solo", "beach", "cake", "space", "novel", "hungry", "shelf")}


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    name, out = args[0], os.path.abspath(args[1])
    w = int(args[2]) if len(args) > 2 else 960
    samples = int(args[3]) if len(args) > 3 else 48
    o = dict(a.split("=") for a in args[4:])
    for x in list(bpy.data.objects): bpy.data.objects.remove(x)
    studio(w, round(w * float(o.get("ratio", 9 / 16))), samples, exposure=float(o.get("exposure", 0)), clear=o.get("clear") == "1")
    made = SCENES[name](o)
    s = bpy.context.scene
    if "at" in o:
        # Look somewhere else from the same spot: x,y,z.
        to, cam = Vector([float(v) for v in o["at"].split(",")]), s.camera
        aim(cam, to); cam.data.lens = float(o.get("lens", cam.data.lens))
        cam.data.dof.focus_distance = (to - cam.location).length; cam.data.dof.aperture_fstop = float(o.get("f", 11 if name == "layer" else cam.data.dof.aperture_fstop))
    if out.endswith(".jpg"): s.render.image_settings.file_format = "JPEG"; s.render.image_settings.quality = 94
    if "frames" in o:
        a, b = (int(x) for x in o["frames"].split("-"))
        for t in range(a, b + 1, int(o.get("step", 1))):
            made["frame"](t)
            s.render.filepath = out.replace("#", f"{t:03d}")
            bpy.ops.render.render(write_still=True)
        return
    s.render.filepath = out
    bpy.ops.render.render(write_still=True)


main()
