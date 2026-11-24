# System Spec — Galaxy Map

*All Space · Tier 2 System Spec*

**Status:** Implemented — `SphereMesh` close-LOD star with `StandardMaterial3D`
**Supersedes:** `feature_spec-star_field_2.md` §Galactic Map (2D SubViewport implementation — replaced)

---

## 1. Overview

The Galaxy Map is a physical 3D object permanently parented to `GameCamera`. It contains the full star catalog — approximately 80,400 stars — placed at their correct relative positions in scaled galaxy space. Because it travels with the camera at all times, the player is always inside the galaxy. No mode switch is required to begin rendering it.

When the player opens the galaxy map, the camera detaches from the ship and enters free-flight navigation. The player moves the camera outward through the galaxy. The solar system geometry recedes naturally. There is no SubViewport, no overlay scene, no hard cut, and no separate coordinate space. It is one continuous 3D scene at every scale.

**What this system is not:**
- Not a 2D canvas map
- Not a SubViewport overlay
- Not a separate scene loaded on demand
- Not a decorative background — stars have real 3D positions in scaled galaxy space

**Design goals:**
- Seamless continuous zoom from pilot perspective to full galaxy view and back
- The galaxy reads correctly from inside at any scale — the player is always inside it
- A single tunable value (`galaxy_scale`) controls how large the galaxy feels relative to world space
- The star buffer is populated once per map session and never rebuilt during flight
- Technically correct first; visual polish is a subsequent pass

---

## 2. Scene Tree

```
Main.tscn
├── GameOrchestrator
├── World (Node3D)
│   ├── SolarSystem (instantiated at runtime)
│   └── ChunkStreamer
├── GameCamera (Camera3D)
│   ├── GalaxyContainer (Node3D)
│   │   ├── BillboardField (MultiMeshInstance3D)
│   │   ├── ProceduralField (MeshInstance3D)
│   │   └── StarContainer (Node3D)
│   └── [existing camera children]
└── UILayer (CanvasLayer)
    ├── PilotHUD
    ├── ModeSwitch
    └── GalaxyMapUI (CanvasLayer, layer 10)
        ├── SelectionIndicator (Control)
        └── HUDHints (Label)
```

`GalaxyContainer` sits at local position zero relative to `GameCamera` and inherits its world transform automatically. All star positions within it are expressed in **local scaled galaxy space** — relative to the camera, not to the world origin. When the camera moves, `GalaxyContainer` moves with it and all stars maintain correct relative positions.

> **Coordinate rule:** Star positions inside `GalaxyContainer` are always set using `position` (local). Never `global_position`. Setting `global_position` fixes stars to world space — they will not follow the camera.

---

## 3. Render Layers

```
Layer 1 — Galaxy rendering
    BillboardField, ProceduralField, StarContainer children
    Materials: depth_draw_never, blend_add, depth_test_disabled
    Always renders behind solar system geometry

Layer 2 — Solar system geometry
    Ships, planets, asteroids, stations
    Renders on top of layer 1
```

`BillboardField` and `ProceduralField` are assigned to layer 1 explicitly. `GameCamera.cull_mask` retains its default (all layers); no camera changes are required.

---

## 4. Modes

| Mode | Camera behavior | Galaxy rendering |
|---|---|---|
| Pilot | Follows ship | `BillboardField` visible but empty; `StarContainer` hidden |
| Galaxy Map — free flight | Detached from ship; player-controlled | `BillboardField` populated; `StarContainer` active |
| Galaxy Map — focused | Orbiting a selected star system | Same as free flight |

Mode transitions are driven by `GameEventBus` signal `game_mode_changed`. The system listens for this signal and responds without polling.

**Map entry state.** Opening the galaxy map from pilot mode does **not** drop the player into free flight. The camera enters **focused orbit** (§10) on the current system immediately — `StarField.current_system` is always known at transition time.

The galaxy **stays put** on open: `GalaxyContainer` stops following the camera but is *not* moved to the origin, so the current system's star keeps a fixed world position throughout the transition. The camera flies to `focus_default_distance` from that star and ends oriented at it. Because the focus target does not move, the camera placement is computed against the star's true world position (`GalaxyContainer.get_star_world_position()`, which applies the container transform) rather than assuming the container is at the origin.

