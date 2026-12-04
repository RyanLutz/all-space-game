"""Independent station parts, wave 2: cores, industry, services and docks.

This script ADDS new parts to an EXISTING parts file. It does not touch the parts that are
already in the file. If any object name that it would make already exists in the file, it
refuses: it stops with an error and saves nothing.

Run (from any folder):
  /Applications/Blender.app/Contents/MacOS/Blender -b \
      content/station_modules/independent/parts.blend \
      --python-exit-code 1 --python tools/blender/independent_station_wave2.py -- [--meta <file.json>]

It adds the parts to the collection 'Independent Station Parts', saves the .blend over itself
(no .blend1 backup) and exports parts.glb next to it (same exporter settings as the first kit).
--meta writes a JSON file with the size, sockets and berths of each new part (for checks).

Rules: docs/spec/system-stations/system-stations.md §4, §6.1, §10.
Plan coordinates (x, z, h): x = Godot +X, z = Godot +Z (plan "down"), h = height.
Blender coordinates = (x, -z, h). One cell = 50 m. Module origin = min corner of the footprint.
Vertex colour codes (assets/blender/README.md): P = primary (1,0,0), S = secondary (0,1,0),
GL = glow (1,1,0). Windows and lights use GL.
"""
import bpy, bmesh, math, sys, os, json
from mathutils import Vector, Matrix

ARGV = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
META = ARGV[ARGV.index('--meta') + 1] if '--meta' in ARGV else None
COLL = 'Independent Station Parts'
G = 50.0
P, S, GL = 1, 2, 3
RGBA = {P: (1, 0, 0, 1), S: (0, 1, 0, 1), GL: (1, 1, 0, 1)}
FACE_ROT = {'px': 0.0, 'nx': math.pi, 'pz': -math.pi / 2, 'nz': math.pi / 2}  # arrow display only


