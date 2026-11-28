# Camera System
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

A perspective camera system that follows a target node from above and behind at a fixed shallow angle. Position is smoothed with a critically damped spring; the camera leads toward the player's aim point using a cursor-derived world offset. Zoom is implemented by raising and lowering the camera along the Y axis — the viewing angle stays constant throughout.

All tunable camera values live in a `CameraSettingsResource` — no balance-relevant values are hardcoded in `GameCamera.gd`.

`GameCamera.gd` owns the canonical mouse-to-world conversion utility for the entire project. Any system that needs a world-space cursor position calls or mirrors this method. It is not duplicated elsewhere.

**Design Goals:**
- Follow feels smooth and responsive — no overshoot, no wobble, no snap
- Shallow angle gives ships visual depth and forward visibility
- Cursor offset leads the view toward where the player is aiming, scaled proportionally to aim distance and current zoom
- Zoom via scroll wheel with smooth interpolation — no FOV distortion at any zoom level
- Camera is decoupled from any specific ship — retargeting is a single call
- Architecture supports free-pan tactical view, camera shake, and death cam without refactoring

### Why Height Zoom Instead of FOV Zoom

Adjusting FOV to zoom changes the perspective distortion of the scene — narrow FOV flattens geometry (telephoto compression), wide FOV warps edges. Raising and lowering the camera along Y keeps distortion constant at all zoom levels. The world simply appears closer or farther, like a crane moving up and down. The viewing angle is fixed; only camera height changes.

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

## 3. Resource Definitions

All camera Resource scripts live in `/core/resources/camera/`.

---

### CameraSettingsResource

One instance per game mode or tuning preset. The active instance is loaded at startup and
drives all camera behavior. All fields are `@export` properties, fully editable in the Inspector.

Field groups:
- **Angle & Position** — camera angle from overhead, spring smoothing speed, maximum cursor offset
- **Zoom** — min/max/default heights, scroll step size, zoom interpolation speed

Full field schema lives in `phase-camera_settings.md` (tier 3 — not yet written).

---

## 4. Key Behaviors

### Camera Geometry

The camera is positioned above and behind the follow target. "Behind" is derived from the current height and `camera_angle` — as height increases with zoom, the camera pulls farther back along the Z axis in proportion. The camera always looks at the follow target's world position. No position or orientation data is baked into the scene; geometry is computed every frame.

Camera position at any frame:

- X — target X plus horizontal component of cursor offset
- Y — current interpolated height
- Z — target Z plus Z component of cursor offset, plus depth pullback derived from height and angle

The depth pullback ensures the camera reads at the correct angle at every zoom level. The ratio of pullback to height is fixed by `camera_angle` and does not require per-zoom adjustment.

### Cursor Offset

Each frame, the camera samples the world-space cursor position (see Mouse-to-World below) and computes a vector from the follow target to that position on the XZ plane. The offset is clamped to `max_cursor_offset` and scaled inversely by current zoom level — at wider zoom the player can already see more of the world, so the offset shrinks proportionally. The resulting offset is added to the desired camera position, leading the view toward the aim direction.

When the cursor is centered on the ship, offset is zero. The offset grows smoothly as the aim point moves away.

### Critically Damped Spring Follow

Camera position is smoothed using a critically damped spring, not a lerp. A critically damped spring settles precisely on its target with no overshoot and no oscillation, regardless of frame delta. It integrates an internal velocity state that carries across frames — the camera decelerates naturally as it approaches the desired position.

The spring velocity is reset to zero whenever the follow target changes or is released. This prevents motion from a previous target carrying over to the new one.

### Zoom

Scroll input changes the target height. Current height interpolates toward target height each frame using an exponential lerp — simpler than a spring because zoom is user-initiated and does not need to track a moving target. Height is clamped between `height_min` and `height_max` at all times.

The camera angle is not affected by zoom. Only Y position changes.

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

Each physics tick validates the follow target, updates zoom interpolation, computes the
desired position from follow target and cursor offset, applies the critically damped
spring, and orients the camera. Full step order, spring coefficients, and look-at logic
live in `phase-camera_settings.md` (tier 3 — not yet written).

### Target Management

`GameCamera.gd` exposes three interface methods:

- `follow(target: Node3D)` — sets the follow target and resets spring velocity
- `release()` — clears the follow target; camera holds position naturally since desired equals current
- `get_follow_target() -> Node3D` — returns the current target or null

On `_ready`, the camera searches the scene for the first node in the `"player"` group and calls `follow()` on it. It also connects to `GameEventBus.player_ship_changed` and calls `follow()` whenever that signal fires.

### Scene / Backdrop Camera

The camera system owns a second render pass for **backdrop** geometry — distant celestial bodies (planets, moons, the star corona haze) that sit far below the play plane at orbital distances exceeding the gameplay far plane. Pushing the gameplay camera's far plane out to reach them would wreck depth-buffer precision for gameplay-scale objects, so the backdrop is rendered separately and composited behind the gameplay render.

The Camera system is the **authoritative owner** of this pass; the Solar System system depends on it (see `system-solar_system.md` §4) but does not build it.

**Why a SubViewport.** Godot has no "depth-clear-only" `Camera3D` mode, and one `Viewport` renders only its single current camera. Two passes therefore require two viewports.

**Structure:**