The transition drives camera position and rotation from a single interpolation that **slerps the rotation quaternion** (shortest arc). Euler-angle interpolation is not used here: the focused-orbit target orientation can sit near the antipode of the pilot yaw, and lerping Euler angles across that gap produces a ~180° camera swing.

On exit, the camera tweens back to the ship while `GalaxyContainer` drifts in parallel to the camera's final pilot position; camera-following is re-enabled only at the end of the tween, so the galaxy re-attaches as the fixed backdrop with no pop.

Free flight is reached only when the player presses Esc to drop out of focus.

### 4.1 Map view switch (user decision 2026-11-24)

Tab stays the Pilot ↔ Tactical toggle. Y opens the system map (`system-locations.md §8`);
M opens the galaxy map. The map screen also has an on-screen view switch: two buttons,
**SYSTEM** and **GALAXY**, centred at the top of the screen. It is visible while the system
map is open or the game mode is `galaxy_map`; the button of the shown view is highlighted.

| Action | Result |
|---|---|
| GALAXY button, or M, while the system map is open | System map closes; `request_mode("galaxy_map")` |
| SYSTEM button, or Y, while the galaxy map is open | `request_mode("pilot")` (galaxy exit transition); the system map opens |

The switch is part of `SystemMap` (client UI). It uses `UITokens` colours and fonts and asks
the mode owner (`PlayerState.request_mode`); it emits no new signals.

---

## 5. Resource — GalaxyMapConfig

All tunable values for this system are owned by a `GalaxyMapConfig` Resource (`.tres`).
No balance-relevant values live in code.

Field groups:

- **Galaxy scaling** — `galaxy_scale` master divisor
- **LOD thresholds** — mesh spawn distance, crossfade range, evaluation interval
- **Navigation (free flight)** — movement speed, fast multiplier, rotation and pan rates
- **Navigation (focused orbit)** — orbit speed, zoom rate, distance clamp bounds, default distance
- **Procedural field** — sphere mesh radius
- **SDF star shader** — corona intensity, noise scale, flow speed, surface brightness,
  limb darkening, star disc radius

Full field schema and default values live in `phase-galaxy_catalog.md` (tier 3 — not
yet written).

## 6. Nodes and Responsibilities

### GalaxyContainer

The scene root for all galaxy map rendering. Owns the catalog reference, the LOD state machine, and all child galaxy nodes. Responds to `game_mode_changed` to activate and deactivate galaxy map rendering. On activation, triggers `BillboardField` population. Manages the `StarContainer` child population and LOD crossfade updates on a timer during active galaxy map sessions.

### BillboardField (MultiMeshInstance3D)

Owns and manages the `MultiMesh` instance. Renders the full catalog in a single GPU draw call. Populated exactly once per galaxy map session open — never rebuilt during free flight. The buffer is static once built.

The MultiMesh buffer carries per-instance transform, color, brightness, LOD blend
alpha, and a navigable-system flag. Full buffer layout and shader varying wiring
live in `phase-galaxy_lod_system.md` (tier 3 — not yet written).

### ProceduralField (MeshInstance3D)

A large sphere mesh centered on `GalaxyContainer`. Its shader evaluates procedural galaxy structure density — core brightness, disc thinning at radius, spiral arm modulation — from 3D position converted back to galaxy coordinates. Provides density context beyond where individual billboard stars are distinguishable. Fades out near `lod_mesh_distance` to avoid visual overlap with mesh stars.

Shares noise utility functions (`hash`, `vnoise`) with the star field sky shader. These functions must match exactly.

### StarContainer

A `Node3D` child of `GalaxyContainer`. Contains all active `GalaxyStar` nodes during galaxy map mode. Hidden entirely during pilot mode. Stars are added and removed as children of this node — never of any other node.

### GalaxyStar

A per-star node instantiated for stars within `lod_mesh_distance` of the camera. Contains a `SphereMesh` with `StandardMaterial3D` (unshaded, emissive) and a `CollisionShape3D` for raycast selection. Only destination stars (navigable systems) have collision enabled — backdrop stars do not. Exposes a `set_blend_alpha()` interface used by `GalaxyContainer` during LOD crossfade.

---

## 7. Coordinate Scaling

The single architectural principle that makes seamless zoom work:

> All galaxy catalog positions are divided by `galaxy_scale` before placement in `GalaxyContainer` local space.

