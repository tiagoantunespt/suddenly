"""The toys in the film's photographs, modelled in code: a felt cat, a tin robot, a wooden lighthouse and a cardboard sea.

One unit is half the width of the cat's head. Toys face -Y, and Z is up.
"""
import math
import random

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector, noise

TAU = 2 * math.pi


def lin(h, a=1.0):
    """0xRRGGBB to the linear color Blender wants."""
    c = [((h >> s) & 255) / 255 for s in (16, 8, 0)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c) + (a,)


# MARK: Materials

_mats = {}


def material(name, color, rough=0.5, metal=0.0, coat=0.0, bump=0.0, grain=8.0, vary=0.06, sheen=0.0, glow=0.0, clear=0.0, sss=0.0, second=None, attr=None, edge=0.0, wear=None, weave=0.0):
    """One paint for everything: a base color that varies a little, some grain, and optionally a second color picked by a signed distance stored on the mesh."""
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    n, l = t.nodes, t.links
    b = next(x for x in n if x.type == "BSDF_PRINCIPLED")
    co = n.new("ShaderNodeTexCoord")
    big = n.new("ShaderNodeTexNoise"); big.inputs["Scale"].default_value = 1.7; big.inputs["Detail"].default_value = 4
    l.new(co.outputs["Object"], big.inputs["Vector"])
    fine = n.new("ShaderNodeTexNoise"); fine.inputs["Scale"].default_value = grain; fine.inputs["Detail"].default_value = 8; fine.inputs["Roughness"].default_value = 0.7
    l.new(co.outputs["Object"], fine.inputs["Vector"])

    def mix(fac, a, c, mode="MIX"):
        x = n.new("ShaderNodeMix"); x.data_type = "RGBA"; x.blend_type = mode
        f, s1, s2 = x.inputs[0], x.inputs[6], x.inputs[7]
        if hasattr(fac, "links"): l.new(fac, f)
        else: f.default_value = fac
        for v, s in ((a, s1), (c, s2)):
            if hasattr(v, "links"): l.new(v, s)
            else: s.default_value = v
        return x.outputs[2]

    def math_node(op, a, c, clamp=False):
        x = n.new("ShaderNodeMath"); x.operation = op; x.use_clamp = clamp
        for v, s in ((a, x.inputs[0]), (c, x.inputs[1])):
            if hasattr(v, "links"): l.new(v, s)
            else: s.default_value = v
        return x.outputs[0]

    base = lin(color) if isinstance(color, int) else color
    out = base
    if second is not None:
        at = n.new("ShaderNodeAttribute"); at.attribute_name = attr
        wob = math_node("MULTIPLY", math_node("SUBTRACT", fine.outputs[0], 0.5), edge * 6)
        d = math_node("ADD", math_node("DIVIDE", math_node("SUBTRACT", at.outputs["Fac"], 0.5), 1.5), wob)
        fac = math_node("ADD", math_node("DIVIDE", math_node("MULTIPLY", d, -1), max(edge, 0.004) * 2), 0.5, True)
        out = mix(fac, base, lin(second))
    if vary:
        shade = n.new("ShaderNodeMapRange"); shade.inputs[1].default_value = 0.25; shade.inputs[2].default_value = 0.75; shade.inputs[3].default_value = 1 - vary * 2; shade.inputs[4].default_value = 1 + vary
        l.new(big.outputs[0], shade.inputs[0])
        g = n.new("ShaderNodeCombineColor"); [l.new(shade.outputs[0], g.inputs[i]) for i in range(3)]
        out = mix(1.0, out, g.outputs[0], "MULTIPLY")
    rough_out = None
    if wear is not None:
        # Paint rubbed off along the edges.
        geo = n.new("ShaderNodeNewGeometry")
        r = n.new("ShaderNodeMapRange"); r.inputs[1].default_value = 0.53; r.inputs[2].default_value = 0.60
        l.new(math_node("ADD", geo.outputs["Pointiness"], math_node("MULTIPLY", math_node("SUBTRACT", fine.outputs[0], 0.5), 0.10)), r.inputs[0])
        out = mix(r.outputs[0], out, lin(wear))
        l.new(math_node("MULTIPLY", r.outputs[0], 0.9), b.inputs["Metallic"])
    else:
        b.inputs["Metallic"].default_value = metal
    if hasattr(out, "links"): l.new(out, b.inputs["Base Color"])
    else: b.inputs["Base Color"].default_value = out
    if bump or weave:
        height = fine.outputs[0]
        if weave:
            w1 = n.new("ShaderNodeTexWave"); w1.inputs["Scale"].default_value = weave; w1.bands_direction = "X"
            w2 = n.new("ShaderNodeTexWave"); w2.inputs["Scale"].default_value = weave; w2.bands_direction = "Z"
            l.new(co.outputs["Object"], w1.inputs["Vector"]); l.new(co.outputs["Object"], w2.inputs["Vector"])
            height = math_node("ADD", math_node("MULTIPLY", w1.outputs[1], w2.outputs[1]), math_node("MULTIPLY", fine.outputs[0], 0.6))
        bm = n.new("ShaderNodeBump"); bm.inputs["Strength"].default_value = bump; bm.inputs["Distance"].default_value = 0.05
        l.new(height, bm.inputs["Height"]); l.new(bm.outputs[0], b.inputs["Normal"])
    r = n.new("ShaderNodeMapRange"); r.inputs[1].default_value = 0.3; r.inputs[2].default_value = 0.7; r.inputs[3].default_value = max(0.02, rough - 0.07); r.inputs[4].default_value = min(1, rough + 0.09)
    l.new(fine.outputs[0], r.inputs[0]); l.new(r.outputs[0], b.inputs["Roughness"])
    b.inputs["Coat Weight"].default_value = coat; b.inputs["Coat Roughness"].default_value = 0.08
    b.inputs["Sheen Weight"].default_value = sheen; b.inputs["Sheen Roughness"].default_value = 0.35
    if sheen: b.inputs["Sheen Tint"].default_value = (1, 0.97, 0.93, 1)
    if sss: b.inputs["Subsurface Weight"].default_value = sss; b.inputs["Subsurface Radius"].default_value = (0.12, 0.07, 0.05); b.inputs["Subsurface Scale"].default_value = 0.5
    if clear: b.inputs["Transmission Weight"].default_value = clear
    if glow:
        if hasattr(out, "links"): l.new(out, b.inputs["Emission Color"])
        else: b.inputs["Emission Color"].default_value = out
        b.inputs["Emission Strength"].default_value = glow
    _mats[name] = m
    return m