- A dedicated `SubViewport` (the *celestial viewport*) renders the backdrop. It **shares the main `World3D`** (`world_3d` assigned from the main viewport) so that solar-system lights and the `WorldEnvironment` apply to backdrop bodies and those bodies keep their real world-space transforms — no duplicate scene, no position remapping.
- The celestial viewport contains the **scene camera** (`Camera3D`), which is set `current` within that viewport.
- The celestial viewport's texture is drawn **behind** the gameplay render: a full-rect background node fed by the SubViewport, with the main viewport's background set transparent so gameplay composites on top.

**Cull masks and far planes:**

| Camera | Cull mask | Far plane |
|---|---|---|
| Gameplay camera (main viewport) | Layer 1 only | gameplay-scale |
| Scene camera (celestial SubViewport) | Layer 2 only | sized for orbital distances |

**Per-frame mirroring.** The scene camera does not follow a target. Each frame it copies the gameplay camera's `global_transform`, `fov`, `projection`, and `keep_aspect`. It keeps its own `near` (`backdrop_near`, default 10) and `far` (`backdrop_far`, default 2 000 000). The ratio far / near must stay below about 1e6: at a larger ratio, `(far + near) / (far - near)` rounds to exactly 1 in float32, the far frustum plane has a zero normal, and the renderer light culler fails every frame (`rendering_light_culler.cpp create_frustum_points`). Backdrop bodies are always far from the camera, so the larger near plane hides nothing (fixed 2026-11-24, revision P2). This keeps the two passes perfectly aligned so the backdrop shows correct parallax as the gameplay camera moves and zooms. The celestial viewport's size tracks the main viewport's size.

Mirroring runs in the same per-frame pipeline as the follow update, after the gameplay camera's transform is finalized for the frame.

**Visual layer convention** (project-wide; defined in `system-solar_system.md` §4): Layer 1 = gameplay (ships, projectiles, asteroids, stations), Layer 2 = backdrop (the location background layers of `system-locations.md` §4.5: nebula, star body, planet, asteroid backdrop; Q2). Every `MeshInstance3D` sets its layer explicitly at instantiation — never the Godot default.

---

## 5. Signals

`GameCamera.gd` does not emit cross-system signals. It consumes one:

| Signal | Source | Action |
|---|---|---|
| `player_ship_changed` | `GameEventBus` | Call `follow(ship)` — smoothly retargets to the new player ship |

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

The camera is lightweight — one spring calculation and one `look_at` per frame. It is not instrumented by default.

If profiling identifies the camera as a concern, wrap the full physics process body using the reserved metric name `Camera.update`. This name is in the canonical table in the Core Spec. Do not add it to the performance overlay by default.

---

## 7. Files

```
/core/
    /resources/
        /camera/
            CameraSettingsResource.gd

/gameplay/
    /camera/
        GameCamera.gd
        GameCamera.tscn             ← Camera3D with GameCamera.gd attached
        scene_backdrop.gdshader     ← composites the celestial SubViewport behind gameplay

/content/
    /camera/
        default_settings.tres       ← CameraSettingsResource for normal play
```

`GameCamera.tscn` is instanced in the main scene as a sibling of the game world node. It is never nested inside a ship scene or under the world root's entity hierarchy.

---

## 8. Dependencies

- Player ship must be in the `"player"` group for initial target acquisition in `_ready()`
- `GameEventBus` defines `player_ship_changed` before `GameCamera` enters the scene tree
- `PlayerState` emits `player_ship_changed` — camera depends on that signal contract, not on `PlayerState` directly
- `CameraSettingsResource` loaded from `/content/camera/default_settings.tres` at startup — no camera behavior is possible before this Resource is present
- No dependency on `PerformanceMonitor` (optional instrumentation only)
- No dependency on any specific ship implementation — `follow()` accepts any `Node3D`

---

## 9. Assumptions

- `camera_angle` default of 25° is a starting point — adjust during first playtest to taste. Shallower angles feel more arcade; steeper angles feel more cinematic.
- `max_cursor_offset` default assumes a medium zoom level and moderate ship speed — tune against actual content scale.
- `smoothing_speed` default is a reasonable starting value for a fighter-class ship. The camera does not know which ship it is following — per-ship camera feel is deferred.
- Zoom bounds are untested defaults — adjust after seeing actual content scale and map density.
- The mouse-to-world intersection assumes the camera never tilts so far that the horizon rises above the ship. With `camera_angle` below roughly 60°, this is guaranteed safe.
- Cursor offset zoom scaling uses `height_default` as the reference height; this ratio holds as long as `height_default` reflects a representative play zoom level.

---

## 10. Success Criteria

- [ ] Camera follows the player ship with no overshoot or wobble at any ship speed
- [ ] Camera offset visibly leads toward the cursor — aiming right shifts the view right
- [ ] Cursor offset is proportional to aim distance from ship — cursor centered on ship produces zero offset
- [ ] Cursor offset scales down when zoomed out so it does not overcorrect at wide view
- [ ] Scroll wheel zooms smoothly with no snapping or FOV distortion
- [ ] Zooming in and out does not change the camera angle
- [ ] Freeing the follow target holds camera position — no snap to origin, no crash
- [ ] `follow(new_target)` transitions smoothly with no position discontinuity
- [ ] `get_cursor_world_position()` returns the correct XZ world position under the cursor at all zoom levels
- [ ] `GameCamera` is never a child of the ship node in the scene tree
- [ ] All `CameraSettingsResource` fields are tunable in the Godot Inspector without opening a script
- [ ] `GameEventBus.player_ship_changed` causes the camera to smoothly retarget the new ship
- [ ] Adding a new camera preset requires only a new `CameraSettingsResource` `.tres` file — no code changes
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
