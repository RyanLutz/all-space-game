# Camera System
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

A perspective camera system that follows a target node from above and behind. Position is smoothed with a critically damped spring; at speed the camera leads toward the player's aim point. Zoom is implemented by raising and lowering the camera along the Y axis. The tilt follows a curve over the zoom height: angled (45°) near the ground, straight down (90°) at the farthest zoom.

All tunable camera values are `@export` properties on `GameCamera.gd` (Inspector groups Zoom, Pilot, Tactical, Galaxy Map, Scene Backdrop), set in `GameCamera.tscn`. Galaxy-map container navigation values come from `data/galaxy_camera_config.tres` (`GalaxyMapCameraConfig`) and the procedural field from `data/galaxy_scene_config.tres` (`GalaxySceneConfig`), both through `data/world_config.tres`.

`GameCamera.gd` owns the canonical mouse-to-world conversion utility for the entire project. Any system that needs a world-space cursor position calls or mirrors this method. It is not duplicated elsewhere.

**Design Goals:**
- Follow feels smooth and responsive — no overshoot, no wobble, no snap
- Angled view near the ground gives ships visual depth; top-down at altitude gives a map view
- Cursor offset leads the view toward where the player is aiming, scaled by ship speed
- Zoom via scroll wheel with smooth interpolation — no FOV distortion at any zoom level
- Camera is decoupled from any specific ship — retargeting is a single call
- Architecture supports free-pan tactical view, camera shake, and death cam without refactoring

### Why Height Zoom Instead of FOV Zoom

Adjusting FOV to zoom changes the perspective distortion of the scene — narrow FOV flattens geometry (telephoto compression), wide FOV warps edges. Raising and lowering the camera along Y keeps distortion constant at all zoom levels. The world simply appears closer or farther, like a crane moving up and down. The FOV is fixed; the height sets the tilt through the tilt curve.

---

## 2. Architecture

```
Main Scene
    ├── GameWorld
    │       ├── Player Ship (RigidBody3D)
    │       ├── AI Ships
    │       └── ...
    ├── GameCamera (Camera3D)         ← sibling of GameWorld; never a child of any ship
    │       └── GameCamera.gd
    └── UI (CanvasLayer)
```

`GameCamera` is a sibling of the game world, never a child of the player ship. It computes its own position each frame from the follow target's world position. This means:

- Switching the followed ship = one call: `follow(new_ship)`
- Free-pan mode = `release()`, then move the camera position directly in response to pan input (WASD and edge scroll; edge scroll runs only while the mouse is inside the game window and the window has focus, 2026-11-26 Q0)
- Camera survives the player ship being destroyed — it holds position naturally, watches the explosion, then retargets

`GameCamera.gd` is attached directly to the `Camera3D` node. The script is the camera — there is no separate child camera reference.

---

## 3. Tunables

There is no camera Resource. The tunables are `@export` properties on `GameCamera.gd` (script defaults; `Main.tscn` overrides `zoom_height_max` 80 000, `angle_curve` 0.25, `smoothing_speed` 25, `cursor_blend_max` 0.25, `cursor_blend_cap` 400, `pan_speed` 400, `default_zoom_height_tactical` 750, fov 60):

- **Zoom** — `zoom_height_min` (50), `zoom_height_max` (120 000), `angle_at_min_height` (45°), `angle_at_max_height` (90°), `angle_curve` (1 = linear), `zoom_step_fraction` (0.15 of the current height per scroll tick), `zoom_smoothing` (10)
- **Pilot** — `smoothing_speed` (7, spring stiffness), `cursor_blend_max` (0.55), `cursor_blend_cap` (900 m), `zoom_height_max_pilot` (500), `default_zoom_height_pilot` (200)
- **Tactical** — `pan_speed` (800, scales with height), `edge_scroll_margin` (20 px), `default_zoom_height_tactical` (900)
- **Galaxy Map** — `galaxy_entry_height` (500 000)
- **Scene Backdrop** — `backdrop_near` (10), `backdrop_far` (2 000 000)

---

## 4. Key Behaviors

### Camera Geometry

The camera is positioned above and behind the look point. "Behind" is derived from the current height and the tilt: depth pullback = height × tan(90° − tilt). The tilt is `lerp(angle_at_min_height, angle_at_max_height, t ^ angle_curve)` with `t` = the height's fraction of `zoom_height_min .. zoom_height_max`. The camera rotation is pitch only (−tilt about X); it does not turn with the ship. No position or orientation data is baked into the scene; geometry is computed every frame.