# ---------------------------------------------------------------- profiles
def rr(w, d, r=0.0, seg=3):
    """Rounded rectangle profile. seg=1 gives a chamfer (octagon)."""
    hw, hd = w / 2, d / 2
    if r <= 0:
        return [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]
    r = min(r, hw, hd)
    pts = []
    for cx, cy, a0 in ((hw - r, -hd + r, -90), (hw - r, hd - r, 0), (-hw + r, hd - r, 90), (-hw + r, -hd + r, 180)):
        for i in range(seg + 1):
            a = math.radians(a0 + 90.0 * i / seg)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def circ(r, n=16):
    return [(r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def rot(prof, a):
    ca, sa = math.cos(a), math.sin(a)
    return [(u * ca - v * sa, u * sa + v * ca) for u, v in prof]


# ---------------------------------------------------------------- mesh builder
class Mesh:
    def __init__(self, origin=(0.0, 0.0, 0.0)):
        self.bm = bmesh.new()
        self.lay = self.bm.faces.layers.int.new('code')
        self.o = origin

    def V(self, x, z, h):
        return self.bm.verts.new((x - self.o[0], -(z - self.o[1]), h - self.o[2]))

    def face(self, verts, color):
        try:
            f = self.bm.faces.new(verts)
            f[self.lay] = color
        except ValueError:
            pass

    def prism(self, prof, axis, c, t0, t1, color, cap=None, k=1.0, prof1=None, c0=True, c1=True):
        cx, cz, ch = c

        def pt(u, v, t):
            if axis == 'h':
                return (cx + u, cz + v, ch + t)
            if axis == 'z':
                return (cx + u, cz + t, ch + v)
            return (cx + t, cz + u, ch + v)  # 'x'
        r0 = [self.V(*pt(u, v, t0)) for u, v in prof]
        p1 = prof1 if prof1 is not None else [(u * k, v * k) for u, v in prof]
        r1 = [self.V(*pt(u, v, t1)) for u, v in p1]
        n = len(prof)
        for i in range(n):
            j = (i + 1) % n
            self.face([r0[i], r0[j], r1[j], r1[i]], color)
        if c0:
            self.face(r0[::-1], cap or color)
        if c1:
            self.face(r1, cap or color)

    def box(self, c, size, color, r=0.0, seg=2, cap=None, k=1.0):
        w, d, h = size
        self.prism(rr(w, d, r, seg), 'h', c, -h / 2, h / 2, color, cap, k)

    def box_yaw(self, c, size, yaw, color):
        """Box turned about the vertical axis. size = (along local x, along local z, height)."""
        w, d, h = size
        self.prism(rot(rr(w, d), yaw), 'h', c, -h / 2, h / 2, color)

    def bar(self, axis, c, L, a, b, color, r=0.0, seg=2, cap=None):
        self.prism(rr(a, b, r, seg), axis, c, -L / 2, L / 2, color, cap)

    def cyl(self, axis, c, r, L, color, n=16, cap=None, k=1.0):
        self.prism(circ(r, n), axis, c, -L / 2, L / 2, color, cap, k)

    def bev(self, c, size, color=P, r=0.0, b=3.0, cap=None, seg=2, bottom=True):
        """Box with chamfered top (and bottom) edges."""
        w, d, h = size
        b = min(b, w / 2 - 1, d / 2 - 1, h / 2 - 1)
        r1 = max(r - b, 0.01) if r > 0 else 0.0
        pa, pb = rr(w, d, r, seg), rr(w - 2 * b, d - 2 * b, r1, seg)
        lo = -h / 2 + (b if bottom else 0.0)
        self.prism(pa, 'h', c, lo, h / 2 - b, color, c0=bottom is False, c1=False)
        self.prism(pa, 'h', c, h / 2 - b, h / 2, color, cap=cap, prof1=pb, c0=False)
        if bottom:
            self.prism(pa, 'h', c, -h / 2 + b, -h / 2, color, cap=cap, prof1=pb, c0=False)

    def plate(self, c, size, color=S, r=0.0):
        """Thin raised panel. c = centre of its base; it rises 0.8 m."""
        w, d = size
        self.prism(rr(w, d, r, 2), 'h', (c[0], c[1], c[2]), 0, 0.8, color)

    def annulus(self, c, r_in, r_out, L, color, n=24):
        cx, cz, ch = c

        def ring(r, h):
            return [self.V(cx + r * math.cos(2 * math.pi * i / n), cz + r * math.sin(2 * math.pi * i / n), h) for i in range(n)]
        o0, o1 = ring(r_out, ch - L / 2), ring(r_out, ch + L / 2)
        i0, i1 = ring(r_in, ch - L / 2), ring(r_in, ch + L / 2)
        for i in range(n):
            j = (i + 1) % n
            self.face([o0[i], o0[j], o1[j], o1[i]], color)
            self.face([i0[j], i0[i], i1[i], i1[j]], color)
            self.face([o1[i], o1[j], i1[j], i1[i]], color)
            self.face([o0[j], o0[i], i0[i], i0[j]], color)

    def sphere(self, c, rad, color, seg=(16, 8)):
        n0 = len(self.bm.faces)
        m = Matrix.Translation(Vector((c[0] - self.o[0], -(c[1] - self.o[1]), c[2] - self.o[2])))
        bmesh.ops.create_uvsphere(self.bm, u_segments=seg[0], v_segments=seg[1], radius=rad, matrix=m)
        self.bm.faces.ensure_lookup_table()
        for f in self.bm.faces[n0:]:
            f[self.lay] = color

    # ---- helpers added for wave 2
    def beam(self, p0, p1, prof, color):
        """Straight member between two plan points (x, z, h), any direction. prof = cross-section."""
        a, b = Vector(p0), Vector(p1)
        d = (b - a).normalized()
        ref = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
        s = d.cross(ref).normalized()
        u = s.cross(d)
        r0 = [self.V(*(a + s * pu + u * pv)) for pu, pv in prof]
        r1 = [self.V(*(b + s * pu + u * pv)) for pu, pv in prof]
        n = len(prof)
        for i in range(n):
            j = (i + 1) % n
            self.face([r0[i], r0[j], r1[j], r1[i]], color)
        self.face(r0[::-1], color)
        self.face(r1, color)

    def wins(self, axis, c, L, n, size, color=GL):
        """A row of n window boxes along 'x' or 'z'. size = (along, across, height)."""
        a, b, h = size
        for i in range(n):
            t = -L / 2 + (i + 0.5) * L / n
            if axis == 'x':
                self.box((c[0] + t, c[1], c[2]), (a, b, h), color)
            else:
                self.box((c[0], c[1] + t, c[2]), (b, a, h), color)

    def ring_boxes(self, c, R, n, size, color, a0=0.0):
        """n boxes on a circle, each turned to face out. size = (radial, tangential, height)."""
        for i in range(n):
            a = a0 + 2 * math.pi * i / n
            self.box_yaw((c[0] + R * math.cos(a), c[1] + R * math.sin(a), c[2]), size, a, color)

    def dome(self, c, R, h0, sq, angles, colors, n=24):
        """Stacked frusta that follow a squashed sphere. Each band is a closed solid."""
        for i in range(len(angles) - 1):
            a0, a1 = math.radians(angles[i]), math.radians(angles[i + 1])
            self.prism(circ(R * math.cos(a0), n), 'h', (c[0], c[1], 0), h0 + sq * R * math.sin(a0),
                       h0 + sq * R * math.sin(a1), colors[i], prof1=circ(R * math.cos(a1), n))

    def dish(self, c, r_top, r_bot, h_bot, H, depth, col_out, col_in, n=24):
        """Closed dish solid: cone outside, a shallow bowl on top."""
        cx, cz = c
        r_in = r_bot * 0.6

        def ring(r, h):
            return [self.V(cx + r * math.cos(2 * math.pi * i / n), cz + r * math.sin(2 * math.pi * i / n), h) for i in range(n)]
        ob, ot, ib = ring(r_bot, h_bot), ring(r_top, h_bot + H), ring(r_in, h_bot + H - depth)
        for i in range(n):
            j = (i + 1) % n
            self.face([ob[i], ob[j], ot[j], ot[i]], col_out)
            self.face([ot[i], ot[j], ib[j], ib[i]], col_in)
        self.face(ob[::-1], col_out)
        self.face(ib, col_in)


class Part:
    def __init__(self, name, W, D):
        self.name, self.W, self.D = name, W, D
        self.m = Mesh()
        self.hits, self.socks, self.hards, self.spins, self.berths = [], [], [], [], []

    def hbox(self, c, size, r=0.0):
        h = Mesh()
        h.box(c, size, P, r=r)
        self.hits.append(h)

    def hbox_yaw(self, c, size, yaw):
        h = Mesh()
        h.box_yaw(c, size, yaw, P)
        self.hits.append(h)

    def hcyl(self, axis, c, r, L, n=16):
        h = Mesh()
        h.cyl(axis, c, r, L, P, n=n)
        self.hits.append(h)

    def sock(self, cx, cz, face):
        assert 0 <= cx < self.W and 0 <= cz < self.D, (self.name, cx, cz)
        edge = {'nz': cz == 0, 'pz': cz == self.D - 1, 'nx': cx == 0, 'px': cx == self.W - 1}[face]
        assert edge, ('socket not on the footprint edge', self.name, cx, cz, face)
        self.socks.append((cx, cz, face))

    def joint(self, cx, cz, face, neck_to=None, neck_h=0.0, neck=(14, 14)):
        """Socket plus its collar (S, 34 x 10 x 24 m, at the cell face). The collar fills the
        last 4 m of the edge (edge rule). neck_to: plan depth where a neck bar from the collar ends."""
        self.sock(cx, cz, face)
        m, Wm, Dm = self.m, self.W * G, self.D * G
        if face in ('nz', 'pz'):
            x = cx * G + 25
            z = 5 if face == 'nz' else Dm - 5
            m.bev((x, z, 0), (34, 10, 24), S, r=3, b=2)
            m.box((x, z, 12.3), (8, 2, 0.6), GL)
            if neck_to is not None:
                z0 = 6 if face == 'nz' else Dm - 6
                m.bar('z', (x, (z0 + neck_to) / 2, neck_h), abs(neck_to - z0), neck[0], neck[1], S)
        else:
            z = cz * G + 25
            x = 5 if face == 'nx' else Wm - 5
            m.bev((x, z, 0), (10, 34, 24), S, r=3, b=2)
            m.box((x, z, 12.3), (2, 8, 0.6), GL)
            if neck_to is not None:
                x0 = 6 if face == 'nx' else Wm - 6
                m.bar('x', ((x0 + neck_to) / 2, z, neck_h), abs(neck_to - x0), neck[0], neck[1], S)

    def hard(self, loc, size, pos):
        self.hards.append((loc, size, pos))

    def spin(self, origin):
        m = Mesh(origin)
        self.spins.append((origin, m))
        return m


# ---------------------------------------------------------------- parts
# Same language as the first kit: curved shells, drums and domes joined by structural right
# angles. P = hull skin, S = frames / trim / recesses, GL = lights and windows.

def core_outpost():
    """Small core, 2 x 2. Octagon hull with an offset command dome and a window ring."""
    p = Part('independent_core_outpost', 2, 2)
    m = p.m
    c = 50.0
    m.bev((c, c, 0), (72, 72, 22), P, r=16, b=3, seg=1)          # octagon hull, h -11..11
    m.box((c, c, -13), (58, 58, 4), S, r=12, seg=1)                # under skirt
    m.cyl('h', (c, c, -17), 10, 4, S, n=12)
    m.cyl('h', (c, c, -20), 6, 2.4, GL, n=12)                      # belly light
    for sg in (-1, 1):                                             # window rows on the flat sides
        m.wins('x', (c, c + sg * 36, 3), 34, 6, (4, 0.8, 2.2))
        m.wins('z', (c + sg * 36, c, 3), 34, 6, (4, 0.8, 2.2))
        m.wins('x', (c, c + sg * 36, -4), 34, 6, (4, 0.8, 1.4))
        m.wins('z', (c + sg * 36, c, -4), 34, 6, (4, 0.8, 1.4))
    m.plate((c, c, 11), (46, 46), S, r=10)
    # command dome, offset to the front right
    dx, dz = 58.0, 42.0
    m.cyl('h', (dx, dz, 17), 14, 10, P, n=24, cap=S)               # h 12..22
    m.ring_boxes((dx, dz, 18), 14, 16, (0.8, 3.6, 2.4), GL)
    m.cyl('h', (dx, dz, 13.6), 15.4, 1.6, S, n=24)
    m.dome((dx, dz), 14, 22, 0.7, (0, 30, 55, 78), (P, GL, S))
    m.cyl('h', (dx, dz, 31.4), 1.6, 1.2, GL, n=8)
    # antenna mast and comms box at the back left
    m.cyl('h', (26, 74, 26), 1.0, 30, S, n=6)                      # h 11..41
    m.box((26, 74, 33), (9, 1, 1), S)
    m.box((26, 74, 37), (1, 6, 1), S)
    m.cyl('h', (26, 74, 41.8), 1.6, 1.6, GL, n=8)
    m.bev((32, 32, 14.4), (12, 10, 7), S, r=2, b=1)                # h 10.9..17.9
    m.box((32, 32, 18.2), (6, 2, 0.6), GL)
    m.bev((70, 72, 13.4), (14, 10, 5), S, r=2, b=1)
    m.box((70, 72, 16.2), (2, 6, 0.6), GL)
    for x, z in ((24, 50), (76, 50), (50, 24), (50, 76)):            # deck marker lights
        m.box((x, z, 12.1), (2, 2, 0.6), GL)
    p.joint(0, 0, 'nz', neck_to=26)
    p.joint(1, 0, 'px', neck_to=74)
    p.joint(1, 1, 'pz', neck_to=74)
    p.joint(0, 1, 'nx', neck_to=26)
    p.hbox((c, c, 0), (72, 72, 22), r=16)
    p.hcyl('h', (dx, dz, 22), 14, 20, n=12)
    return p


def core_citadel():
    """Large core, 5 x 5. Big drum with command windows, a square frame, corner towers, masts."""
    p = Part('independent_core_citadel', 5, 5)
    m = p.m
    c = 125.0
    m.cyl('h', (c, c, 0), 60, 40, P, n=24, cap=S)                  # main drum, h -20..20
    for hh in (-13, 13):
        m.cyl('h', (c, c, hh), 63, 2.4, S, n=24)
    m.ring_boxes((c, c, 2), 60, 24, (0.8, 9, 4), GL)              # command windows
    m.cyl('h', (c, c, -23), 20, 6, P, n=16)                        # underside, h -26..-20
    m.cyl('h', (c, c, -26.6), 8, 1.2, GL, n=12)
    m.cyl('h', (c, c, 27), 44, 14, P, n=24, cap=S)                 # upper tier, h 20..34
    m.cyl('h', (c, c, 21.5), 46.5, 3, S, n=24)
    m.ring_boxes((c, c, 28), 44, 24, (0.8, 7, 3.6), GL)           # ring of command windows
    m.dome((c, c), 44, 34, 0.55, (0, 22, 45, 65, 80), (P, GL, P, S), n=24)
    m.cyl('h', (c, c, 58.6), 7, 1.2, GL, n=16)
    # antenna masts
    m.cyl('h', (c, c, 74.5), 1.6, 31, S, n=8)                      # h 59..90
    m.box((c, c, 72), (16, 1.2, 1.2), S)
    m.box((c, c, 80), (1.2, 10, 1.2), S)
    m.cyl('h', (c, c, 90.8), 2.2, 1.6, GL, n=8)
    for (ax, az), top in (((-27, -27), 72), ((27, -27), 64), ((27, 27), 76), ((-27, 27), 60)):
        x, z = c + ax, c + az
        m.cyl('h', (x, z, (40 + top) / 2), 1.1, top - 40, S, n=6)
        m.box((x, z, top - 6), (7, 1, 1), S)
        m.cyl('h', (x, z, top + 0.8), 1.6, 1.6, GL, n=8)
    # square frame (x bars 12 x 16, z bars 12 x 15 so their faces never meet in one plane)
    for q in (30.0, 220.0):
        m.bar('x', (c, q, 0), 196, 12, 16, S)
        m.bar('z', (q, c, 0), 196, 12, 15, S)
        m.box((c, q, 8.3), (150, 2, 0.6), GL)
        m.box((q, c, 7.8), (2, 150, 0.6), GL)
    # mid-side blocks between the two sockets of each side, with window rows
    for (x, z, ax) in ((c, 30, 'x'), (c, 220, 'x'), (30, c, 'z'), (220, c, 'z')):
        size = (44, 26, 26) if ax == 'x' else (26, 44, 26)
        m.bev((x, z, 0), size, P, r=4, b=3)
        out = -13 if (z == 30 or x == 30) else 13
        if ax == 'x':
            m.wins('x', (x, z + out, 3), 36, 5, (5, 0.8, 2.4))
            m.box((x, z, 13.3), (24, 2, 0.6), GL)
        else:
            m.wins('z', (x + out, z, 3), 36, 5, (5, 0.8, 2.4))
            m.box((x, z, 13.3), (2, 24, 0.6), GL)
    # corridors from the mid blocks to the drum
    m.box((c, 54, 0), (20, 28, 14), P)
    m.box((c, 196, 0), (20, 28, 14), P)
    m.box((54, c, 0), (28, 20, 14), P)
    m.box((196, c, 0), (28, 20, 14), P)
    # girders from the frame to the drum on the socket lines (z girders 10 x 12, x girders 10 x 11)
    for q in (75.0, 175.0):
        m.bar('z', (q, 63, 0), 56, 10, 12, S)
        m.bar('z', (q, 187, 0), 56, 10, 12, S)
        m.bar('x', (63, q, 0), 56, 10, 11, S)
        m.bar('x', (187, q, 0), 56, 10, 11, S)
    # corner towers
    for x, z in ((30, 30), (220, 30), (30, 220), (220, 220)):
        m.bev((x, z, 6), (36, 36, 72), P, r=8, b=4)                # h -30..42
        m.plate((x, z, 42), (24, 24), S)
        m.box((x, z, 43.1), (8, 8, 0.6), GL)
        m.box((x, z, -20), (40, 40, 4), S)
        sx, sz = (1 if x > c else -1), (1 if z > c else -1)
        for k in (-6, 6):                                          # vertical window slits, outer faces
            m.box((x + k, z + sz * 18, 20), (2, 0.8, 16), GL)
            m.box((x + sx * 18, z + k, 20), (0.8, 2, 16), GL)
        m.cyl('h', (x, z, 50), 0.9, 14, S, n=6)
        m.cyl('h', (x, z, 57.6), 1.4, 1.2, GL, n=8)
    p.joint(1, 0, 'nz', neck_to=30); p.joint(3, 0, 'nz', neck_to=30)
    p.joint(1, 4, 'pz', neck_to=220); p.joint(3, 4, 'pz', neck_to=220)
    p.joint(0, 1, 'nx', neck_to=30); p.joint(0, 3, 'nx', neck_to=30)
    p.joint(4, 1, 'px', neck_to=220); p.joint(4, 3, 'px', neck_to=220)
    p.hcyl('h', (c, c, -2), 60, 52, n=16)
    p.hcyl('h', (c, c, 39), 44, 38, n=16)
    for x, z in ((30, 30), (220, 30), (30, 220), (220, 220)):
        p.hbox((x, z, 6), (36, 36, 72))
    p.hbox((c, 30, 0), (202, 26, 26))
    p.hbox((c, 220, 0), (202, 26, 26))
    p.hbox((30, c, 0), (26, 202, 26))
    p.hbox((220, c, 0), (26, 202, 26))
    return p


def ore_processor():
    """2 x 2. Two hoppers feed a crusher house through chutes. Pipes and a vent stack."""
    p = Part('independent_ore_processor', 2, 2)
    m = p.m
    m.bev((50, 50, -14), (78, 78, 6), S, r=6, b=1.5)               # deck, h -17..-11
    m.bev((56, 68, 1), (64, 40, 26), P, r=6, b=3)                  # crusher house, h -12..14
    m.cyl('x', (56, 60, 16), 5, 52, S, n=12)                       # crusher roller housings
    m.cyl('x', (56, 76, 16), 5, 52, S, n=12)
    for x in (30, 82):
        m.box((x, 68, 17), (4, 26, 6), P)
    for x in (44, 56, 68):
        m.box((x, 68, 21.3), (6, 1.4, 0.6), GL)
    m.wins('x', (78, 48, 6), 16, 3, (4, 0.8, 2))
    m.wins('z', (88, 68, 6), 28, 4, (5, 0.8, 1.6))
    m.box((56, 88.4, -2), (30, 0.8, 14), S)                        # back door
    m.box((56, 88.6, 6), (32, 0.8, 1), GL)
    for x in (30.0, 64.0):                                         # hoppers
        m.prism(rr(10, 10, 2), 'h', (x, 28, 0), 2, 24, P, cap=S, prof1=rr(28, 28, 4))
        m.bar('x', (x, 14.8, 24.6), 29, 2.6, 1.6, P)              # light rims outline the hopper
        m.bar('x', (x, 41.2, 24.4), 29, 2.6, 1.2, P)
        m.bar('z', (x - 13.2, 28, 24.5), 24, 2.6, 1.4, P)
        m.bar('z', (x + 13.2, 28, 24.5), 24, 2.6, 1.4, P)
        for gx in (-4.5, 0, 4.5):                                  # grizzly bars over the opening
            m.bar('z', (x + gx, 28, 24.3), 24, 1.2, 0.6, P)
        m.box((x + 12, 16, 25.8), (2, 2, 1), GL)
        for sx in (-1, 1):
            for sz in (-1, 1):
                m.box((x + sx * 10, 28 + sz * 10, 1), (2, 2, 24), S)
        m.beam((x, 28, 3), (x, 50, -6), rr(6, 5), S)               # chute into the crusher
    m.cyl('h', (82, 56, 27), 4, 25, S, n=12)                       # vent stack, h 14.5..39.5
    m.annulus((82, 56, 34), 4, 5, 1.6, P, n=12)
    m.cyl('h', (82, 56, 40.1), 4.6, 1.2, GL, n=12)
    m.cyl('x', (35, 92, -6), 2.5, 42, S, n=8)                      # pipes
    m.cyl('z', (16, 68, -6), 2, 40, S, n=8)
    m.cyl('h', (16, 49, -9), 2, 6, S, n=8)
    m.box((88, 30, -6), (6, 14, 8), S)                             # pump box
    m.box((88, 30, -1.7), (2, 8, 0.6), GL)
    p.joint(0, 0, 'nz', neck_to=16, neck_h=-8, neck=(14, 10))
    p.joint(1, 0, 'px', neck_to=84, neck_h=-8, neck=(14, 10))
    p.joint(1, 1, 'pz', neck_to=84, neck_h=-8, neck=(14, 10))
    p.joint(0, 1, 'nx', neck_to=16, neck_h=-8, neck=(14, 10))
    p.hbox((50, 50, -14), (78, 78, 6))
    p.hbox((56, 68, 1), (64, 40, 26))
    p.hbox((30, 28, 11), (28, 28, 28))
    p.hbox((64, 28, 11), (28, 28, 28))
    return p


def refinery():
    """3 x 4. Tall columns, a central pipe rack, a furnace block and a flare stack."""
    p = Part('independent_refinery', 3, 4)
    m = p.m
    # pipe rack along z
    for x in (68, 82):
        m.bar('z', (x, 100, -4), 184, 4, 6, S)
    for z in range(16, 190, 16):
        m.box((75, z, -4), (18, 3, 3), S)
        if z % 32 == 0:
            m.box((65.8, z, -4), (0.8, 1.6, 1.6), GL)
            m.box((84.2, z, -4), (0.8, 1.6, 1.6), GL)
    for x, col in ((70.5, P), (75, S), (79.5, P)):
        m.cyl('z', (x, 100, 0.8), 1.8, 180, col, n=8)
    # columns: (x, z, radius, top)
    cols = ((34, 40, 13, 62), (34, 92, 10, 48), (34, 136, 11, 70), (116, 36, 12, 58), (118, 80, 10, 74))
    for x, z, r, top in cols:
        m.box((x, z, -17), (2 * r + 10, 2 * r + 10, 2), S)          # foundation pad, h -18..-16
        m.cyl('h', (x, z, -14), r + 2, 4, S, n=12)                  # base skirt, h -16..-12
        m.cyl('h', (x, z, (top - 12) / 2), r, top + 12, P, n=12)   # shaft, h -12..top
        for hh in range(2, int(top) - 6, 14):
            m.cyl('h', (x, z, hh), r + 1.2, 1.6, S, n=12)
        m.cyl('h', (x, z, top - 5), r + 0.5, 2.2, GL, n=12)
        m.prism(circ(r, 12), 'h', (x, z, 0), top, top + r * 0.45, P, cap=S, k=0.5)
        m.cyl('h', (x, z, top + r * 0.45 + 0.6), r * 0.25, 1.2, GL, n=8)
        side = 1 if x < 75 else -1
        m.cyl('h', (x + side * (r + 1.6), z, (top - 14) / 2), 1.0, top, S, n=6)
        x0, x1 = (x + r - 1, 68) if x < 75 else (82, x - r + 1)
        m.cyl('x', ((x0 + x1) / 2, z, 8), 1.6, x1 - x0, S, n=8)
    for zc, L in ((40.0, 40.0), (83.0, 34.0)):                     # bullet tanks
        m.cyl('z', (139, zc, -6), 4.5, L, P, n=12, cap=S)
        m.prism(circ(4.5, 12), 'z', (139, 0, -6), zc - L / 2, zc - L / 2 - 2.5, P, cap=S, k=0.5)
        m.prism(circ(4.5, 12), 'z', (139, 0, -6), zc + L / 2, zc + L / 2 + 2.5, P, cap=S, k=0.5)
        for dz in (-L / 3, L / 3):
            m.box((139, zc + dz, -11.5), (11, 3, 3), S)
        m.box((139, zc, -1.2), (2, 2, 0.6), GL)
    m.cyl('z', (133, 112, -10), 1.2, 26, S, n=6)
    # walkways to the side sockets
    m.bar('x', (37, 75, -4), 62, 8, 5, S)
    m.bar('x', (113, 125, -4), 62, 8, 5, S)
    m.box((37, 75, -1.2), (54, 1.2, 0.6), GL)
    m.box((113, 125, -1.2), (54, 1.2, 0.6), GL)
    # control house with windows
    m.bev((98, 110, 0), (22, 16, 12), P, r=3, b=1.5)
    m.wins('x', (98, 102, 2), 18, 4, (3.4, 0.8, 2.4))
    m.wins('z', (109, 110, 2), 12, 2, (4, 0.8, 2.4))
    m.box((98, 110, 6.3), (10, 2, 0.6), GL)
    # furnace block
    m.bev((62, 171, -2), (96, 40, 30), P, r=5, b=3)                # x 14..110, z 151..191, h -17..13
    m.wins('x', (62, 151, 3), 84, 10, (5, 0.8, 3))
    for x in (30, 46):
        m.cyl('h', (x, 171, 22), 4.5, 18, S, n=12)                 # chimneys, h 13..31
        m.cyl('h', (x, 171, 29), 5.2, 2, GL, n=12)
    for z in (160, 166, 172, 178, 184):
        m.box((86, z, 13.4), (36, 2, 0.8), S)                      # heat exchanger ribs
    m.box((86, 158, 14.1), (34, 1.2, 0.6), GL)
    # flare stack with guy struts
    m.box((130, 174, -16), (16, 16, 4), S)
    m.cyl('h', (130, 174, 34), 2.5, 96, S, n=10)                   # h -14..82
    for hh in (20, 50, 76):
        m.cyl('h', (130, 174, hh), 3.3, 1.6, P, n=10)
    m.cyl('h', (130, 174, 83.5), 3.4, 3, GL, n=10)
    for bx, bz in ((122, 166), (140, 168), (128, 186)):
        m.beam((130, 174, 40), (bx, bz, -14), rr(1, 1), S)
    p.joint(1, 0, 'nz', neck_to=10, neck_h=-4, neck=(18, 8))
    p.joint(1, 3, 'pz')
    p.joint(0, 1, 'nx')
    p.joint(2, 2, 'px')
    p.hbox((75, 100, -2), (24, 184, 12))
    for x, z, r, top in cols:
        p.hcyl('h', (x, z, (top + r * 0.45 - 16) / 2), r + 2, top + r * 0.45 + 16, n=12)
    p.hbox((62, 171, -2), (96, 40, 30))
    p.hcyl('h', (130, 174, 34), 3.4, 100, n=8)
    p.hbox((139, 60, -6), (9, 86, 10))
    return p


def factory():
    """3 x 3. Three long assembly halls with saw-tooth roofs, two gantry cranes, loading doors."""
    p = Part('independent_factory', 3, 3)
    m = p.m
    for x in (28.0, 75.0, 122.0):
        m.bev((x, 75, -4), (38, 122, 22), P, r=4, b=2)            # hall, z 14..136, h -15..7
        for k in range(9):                                         # saw-tooth roof
            zc = 27 + 12 * k
            m.prism([(-6, 0), (6, 0), (6, 7)], 'x', (x, zc, 7), -17, 17, S)
            m.box((x, zc + 6.3, 10.5), (32, 0.6, 5), GL)           # roof glazing
        for sg in (-1, 1):
            m.wins('z', (x + sg * 19, 75, -8), 110, 10, (7, 0.8, 1.6))
        if x != 75.0:                                              # loading doors on the side halls
            for zf, sg in ((14, -1), (136, 1)):
                m.box((x, zf + sg * 0.3, -6), (26, 0.8, 14), S)
                m.box((x, zf + sg * 0.5, 2.6), (28, 0.8, 1), GL)
                m.box((x - 15, zf + sg * 0.5, -6), (1, 0.8, 12), GL)
                m.box((x + 15, zf + sg * 0.5, -6), (1, 0.8, 12), GL)
    m.bar('x', (75, 75, -10), 128, 10, 8, S)                       # cross corridor
    for x in (51.5, 98.5):                                         # service pipes between halls
        m.cyl('z', (x, 75, -2), 2, 118, S, n=8)
        m.cyl('z', (x, 75, 3), 1.2, 118, P, n=6)
    for z, xt in ((50.0, 75.0), (104.0, 122.0)):                   # gantry cranes
        for x in (7.0, 143.0):
            m.box((x, z, 5), (4, 6, 40), S)                        # posts, h -15..25
            m.box((x, z, 25.3), (3, 3, 0.6), GL)
        m.bar('x', (75, z - 3, 25), 138, 3, 4, S)
        m.bar('x', (75, z + 3, 25), 138, 3, 4, S)
        m.box((xt, z, 28.5), (10, 12, 3), P)                       # trolley
        m.box((xt, z, 30.3), (4, 4, 0.6), GL)
        m.cyl('h', (xt, z, 19), 0.5, 14, S, n=6)
        m.box((xt, z, 11), (5, 5, 2), S)
        m.box((xt, z, 9.7), (3, 3, 0.6), GL)
    p.joint(1, 0, 'nz', neck_to=16, neck=(14, 12))
    p.joint(1, 2, 'pz', neck_to=134, neck=(14, 12))
    p.joint(0, 1, 'nx', neck_to=12, neck=(14, 12))
    p.joint(2, 1, 'px', neck_to=138, neck=(14, 12))
    for x in (28.0, 75.0, 122.0):
        p.hbox((x, 75, -0.5), (38, 122, 29))
    return p


def storage_depot():
    """2 x 2. Stacked containers and tanks inside an open frame."""
    p = Part('independent_storage_depot', 2, 2)
    m = p.m
    corners = ((12, 12), (88, 12), (12, 88), (88, 88))
    for x, z in corners:
        m.box((x, z, 0), (6, 6, 36), S)                            # posts, h -18..18
        m.box((x, z, 18.3), (4, 4, 0.6), GL)
    for hh in (-16, 0, 16):
        for q in (12, 88):
            m.bar('x', (50, q, hh), 72, 3, 3, S)
            m.bar('z', (q, 50, hh), 72, 3, 3, S)
    m.box((50, 50, -15), (70, 70, 3), S)                           # deck, h -16.5..-13.5
    stacks = ((3, 2), (1, 3), (2, 2), (3, 1), (2, 3), (1, 2))
    for row, z in enumerate((22.5, 32.5, 42.5, 52.5, 62.5, 72.5)):
        for col, x in enumerate((29.0, 51.0)):
            for k in range(stacks[row][col]):
                hb = -13.5 + k * 8.6
                color = P if (row + col + k) % 3 else S
                m.box((x, z, hb + 4), (20, 9, 8), color)
                m.box((x - 10.2, z, hb + 4), (0.6, 7, 6), S if color == P else P)   # door end
            top = -13.5 + stacks[row][col] * 8.6 - 0.6
            if (row + col) % 2 == 0:
                m.box((x + 8, z, top + 0.3), (1.6, 1.6, 0.6), GL)
    for x in (70.0, 82.0):                                         # tanks, two layers
        for hh in (-7.0, 5.0):
            m.cyl('z', (x, 50, hh), 5.5, 56, P, n=16, cap=S)
            m.prism(circ(5.5, 16), 'z', (x, 0, hh), 22, 18, P, cap=S, k=0.55)
            m.prism(circ(5.5, 16), 'z', (x, 0, hh), 78, 82, P, cap=S, k=0.55)
            for z in (34, 50, 66):
                m.cyl('z', (x, z, hh), 5.9, 1.6, S, n=16)
    for z in (30, 70):
        m.box((76, z, -13), (26, 3, 2), S)
    m.bar('x', (50, 50, 18), 74, 3, 3, S)                          # spreader crane
    m.box((40, 50, 14), (8, 14, 3), P)
    m.box((40, 50, 12.2), (3, 3, 0.6), GL)
    p.joint(0, 0, 'nz', neck_to=14, neck=(10, 10))
    p.joint(1, 0, 'px', neck_to=86, neck=(10, 10))
    p.joint(1, 1, 'pz', neck_to=86, neck=(10, 10))
    p.joint(0, 1, 'nx', neck_to=14, neck=(10, 10))
    p.hbox((50, 50, 0), (82, 82, 36))
    return p


def market_hub():
    """3 x 3. Lit atrium dome in a ring concourse of shop fronts, banner masts and kiosks."""
    p = Part('independent_market_hub', 3, 3)
    m = p.m
    c = 75.0
    m.cyl('h', (c, c, -5), 34, 18, P, n=32, cap=S)                 # atrium drum, h -14..4
    m.ring_boxes((c, c, -3), 34, 24, (0.8, 6, 5), GL)
    m.cyl('h', (c, c, 4.7), 36, 1.2, S, n=32)
    ang = (0, 20, 40, 58, 74, 86)
    m.dome((c, c), 34, 4, 0.7, ang, (P, GL, GL, GL, S), n=32)
    for a in ang[1:4]:                                             # dome ribs between glass bands
        r, hh = 34 * math.cos(math.radians(a)), 4 + 0.7 * 34 * math.sin(math.radians(a))
        m.cyl('h', (c, c, hh), r + 0.8, 1.0, S, n=32)
    m.cyl('h', (c, c, 34), 1.0, 14, S, n=6)
    m.box((c, c, 36), (8, 1, 1), S)
    m.cyl('h', (c, c, 41.6), 1.8, 1.6, GL, n=8)
    m.cyl('h', (c, c, -16), 16, 4, S, n=16)
    m.cyl('h', (c, c, -18.6), 8, 1.2, GL, n=12)
    # ring concourse
    m.annulus((c, c, -4), 46, 56, 14, P, n=32)                     # h -11..3
    m.annulus((c, c, 3.3), 50.6, 51.4, 0.6, GL, n=24)
    m.ring_boxes((c, c, -4), 56, 24, (0.8, 9, 6), GL, a0=math.pi / 24)        # shop fronts
    m.ring_boxes((c, c, 0.6), 56.6, 24, (2.4, 10, 0.8), S, a0=math.pi / 24)   # awnings
    m.ring_boxes((c, c, -4), 46, 16, (0.8, 8, 4), GL, a0=math.pi / 16)
    for i in range(8):                                             # kiosks on the concourse roof
        a = math.pi / 8 + i * math.pi / 4
        x, z = c + 51 * math.cos(a), c + 51 * math.sin(a)
        m.box_yaw((x, z, 4.6), (5, 6, 3), a, P)
        m.box_yaw((x, z, 6.4), (3, 4, 0.6), a, GL)
    for i in range(4):                                             # banner masts
        a = math.pi / 4 + i * math.pi / 2
        x, z = c + 51 * math.cos(a), c + 51 * math.sin(a)
        m.cyl('h', (x, z, 12.2), 0.8, 18, S, n=6)                  # h 3.2..21.2
        tx, tz = -math.sin(a), math.cos(a)
        m.box_yaw((x + tx * 3.6, z + tz * 3.6, 15), (0.4, 6, 10), a, P if i % 2 else S)
        m.box_yaw((x + tx * 3.6, z + tz * 3.6, 9.6), (0.6, 6, 0.8), a, GL)
        m.cyl('h', (x, z, 21.6), 1.4, 1.2, GL, n=8)
    for sg in (-1, 1):                                             # spokes from atrium to ring
        m.bar('x', (c + sg * 40, c, -6), 16, 10, 7, S)
        m.bar('z', (c, c + sg * 40, -6), 16, 10, 7, S)
    p.joint(1, 0, 'nz', neck_to=21, neck_h=-4, neck=(14, 12))
    p.joint(2, 1, 'px', neck_to=129, neck_h=-4, neck=(14, 12))
    p.joint(1, 2, 'pz', neck_to=129, neck_h=-4, neck=(14, 12))
    p.joint(0, 1, 'nx', neck_to=21, neck_h=-4, neck=(14, 12))
    p.hcyl('h', (c, c, 7), 34, 42, n=16)
    for i in range(8):
        a = i * math.pi / 4
        p.hbox_yaw((c + 51 * math.cos(a), c + 51 * math.sin(a), -4), (11, 42, 14), a)
    return p


def survey_array():
    """1 x 2. A big dish on a mast (the dish head spins), a boom and a sensor block."""
    p = Part('independent_survey_array', 1, 2)
    m = p.m
    m.bev((25, 74, -4), (32, 34, 18), P, r=6, b=2)                 # sensor block, x 9..41, z 57..91
    m.plate((25, 76, 5), (24, 24), S, r=4)
    m.box((15, 66, 8.8), (6, 6, 6), S)
    m.box((15, 62.8, 9), (4, 0.6, 2), GL)
    m.box((34, 68, 7.8), (6, 4, 4), S)
    m.box((34, 68, 10.1), (2, 2, 0.6), GL)
    m.sphere((32, 82, 7), 4, P, seg=(12, 6))
    m.sphere((17, 84, 6.6), 3, P, seg=(10, 5))
    m.wins('z', (9, 74, -2), 24, 4, (4, 0.8, 1.6))
    m.wins('z', (41, 74, -2), 24, 4, (4, 0.8, 1.6))
    m.bar('z', (25, 45, -6), 26, 8, 6, S)                          # boom, z 32..58
    m.box((25, 45, -2.7), (2, 20, 0.6), GL)
    m.bar('z', (25, 45, -11), 26, 4, 3, S)
    m.bev((25, 32, -12), (12, 12, 6), P, r=2, b=1)                 # mast foot
    m.cyl('h', (25, 32, 2), 3, 28, S, n=10)                        # mast, h -12..16
    for hh in (-4, 6):
        m.cyl('h', (25, 32, hh), 3.8, 1.6, P, n=10)
    sp = p.spin((25.0, 32.0, 0.0))                                 # dish head
    sp.cyl('h', (25, 32, 17), 4, 4, S, n=12)                       # h 15..19
    sp.dish((25, 32), 21, 5, 18, 7, 4.5, P, S, n=32)               # r 21, h 18..25
    sp.annulus((25, 32, 25.3), 20.2, 21.2, 0.6, S, n=32)
    for i in range(3):
        a = math.pi / 2 + i * 2 * math.pi / 3
        sp.beam((25 + 19 * math.cos(a), 32 + 19 * math.sin(a), 25), (25, 32, 33), rr(0.8, 0.8), S)
    sp.cyl('h', (25, 32, 33.5), 1.8, 3, S, n=10)
    sp.cyl('h', (25, 32, 35.6), 1.2, 1.2, GL, n=8)
    for i in range(8):                                             # dish ribs
        a = i * math.pi / 4
        ca, sa = math.cos(a), math.sin(a)
        sp.beam((25 + 4 * ca, 32 + 4 * sa, 20.9), (25 + 20 * ca, 32 + 20 * sa, 25.1), rr(0.7, 0.7), S)
    sp.box((41, 32, 24.6), (5, 4, 3), S)                           # sensor pod (shows the spin)
    sp.box((43.6, 32, 24.6), (0.6, 2.4, 1.6), GL)
    p.joint(0, 1, 'pz')
    p.hbox((25, 74, -4), (32, 34, 18))
    p.hcyl('h', (25, 32, 6), 21, 40, n=12)
    return p


def repair_bay():
    """3 x 2. Open-top bay between two walls, a gantry and two articulated arms. No roof."""
    p = Part('independent_repair_bay', 3, 2)
    m = p.m
    m.box((75, 41, -15), (98, 70, 3), S)                           # floor, x 26..124, z 6..76
    m.box((75, 40, -13.2), (1.2, 60, 0.6), GL)
    for x in (45, 105):
        for z in range(14, 72, 12):
            m.box((x, z, -13.2), (1.2, 7, 0.6), GL)
    for z in (20, 56):
        m.box((75, z, -13.15), (50, 1.2, 0.5), GL)
    for x in (16.0, 134.0):
        m.bev((x, 50, -1), (22, 88, 28), P, r=4, b=2)              # walls, z 6..94, h -15..13
        inner = 27 if x < 75 else 123
        outer = 5 if x < 75 else 145
        for z in (16, 30, 44, 58):
            m.box((inner - 3 if x < 75 else inner + 3, z, 13.3), (2, 6, 0.6), GL)
        m.wins('z', (inner, 46, 4), 70, 7, (6, 0.8, 1.6))
        for z in (16, 40, 64, 88):
            m.box((outer + (0.2 if x < 75 else -0.2), z, -1), (1.2, 3, 22), S)
        m.plate((x, 72, 13), (14, 30), S, r=2)
    m.bev((75, 84, -1), (94, 20, 24), P, r=3, b=2)                 # back block, x 28..122, h -13..11
    m.wins('x', (75, 74, 0), 80, 10, (6, 0.8, 2))
    m.bev((75, 84, 16), (30, 12, 10), P, r=2, b=1.5)               # control cab
    m.box((75, 78, 17), (24, 0.8, 3), GL)
    m.box((75, 84, 21.3), (12, 2, 0.6), GL)
    for z in (20.0, 56.0):                                         # gantry portals
        for x in (16.0, 134.0):
            m.box((x, z, 20.5), (5, 5, 15), S)
        m.bar('x', (75, z, 29), 126, 4, 5, S)
        for x in (50, 75, 100):
            m.box((x, z, 26.2), (3, 3, 0.6), GL)
    for (bx, bz), (ex, ez, eh), (wx, wz, wh) in (((16, 34), (36, 36, 30), (52, 40, 10)),
                                                  ((134, 66), (112, 68, 32), (96, 62, 12))):
        m.cyl('h', (bx, bz, 15.5), 5, 5, S, n=12)                  # turret, h 13..18
        m.cyl('h', (bx, bz, 19), 3, 2, P, n=10)
        m.beam((bx, bz, 19), (ex, ez, eh), rr(4, 4, 1), P)         # upper arm
        m.sphere((ex, ez, eh), 3, S, seg=(10, 6))
        m.beam((ex, ez, eh), (wx, wz, wh), rr(3.2, 3.2, 0.8), P)   # forearm
        m.sphere((wx, wz, wh), 2.2, S, seg=(8, 5))
        m.box((wx, wz, wh - 3), (5, 5, 4), S)                      # tool head
        m.box((wx, wz, wh - 5.3), (3, 3, 0.6), GL)                 # work light
    p.joint(1, 1, 'pz')
    p.joint(0, 1, 'nx')
    p.joint(2, 1, 'px')
    p.hbox((16, 50, -1), (22, 88, 28))
    p.hbox((134, 50, -1), (22, 88, 28))
    p.hbox((75, 84, 3), (94, 20, 32))
    p.hbox((75, 41, -15), (98, 70, 3))
    return p


def fuel_depot():
    """2 x 2. Three spherical tanks on a frame, a pipe manifold and a hose boom."""
    p = Part('independent_fuel_depot', 2, 2)
    m = p.m
    for q in (20.0, 80.0):                                         # base frame
        m.bar('x', (50, q, -18), 68, 6, 6, S)
        m.bar('z', (q, 50, -18), 68, 6, 5, S)
    for x, z in ((20, 20), (80, 20), (20, 80), (80, 80)):
        m.box((x, z, -14.6), (3, 3, 0.8), GL)
    tanks = ((32.0, 34.0, 17.0), (68.0, 34.0, 17.0), (50.0, 68.0, 15.0))
    for x, z, r in tanks:
        m.sphere((x, z, 0), r, P, seg=(16, 8))
        m.annulus((x, z, 0), r - 0.6, r + 1.0, 2.2, S, n=16)
        m.cyl('h', (x, z, -r + 4), r * 0.6, 5, S, n=16)            # cradle ring
        m.cyl('h', (x, z, r + 0.2), 2.4, 1.6, S, n=10)             # top valve
        m.cyl('h', (x, z, r + 1.3), 1.4, 0.6, GL, n=8)
        for i in range(4):                                         # status lights on the band
            a = i * math.pi / 2 + math.pi / 4
            m.box_yaw((x + (r + 1.2) * math.cos(a), z + (r + 1.2) * math.sin(a), 0), (0.6, 2, 1.2), a, GL)
    m.bev((50, 50, -10), (12, 12, 10), S, r=2, b=1)                # valve block
    m.box((50, 50, -4.7), (6, 6, 0.6), GL)
    for x, z, r in tanks:
        m.beam((x, z, -13), (50, 50, -13), circ(1.4, 8), P)
    m.cyl('x', (67, 50, -13), 1.6, 34, P, n=8)                     # main line to the boom
    m.cyl('z', (84, 66, -13), 1.6, 32, P, n=8)
    m.sphere((84, 50, -13), 2.2, S, seg=(8, 5))
    m.bev((84, 82, -14), (10, 10, 8), S, r=2, b=1)                 # boom base
    m.cyl('h', (84, 82, -2), 2.5, 30, S, n=10)                     # mast, h -17..13
    m.cyl('h', (84, 82, 14), 4, 2, S, n=12)
    m.box((84, 89, 15.5), (6, 4, 4), P)                            # counterweight
    m.beam((84, 82, 15), (86, 46, 24), rr(3, 3, 0.6), S)           # boom
    m.box((86, 46, 25.8), (2, 2, 0.6), GL)
    m.cyl('h', (86, 46, 14), 0.8, 20, P, n=6)                      # hose
    m.box((86, 46, 3.5), (2.4, 2.4, 1), GL)
    p.joint(0, 0, 'nz', neck_to=20, neck_h=-12, neck=(12, 10))
    p.joint(1, 0, 'px', neck_to=80, neck_h=-12, neck=(12, 10))
    p.joint(1, 1, 'pz', neck_to=80, neck_h=-12, neck=(12, 10))
    p.joint(0, 1, 'nx', neck_to=20, neck_h=-12, neck=(12, 10))
    p.hbox((50, 50, -18), (68, 68, 6))
    for x, z, r in tanks:
        p.hcyl('h', (x, z, 0), r, 2 * r, n=12)
    return p


def landing_pad():
    """2 x 3. Small landing dock: an open pad with guide lights, a service block and a tower.
    The berth opens on the nz face."""
    p = Part('independent_landing_pad', 2, 3)
    m = p.m
    m.bev((50, 59, -8), (88, 106, 6), P, r=6, b=1.5)               # pad, x 6..94, z 6..112, h -11..-5
    for x in (30, 70):
        m.bar('z', (x, 58, -13), 100, 4, 4, S)
    m.annulus((50, 58, -4.7), 20, 21.6, 0.6, GL, n=32)             # landing circle
    m.box((50, 58, -4.7), (1.4, 24, 0.6), GL)
    m.box((50, 58, -4.6), (24, 1.4, 0.6), GL)
    for x in (8.0, 92.0):                                          # side rails
        m.box((x, 58, -3.5), (3, 96, 3), S)
    for z in range(14, 106, 12):                                   # edge lights
        m.box((12.5, z, -4.6), (2, 2, 0.8), GL)
        m.box((87.5, z, -4.6), (2, 2, 0.8), GL)
    for z in (14.0, 24.0):                                         # approach chevrons
        m.box_yaw((43, z, -4.7), (10, 1.2, 0.6), math.radians(35), GL)
        m.box_yaw((57, z, -4.7), (10, 1.2, 0.6), math.radians(-35), GL)
    for x in (12.0, 88.0):                                         # guide light posts
        m.cyl('h', (x, 10, 0), 1, 10, S, n=6)
        m.box((x, 10, 5.6), (2.4, 2.4, 1.2), GL)
    m.bev((50, 128, -2), (84, 36, 22), P, r=6, b=3)                # service block, x 8..92, z 110..146
    m.wins('x', (40, 110, 0), 50, 6, (6, 0.8, 2))
    m.plate((36, 128, 9), (30, 20), S, r=3)
    for x in (26, 46):
        m.box((x, 128, 10.1), (4, 2, 0.6), GL)
    m.bev((80, 124, 15), (16, 16, 12), P, r=3, b=1.5)              # control tower, h 9..21
    m.box((80, 116, 17), (12, 0.8, 2.4), GL)
    m.box((80, 132, 17), (12, 0.8, 2.4), GL)
    m.box((72, 124, 17), (0.8, 12, 2.4), GL)
    m.box((88, 124, 17), (0.8, 12, 2.4), GL)
    m.cyl('h', (80, 124, 26), 0.8, 10, S, n=6)
    m.cyl('h', (80, 124, 31.6), 1.4, 1.2, GL, n=8)
    m.sphere((86, 130, 22.5), 2.4, S, seg=(8, 5))
    p.joint(0, 2, 'pz')
    p.joint(1, 2, 'pz')
    p.joint(0, 2, 'nx')
    p.joint(1, 2, 'px')
    p.hbox((50, 59, -8), (88, 106, 6))
    p.hbox((50, 128, -2), (84, 36, 22))
    p.hbox((80, 124, 15), (16, 16, 12))
    p.berths.append(dict(cell=(0, 0), face='nz', approach_cells=2, approach_width_cells=2, kind='landing',
                         ship_class_max='corvette', entry=(50, 0, -100), hold=(50, 0, 58), exit=(50, 0, -100)))
    return p


def slipway():
    """5 x 8. Construction dock: an open-top bay with gantry rails, two crane bridges, a hull on
    the keel in scaffolding, and guide lights. The mouth faces nz."""
    p = Part('independent_slipway', 5, 8)
    m = p.m
    for x in (24.0, 226.0):
        m.bev((x, 180, 0), (36, 344, 40), P, r=8, b=4)             # walls, z 8..352, h -20..20
        m.bar('z', (x + (6 if x < 125 else -6), 180, 22), 336, 6, 4, S)   # gantry rail on top
        outer = 6 if x < 125 else 244
        m.wins('z', (outer, 183, 6), 300, 6, (24, 0.8, 2))
        m.wins('z', (outer, 183, -4), 300, 6, (24, 0.8, 1.2))
        for z in range(45, 340, 60):
            m.box((x - 12 if x < 125 else x + 12, z, 20.4), (2, 4, 0.8), GL)
        inner = 42 if x < 125 else 208
        for z in (14, 26, 38, 50):                                 # mouth guide lights
            m.box((inner, z, 8), (0.8, 6, 2), GL)
        bx = x - 8 if x < 125 else x + 8
        m.cyl('h', (bx, 16, 22.2), 4, 4, S, n=8)                  # mouth beacon
        m.box((bx, 16, 24.6), (5, 5, 0.8), GL)
    m.box((125, 173, -17), (168, 330, 3), S)                       # floor, x 41..209, z 8..338
    for z in range(30, 330, 40):
        m.box((125, z, -15.2), (1.6, 14, 0.6), GL)
    for x in (60, 190):
        m.box((x, 173, -15.2), (1.2, 300, 0.6), GL)
    for z in (14, 30):                                             # chevrons at the mouth
        m.box_yaw((112, z, -15.2), (22, 1.6, 0.6), math.radians(30), GL)
        m.box_yaw((138, z, -15.2), (22, 1.6, 0.6), math.radians(-30), GL)
    m.bev((125, 366, 3), (234, 56, 44), P, r=10, b=4)              # back block, x 8..242, z 338..394, h -19..25
    m.wins('x', (125, 338, 10), 160, 8, (14, 0.8, 2.4))
    m.wins('x', (125, 338, -2), 160, 8, (14, 0.8, 1.6))
    m.wins('x', (125, 394, 6), 120, 6, (12, 0.8, 2))
    m.plate((80, 366, 25), (80, 36), S, r=4)
    for x in (55, 80, 105):
        m.box((x, 366, 26.1), (6, 30, 0.6), GL)
    m.bev((200, 360, 31), (26, 20, 12), P, r=3, b=1.5)             # control tower, h 25..37
    m.box((200, 350, 32), (20, 0.8, 3), GL)
    m.box((200, 370, 32), (20, 0.8, 3), GL)
    m.box((187, 360, 32), (0.8, 14, 3), GL)
    m.box((213, 360, 32), (0.8, 14, 3), GL)
    for x, top in ((150, 52), (165, 44)):
        m.cyl('h', (x, 375, (25 + top) / 2), 1.0, top - 25, S, n=6)
        m.cyl('h', (x, 375, top + 0.8), 1.6, 1.6, GL, n=8)
    m.cyl('h', (135, 380, 28), 6, 6, S, n=12)
    for z, xt in ((120.0, 100.0), (240.0, 150.0)):                 # crane bridges
        for x in (30.0, 220.0):
            m.box((x, z, 28), (14, 20, 8), P)                      # end trucks on the rails
        for dz in (-5, 5):
            m.bar('x', (125, z + dz, 31), 196, 4, 6, S)
        for x in (70, 125, 180):
            m.box((x, z - 5, 27.7), (2, 2, 0.6), GL)
        m.box((xt, z, 36), (14, 16, 4), P)                         # trolley, h 34..38
        m.box((xt, z, 38.3), (6, 2, 0.6), GL)
        m.cyl('h', (xt, z, 20), 0.6, 28, S, n=6)
        m.box((xt, z, 4.5), (4, 4, 3), S)
        m.box((xt, z, 2.7), (2.4, 2.4, 0.6), GL)
    # ship hull on the keel: keel, ribs, stringers and a finished stern section
    m.bar('z', (125, 190, -6), 260, 6, 5, S)                       # z 60..320
    n = 8
    ribs = []
    for z in range(68, 260, 24):                                   # ribs, z 68..236, open frames
        w = 34 * min(1.0, (z - 56) / 110) ** 0.6 + 4
        hh = 0.35 * w
        pts = [(125 + w * math.cos(2 * math.pi * i / n), z, -6 + hh + hh * math.sin(2 * math.pi * i / n)) for i in range(n)]
        ribs.append(pts)
        for i in range(n):
            m.beam(pts[i], pts[(i + 1) % n], rr(2.4, 2.4), S)
    for k in (0, n // 2):                                          # stringers trace the hull outline
        for a, b in zip(ribs, ribs[1:]):
            m.beam(a[k], b[k], rr(2.2, 2.2), S)
    w, hh = 38.0, 0.35 * 38.0
    prof = [(w * math.cos(2 * math.pi * i / 20), hh * math.sin(2 * math.pi * i / 20)) for i in range(20)]
    m.prism(prof, 'z', (125, 0, -6 + hh), 248, 322, P)            # finished stern section, z 248..322
    for z in (270, 302):
        m.prism([(u * 1.03, v * 1.06) for u, v in prof], 'z', (125, 0, -6 + hh), z - 1.5, z + 1.5, S)
    for sx in (-1, 1):
        m.cyl('z', (125 + sx * 14, 324, 1), 6, 4, S, n=8)         # unfinished engine bells
    m.box((125, 290, 20.6), (12, 50, 0.8), S)
    m.box((125, 290, 21.3), (2, 44, 0.6), GL)
    for x in (72.0, 178.0):                                        # scaffolding
        for z in range(90, 331, 60):
            m.box((x, z, 0), (1.6, 1.6, 32), S)
            m.box((x, z, 16.4), (2, 2, 0.8), GL)
        for hh2 in (0, 12):
            m.box((x, 210, hh2), (6, 244, 0.8), S)
    p.joint(1, 7, 'pz')
    p.joint(3, 7, 'pz')
    p.joint(0, 3, 'nx')
    p.joint(0, 6, 'nx')
    p.joint(4, 3, 'px')
    p.joint(4, 6, 'px')
    p.hbox((24, 180, 0), (36, 344, 40))
    p.hbox((226, 180, 0), (36, 344, 40))
    p.hbox((125, 366, 3), (234, 56, 44))
    p.hbox((125, 173, -17), (168, 330, 3))
    p.berths.append(dict(cell=(2, 0), face='nz', approach_cells=4, approach_width_cells=4, kind='construction',
                         ship_class_max='cruiser', entry=(125, 0, -200), hold=(125, 0, 190), exit=(125, 0, -200)))
    return p


PARTS = [core_outpost, core_citadel, ore_processor, refinery, factory, storage_depot, market_hub,
         survey_array, repair_bay, fuel_depot, landing_pad, slipway]


# ---------------------------------------------------------------- scene
def finish(mesh, name, colored, location=(0, 0, 0)):
    bm = mesh.bm
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.faces.ensure_lookup_table()
    codes = [f[mesh.lay] or P for f in bm.faces]
    bm.faces.layers.int.remove(mesh.lay)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if colored:
        ca = me.color_attributes.new('Attribute', 'BYTE_COLOR', 'CORNER')
        for poly, code in zip(me.polygons, codes):
            for li in poly.loop_indices:
                ca.data[li].color = RGBA[code]
        me.color_attributes.active_color = ca
    ob = bpy.data.objects.new(name, me)
    ob.location = location
    return ob


def object_names(p):
    names = [p.name] + [f'{p.name}-hitbox{i + 1}-convcolonly' for i in range(len(p.hits))]
    names += [f'{p.name}-spin' for _ in p.spins]
    counts = {}
    for _, _, face in p.socks:
        counts[face] = counts.get(face, 0) + 1
        names.append(f'SOCK_{p.name}_{face}_{counts[face]}')
    names += [f'HardpointEmpty_{p.name}_{loc}_{size}' for loc, size, _ in p.hards]
    return names


def build():
    coll = bpy.data.collections.get(COLL)
    if coll is None:
        raise RuntimeError(f"collection '{COLL}' not found: open the existing parts.blend first")
    parts = [fn() for fn in PARTS]
    clash = [n for p in parts for n in object_names(p) if n in bpy.data.objects]
    if clash:
        raise RuntimeError(f'REFUSED: these names already exist in the file, nothing was changed: {clash}')
    meta = {}
    for p in parts:
        ob = finish(p.m, p.name, True)
        coll.objects.link(ob)
        nf = len(ob.data.polygons)
        for i, h in enumerate(p.hits):
            coll.objects.link(finish(h, f'{p.name}-hitbox{i + 1}-convcolonly', False))
        for origin, sm in p.spins:
            sob = finish(sm, f'{p.name}-spin', True, (origin[0], -origin[1], origin[2]))
            coll.objects.link(sob)
            sob.parent = ob
            nf += len(sob.data.polygons)
        counts = {}
        for cx, cz, face in p.socks:
            counts[face] = counts.get(face, 0) + 1
            e = bpy.data.objects.new(f'SOCK_{p.name}_{face}_{counts[face]}', None)
            e.empty_display_type = 'ARROWS'
            e.empty_display_size = 6.0
            e.location = ((cx + 0.5) * G, -(cz + 0.5) * G, 0.0)
            e.rotation_euler = (0, 0, FACE_ROT[face])
            coll.objects.link(e)
            e.parent = ob
        for loc, size, pos in p.hards:
            e = bpy.data.objects.new(f'HardpointEmpty_{p.name}_{loc}_{size}', None)
            e.empty_display_type = 'ARROWS'
            e.empty_display_size = 6.0
            e.location = (pos[0], -pos[1], pos[2])
            coll.objects.link(e)
            e.parent = ob
        meta[p.name] = dict(cells=[p.W, p.D], sockets=p.socks, berths=p.berths, faces=nf,
                            hitboxes=len(p.hits), spin=[f'{p.name}-spin' for _ in p.spins])
        print('ADDED', p.name, f'{p.W}x{p.D}', 'faces', nf, 'hitboxes', len(p.hits), 'sockets', len(p.socks))
    return meta


meta = build()
if META:
    with open(META, 'w') as f:
        json.dump(meta, f, indent=1)
bpy.context.preferences.filepaths.save_version = 0                # no .blend1 backup next to the file
bpy.ops.wm.save_mainfile()
glb = os.path.join(os.path.dirname(bpy.data.filepath), 'parts.glb')
bpy.ops.export_scene.gltf(filepath=glb, export_format='GLB', export_yup=True)
print('SAVED', bpy.data.filepath, 'and', glb)