A star at galaxy position `(50000, 400, 80000)` with `galaxy_scale = 100` sits at local position `(500, 4, 800)`. All LOD distances, camera speeds, orbit radii, and procedural field dimensions are expressed in this same scaled space. Changing `galaxy_scale` requires no code changes — it is a value in `GalaxyMapConfig`.

---

## 8. LOD Strategy

The system maintains two rendering tiers simultaneously near the camera:

**Billboard tier** — the full 80,400-star MultiMesh. One draw call. Always present during galaxy map mode. Stars in this tier near the camera fade out as mesh stars appear.

**Mesh tier** — individual `GalaxyStar` nodes spawned when the camera is within `lod_mesh_distance` of a star. Rendered with the SDF shader. Each has a collision shape enabling selection. Stars in this tier fade in as they become close; their billboard counterparts fade out in sync.

The crossfade overlap zone is `lod_fade_range` units wide. Stars in this zone exist in both tiers simultaneously with complementary alpha values. There is no visible pop at the tier boundary.

Population of the mesh tier is checked on an interval (`star_spawn_check_interval`) rather than every frame. This check runs only during active galaxy map sessions.

---

## 9. Navigation — Free Flight

Active when the galaxy map is open and no system is focused. The player controls the
camera directly with WASD movement, Q/E pan, right-drag rotation, scroll zoom, and
Tab/Shift+Tab cycling through navigable systems. Left click on a mesh star focuses
that system.

Full input mapping and clamp values live in `phase-galaxy_navigation.md` (tier 3 —
not yet written).

---

## 10. Navigation — Focused Orbit

Active when a system is focused — including the moment the map is opened, which
focuses the current system (§4). The camera orbits the focus point at a spherical
offset (`focus_default_distance`, default yaw 0, default pitch −25°) and reorients to
look at the focus point every frame; there is no free camera rotation while focused.
WASD input is reinterpreted as orbit-relative zoom and yaw; Q/E orbits pitch.
Right-drag orbits around the focus point. Scroll wheel zooms. Esc or left-click
off-star unfocuses (drops to free flight). Full input mapping and clamp values live in
`phase-galaxy_navigation.md` (tier 3 — not yet written).

The focus-entry transition and the per-frame focused-orbit update share a single
spherical-offset computation so the camera placement is identical at handoff — there
is no visible pop when the open transition completes.

---

## 11. Star Selection

Only destination stars (navigable systems, `is_destination == true`) are selectable. Backdrop stars have no collision shape and cannot be selected.

Selection is performed by raycast from the camera through the click position against `GalaxyStar` collision shapes. On a confirmed hit, the system evaluates reachability against the player's current system and warp range. The selection state is broadcast via `GameEventBus` signal `tactical_selection_changed`.

**Jump confirm (revision P3, 2026-11-24):** a second click on the already-selected star, when it
is reachable, emits `warp_destination_selected(system_id)` and closes the map. The client turns
it into `request_warp(&"<system_id>/arrival")` (`system-locations/system-warp_transition.md`).

A double-click or confirm input on a reachable, focused system emits `warp_destination_selected(system_id)` via `GameEventBus`. `GameOrchestrator` already listens for this signal; no changes to `GameOrchestrator` are required.

---

## 12. Signals

| Signal | Direction | Payload | Purpose |
|---|---|---|---|
| `game_mode_changed(old_mode, new_mode)` | Consumed | Strings | Triggers map activation / deactivation |
| `tactical_selection_changed(star_record)` | Emitted | `StarRecord` | Notifies UI of the currently selected system |
| `warp_destination_selected(system_id)` | Emitted | int | Confirms travel to a reachable system |

---

## 13. Dependencies

| System | Contract |
|---|---|
| `StarField` autoload | Provides `get_catalog()`, `get_destinations()`, `current_system` |
| `GameEventBus` | `game_mode_changed`, `tactical_selection_changed`, `warp_destination_selected` |
| `GameCamera` | Must expose `release()` and `follow()` — already implemented |
| `PlayerState` | `get_active_ship()` called on galaxy map exit to re-follow the ship |
| `InputManager` | Must suppress WASD ship input while galaxy map mode is active |
| `GalaxyMapConfig` Resource | All tunable values; loaded at scene ready |

---

## 14. Performance Instrumentation