Camera position at any frame:

- X — look point X (target plus cursor offset)
- Y — current interpolated height
- Z — look point Z plus the depth pullback

The depth pullback keeps the look point at screen centre at every tilt.

### Cursor Offset

Each frame, the camera samples the world-space cursor position (see Mouse-to-World below). The offset = (cursor − ship) × speed ratio × `cursor_blend_max`, capped at `cursor_blend_cap`. The speed ratio is the ship's display speed / `max_speed`, clamped 0..1. At rest the camera centres on the ship; at full speed the look point drifts toward the cursor, so the view leads in the direction of travel.

### Critically Damped Spring Follow

Camera position is smoothed using a critically damped spring, not a lerp. A critically damped spring settles precisely on its target with no overshoot and no oscillation, regardless of frame delta. It integrates an internal velocity state that carries across frames — the camera decelerates naturally as it approaches the desired position.

The spring velocity is reset to zero whenever the follow target changes or is released. This prevents motion from a previous target carrying over to the new one.

### Zoom

Scroll input changes the target height by `zoom_step_fraction` of the current height. Current height interpolates toward target height each frame using an exponential lerp (`zoom_smoothing`). Height is clamped to the mode limits: Pilot `zoom_height_min .. zoom_height_max_pilot`, Tactical up to `zoom_height_max`.

The tilt follows the height (tilt curve above).

**Zoom per mode (pre-merge fix 2026-11-27):** the camera remembers the last target height of
Pilot and of Tactical. Leaving a mode stores its height; entering Pilot or Tactical (Tab, the
galaxy map closing, a warp cinematic leaving and returning to Tactical) restores the stored height
of that mode, clamped to its limits. `default_zoom_height_pilot` / `default_zoom_height_tactical`
are used only the first time. So a warp or a jump does not change the zoom: in Pilot the height
is untouched; in Tactical the cinematic forces Pilot and PlayerState returns to Tactical after it
at the stored Tactical height. The galaxy map has its own zoom and always returns to Pilot.

### Mouse-to-World Conversion

`GameCamera.gd` owns the canonical method for converting mouse screen position to a world-space XZ position. This is the project-wide utility — no other script duplicates this logic.

The method projects a ray from the camera through the screen-space mouse position and intersects it with the Y = 0 play plane using `Plane(Vector3.UP, 0.0)`. The result is a `Vector3` on the XZ plane.

`get_global_mouse_position()` does not exist in 3D. Any system that needs the cursor's world position either calls this method on the camera reference or reads the aim point from `PlayerState` once that autoload provides it.

### Per-Frame Pipeline

Each physics tick (`_physics_process`, wrapped in `Camera.update`) validates the follow
target, updates zoom interpolation and the procedural field, then runs one of: galaxy-map
container navigation, Tactical pan, or Pilot follow (desired position from look point and
pullback → critically damped spring with stiffness `smoothing_speed`). Then it sets the
tilt and mirrors the scene camera. After a `shown_location_changed` the next follow snaps
instead of springing across.

### Target Management

`GameCamera.gd` exposes three interface methods:

- `follow(target: Node3D)` — sets the follow target and resets spring velocity
- `release()` — clears the follow target; camera holds position naturally since desired equals current
- `get_follow_target() -> Node3D` — returns the current target or null

On `_ready`, the camera follows `PlayerState.get_active_ship()` if it is in the tree. It also connects to `GameEventBus.player_ship_changed` and calls `follow()` whenever that signal fires (in Tactical it only stores the ship for the return to Pilot).

### Scene / Backdrop Camera

The camera system owns a second render pass for **backdrop** geometry — distant celestial bodies (planets, moons, the star corona haze) that sit far below the play plane at orbital distances exceeding the gameplay far plane. Pushing the gameplay camera's far plane out to reach them would wreck depth-buffer precision for gameplay-scale objects, so the backdrop is rendered separately and composited behind the gameplay render.

The Camera system is the **authoritative owner** of this pass; `LocationBackdrop` and `Planet` (system-locations §4.5, system-solar_system) depend on it but do not build it.

**Why a SubViewport.** Godot has no "depth-clear-only" `Camera3D` mode, and one `Viewport` renders only its single current camera. Two passes therefore require two viewports.

