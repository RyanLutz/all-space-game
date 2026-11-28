# System Spec — Galaxy Map

*All Space · Tier 2 System Spec*

**Status:** Implemented — billboard field + selectable `GalaxyStar` overlays, container navigation (rewritten as built 2026-11-28, R3)
**Supersedes:** `feature_spec-star_field_2.md` §Galactic Map (2D SubViewport implementation — replaced)
**Related:** `feature_spec-pilot_galaxy_transition.md` (pilot lock, per-system tilt, instant open / close)

---

## 1. Overview

The Galaxy Map is a physical 3D object (`GalaxyContainer`) that holds the star catalog
(`StarField`, 80 000 systems in `data/galaxy_data_config.tres`; every catalog star is a
destination) at scaled galaxy positions. In Pilot and Tactical it is the sky: the container is
pinned to the camera (`PILOT_LOCK`), so the stars do not parallax as the ship moves. When the
player opens the galaxy map, the camera jumps straight down at `galaxy_entry_height` in one frame
and the player moves the **container** (drag, rotate, zoom); the camera stays fixed.

**What this system is not:**
- Not a 2D canvas map
- Not a SubViewport overlay
- Not a separate scene loaded on demand
- Not a decorative background — stars have real 3D positions in scaled galaxy space

**Design goals:**
- The galaxy reads correctly from inside at any scale
- A single tunable value (`galaxy_scale`) controls how large the galaxy feels relative to world space
- The billboard buffer is populated once at startup and never rebuilt during navigation
- Technically correct first; visual polish is a subsequent pass

---

## 2. Scene Tree

```
Main.tscn
├── LocationManager            (location instances; the shown one is the root world)
├── GameCamera (Camera3D)
│   └── ProceduralField (MeshInstance3D, made by GameCamera)
├── GalaxyContainer (Node3D)   ← sibling of GameCamera; finds the camera with get_viewport().get_camera_3d()
│   ├── BillboardField (MultiMeshInstance3D)
│   ├── StarContainer (Node3D)   ← GalaxyStar overlays, galaxy map only
│   ├── CurrentSystemMarker (MeshInstance3D)
│   └── Route (MeshInstance3D, Q5)
└── UILayer (CanvasLayer)
    ├── PilotHUD
    └── ModeSwitch
```

The map view switch (§4.1) is part of `SystemMap`. There is no separate galaxy-map UI layer.

> **Coordinate rule:** Star positions inside `GalaxyContainer` are always set using `position` (local). Never `global_position`.

---

## 3. Render Layers

| Object | 3D visual layer | Seen by |
|---|---|---|
| `BillboardField`, `ProceduralField` | 1 | Gameplay camera |
| `GalaxyStar` hover / selection rings, labels, debug tilt visuals; route line; `CurrentSystemMarker` | 2 | Scene camera (celestial pass) |

Galaxy materials use additive blend with no depth write, so ships and gameplay objects draw
on top. The project-wide layer convention is in `system-camera.md` (Visual layer convention).

---

## 4. Modes

| Mode | Camera behavior | Galaxy rendering |
|---|---|---|
| Pilot / Tactical | Follows ship / pans | Container in `PILOT_LOCK` (pinned to the camera, per-system tilt); `BillboardField` visible; `StarContainer` hidden; the current system's star and marker hidden (the location backdrop stands in) |
| Galaxy map (`galaxy_map`) | Fixed, straight down at `galaxy_entry_height` | Container in `MAP_FREE`; `StarContainer` populated near the camera; current star + marker shown |

Mode transitions are driven by `game_mode_changed` from `PlayerState` (M toggles `galaxy_map`).
`GameCamera` calls `GalaxyContainer.activate_map_rendering()` on open and
`set_state_pilot_lock()` on close; the container tears down the close-detail tier on close.