# MARK: Shapes

def put(name, data, mat=None, parent=None, at=(0, 0, 0), turn=(0, 0, 0), size=1.0, smooth=True):
    o = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(o)
    o.location, o.rotation_euler, o.parent = at, turn, parent
    o.scale = (size,) * 3 if isinstance(size, (int, float)) else size
    if mat is not None: data.materials.append(mat)
    if smooth and data.id_type == "MESH": data.shade_smooth()
    return o


def empty(name, parent=None, at=(0, 0, 0), turn=(0, 0, 0), size=1.0):
    return put(name, None, None, parent, at, turn, size, False) if False else _empty(name, parent, at, turn, size)


def _empty(name, parent, at, turn, size):
    o = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(o)
    o.location, o.rotation_euler, o.parent, o.scale = at, turn, parent, (size,) * 3
    return o


def mesh(name, verts, faces):
    m = bpy.data.meshes.new(name); m.from_pydata(verts, [], faces); m.update()
    return m


def show(o, on):
    for x in (o, *o.children_recursive): x.hide_render = not on


def pose(puss, head=None, look=None, lids=None, tail=None):
    """Moves a cat that is already on the set."""
    for x in puss.children_recursive:
        n = x.name.split(".0")[0]
        if n == "cat.head" and head: x.rotation_euler = head
        elif n == "cat.tail" and tail is not None: x.rotation_euler = (0, 0, tail)
        elif n == "gaze" and look:
            e = 1 if x.parent.location.x > 0 else -1
            x.rotation_euler = (-look[1] * 0.5, 0, look[0] * 0.6 - e * 0.18)
        elif n == "lid" and lids is not None: x.rotation_euler[0] = -math.pi / 2 + lids * math.pi


def ball(r=(1, 1, 1), at=(0, 0, 0), e1=1.0, e2=1.0, nu=40, nv=64, turn=None):
    """An ellipsoid, or with exponents under 1 a box with soft corners."""
    if isinstance(r, (int, float)): r = (r, r, r)
    f = lambda v, e: math.copysign(abs(v) ** e, v)
    verts, faces = [], []
    for i in range(nu + 1):
        u = -math.pi / 2 + math.pi * i / nu
        for j in range(nv):
            v = TAU * j / nv
            p = Vector((r[0] * f(math.cos(u), e1) * f(math.cos(v), e2), r[1] * f(math.cos(u), e1) * f(math.sin(v), e2), r[2] * f(math.sin(u), e1)))
            if turn: p.rotate(Euler(turn))
            verts.append(p + Vector(at))
    for i in range(nu):
        for j in range(nv):
            a, b = i * nv + j, i * nv + (j + 1) % nv
            faces.append((a, b, b + nv, a + nv))
    return verts, faces


def lathe(profile, n=96, squash=1.0):
    """Turns a profile of (radius, height) around Z."""
    verts, faces = [], []
    for r, z in profile:
        for j in range(n):
            a = TAU * j / n
            verts.append((r * math.cos(a), r * math.sin(a) * squash, z))
    for i in range(len(profile) - 1):
        for j in range(n):
            a, b = i * n + j, i * n + (j + 1) % n
            faces.append((a, b, b + n, a + n))
    faces.append(tuple(reversed(range(n)))); faces.append(tuple(range((len(profile) - 1) * n, len(profile) * n)))
    return verts, faces


def curve(points, k=10, closed=False):
    """A smooth line through points (Catmull-Rom)."""
    p, n = [Vector(q) for q in points], len(points)
    at = (lambda i: p[i % n]) if closed else (lambda i: p[max(0, min(n - 1, i))])
    out = []
    for i in range(n if closed else n - 1):
        a, b, c, d = at(i - 1), at(i), at(i + 1), at(i + 2)
        for s in range(k):
            t = s / k
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    if not closed: out.append(p[-1])
    return out


def tube(name, points, r, mat, parent=None, k=10, taper=None, closed=False, **kw):
    c = bpy.data.curves.new(name, "CURVE"); c.dimensions = "3D"; c.bevel_depth = r; c.bevel_resolution = 5; c.use_fill_caps = True
    pts = curve(points, k, closed) if k > 1 else [Vector(q) for q in points]
    s = c.splines.new("POLY"); s.points.add(len(pts) - 1); s.use_cyclic_u = closed; s.use_smooth = True
    for i, p in enumerate(pts):
        s.points[i].co = (*p, 1); s.points[i].radius = taper(i / (len(pts) - 1)) if taper else 1
    return put(name, c, mat, parent, smooth=False, **kw)


def board(name, outline, thick, mat, parent=None, soft=0.03, holes=(), **kw):
    """A shape cut out of board, standing up: outline is in (x, z)."""
    c = bpy.data.curves.new(name, "CURVE"); c.dimensions = "2D"; c.fill_mode = "BOTH"; c.extrude = thick / 2 - soft; c.bevel_depth = soft; c.bevel_resolution = 2; c.offset = -soft
    for ring in (outline, *holes):
        s = c.splines.new("POLY"); s.points.add(len(ring) - 1); s.use_cyclic_u = True
        for i, p in enumerate(ring): s.points[i].co = (p[0], p[1], 0, 1)
    turn = kw.pop("turn", (0, 0, 0))
    return put(name, c, mat, parent, turn=(turn[0] + math.pi / 2, turn[1], turn[2]), smooth=False, **kw)