**Structure:**

- A dedicated `SubViewport` (the *celestial viewport*) renders the backdrop. It renders the **shown** instance's `World3D`: on each `shown_location_changed` the camera sets its `world_3d` to the root viewport's world explicitly (an inheriting SubViewport keeps the world it entered with, Q2). So the location lights and `WorldEnvironment` apply to backdrop bodies, which keep their real world-space transforms.
- The celestial viewport contains the **scene camera** (`Camera3D`), which is set `current` within that viewport.
- The celestial viewport's texture is drawn **behind** the gameplay render: a full-rect background node fed by the SubViewport, with the main viewport's background set transparent so gameplay composites on top.
- The composite quad (`scene_backdrop.gdshader`) has its depth pinned to the far plane and is depth-tested, so opaque ships (which write depth) always stay on top of it. Render order in the transparent pass: galaxy billboards and the procedural field `render_priority` −2, composite −1 (planets cover stars; the composite draws the celestial texture over the system sky texture, system-locations.md §4.7, 2026-11-30), gameplay effects 0 and above (drawn over planets). (Fix 2026-11-29: the composite was depth-test-disabled at priority 10 and covered ships under a planet.)

**Cull masks and far planes:**

| Camera | Cull mask | Far plane |
|---|---|---|
| Gameplay camera (main viewport) | Layer 1 only | 2 000 000 in `GameCamera.tscn`; `Main.tscn` uses its own `Camera3D` node with the script and does not set `far` (Godot default 4000; near 0.5). Intended: galaxy billboards are depth-pinned, and far map objects are on layer 2 (`feature_spec-pilot_galaxy_transition.md §15a`) |
| Scene camera (celestial SubViewport) | Layer 2 only | `backdrop_far` (2 000 000), near `backdrop_near` (10) |

**Per-frame mirroring.** The scene camera does not follow a target. Each frame it copies the gameplay camera's `global_transform`, `fov`, `projection`, and `keep_aspect`. It keeps its own `near` (`backdrop_near`, default 10) and `far` (`backdrop_far`, default 2 000 000). The ratio far / near must stay below about 1e6: at a larger ratio, `(far + near) / (far - near)` rounds to exactly 1 in float32, the far frustum plane has a zero normal, and the renderer light culler fails every frame (`rendering_light_culler.cpp create_frustum_points`). Backdrop bodies are always far from the camera, so the larger near plane hides nothing (fixed 2026-11-24, revision P2). This keeps the two passes perfectly aligned so the backdrop shows correct parallax as the gameplay camera moves and zooms. The celestial viewport's size tracks the main viewport's size.

Mirroring runs in the same per-frame pipeline as the follow update, after the gameplay camera's transform is finalized for the frame.

### Visual layer convention (project-wide; owned by this spec, C-25)

Visual layers control which camera sees an object, not render order.

| 3D visual layer | Seen by | Contents |
|---|---|---|
| 1 | Gameplay camera | Ships, projectiles, asteroids, stations, effects, the backdrop composite quad, the procedural galaxy field, the galaxy billboard field |
| 2 | Scene camera (celestial pass) | Location background layers (`LocationBackdrop`: asteroid field; Q2). Planets, moons, star and nebula moved to the system sky pass (system-locations.md §4.7, 2026-11-30), galaxy-map overlays (`GalaxyStar` hover / selection rings and labels, route line, `CurrentSystemMarker`) |

Backdrop and map-overlay objects set their layer explicitly at instantiation. Lights are not
layer-restricted. The warp streak view (`WarpStreakView`) renders its own `World3D`, so it needs
no layer.

UI `CanvasLayer` order (`UITokens`): HUD 1, Tactical UI 5, warp view 6 (`WARP_CANVAS_LAYER`),
system map window 7 (`MAP_CANVAS_LAYER`).

---

## 5. Signals

| Signal | Direction | Action |
|---|---|---|
| `player_ship_changed` | listens (`GameEventBus`) | Call `follow(ship)` — smoothly retargets to the new player ship |
| `game_mode_changed` | listens | Enter / leave Tactical and the galaxy map; zoom per mode |
| `shown_location_changed` | listens | Hold radius of the new location, snap on the next follow, point the celestial viewport at the shown world |
| `galactic_map_toggled` | emits | When the galaxy map opens / closes (no listener yet) |
| `warp_destination_selected` | emits | Galaxy-map jump confirm (second click on a reachable star) → SystemMap |

