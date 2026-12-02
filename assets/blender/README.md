# Building Ship Parts in Blender

Quick reference for authoring ship part meshes. The authoritative rules are in
`docs/spec/system-ship/system-ship.md` (§Faction colour scheme, §5 Parts GLB Structure).
For the content folder and `ship.tres`, use the `new-ship` skill.

## Vertex colour codes

Each colour channel counts as on (> 0.5) or off. Always paint exact 0 or 1 values.

| Paint (RGB) | Hex | Slot | Look comes from |
|---|---|---|---|
| 1, 0, 0 | `FF0000` | primary | faction colour + `primary_surface` |
| 0, 1, 0 | `00FF00` | secondary | faction colour + `secondary_surface` |
| 1, 1, 0 | `FFFF00` | glow | faction `glow_color` + `glow_strength` |
| 0, 0, 1 | `0000FF` | engine (glow + streamer) | faction `engine_color`; strength in `GameplayBalance.engine_glow_strength` |
| anything else | — | primary (reserved) | — |

Alpha is unused.

- Paint per face. All corners of a face must have the same code. Codes do not blend.
- The shader tests the code per pixel, but an engine point counts a face only when all three corners are pure blue.
- Do not paint exactly 0.5. The shader and the engine point finder treat 0.5 differently.

## Painting in Vertex Paint mode

1. Select the part mesh in Object Mode. Press **Ctrl+Tab** and pick **Vertex Paint**, or use the mode menu at the top left.
2. Set the brush colour to an exact value from the table. Set **Strength** to 1.0.
3. Turn on **Face Selection Masking** (face icon in the header). Select faces, then press **Shift+K** to fill them.
4. Check **Object Data Properties > Color Attributes** to confirm that the attribute exists and that the glTF export includes it.

## Engine points

- Each connected island of blue faces is one engine point. Faces that share a vertex position are in the same island.
- The point sits at the island's area-weighted centre. The exhaust direction is the average face normal.
- Paint each nozzle as its own island, with its faces pointing aft. Nozzles that touch merge into one point.
- `ShipFactory` adds `EngineEmpty_<category>_<n>` markers with an `EngineStreamer` at run time. Do not add engine empties by hand.

## Part file layout

- Each ship class has one parts file (`parts.blend` or `parts.glb`) in `content/ships/<class_id>/`. `ship.tres` → `assets.parts` names it.
- Each part is one named top-level object, for example `corvette_hull_standard`. Variants in `ship.tres` refer to these names.
- Collision: one convex object per part, named `<part>-hitbox-convcolonly`. Godot imports it as `<part>-hitbox`. A part without one gets a placeholder box.
- Hardpoints: empties in the part, named `HardpointEmpty_<part>_<location>_<size>`, for example `HardpointEmpty_sharps_hp_wing_port_small`. The empty's `-Z` axis in Godot is the muzzle direction.
- Godot's import option **Nodes → Visible** must be **All** (the default) if a part has hidden objects.
- A `.blend` parts file needs Blender on every machine that imports the project.