def fused(name, parts, mat, voxel=0.035, rounds=14, parent=None, paint=None, **kw):
    """Lumps of clay pressed together: the parts are merged and the seams smoothed away."""
    bm = bmesh.new()
    for verts, faces in parts:
        vs = [bm.verts.new(v) for v in verts]
        for f in faces:
            try: bm.faces.new([vs[i] for i in f])
            except ValueError: pass
    m = bpy.data.meshes.new(name); bm.to_mesh(m); bm.free()
    o = put(name, m, mat, parent, **kw)
    r = o.modifiers.new("fuse", "REMESH"); r.mode = "VOXEL"; r.voxel_size = voxel; r.use_smooth_shade = True
    s = o.modifiers.new("smooth", "SMOOTH"); s.factor = 0.5; s.iterations = rounds
    done = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    o.modifiers.clear(); o.data = done
    if not done.materials: done.materials.append(mat)
    done.shade_smooth()
    if paint:
        for key, f in paint.items():
            # Kept as a color, 0.5 being the edge: it is the only thing loose fibers inherit from the surface they grow on.
            a = done.color_attributes.new(key, "BYTE_COLOR", "CORNER")
            at = [max(0.0, min(1.0, 0.5 + f(v.co) * 1.5)) for v in done.vertices]
            flat = []
            for q in done.loops: flat += [at[q.vertex_index]] * 3 + [1.0]
            a.data.foreach_set("color", flat)
    return o


def limb(a, b, ra, rb, n=14):
    out = []
    for i in range(n + 1):
        t = i / n
        out.append(ball(ra + (rb - ra) * t, Vector(a).lerp(Vector(b), t), nu=14, nv=20))
    return out


def fuzz(o, count, length, seed=1, mat_index=1, radius=0.0042):
    """Short loose fibers, as on needle felt."""
    p = o.modifiers.new("fuzz", "PARTICLE_SYSTEM").particle_system
    s = p.settings
    p.seed = seed
    s.type = "HAIR"; s.count = count; s.hair_length = length; s.hair_step = 4
    s.use_advanced_hair = True; s.factor_random = length * 0.55; s.brownian_factor = length * 0.35; s.tangent_factor = 0.0; s.normal_factor = length * 0.5
    s.root_radius = 1.0; s.tip_radius = 0.2; s.radius_scale = radius; s.material = mat_index
    return s


# MARK: The cat

FUR, PATCH, PINK, SCARF = 0xF3E6D0, 0x3A3550, 0xEE8595, 0xD8281E


def _poly_sd(p, ring):
    """Signed distance to a polygon; negative inside."""
    best, inside, n = 1e9, False, len(ring)
    for i in range(n):
        ax, ay = ring[i]; bx, by = ring[(i + 1) % n]
        dx, dy = bx - ax, by - ay
        t = max(0, min(1, ((p[0] - ax) * dx + (p[1] - ay) * dy) / (dx * dx + dy * dy)))
        best = min(best, math.hypot(p[0] - ax - t * dx, p[1] - ay - t * dy))
        if (ay > p[1]) != (by > p[1]) and p[0] < (bx - ax) * (p[1] - ay) / (by - ay) + ax: inside = not inside
    return -best if inside else best