### `CameraEffects` — screen-space effects companion (planned, not yet built)

The [Effects System](../system-vfx/system-effects.md) owns **world-space** effects only.
**Screen-space** responses (camera shake, FOV pulse, chromatic aberration, vignette
flash) are owned here by a future `CameraEffects` node. The two never call each other:
they react independently to the same `GameEventBus` signals. In particular, on
`warp_state_changed` the Effects System spawns/stops the world-space warp field while
`CameraEffects` independently drives the screen-space response. `CameraEffects` is not
yet implemented — this records the contract and ownership boundary.

---

## 6. Performance Instrumentation

The full `GameCamera._physics_process` body (follow, tactical pan, galaxy map, celestial pass)
is wrapped in `Camera.update` (R1a 2026-11-28, A-9: the overlay row read 0 before). The name is
in the canonical table in the Core Spec.

---

## 7. Files

```
/gameplay/
    /camera/
        GameCamera.gd
        GameCamera.tscn             ← Camera3D with GameCamera.gd attached; tunables set here
        scene_backdrop.gdshader     ← composites the celestial SubViewport behind gameplay

/data/
    galaxy_camera_config.tres       ← GalaxyMapCameraConfig (container drag / rotate / zoom)
    galaxy_scene_config.tres        ← GalaxySceneConfig (procedural field)
```

`GameCamera.tscn` is instanced in the main scene as a sibling of the game world node. It is never nested inside a ship scene or under the world root's entity hierarchy.

---

## 8. Dependencies

- `PlayerState` provides the initial ship (`get_active_ship()`) and emits `player_ship_changed`
- `GameEventBus` defines `player_ship_changed`, `game_mode_changed`, `shown_location_changed`
- `LocationDirectory` gives the hold radius of the shown location
- `PerformanceMonitor` (`Camera.update`)
- No dependency on any specific ship implementation — `follow()` accepts any `Node3D`

---

## 9. Assumptions

- The tilt curve defaults (45° → 90°, linear) are a starting point — tune in playtests.
- `cursor_blend_max` / `cursor_blend_cap` defaults assume fighter-class speeds — tune against actual content scale.
- `smoothing_speed` default is a reasonable starting value for a fighter-class ship. The camera does not know which ship it is following — per-ship camera feel is deferred.
- Zoom bounds are untested defaults — adjust after seeing actual content scale and map density.
- The mouse-to-world intersection assumes the horizon never rises above the ship. With a minimum tilt of 45° this holds.

---

## 10. Success Criteria

- [ ] Camera follows the player ship with no overshoot or wobble at any ship speed
- [ ] Camera offset visibly leads toward the cursor — aiming right shifts the view right
- [ ] Cursor offset is zero at rest and grows with ship speed, capped at `cursor_blend_cap`
- [ ] Scroll wheel zooms smoothly with no snapping or FOV distortion
- [ ] The tilt follows the tilt curve: 45° at the closest zoom, 90° at the farthest
- [ ] Freeing the follow target holds camera position — no snap to origin, no crash
- [ ] `follow(new_target)` transitions smoothly with no position discontinuity
- [ ] `get_cursor_world_position()` returns the correct XZ world position under the cursor at all zoom levels
- [ ] `GameCamera` is never a child of the ship node in the scene tree
- [ ] All camera tunables are `@export` properties editable in the Inspector
- [ ] `GameEventBus.player_ship_changed` causes the camera to smoothly retarget the new ship
- [ ] Backdrop bodies (Layer 2) render via the celestial SubViewport and composite behind gameplay geometry
- [ ] Scene camera mirrors the gameplay camera's transform and FOV every frame — backdrop parallax tracks the gameplay view at all zoom levels with no misalignment
- [ ] Backdrop bodies at maximum orbital distance are visible without clipping while gameplay depth precision is unaffected

---

## Location Boundary Hold (revision P3, decided 2026-11-24)

When the followed ship is farther than the location `radius` from the location origin, the
camera stops following it. The camera's follow target is clamped to the point on the `radius`
circle nearest the ship, and the camera moves along the circle as the ship moves. The ship can
go off-screen. When the ship comes back inside `radius`, normal follow resumes with the usual
smoothing. The HUD edge arrow (system-locations §6) points to the ship. Radius comes from the
active location; no camera-side tunable is needed.
