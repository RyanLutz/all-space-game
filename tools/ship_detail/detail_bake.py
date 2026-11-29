import bpy, bmesh, math, sys, os
import numpy as np
from mathutils import Vector, Matrix, Color

OUT = sys.argv[sys.argv.index("--") + 1]
EDGE_ANGLE = math.radians(30)
RIVET_R, RIVET_H, RIVET_SPACING, RIVET_INSET, RIVET_MARGIN = 0.03, 0.025, 0.22, 0.07, 0.1
TEX = 2048

def code(bm, f, layer):
    c = f.loops[0][layer]
    r, g, b = c[0] > 0.5, c[1] > 0.5, c[2] > 0.5
    return ("B" if b and not r and not g else "RG" if r and g and not b else "G" if g else "R")

def align(n, t=None):
    n = n.normalized()
    if t is None or abs(t.dot(n)) > 0.95:
        t = Vector((0, 1, 0)) if abs(n.y) < 0.9 else Vector((1, 0, 0))
    t = (t - n * t.dot(n)).normalized()
    b = n.cross(t)
    m = Matrix((t, b, n)).transposed()
    return m.to_4x4()

def add_rivet(bm, p, n):
    # flat-topped, slightly tapered head; half its height below the surface
    m = Matrix.Translation(p) @ align(n)
    bmesh.ops.create_cone(bm, cap_ends=True, segments=10, radius1=RIVET_R, radius2=RIVET_R * 0.75,
                          depth=RIVET_H * 2, matrix=m)

def add_box(bm, m, sx, sy, sz):
    bmesh.ops.create_cube(bm, size=1.0, matrix=m @ Matrix.Diagonal((sx, sy, sz, 1)))

def add_vent(bm, centre, n, L, W):
    base = Matrix.Translation(centre) @ align(n, Vector((0, 1, 0)))
    h = 0.12
    add_box(bm, base @ Matrix.Translation((0,  W / 2, 0)), L, 0.06, h)   # frame
    add_box(bm, base @ Matrix.Translation((0, -W / 2, 0)), L, 0.06, h)
    add_box(bm, base @ Matrix.Translation(( L / 2, 0, 0)), 0.06, W, h)
    add_box(bm, base @ Matrix.Translation((-L / 2, 0, 0)), 0.06, W, h)
    k = max(3, int(W / 0.14))
    for i in range(k):                                                   # tilted louvres
        y = -W / 2 + (i + 0.5) * W / k
        add_box(bm, base @ Matrix.Translation((0, y, 0)) @ Matrix.Rotation(math.radians(35), 4, 'X'),
                L * 0.92, W / k * 0.75, 0.06)

parts = [o for o in bpy.data.objects if o.type == 'MESH' and "-hitbox" not in o.name and o.parent is None]
for o in bpy.data.objects:
    o.hide_set(False); o.hide_render = False; o.hide_select = False