def cat(at=(0, 0, 0), turn=0.0, size=1.0, mood="bored", look=(0, 0), head=(0, 0, 0), tail=0.0, lids=None, hair=True, only_head=False):
    """Sits with its paws at z = 0. `head` turns the head (pitch, roll, yaw); `lids` runs from 0, open, to 1, shut."""
    felt = material("felt", FUR, rough=0.95, bump=0.5, grain=26, vary=0.05, sheen=0.5, second=PATCH, attr="patch", edge=0.02, sss=0.12)
    fibers = material("fibers", FUR, rough=0.9, vary=0.05, sheen=0.3, second=PATCH, attr="patch", edge=0.02)
    pink, cloth = material("pink", PINK, rough=0.8, bump=0.3, grain=30, sss=0.2), material("scarf", SCARF, rough=0.85, bump=0.35, grain=20, sheen=0.4, weave=9, vary=0.1)
    ink = material("thread", 0x16131C, rough=0.6)
    root = _empty("cat", None, at, (0, 0, turn), size)
    seat = _empty("cat.body", root, (0, 0, 2.95), (0, 0, 0), 1)
    if not only_head:
        parts = [ball((0.62, 0.55, 0.75), (0, 0.08, -1.05)), ball((0.86, 0.74, 0.92), (0, 0.16, -1.75)), ball((1.0, 0.9, 0.74), (0, 0.3, -2.25))]
        for e in (-1, 1):
            parts += limb((e * 0.36, -0.36, -1.45), (e * 0.32, -0.62, -2.72), 0.27, 0.2)
            parts += [ball((0.27, 0.36, 0.19), (e * 0.33, -0.78, -2.76)), ball((0.44, 0.72, 0.58), (e * 0.7, 0.05, -2.36)), ball((0.26, 0.4, 0.17), (e * 0.86, -0.42, -2.78))]
        spot = lambda p: ((p.x - 0.92) ** 2 / 0.3 + (p.y - 0.2) ** 2 / 0.9 + (p.z + 2.0) ** 2 / 0.34) ** 0.5 * 0.5 - 0.5
        body = fused("cat.torso", parts, felt, 0.04, 16, seat, {"patch": spot})
        body.data.materials.append(fibers)
        if hair: fuzz(body, 90000, 0.036, 3, 2)
        path = curve([(0, 0, 0), (0.7, 0.0, -0.04), (1.3, -0.35, 0.1), (1.57, -0.6, 0.6), (1.41, -0.7, 1.08)], 7)
        tip = path[-1]
        end = fused("cat.tail", [ball(0.2 if i < len(path) - 4 else 0.21, p, nu=14, nv=18) for i, p in enumerate(path)], felt, 0.04, 10, seat, {"patch": lambda p: (p - tip).length - 0.52}, at=(0.45, 0.95, -2.7), turn=(0, 0, tail))
        end.data.materials.append(fibers)
        if hair: fuzz(end, 20000, 0.036, 4, 2)
    # The neckerchief: a rolled band and a flap.
    if True:
        band = []
        for i in range(97):
            a = TAU * i / 96
            band.append((0.66 * math.sin(a), -0.6 * math.cos(a) + 0.04, -0.84 - 0.09 * math.cos(a) + 0.02 * math.sin(a * 5)))
        tube("scarf.band", band[:-1], 0.17, cloth, seat, k=1, closed=True, taper=lambda t: 1 + 0.10 * math.sin(t * 40) + 0.05 * math.sin(t * 90))
        verts, faces, n = [], [], 22
        for i in range(n + 1):
            t = i / n
            for j in range(n + 1):
                s = -1 + 2 * j / n
                w = (1 - t) ** 0.9 * 0.74 + 0.02
                x = s * w + 0.06 * t
                verts.append((x, -0.73 - 0.24 * t + 0.34 * x * x + 0.035 * math.sin(s * 6 + t * 3) * (1 - t * 0.4), -0.84 - 0.82 * t))
        for i in range(n):
            for j in range(n):
                a = i * (n + 1) + j; faces.append((a, a + 1, a + n + 2, a + n + 1))
        flap = put("scarf.flap", mesh("flap", verts, faces), cloth, seat)
        s = flap.modifiers.new("t", "SOLIDIFY"); s.thickness = 0.05
        d = flap.modifiers.new("s", "SUBSURF"); d.levels = d.render_levels = 1
    # The head.
    hd = _empty("cat.head", seat, (0, 0, -0.05), (head[0], head[1], head[2]), 1)
    ears = []
    for e in (-1, 1):
        tipx, tipz = (0.92, 1.30) if mood != "wide" else (1.10, 1.22)
        a, b, c = Vector((e * 0.58, 0.05, 0.36)), Vector((e * 0.76, 0.03, 0.85)), Vector((e * tipx, 0.0, tipz))
        for i in range(17):
            t = i / 16
            p = a.lerp(c, t); r = 0.47 * (1 - t) ** 0.82 + 0.05
            ears.append(ball((r, r * 0.52, r), p, nu=14, nv=20))
    skull = [ball((1.02, 0.84, 0.77), (0, 0, 0), 1, 1), ball((0.62, 0.5, 0.42), (0, -0.36, -0.26)), ball((0.25, 0.2, 0.2), (-0.17, -0.76, -0.3)), ball((0.25, 0.2, 0.2), (0.17, -0.76, -0.3)), ball((0.2, 0.17, 0.15), (0, -0.74, -0.45))]
    ring = [(-1.6, 1.7), (-0.18, 1.5), (-0.13, 0.62), (-0.17, 0.25), (-0.22, -0.02), (-0.46, -0.3), (-0.72, -0.32), (-1.0, -0.12), (-1.6, 0.05)]
    face = fused("cat.skull", skull + ears, felt, 0.032, 10, hd, {"patch": lambda p: _poly_sd((p.x, p.z), ring)})
    face.data.materials.append(fibers)
    if hair: fuzz(face, 70000, 0.030, 5, 2)
    for e in (-1, 1):
        inner = [(-0.10, 0.0), (0.27, -0.06), (0.22, 0.25), (0.05, 0.56), (-0.16, 0.26)]
        verts = [Vector((e * (0.62 + x * 0.86 + z * (0.42 if mood != "wide" else 0.7)), -0.262 - 0.03 * (1 - abs(x)) + z * 0.27, 0.66 + z * 0.92)) for x, z in inner]
        c = Vector((0, 0, 0))
        for v in verts: c += v / len(verts)
        c.y -= 0.03
        o = put("ear", mesh("ear", [c] + verts, [(0, 1 + i, 1 + (i + 1) % 5) for i in range(5)]), pink, hd)
        s = o.modifiers.new("s", "SUBSURF"); s.levels = s.render_levels = 3
    wide = mood == "wide"
    glass = material("eye.wide" if wide else "eye", 0xEFF39A if wide else 0xA9CF3C, rough=0.12, coat=1.0, vary=0.02)
    pupil = material("pupil", 0x050407, rough=0.1, coat=1.0, vary=0)
    shut = lids if lids is not None else {"bored": 0.46, "wide": -0.4, "narrow": 0.56, "soft": 0.33}[mood]
    for e in (-1, 1):
        r = 0.365 if wide else 0.325
        c = _empty("eye", hd, (e * 0.425, -0.60 if not wide else -0.64, 0.08 if not wide else 0.12), (0, 0, e * 0.24), 1)
        v, f = ball(r, nu=32, nv=48)
        put("eyeball", mesh("eyeball", v, f), glass, c)
        look_at = _empty("gaze", c, (0, 0, 0), (-look[1] * 0.5, 0, look[0] * 0.6 - e * 0.18), 1)
        pr = (0.085, 0.085) if wide else (0.115, 0.20) if mood != "soft" else (0.19, 0.23)
        v, f = ball((pr[0], 0.04, pr[1]), nu=16, nv=32)
        put("pupil", mesh("pupil", v, f), pupil, look_at, (0, -r * 0.955, 0))
        if shut > -0.3:
            # Half a shell that turns over the eye.
            v, f = ball(r * 1.085, nu=40, nv=48)
            keep = [i for i, p in enumerate(v) if p.z >= -0.001]
            remap = {k: i for i, k in enumerate(keep)}
            m = mesh("lid", [v[i] for i in keep], [tuple(remap[i] for i in q) for q in f if all(i in remap for i in q)])
            lid = put("lid", m, material("lid.dark", PATCH, rough=0.9, bump=0.4, grain=26, sheen=0.4) if e < 0 else material("lid.light", FUR, rough=0.9, bump=0.4, grain=26, sheen=0.4), c, turn=(-math.pi / 2 + shut * math.pi, 0.10 * e * (-1 if mood == "narrow" else 0.3), 0))
            s = lid.modifiers.new("t", "SOLIDIFY"); s.thickness = 0.03; s.offset = 1
    v, f = ball((0.125, 0.08, 0.085), nu=20, nv=24)
    put("nose", mesh("nose", v, f), material("nose", 0xE8707F, rough=0.35, coat=0.4, sss=0.2), hd, (0, -0.95, -0.17))
    if wide:
        v, f = ball((0.1, 0.05, 0.13), nu=20, nv=24)
        put("mouth", mesh("mouth", v, f), material("mouth", 0x5A1622, rough=0.4), hd, (0, -0.93, -0.5))
    else:
        for e in (-1, 1):
            droop = 0.05 if mood == "soft" else -0.03
            tube("mouth", [(0, -0.955, -0.28), (e * 0.03, -0.965, -0.36), (e * 0.13, -0.955, -0.42), (e * 0.27, -0.90, -0.39 + droop)], 0.016, ink, hd)
    for e in (-1, 1):
        for k in range(3):
            y = -0.26 - k * 0.1; lift = 0.22 if wide else -0.05
            tube("whisker", [(e * 0.30, -0.84, y), (e * 0.8, -0.92, y - (k - 1) * 0.05 + lift * 0.4), (e * 1.32, -0.78, y - (k - 1) * 0.16 + lift)], 0.0085, ink, hd, taper=lambda t: 1 - t * 0.6)
    return root