**Open and close are instant (Q3, user decision 2026-11-26, `docs/plan/pre_merge_polish.md` §2).**
There is no camera fly. On open, in one frame, the camera goes straight down at
`galaxy_entry_height`, the location backdrop is hidden, and `GalaxyContainer` enters `MAP_FREE` at
the pilot pose, so the current system is at screen centre with its marker. On close (M or Esc), in
one frame, the camera is back over the ship at pilot zoom and the container is back in
`PILOT_LOCK`. Detail: `feature_spec-pilot_galaxy_transition.md` §10, §12. The galaxy map always
returns to Pilot.

### 4.1 Map view switch (user decision 2026-11-24)

Tab stays the Pilot ↔ Tactical toggle. Y opens the system map (`system-locations.md §8`);
M opens the galaxy map. The map screen also has an on-screen view switch: two buttons,
**SYSTEM** and **GALAXY**, centred at the top of the screen. It is visible while the system
map is open or the game mode is `galaxy_map`; the button of the shown view is highlighted.

| Action | Result |
|---|---|
| GALAXY button, or M, while the system map is open | System map closes; `request_mode("galaxy_map")` |
| SYSTEM button, or Y, while the galaxy map is open | `request_mode("pilot")` (instant galaxy exit); the system map opens |

The switch is part of `SystemMap` (client UI). It uses `UITokens` colours and fonts and asks
the mode owner (`PlayerState.request_mode`); it emits no new signals.

---

## 5. Resources

There is no single `GalaxyMapConfig`. Three Resources, referenced from `data/world_config.tres`:

| Resource | File | Fields used here |
|---|---|---|
| `GalaxyDataConfig` | `data/galaxy_data_config.tres` | Catalog generation (`StarField`): seed, `system_count`, radius, zones, colours, nebulae, warp range min / max, star types |
| `GalaxySceneConfig` | `data/galaxy_scene_config.tres` | `galaxy_scale`, billboard size / scale / core / halo, `mesh_star_radius`, `lod_distance`, `lod_fade_range`, `spawn_check_interval`, procedural field cell size and sphere radius |
| `GalaxyMapCameraConfig` | `data/galaxy_camera_config.tres` | `pilot_offset_distance`, `system_tilt_max_degrees`, container drag / rotation / zoom speed, zoom min / max, drag damping, `route_width` |

`GalaxyMapCameraConfig` still has the free-flight and focus-orbit fields of the removed
navigation (`camera_rotation_speed`, `cluster_view_*`, `free_flight_*`, `pan_speed`,
`focus_*`); nothing reads them.

## 6. Nodes and Responsibilities

### GalaxyContainer

The root of all galaxy rendering. Reads the catalog from `StarField`, builds a spatial grid,
runs the `PILOT_LOCK` / `MAP_FREE` state machine (`feature_spec-pilot_galaxy_transition.md §7`),
populates `StarContainer` on a timer (`spawn_check_interval`) while the map is open, positions the
current-system marker and the route line. Listens to `game_mode_changed` and
`shown_location_changed` (current system, tilt, marker).

### BillboardField (MultiMeshInstance3D)

Renders the full catalog in one draw call. Populated once in `GalaxyContainer._ready()`; it is
visible in every mode. Per-instance data: transform, colour, brightness, blend alpha.
`reset_alphas()` restores full alpha; the current star is hidden in `PILOT_LOCK`.

### ProceduralField (MeshInstance3D)

A large sphere mesh made and moved by `GameCamera` (`proc_field_sphere_radius`). Its shader
(`core/starfield/galaxy_map_field.gdshader`) evaluates procedural galaxy density — core
brightness, disc thinning at radius, spiral arm modulation. Shares noise utility functions
(`hash`, `vnoise`) with the star field sky shader. These functions must match exactly.

### StarContainer

A `Node3D` child of `GalaxyContainer`. Holds the `GalaxyStar` nodes during the galaxy map.
Hidden and emptied when the map closes.

### GalaxyStar (Area3D)

