# Ship detail bake (prototype, parked 2026-11-29)

Rule-placed detail baked to a normal map. Not approved yet; needs tuning.

- `detail_bake.py` — Blender: rivets along the primary/secondary paint border (R side),
  vents on side faces and rear-top faces; bakes `detail_normal.png` (GPU, ~20 s) into a
  `BakeUV` map. Run: `Blender -b parts.blend --python detail_bake.py -- <out_dir>`
- `to_game.py` — strips the high-detail objects and keeps `BakeUV` as the only UV map.
- `render.py` — Cycles preview of two variants.

Known issues: vents on thin faces smear in the bake; rivet rows break where paint borders
cross inside faces; detail is too small to read from the game camera.