# MARK: The robot

SHELL, SHADE, BRASS, NAVY, CAP = 0x7FD2BC, 0x3F9688, 0xD79A2B, 0x161E3A, 0x22347E


def robot(at=(0, 0, 0), turn=0.0, size=1.16, look=(0, 0), head=(0, 0, 0), left=None, right=None, eyes=2.4, body=(0, 0, 0)):
    """Stands with its boots at z = 0. Arms are lists of points from shoulder to hand, relative to the middle of its head."""
    tin = material("tin", SHELL, rough=0.34, coat=0.7, bump=0.05, grain=5, vary=0.05, wear=0xB9B3A6)
    hose = material("hose", SHADE, rough=0.5, bump=0.1, vary=0.06)
    brass = material("brass", BRASS, rough=0.28, metal=1.0, bump=0.08, grain=14, vary=0.12)
    dark = material("enamel", NAVY, rough=0.3, coat=0.8, vary=0.03)
    cap = material("cap", CAP, rough=0.85, bump=0.3, grain=22, sheen=0.35, weave=11, vary=0.08)
    white, red = material("dial", 0xF6F1E4, rough=0.4, coat=0.5, vary=0.03), material("needle", 0xD8281E, rough=0.4)
    root = _empty("robot", None, at, (0, 0, turn), size)
    mid = _empty("robot.mid", root, (0, 0, 4.18), body, 1)

    def part(name, shape, mat, parent, at=(0, 0, 0), turn=(0, 0, 0)):
        return put(name, mesh(name, *shape), mat, parent, at, turn)

    for x in (-0.52, 0.52):
        part("leg", lathe([(0.0, -3.95), (0.25, -3.95), (0.25, -3.2), (0.0, -3.2)], 40), hose, mid, (x, 0, 0))
        for k in range(4):
            part("ring", lathe([(0.255 + 0.035 * math.sin(a * math.pi / 6), -3.4 - k * 0.14 + 0.05 * math.cos(a * math.pi / 6)) for a in range(7)], 40), hose, mid, (x, 0, 0))
        part("boot", ball((0.40, 0.56, 0.26), (0, -0.12, 0), 0.5, 0.75), dark, mid, (x, 0, -3.95))
    part("neck", lathe([(0.32, -1.15), (0.36, -1.0), (0.32, -0.85), (0.36, -0.72), (0.32, -0.55)], 48), dark, mid)
    trunk = part("trunk", ball((1.18, 0.86, 1.23), (0, 0, 0), 0.42, 0.62, 72, 120), tin, mid, (0, 0, -2.12))
    v, f = ball((1.196, 0.876, 0.09), (0, 0, 0), 0.35, 0.62, 16, 120)
    part("belt", (v, f), brass, mid, (0, 0, -2.86))
    for s in (-1, 1):
        for z in (-1.35, -2.5):
            part("rivet", ball(0.045, nu=10, nv=14), brass, mid, (s * 0.92, -0.80, z))
    # The dial.
    dial = _empty("dial", mid, (0.44, -0.845, -1.74), (math.pi / 2, 0, 0), 1)
    part("face", lathe([(0, 0), (0.33, 0), (0.33, 0.05), (0, 0.05)], 64), white, dial)
    part("rim", lathe([(0.32 + 0.05 * math.cos(a), 0.04 + 0.05 * math.sin(a)) for a in [k * TAU / 16 for k in range(17)]], 64), brass, dial)
    for k in range(9):
        a = math.pi * (1.18 - k * 0.17)
        tube("tick", [(math.cos(a) * 0.20, math.sin(a) * 0.20, 0.055), (math.cos(a) * 0.26, math.sin(a) * 0.26, 0.055)], 0.011, dark, dial, k=1)
    tube("needle", [(-0.05, -0.05, 0.075), (0.16, 0.17, 0.075)], 0.017, red, dial, k=1, taper=lambda t: 1.3 - t)
    part("hub", ball(0.035, nu=10, nv=14), dark, dial, (0, 0, 0.075))
    for k in range(3): part("button", ball((0.12, 0.07, 0.12), nu=18, nv=24), brass, mid, (-0.44, -0.855, -1.42 - k * 0.40))
    # Bendy arms.
    for s, pts in ((-1, left or [(-1.12, 0, -1.5), (-1.62, -0.12, -2.1), (-1.5, -0.3, -2.95)]), (1, right or [(1.12, 0, -1.5), (1.62, -0.12, -2.1), (1.5, -0.3, -2.95)])):
        path = curve(pts, 14)
        tube("arm", path, 0.145, hose, mid, k=1)
        run, last = 0.0, path[0]
        for p, q in zip(path, path[1:]):
            run += (q - p).length
            if run > 0.135:
                run = 0
                d = (q - p).normalized()
                o = part("ring", lathe([(0.135 + 0.055 * math.cos(a), 0.05 * math.sin(a)) for a in [k * TAU / 12 for k in range(13)]], 32), hose, mid, q)
                o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
        part("shoulder", ball((0.30, 0.30, 0.30)), brass, mid, path[0])
        end, d = path[-1], (path[-1] - path[-4]).normalized()
        part("cuff", ball((0.2, 0.2, 0.12)), brass, mid, end - d * 0.05).rotation_euler = d.to_track_quat("Z", "Y").to_euler()
        hand = end + d * 0.2
        part("hand", ball((0.29, 0.25, 0.29), e1=0.85, e2=0.85), tin, mid, hand)
        side = Vector((-s, 0, 0)) if abs(d.x) < 0.8 else Vector((0, 0, 1))
        part("thumb", ball((0.12, 0.12, 0.2)), tin, mid, hand + side * 0.27 + d * 0.05)
    # The head.
    hd = _empty("robot.head", mid, (0, 0, 0), head, 1)
    part("skull", ball((1.05, 0.80, 0.82), (0, 0, 0.02), 0.45, 0.55, 72, 120), tin, hd)
    part("visor", ball((0.80, 0.16, 0.37), (0, 0, 0), 0.42, 0.5, 48, 96), dark, hd, (0, -0.73, 0.08))
    lamp = material("robot.eyes", 0xFFB81C, rough=0.4, glow=eyes, vary=0)
    core = material("robot.pupils", 0xFFE48A, rough=0.4, glow=eyes * 1.5, vary=0)
    for s in (-1, 1):
        x, z = s * 0.36 + look[0] * 0.12, 0.07 + look[1] * 0.10
        part("eye", ball((0.225, 0.05, 0.225), nu=20, nv=40), lamp, hd, (x, -0.875, z))
        part("spark", ball((0.10, 0.03, 0.10), nu=14, nv=28), core, hd, (x - 0.05, -0.915, z + 0.06))
        part("ear", lathe([(0, -0.14), (0.27, -0.14), (0.30, -0.08), (0.30, 0.08), (0.27, 0.14), (0, 0.14)], 48), brass, hd, (s * 1.10, 0, 0.06), (0, math.pi / 2, 0))
        part("bolt", ball((0.09, 0.05, 0.05)), dark, hd, (s * 1.26, 0, 0.06))
    for k in range(3): part("grille", ball((0.32, 0.03, 0.028), e1=0.5, e2=0.4, nu=14, nv=40), dark, hd, (0, -0.795 + k * 0.012, -0.40 - k * 0.10))
    prof = curve([(0.90, 0.80, 0), (0.95, 0.96, 0), (1.12, 1.16, 0), (1.17, 1.28, 0), (1.05, 1.44, 0), (0.66, 1.56, 0), (0.02, 1.60, 0)], 8)
    part("crown", lathe([(p.x, p.y) for p in prof], 96, 0.90), cap, hd)
    part("band", lathe([(0.93, 0.70), (0.965, 0.74), (0.965, 0.96), (0.93, 0.99)], 96, 0.90), dark, hd)
    tube("cord", [(0.98 * math.sin(a), -0.885 * math.cos(a), 0.93) for a in [-1.35 + k * 2.7 / 40 for k in range(41)]], 0.028, brass, hd, k=1)
    # The peak of the cap.
    verts, faces, n = [], [], 40
    for i in range(9):
        t = i / 8
        for j in range(n + 1):
            a = -1.12 + 2.24 * j / n
            reach = 1 + 0.40 * t * math.cos(a * 1.25) ** 0.8 if abs(a * 1.25) < math.pi / 2 else 1
            verts.append((0.965 * math.sin(a) * reach, -0.87 * math.cos(a) * reach, 0.76 - 0.23 * t * math.cos(a) - 0.03 * t))
    for i in range(8):
        for j in range(n):
            a = i * (n + 1) + j; faces.append((a, a + 1, a + n + 2, a + n + 1))
    peak = put("peak", mesh("peak", verts, faces), dark, hd)
    s = peak.modifiers.new("t", "SOLIDIFY"); s.thickness = 0.055; s.offset = 0
    s = peak.modifiers.new("s", "SUBSURF"); s.levels = s.render_levels = 2
    part("badge", lathe([(0, 0), (0.2, 0), (0.22, 0.03), (0.2, 0.07), (0.1, 0.10), (0, 0.10)], 48), brass, hd, (0, -0.99, 1.2), (math.pi / 2 - 0.12, 0, 0))
    return root