| Metric | Name | Expected range |
|---|---|---|
| Close LOD population check | `GalaxyMap.population_update` | < 2ms |
| LOD crossfade update | `GalaxyMap.crossfade_update` | < 1ms |
| Active mesh star nodes | `GalaxyMap.mesh_star_nodes` | 0 (pilot), 0–50 (galaxy map) |
| Active billboard instances | `GalaxyMap.billboard_instances` | 80,400 (constant during galaxy map) |

`GalaxyMap.billboard_instances` is constant once populated. `GalaxyMap.population_update` applies only to the close-LOD mesh tier — it iterates only stars within range, not the full catalog.

---

## 15. Files

| Path | Purpose |
|---|---|
| `ui/galactic_map/GalaxyContainer.gd` | Scene root; catalog, LOD management, mode transitions |
| `ui/galactic_map/GalaxyBillboardField.gd` | MultiMeshInstance3D; full catalog, one draw call |
| `ui/galactic_map/GalaxyStar.gd` | Close-LOD mesh star with selection collision |
| `ui/galactic_map/GalaxyStar.tscn` | SphereMesh + CollisionShape3D scene |
| `ui/galactic_map/galaxy_billboard.gdshader` | Billboard shader for distant star field |
| `core/starfield/galaxy_map_field.gdshader` | Procedural galaxy density field shader |
| `gameplay/camera/GameCamera.gd` | Extended to support galaxy map free-flight mode |

> **Superseded — do not extend:**
> `ui/galactic_map/GalacticMap.gd` and `ui/galactic_map/GalacticMap.tscn` — the original 2D canvas implementation. These files remain in the repository for reference only.

---

## 16. Constraints and Invariants

- `BillboardField.populate()` is called exactly once per galaxy map session. Never in pilot mode. Never during free flight. The buffer is static once built.
- `GalaxyStar` nodes are always children of `StarContainer`, never of any other node.
- `GalaxyStar` positions are always set using local `position`, never `global_position`.
- Backdrop stars have no `CollisionShape3D`. Only destination stars are selectable.
- All tunable values are owned by `GalaxyMapConfig.tres`. No balance-relevant constants exist in any `.gd` file.
- `galaxy_scale` is the single value that controls perceived galaxy size. Changing it requires no code changes.
- The `ProceduralField` sphere uses the same noise utility functions as the star field sky shader — these must remain in sync.

---

## 17. Success Criteria

- [ ] Galaxy stars are visible in pilot mode as background — no mode switch required
- [ ] Stars do not parallax during ship movement — correctly attached to camera
- [ ] M key detaches camera and enters free-flight mode
- [ ] WASD moves the camera relative to its own orientation in free flight
- [ ] Q / E pans the camera vertically in free flight; pitch clamped to ±80°
- [ ] Shift modifies all movement and rotation speeds
- [ ] Right mouse drag rotates the camera; pitch clamped to ±80°
- [ ] Scroll wheel moves the camera forward / backward in free flight
- [ ] Tab / Shift+Tab cycles focus through navigable systems
- [ ] Left click on a mesh star focuses that system
- [ ] Left click off a star unfocuses
- [ ] W / S zooms when focused; A / D orbits yaw; Q / E orbits pitch
- [ ] Esc unfocuses when focused; unfocused Esc exits galaxy map
- [ ] `populate()` is never called in pilot mode
- [ ] Mesh star nodes are never visible in pilot mode
- [ ] Entering galaxy map calls `populate()` exactly once per session
- [ ] Mesh stars are children of `StarContainer` and move with the camera
- [ ] Mesh star positions use local `position`, not `global_position`
- [ ] Mesh / billboard crossfade is smooth — no pop at tier boundary
- [ ] Procedural field shows galaxy structure — bright core, visible spiral arms, thin disc
- [ ] Reachable destination systems are visually distinct from out-of-range systems
- [ ] Double-click on a focused reachable system emits `warp_destination_selected`
- [ ] M again returns to pilot mode following the player ship
- [ ] Changing `galaxy_scale` in `GalaxyMapConfig.tres` requires no code changes
- [ ] `GalaxyMap.billboard_instances` reads 80,400 in the performance overlay
- [ ] `GalaxyMap.population_update` reads under 2ms in the performance overlay
- [ ] No tunable values exist as constants or literals in any `.gd` file