A selectable overlay for a billboard star within `lod_distance` of the camera. It has no star
mesh (the billboard is the visual). It has a `SphereShape3D` collision (6 × the star radius, for
comfortable hover), a hover ring + name label, a selection ring (colour shows reachable /
unreachable, `set_reachable`), and debug tilt visuals. Its size and alpha constants are in
`GalaxyStar.gd`.

### CurrentSystemMarker

`ui/galactic_map/CurrentSystemMarker.tscn` (MeshInstance3D, visual layer 2). Marks the current
system's star; hidden in `PILOT_LOCK`, shown in `MAP_FREE`.

---

## 7. Coordinate Scaling

> All galaxy catalog positions are divided by `galaxy_scale` before placement in `GalaxyContainer` local space.

A star at galaxy position `(50000, 400, 80000)` with `galaxy_scale = 100` sits at local position
`(500, 4, 800)`. LOD distances and the procedural field are expressed in this scaled space.
Changing `galaxy_scale` requires no code changes — it is a value in `GalaxySceneConfig`.

---

## 8. LOD Strategy

**Billboard tier** — the full catalog MultiMesh. One draw call. Always present.

**Overlay tier** — `GalaxyStar` nodes for the stars within `lod_distance` of the camera, while
the map is open. Found through the spatial grid on an interval (`spawn_check_interval`), and only
when the camera moved more than 5 units. The overlays add selection and hover only; the billboard
stays the visual. The crossfade pass (`GalaxyMap.crossfade_update`) still runs but has no mesh
tier to fade.

---

## 9. Navigation — Container (MAP_FREE)

The camera is fixed straight down; all input moves `GalaxyContainer.global_transform`
(`GameCamera._galaxy_map_input`, `_galaxy_map_process`):

| Input | Action |
|---|---|
| Left drag (past 20 px) | Translate the container on XZ (`container_drag_speed`); momentum after release, decays with `container_drag_damping` |
| Right drag | Yaw the container about the vertical axis through screen centre (`container_rotation_speed`); momentum |
| Scroll | Move the container along Y, distance clamped to `container_zoom_min .. container_zoom_max` (`container_zoom_speed`) |
| Left click (under 20 px of drag) | Select the star under the cursor; a second click on the selected reachable star confirms the jump (§11); a click off a star clears the selection |
| Mouse move | Hover ring on the star under the cursor |
| Esc, M | Close the map (`request_mode("pilot")`) |

There is no free flight, no focused orbit, and no Tab cycling (removed with the transition
rework, `feature_spec-pilot_galaxy_transition.md`).

---

## 10. (Removed) Focused Orbit

Removed. See §9.

---

## 11. Star Selection

Every catalog star is a destination. Selection is a raycast (areas) from the camera through the
click position against `GalaxyStar` collision shapes. `GameCamera` keeps the selected
`StarRecord` and calls `GalaxyContainer.select_star()`; no signal is emitted for a selection.
Reachable = galaxy distance from `StarField.current_system` ≤ the star's `warp_range`.

**Jump confirm (revision P3, 2026-11-24):** a second click on the already-selected star, when it
is reachable, emits `warp_destination_selected(system_id)` and closes the map. `SystemMap` turns
it into `request_warp(&"<system_id>/arrival")` (`system-locations/system-warp_transition.md`).

**Route line (Q5, 2026-11-26):** while a reachable star other than the current system is
selected, `GalaxyContainer` draws a straight line from the current system's star to it (a thin
unshaded box child of the container, so it follows the map pan and tilt). Colour
`UITokens.MAP_ROUTE`, width `GalaxyMapCameraConfig.route_width` (container-local units). No line
for an unreachable star or with no selection; the line is removed when the map closes.
No route animation plays during the jump (the fold plays instead).

---

## 12. Signals

| Signal | Direction | Payload | Purpose |
|---|---|---|---|
| `game_mode_changed(old_mode, new_mode)` | Consumed (GalaxyContainer, GameCamera) | Strings | Map open / close |
| `shown_location_changed(location_id)` | Consumed (GalaxyContainer) | StringName | Current system, tilt, marker |
| `galactic_map_toggled(open)` | Emitted (GameCamera) | bool | No listener (reserved) |
| `warp_destination_selected(system_id)` | Emitted (GameCamera) | StringName | Confirms travel to a reachable system → SystemMap |