# MARK: The lighthouse

def lighthouse(at=(0, 0, 0), size=1.0, lit=0.0, turn=0.0):
    """Eleven units tall. `lit` is how bright its lamp burns."""
    red, white = material("wood.red", 0xC62A20, rough=0.5, bump=0.25, grain=9, vary=0.10, coat=0.15, wear=0xD9B58A), material("wood.white", 0xF2EBDD, rough=0.55, bump=0.25, grain=9, vary=0.06, wear=0xCBA77E)
    dark, gold = material("iron", 0x1B1C2A, rough=0.5, bump=0.1), material("brass", BRASS, rough=0.28, metal=1.0, bump=0.08, grain=14, vary=0.12)
    root = _empty("lighthouse", None, at, (0, 0, turn), size)
    part = lambda name, shape, mat, at=(0, 0, 0), turn=(0, 0, 0), smooth=True: put(name, mesh(name, *shape), mat, root, at, turn, smooth=smooth)
    r = lambda z: 1.32 - 0.50 * (z / 7) ** 0.85
    for k in range(5):
        a, b = k * 1.4, (k + 1) * 1.4
        part("stripe", lathe([(r(a) - 0.03, a + 0.004), (r(a), a + 0.03)] + [(r(a + (b - a) * t), a + (b - a) * t) for t in (0.2, 0.4, 0.6, 0.8)] + [(r(b), b - 0.03), (r(b) - 0.03, b - 0.004)]), red if k % 2 == 0 else white)
    for k, (z, a) in enumerate([(2.25, 0.25), (4.05, -0.2), (5.45, 0.3)]):
        w = [(-0.17, -0.25), (0.17, -0.25)] + [(0.17 * math.cos(t), 0.08 + 0.2 * math.sin(t)) for t in [math.pi * i / 12 for i in range(13)]]
        hold = _empty("window", root, (r(z) * math.sin(a), -r(z) * math.cos(a), z), (0, 0, a), 1)
        board("pane", w, 0.10, dark, hold, 0.015)
        board("frame", [(x * 1.35, y * 1.28) for x, y in w], 0.06, white if k != 1 else red, hold, 0.015)
    door = [(-0.34, 0), (0.34, 0)] + [(0.34 * math.cos(t), 0.72 + 0.34 * math.sin(t)) for t in [math.pi * i / 16 for i in range(17)]]
    board("door", door, 0.14, dark, root, 0.02, at=(0, -1.31, 0.02))
    # The gallery, its railing and the lantern.
    part("deck", lathe([(0, 6.98), (0.86, 6.98), (1.22, 7.12), (1.28, 7.16), (1.28, 7.26), (0, 7.26)]), white)
    for z in (7.62, 7.92): part("rail", lathe([(1.18 + 0.028 * math.cos(a), z + 0.028 * math.sin(a)) for a in [k * TAU / 10 for k in range(11)]]), dark)
    for k in range(16):
        a = TAU * k / 16
        tube("post", [(1.18 * math.cos(a), 1.18 * math.sin(a), 7.26), (1.18 * math.cos(a), 1.18 * math.sin(a), 7.94)], 0.024, dark, root, k=1)
    part("sill", lathe([(0.0, 7.26), (0.80, 7.26), (0.80, 7.42), (0, 7.42)]), red)
    for k in range(8):
        a = TAU * (k + 0.5) / 8
        tube("mullion", [(0.74 * math.cos(a), 0.74 * math.sin(a), 7.4), (0.74 * math.cos(a), 0.74 * math.sin(a), 8.62)], 0.032, dark, root, k=1)
    lens = [(0.0, 7.5), (0.34, 7.5)] + [(0.40 + 0.11 * math.sin(math.pi * (i / 40)) + 0.022 * (1 if i % 5 < 3 else -1), 7.55 + 0.95 * i / 40) for i in range(41)] + [(0.34, 8.55), (0, 8.55)]
    if lit: part("lens", lathe(lens), material(f"lens{lit}", 0xFFE79A, rough=0.3, glow=lit, vary=0))
    else: part("lens", lathe(lens), material("lens", 0xA8B9C9, rough=0.12, coat=1.0, vary=0.05))
    if not lit:
        g = part("glass", lathe([(0.72, 7.42), (0.72, 8.6)]), material("pane.glass", 0xE8F4FA, rough=0.04, clear=1.0, vary=0))
    dome = curve([(0.98, 8.58, 0), (0.94, 8.70, 0), (0.80, 8.98, 0), (0.50, 9.24, 0), (0.16, 9.38, 0), (0.05, 9.42, 0)], 8)
    part("roof", lathe([(0.0, 8.56), (0.98, 8.56)] + [(p.x, p.y) for p in dome] + [(0.0, 9.42)]), red)
    part("ball", ball(0.15), gold, (0, 0, 9.52)); part("spike", lathe([(0.03, 9.6), (0.012, 10.1), (0, 10.12)], 16), gold)
    return root


