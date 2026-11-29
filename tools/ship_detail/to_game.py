import bpy, sys
out = sys.argv[sys.argv.index("--") + 1]
for o in list(bpy.data.objects):
    if o.name.endswith("-high"):
        bpy.data.objects.remove(o, do_unlink=True)
for o in bpy.data.objects:
    if o.type == 'MESH' and "-hitbox" not in o.name:
        me = o.data
        for uv in [u for u in me.uv_layers if u.name != "BakeUV"]:
            me.uv_layers.remove(uv)
        me.materials.clear()
    # keep the working visibility as authored: hidden in the viewport is fine (import option Visible = All)
for m in list(bpy.data.materials):
    bpy.data.materials.remove(m)
for i in list(bpy.data.images):
    bpy.data.images.remove(i)
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=out)
print("WROTE", out)