stats = {}
highs = {}
for o in parts:
    bm = bmesh.new(); bm.from_mesh(o.data)
    layer = bm.loops.layers.color.active
    bm.faces.ensure_lookup_table()
    ys = [v.co.y for v in bm.verts]; ymin, ymax = min(ys), max(ys)
    hi = bm.copy()
    nr = nv = 0
    # Rule 1: rivets along the primary/secondary border exactly as the game draws it
    # (the shader steps interpolated colour at 0.5, so an R-G corner pair borders at its midpoint).
    # Border pieces are chained into lines; rivets are spaced evenly along each line, R side only.
    tri = bm.copy(); bmesh.ops.triangulate(tri, faces=tri.faces[:])
    tl = tri.loops.layers.color.active
    def ccode(l):
        c = l[tl]; r, g, b_ = c[0] > 0.5, c[1] > 0.5, c[2] > 0.5
        return "B" if b_ and not r and not g else "RG" if r and g else "G" if g else "R"
    segs = []   # (p0, p1, inward, normal)
    for f in tri.faces:
        cs = [ccode(l) for l in f.loops]
        if any(c in ("B", "RG") for c in cs) or len(set(cs)) == 1:
            continue
        mids = []
        for i in range(3):
            l0, l1 = f.loops[i], f.loops[(i + 1) % 3]
            if cs[i] != cs[(i + 1) % 3]:
                mids.append((l0.vert.co + l1.vert.co) / 2)
        if len(mids) != 2:
            continue
        rc = sum((l.vert.co for l, c in zip(f.loops, cs) if c == "R"), Vector()) / cs.count("R")
        d = (mids[1] - mids[0]).normalized()
        inward = f.normal.cross(d)
        if inward.dot(rc - (mids[0] + mids[1]) / 2) < 0:
            inward = -inward
        segs.append((mids[0], mids[1], inward, f.normal.copy()))
    for e in tri.edges:   # whole R face next to whole G face: the border is the shared edge
        if len(e.link_faces) != 2:
            continue
        fc = [{ccode(l) for l in f.loops} for f in e.link_faces]
        if sorted(map(lambda x: next(iter(x)) if len(x) == 1 else "?", fc)) != ["G", "R"]:
            continue
        rf = e.link_faces[0] if fc[0] == {"R"} else e.link_faces[1]
        p0, p1 = e.verts[0].co.copy(), e.verts[1].co.copy()
        inward = rf.normal.cross((p1 - p0).normalized())
        if inward.dot(rf.calc_center_median() - (p0 + p1) / 2) < 0:
            inward = -inward
        segs.append((p0, p1, inward, rf.normal.copy()))
    tri.free()
    # chain segments by shared (snapped) endpoints
    key = lambda v: (round(v.x, 3), round(v.y, 3), round(v.z, 3))
    ends = {}
    for i, sg in enumerate(segs):
        ends.setdefault(key(sg[0]), []).append(i); ends.setdefault(key(sg[1]), []).append(i)
    used = set()
    for start in range(len(segs)):
        if start in used:
            continue
        # walk to one end of the chain, then collect forward
        chain = [start]; used.add(start)
        for direction in (1, 0):
            cur = start; pt = segs[start][direction]
            while True:
                nxt = [j for j in ends.get(key(pt), []) if j not in used]
                if not nxt:
                    break
                j = nxt[0]; used.add(j)
                pt = segs[j][1] if key(segs[j][0]) == key(pt) else segs[j][0]
                if direction == 1: chain.append(j)
                else: chain.insert(0, j)
        # ordered points along the chain
        pts = []
        for j in chain:
            a0, a1 = segs[j][0], segs[j][1]
            if pts and key(a1) == key(pts[-1][0]):
                a0, a1 = a1, a0
            if not pts:
                nb = chain[1] if len(chain) > 1 else None
                if nb is not None and key(a0) in (key(segs[nb][0]), key(segs[nb][1])):
                    a0, a1 = a1, a0
                pts.append((a0, j))
            pts.append((a1, j))
        lengths = [(pts[i + 1][0] - pts[i][0]).length for i in range(len(pts) - 1)]
        total = sum(lengths)
        if total < RIVET_SPACING:
            continue
        cnt = int(total / RIVET_SPACING)
        step = total / cnt
        dist = step / 2
        acc = 0.0
        for i, L in enumerate(lengths):
            while dist <= acc + L and L > 0:
                t = (dist - acc) / L
                p = pts[i][0].lerp(pts[i + 1][0], t)
                _, _, inward, n = segs[pts[i + 1][1]]
                add_rivet(hi, p + inward * RIVET_INSET, n); nr += 1
                dist += step
            acc += L
    # Rule 2: vents on side faces (not front, not bottom); Rule 3: top faces in the rear third
    for f in bm.faces:
        if code(bm, f, layer) in ("B", "RG"):
            continue
        n = f.normal; c = f.calc_center_median()
        side = abs(n.x) > 0.5 and n.y < 0.3 and n.z > -0.2
        rear_top = n.z > 0.7 and c.y < ymin + (ymax - ymin) / 3
        if not (side or rear_top):
            continue
        m = align(n, Vector((0, 1, 0))).inverted()
        pts = [(m @ (v.co - c)) for v in f.verts]
        ext_t = min(abs(min(p.x for p in pts)), max(p.x for p in pts))
        ext_b = min(abs(min(p.y for p in pts)), max(p.y for p in pts))
        L, W = min(1.6, 1.2 * ext_t), min(0.9, 1.2 * ext_b)
        if L < 0.7 or W < 0.4 or f.calc_area() < 0.8:
            continue
        add_vent(hi, c, n, L, W); nv += 1
    me = bpy.data.meshes.new(o.name + "-high"); hi.to_mesh(me); hi.free(); bm.free()
    h = bpy.data.objects.new(o.name + "-high", me); bpy.context.scene.collection.objects.link(h)
    h.matrix_world = o.matrix_world
    highs[o.name] = h
    stats[o.name] = (nr, nv)
    print("DETAIL", o.name, "rivets", nr, "vents", nv)

# Bake UVs: a second UV map, one 3x3 atlas tile per part
img = bpy.data.images.new("axum_fighter_detail_normal", TEX, TEX, alpha=False, float_buffer=False)
img.colorspace_settings.name = "Non-Color"
px = np.tile(np.array([0.5, 0.5, 1.0, 1.0], dtype=np.float32), TEX * TEX)
img.pixels.foreach_set(px)
mat = bpy.data.materials.new("BakeTarget"); mat.use_nodes = True
tex = mat.node_tree.nodes.new("ShaderNodeTexImage"); tex.image = img
mat.node_tree.nodes.active = tex
for i, o in enumerate(sorted(parts, key=lambda o: o.name)):
    uv = o.data.uv_layers.new(name="BakeUV")
    o.data.uv_layers.active = uv
    bpy.ops.object.select_all(action='DESELECT')
    o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.03)
    bpy.ops.object.mode_set(mode='OBJECT')
    tx, ty = i % 3, i // 3
    for l in uv.data:
        l.uv = ((l.uv.x * 0.96 + 0.02 + tx) / 3, (l.uv.y * 0.96 + 0.02 + ty) / 3)
    o.data.materials.clear(); o.data.materials.append(mat)

sc = bpy.context.scene
sc.render.engine = 'CYCLES'; sc.cycles.samples = 8
cp = bpy.context.preferences.addons['cycles'].preferences
try:
    cp.compute_device_type = 'METAL'; cp.get_devices()
    for d in cp.devices: d.use = True
    sc.cycles.device = 'GPU'; print("DEVICE GPU", [d.name for d in cp.devices])
except Exception as ex:
    sc.cycles.device = 'CPU'; print("DEVICE CPU", ex)
bk = sc.render.bake
bk.use_selected_to_active = True; bk.cage_extrusion = 0.2; bk.max_ray_distance = 0.5
bk.use_clear = False; bk.margin = 6; bk.normal_space = 'TANGENT'
for o in parts:
    bpy.ops.object.select_all(action='DESELECT')
    highs[o.name].select_set(True); o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.bake(type='NORMAL')
    print("BAKED", o.name)
img.filepath_raw = os.path.join(OUT, "detail_normal.png"); img.file_format = 'PNG'; img.save()
for h in highs.values():
    h.hide_render = True; h.hide_set(True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "proto_baked.blend"))
print("SAVED")