# MARK: The set

def rock(at, size, seed, squash=0.75, mat=None):
    """A lump of papier-mache, painted."""
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=4, radius=1)
    off = Vector((seed * 3.7, seed * 1.3, seed * 9.1))
    for v in bm.verts:
        n = v.co.normalized()
        cell = noise.cell_vector(n * 1.8 + off)
        k = 1 + 0.32 * noise.noise(n * 1.3 + off) + 0.12 * noise.noise(n * 3.1 + off) + 0.05 * cell.x
        v.co = n * k; v.co.z *= squash
    m = bpy.data.meshes.new("rock"); bm.to_mesh(m); bm.free()
    o = put("rock", m, mat or material("rock", 0x6F789F, rough=0.9, bump=0.6, grain=7, vary=0.22), None, at, (0, 0, seed), size, smooth=False)
    d = o.modifiers.new("d", "DECIMATE"); d.ratio = 0.16
    b = o.modifiers.new("b", "BEVEL"); b.width = 0.03 * (size if isinstance(size, (int, float)) else size[0]); b.segments = 2; b.limit_method = "ANGLE"; b.angle_limit = 0.3
    return o


def wave(y, z, color, phase=0.0, width=46, pitch=2.6, amp=0.42, sway=0.0, deep=6.0, name="wave"):
    """A strip of sea, cut out of board and painted, with a white line along its crest."""
    crest, n = [], int(width / pitch)
    for i in range(n):
        x0 = -width / 2 + i * pitch + phase * pitch
        for k in range(12):
            t = k / 12
            crest.append((x0 + t * pitch, amp * (abs(math.sin(math.pi * t)) ** 0.8 * -1 + 1) + 0.05 * math.sin(x0 * 2.3)))
    root = _empty(name, None, (sway, y, z), (0, 0, 0), 1)
    board("sea", [(crest[-1][0], -deep), (crest[0][0], -deep)] + crest, 0.16, material(f"sea{color:06x}", color, rough=0.6, bump=0.3, grain=3, vary=0.14), root, 0.02)
    tube("foam", [(x, 0, h - 0.10) for x, h in crest], 0.055, material("foam", 0xF4F7FA, rough=0.7, bump=0.2, vary=0.04), root, k=1, size=(1, 0.5, 1), at=(0, -0.08, 0))
    return root


def star(at, size, mat, turn=0.0):
    ring = [((1 if k % 2 == 0 else 0.42) * math.sin(TAU * k / 10), (1 if k % 2 == 0 else 0.42) * math.cos(TAU * k / 10)) for k in range(10)]
    return board("star", ring, 0.22, mat, None, 0.03, at=at, turn=(0, turn, 0), size=size)


