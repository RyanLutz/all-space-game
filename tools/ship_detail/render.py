import bpy, sys, os, math
from mathutils import Color
OUT = sys.argv[sys.argv.index("--") + 1]; MODE = sys.argv[sys.argv.index("--") + 2]
def lin(h):
    c = Color((int(h[1:3], 16) / 255, int(h[3:5], 16) / 255, int(h[5:7], 16) / 255))
    return (*c.from_srgb_to_scene_linear(), 1.0)
img = bpy.data.images["axum_fighter_detail_normal"]
def mat():
    m = bpy.data.materials.new("Game"); m.use_nodes = True
    N = m.node_tree.nodes; L = m.node_tree.links; b = N["Principled BSDF"]
    at = N.new("ShaderNodeAttribute"); at.attribute_type = 'GEOMETRY'; at.attribute_name = "Attribute"
    sep = N.new("ShaderNodeSeparateColor"); L.new(at.outputs["Color"], sep.inputs[0])
    def step(sock):
        n = N.new("ShaderNodeMath"); n.operation = 'GREATER_THAN'; n.inputs[1].default_value = 0.5
        L.new(sock, n.inputs[0]); return n.outputs[0]
    g = step(sep.outputs["Green"]); bl = step(sep.outputs["Blue"])
    def mixc(fac, a, bcol):
        x = N.new("ShaderNodeMix"); x.data_type = 'RGBA'
        cin = [i for i in x.inputs if i.type == 'RGBA' and i.enabled]
        if isinstance(a, tuple): cin[0].default_value = a
        else: L.new(a, cin[0])
        cin[1].default_value = bcol
        L.new(fac, [i for i in x.inputs if i.name == "Factor" and i.enabled][0])
        return [o for o in x.outputs if o.type == 'RGBA' and o.enabled][0]
    base = mixc(g, lin("#2c3034"), lin("#ef291f"))
    base = mixc(bl, base, lin("#ff6b3a"))
    L.new(base, b.inputs["Base Color"])
    rough = N.new("ShaderNodeMapRange"); rough.inputs[3].default_value = 0.75; rough.inputs[4].default_value = 0.25
    L.new(g, rough.inputs[0]); L.new(rough.outputs[0], b.inputs["Roughness"])
    b.inputs["Metallic"].default_value = 0.3
    b.inputs["Emission Color"].default_value = lin("#ff6b3a")
    em = N.new("ShaderNodeMath"); em.operation = 'MULTIPLY'; em.inputs[1].default_value = 6.0
    L.new(bl, em.inputs[0]); L.new(em.outputs[0], b.inputs["Emission Strength"])
    if MODE == "baked":
        uvn = N.new("ShaderNodeUVMap"); uvn.uv_map = "BakeUV"
        t = N.new("ShaderNodeTexImage"); t.image = img; L.new(uvn.outputs[0], t.inputs[0])
        nm = N.new("ShaderNodeNormalMap"); nm.uv_map = "BakeUV"
        L.new(t.outputs[0], nm.inputs["Color"]); L.new(nm.outputs[0], b.inputs["Normal"])
    return m
GAME = mat()
show = {"appendage_1-sharps": 0, "core_3-dagger": 0, "engine_2-tri": 0,
        "appendage_2-donut": 13, "core_2-barrel": 13, "engine_3-slots": 13}
for o in bpy.data.objects:
    if o.type != 'MESH': continue
    o.hide_render = o.name not in show
    if o.name not in show: continue
    o.location.x = show[o.name]
    o.data.materials.clear(); o.data.materials.append(GAME)
sc = bpy.context.scene
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam)
cam.location = (6.5, -22, 34); cam.rotation_euler = (math.radians(33), 0, 0); cam.data.lens = 50; sc.camera = cam
if len(sys.argv) > sys.argv.index("--") + 3:   # close-up
    cam.location = (1.5, -7, 13); cam.data.lens = 50
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", 'SUN')); sc.collection.objects.link(sun)
sun.data.energy = 4.0; sun.rotation_euler = (math.radians(60), math.radians(-25), math.radians(40))
w = sc.world or bpy.data.worlds.new("W"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.02, 0.025, 0.035, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
sc.render.engine = 'CYCLES'
cp = bpy.context.preferences.addons['cycles'].preferences
cp.compute_device_type = 'METAL'; cp.get_devices()
for d in cp.devices: d.use = True
sc.cycles.device = 'GPU'; sc.cycles.samples = 64; sc.cycles.use_denoising = True
sc.render.resolution_x, sc.render.resolution_y = 1600, 900
sc.render.filepath = os.path.join(OUT, "render_%s%s.png" % (MODE, "_close" if len(sys.argv) > sys.argv.index("--") + 3 else ""))
bpy.ops.render.render(write_still=True); print("RENDERED")