---

## 13. Dependencies

| System | Contract |
|---|---|
| `StarField` autoload | `get_catalog()`, `get_destinations()`, `current_system` (StarField sets it on `shown_location_changed`, C-13) |
| `GameEventBus` | `game_mode_changed`, `shown_location_changed`, `galactic_map_toggled`, `warp_destination_selected` |
| `GameCamera` | Galaxy-map input, fixed map camera, `activate_map_rendering()` / `set_state_pilot_lock()` calls |
| `PlayerState` | The mode owner (`request_mode`) |
| `InputManager` | Sends neutral ship commands while the galaxy map mode is active |
| `world_config.tres` | `galaxy_data`, `galaxy_scene`, `galaxy_camera` |

---

## 14. Performance Instrumentation

| Metric | Name | Expected range |
|---|---|---|
| Overlay population check | `GalaxyMap.population_update` | < 2ms |
| Crossfade pass | `GalaxyMap.crossfade_update` | < 1ms |
| Active overlay nodes | `GalaxyMap.mesh_star_nodes` | 0 (pilot), 0–50 (galaxy map) |
| Billboard instances | `GalaxyMap.billboard_instances` | = catalog size (constant) |

Godot monitors: `AllSpace/galaxy_mesh_stars`, `AllSpace/galaxy_billboard_stars`,
`AllSpace/galaxy_population_ms` (registered by `GalaxyContainer`).

---

## 15. Files

| Path | Purpose |
|---|---|
| `ui/galactic_map/GalaxyContainer.gd` | Root; catalog, state machine, overlay population, marker, route |
| `ui/galactic_map/GalaxyBillboardField.gd` | MultiMeshInstance3D; full catalog, one draw call |
| `ui/galactic_map/galaxy_billboard.gdshader` | Billboard shader |
| `ui/galactic_map/GalaxyStar.gd` / `.tscn` | Selectable overlay (Area3D + SphereShape3D) |
| `ui/galactic_map/CurrentSystemMarker.tscn` | Current-system marker |
| `core/starfield/galaxy_map_field.gdshader` | Procedural galaxy density field shader |
| `gameplay/camera/GameCamera.gd` | Map camera, container navigation input, selection |

---

## 16. Constraints and Invariants

- `BillboardField.populate()` is called once, in `GalaxyContainer._ready()`. The buffer is static.
- `GalaxyStar` nodes are always children of `StarContainer`, never of any other node.
- `GalaxyStar` positions are always set using local `position`, never `global_position`.
- `galaxy_scale` is the single value that controls perceived galaxy size. Changing it requires no code changes.
- The `ProceduralField` sphere uses the same noise utility functions as the star field sky shader — these must remain in sync.

---

## 17. Success Criteria

- [ ] Galaxy stars are visible in pilot mode as background — no mode switch required
- [ ] Stars do not parallax during ship movement (container in `PILOT_LOCK`)
- [ ] M opens the map instantly with the current system at screen centre and its marker shown
- [ ] Left drag pans the container with momentum; right drag yaws it about screen centre; scroll zooms within the clamp
- [ ] A click selects a star (selection ring, reachable colour); a click off a star clears it
- [ ] A second click on the selected reachable star emits `warp_destination_selected` and closes the map
- [ ] The route line shows only for a selected reachable star other than the current system
- [ ] Esc or M returns to pilot mode following the player ship, instantly
- [ ] Overlay nodes are never present in pilot mode
- [ ] Procedural field shows galaxy structure — bright core, visible spiral arms, thin disc
- [ ] Changing `galaxy_scale` in `galaxy_scene_config.tres` requires no code changes
- [ ] `GalaxyMap.billboard_instances` equals the catalog size in the performance overlay
- [ ] `GalaxyMap.population_update` reads under 2ms in the performance overlay