def moon(at, size, mat, turn=0.35):
    a = [(math.cos(t), math.sin(t)) for t in [0.95 + (TAU - 1.9) * k / 60 for k in range(61)]]
    x0, r = 0.36, math.hypot(math.cos(0.95) - 0.36, math.sin(0.95))
    t0 = math.atan2(math.sin(0.95), math.cos(0.95) - x0)
    b = [(x0 + r * math.cos(t), r * math.sin(t)) for t in [-t0 + (-(TAU - 2 * t0)) * k / 50 for k in range(1, 50)]]
    return board("moon", a[1:-1] + b[1:-1], 0.22, mat, None, 0.02, at=at, turn=(0, turn, 0), size=size)


def cloud(at, size, mat):
    lumps, ring = [(-1.5, 0.1, 0.5), (-0.7, 0.42, 0.72), (0.25, 0.55, 0.82), (1.1, 0.25, 0.6), (1.75, 0.05, 0.4)], []
    for k in range(81):
        x = -2.05 + 4.2 * k / 80
        ring.append((x, max([z + math.sqrt(max(0, r * r - (x - c) ** 2)) for c, z, r in lumps if abs(x - c) < r] or [-0.2])))
    return board("cloud", ring + [(2.15, -0.22), (-2.05, -0.22)], 0.2, mat, None, 0.05, at=at, size=size)


def bricks(x0, x1, z0, z1, y=0.0, w=1.9, h=0.78, d=1.5, seed=3, colors=(0x6C75A2, 0x7D86B4, 0x5D6592), gate=None, gap=0.09):
    """A little wall, brick by brick. `gate` gives the opening at a height, as (left, right), or nothing."""
    dice = random.Random(seed)
    mats = [material(f"brick{c:06x}", c, rough=0.9, bump=0.55, grain=6, vary=0.16) for c in colors]
    mortar = material("mortar", 0x2E3356, rough=0.95, bump=0.4, grain=8)
    row, z = 0, z0
    while z < z1 - 0.01:
        x = x0 - (w / 2 if row % 2 else 0)
        hole = gate(z + h / 2) if gate else None
        while x < x1:
            a, b = max(x, x0), min(x + w, x1)
            for a, b in ([(a, min(b, hole[0])), (max(a, hole[1]), b)] if hole else [(a, b)]):
                if b - a < 0.16: continue
                s = ((b - a - gap) / 2, d / 2, (h - gap) / 2)
                o = put("brick", mesh("brick", *ball(s, e1=0.10, e2=0.10, nu=16, nv=24)), dice.choice(mats), None, ((a + b) / 2 + dice.uniform(-0.02, 0.02), y + dice.uniform(-0.07, 0.07), z + h / 2), (dice.uniform(-0.015, 0.015), dice.uniform(-0.015, 0.015), dice.uniform(-0.02, 0.02)))
            x += w
        z += h; row += 1
    if not gate: put("mortar", mesh("mortar", *ball(((x1 - x0) / 2 - 0.05, d / 2 - 0.12, (z1 - z0) / 2 - 0.03), e1=0.06, e2=0.06, nu=8, nv=12)), mortar, None, ((x0 + x1) / 2, y, (z0 + z1) / 2))


def backdrop(y, top, low, glow=0.0, height=40, width=80, horizon=0.0, mark=None):
    """A painted cloth."""
    v = [(-width / 2, 0, -height / 2), (width / 2, 0, -height / 2), (width / 2, 0, height / 2), (-width / 2, 0, height / 2)]
    m = bpy.data.materials.new("backdrop"); m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    b = next(x for x in n if x.type == "BSDF_PRINCIPLED")
    co = n.new("ShaderNodeNewGeometry"); sep = n.new("ShaderNodeSeparateXYZ"); l.new(co.outputs["Position"], sep.inputs[0])
    no = n.new("ShaderNodeTexNoise"); no.inputs["Scale"].default_value = 0.35; no.inputs["Detail"].default_value = 6; l.new(co.outputs["Position"], no.inputs["Vector"])
    r = n.new("ShaderNodeMapRange"); r.inputs[1].default_value = horizon; r.inputs[2].default_value = horizon + 15; l.new(sep.outputs[2], r.inputs[0])
    a = n.new("ShaderNodeMath"); a.operation = "ADD"; l.new(r.outputs[0], a.inputs[0])
    k = n.new("ShaderNodeMapRange"); k.inputs[3].default_value = -0.14; k.inputs[4].default_value = 0.14; l.new(no.outputs[0], k.inputs[0]); l.new(k.outputs[0], a.inputs[1])
    ramp = n.new("ShaderNodeValToRGB"); ramp.color_ramp.elements[0].color = lin(low); ramp.color_ramp.elements[1].color = lin(top); l.new(a.outputs[0], ramp.inputs[0])
    l.new(ramp.outputs[0], b.inputs["Base Color"]); b.inputs["Roughness"].default_value = 0.95
    if glow: l.new(ramp.outputs[0], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = glow
    return put("backdrop", mesh("backdrop", v, [(0, 1, 2, 3)]), m, None, (0, y, 0), smooth=False)


def rays(at, size, colors, n=26, seed=2, turn=0.0, hole=0.0, uneven=0.35, thick=0.10):
    """Strips of colored card fanned out behind something."""
    dice, root = random.Random(seed), _empty("rays", None, at, (0, turn, 0), size)
    mats = [material(f"card{c:06x}", c, rough=0.85, bump=0.35, grain=12, vary=0.08) for c in colors]
    for k in range(n):
        a = TAU * k / n + dice.uniform(-1, 1) * uneven * 0.12; w = TAU / n * (0.27 + dice.uniform(0, uneven) * 0.35)
        p = [(hole * math.sin(a), hole * math.cos(a)), (30 * math.sin(a - w), 30 * math.cos(a - w)), (30 * math.sin(a + w), 30 * math.cos(a + w))]
        if hole: p = [(hole * math.sin(a), hole * math.cos(a)), (30 * math.sin(a - w), 30 * math.cos(a - w)), (30 * math.sin(a + w), 30 * math.cos(a + w))]
        board("ray", p, thick, mats[k % len(mats)], root, 0.015, at=(0, dice.uniform(-0.08, 0.08), 0))
    return root
