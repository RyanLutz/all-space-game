# Feature Spec — Pilot ↔ Galaxy Map Transition
*All Space · Tier 3 · Feature Implementation*

---

## 1. Overview

This spec covers three things:

1. **Map-mode navigation model.** In galaxy map mode the camera is **stationary** and the `GalaxyContainer` moves. The player navigates by dragging, rotating, and zooming the container under a fixed top-down camera — not by flying the camera. This replaces the dormant focus-orbit / free-flight navigation in `GameCamera.gd`.
2. **Pilot-mode container offset + per-system tilt.** In pilot mode the container is positioned and oriented so the current system's galaxy star sits at a fixed point just above the play plane (the **offset point**), coincident with the solar-system sun. Each system also carries a deterministic random visual tilt.
3. **The transition between the two**, which **modifies and extends the existing ascent transition** — it does not replace it.

**Relationship to the existing transition.** The camera already ascends straight up to `galaxy_entry_height` with the galaxy container locked to it (committed in `89def12`). That ascent stays. What this spec adds is the **completion** of the transition that was deliberately deferred in [`_finish_enter_galaxy_map()`](../../gameplay/camera/GameCamera.gd) ("the map-rendering handoff … will be reintroduced deliberately in a later pass"). The deferred "part two" is defined here as: **detach the container at the top of the ascent and hand control to the player**, instead of dropping into focus orbit.

So the flow is:

```
pilot → [crossfade sun↔galaxy star] → [camera ascends, container rides it] → [detach: camera fixed, player moves container]
                                                                                              ↑ "part two", defined here
```

The transition is continuous — no hard cuts, no scene switches. It proceeds in named phases that can be implemented and tested independently.

---

## 2. What Currently Exists

Read this before touching any file. These statements are verified against the code as of branch `architecture-overhaul`.

**Container — [`ui/galactic_map/GalaxyContainer.gd`](../../ui/galactic_map/GalaxyContainer.gd):**
- `GalaxyContainer` is **not** a child of `GameCamera`. It lives elsewhere in the tree and *follows* the camera by setting its own `global_transform` each frame when `_follow_camera == true` (`GalaxyContainer.gd:83-92`). There is **no reparenting** anywhere — the follow is a flag, not a tree operation.
- In pilot/tactical mode the follow uses `global_transform = Transform3D(Basis.IDENTITY, _camera.global_position)` — the field rides the camera with identity basis (no parallax, no tilt).
- `BillboardField.populate()` is called **once in `_ready()`** with the full catalog and billboards are **visible in all modes including pilot** (`GalaxyContainer.gd:77-80`). It is *not* per-session.
- `activate_map_rendering()` exists (`GalaxyContainer.gd:441`) — it sets `_follow_camera = false`, shows `StarContainer`, and populates close-detail stars. **It is currently never called** (part two was deferred). This is the handoff seam this spec uses.
- Selection already exists: `select_star()`, `get_active_selection()`, `clear_selection()`, `_is_reachable()` (`GalaxyContainer.gd:385-407`). **This spec does not touch selection** (see §13).
- Helpers already exist: `get_star_world_position(star)`, `_scaled_pos(star)`, and `StarField.current_system` (an `SFStarRecord`). Use these — do not reinvent them.

**Camera — [`gameplay/camera/GameCamera.gd`](../../gameplay/camera/GameCamera.gd):**
- `@export galaxy_entry_height` (default `500000.0`) and `@export galaxy_transition_duration` (default `2.5`) drive the ascent. **Reuse these** for the map height and the transition durations — do not add new ones.
- `_start_enter_galaxy_map()` / `_finish_enter_galaxy_map()` / `_start_exit_galaxy_map()` / `_finish_exit_galaxy_map()` own the transition. The ascent tween holds XZ and orientation fixed and lerps Y; it re-pins the container inline each frame to avoid a one-frame lag.
- The ascent **snaps** the container to `Transform3D(IDENTITY, global_position)` each tween step (`GameCamera.gd:421-422`). This snap must change to a **delta ride** (§9) so the pilot-mode offset+tilt is preserved through the ascent.
- Focus-orbit / free-flight navigation exists but is **dormant** (`_galaxy_focused`, `_focus_*`, `_process_focused`, `_process_unfocused`, `_orbit_offset`, `_cycle_focus`, `_galaxy_map_input` WASD/orbit handling). This spec **removes the navigation** parts (§12) and **defers the selection** parts (§13).
- The camera already finds the solar system via `get_tree().get_first_node_in_group("solar_systems")` and hides it late in the ascent. The crossfade reuses this access path.

**Solar system — [`gameplay/world/SolarSystem.gd`](../../gameplay/world/SolarSystem.gd):**
- The system sun is a `StarBody` (`gameplay/world/Star.tscn`) with custom corona/fire-wall shaders — **not** a plain `OmniLight3D`. Do not assume `OmniLight3D.energy` / `albedo_color.a`. The crossfade goes through a `StarBody` fade method (§10).
- `get_primary_star_world_position()` returns the sun's world position.
- **There is no `system_up`, tilt, orientation, or rotation concept anywhere** — in code or spec. Per-system tilt (§5) is net-new and defined here as deterministic and visual-only.

**Config:**
- There is **no `GalaxyMapConfig`**. Galaxy tunables are split across two resources reached through [`data/world_config.tres`](../../data/world_config.tres):
  - `world_cfg.galaxy_scene` → [`GalaxySceneConfig`](../../core/resources/GalaxySceneConfig.gd) — presentation (scale, LOD, billboards).
  - `world_cfg.galaxy_camera` → [`GalaxyMapCameraConfig`](../../core/resources/GalaxyMapCameraConfig.gd) — camera + interaction.
- New tunables in this spec go in **`GalaxyMapCameraConfig`** (§4).

---

## 3. Architecture Changes

### What changes

| What | Current state | New state |
|---|---|---|
| Pilot-mode container transform | Camera-locked, identity basis | Camera-locked (follow), **tilted** by the per-system basis (§6). World-pin abandoned. |
| Per-system orientation | None | Deterministic random tilt (`Basis`), visual only |
| Ascent container lock | Snaps to `Transform3D(IDENTITY, cam_pos)` each frame | Keeps following the camera (`pin_to_camera()`), now with the tilt basis |
| Transition completion | Deferred — galaxy stays glued, no handoff | At top of ascent: detach (`activate_map_rendering()`), camera fixed top-down, player drives container |
| Map-mode navigation | Dormant focus-orbit / free-flight (camera moves) | Player moves the **container** under a stationary camera |
| Map-mode camera orientation | Held at ascent-start pose | Eased (slerp) to **straight down** over the ascent (no rotation snap at handoff) |
| Sun / galaxy handoff | Hard hide of solar system late in ascent | Sun fades out/in (`set_fade_alpha`) + marker fades; **not** a coincident sun↔star swap (field is a camera-following backdrop) |
| Current system indicator | None | `CurrentSystemMarker` — invisible in pilot, visible in map mode |

### What does not change

- `GalaxyContainer` is never reparented — the `_follow_camera` flag mechanism stays.
- `BillboardField.populate()` stays a once-at-`_ready()` call; billboards stay visible in all modes. (The original draft's "once per session" claim was wrong; do not change this.)
- `GameCamera` reuses `galaxy_entry_height` and `galaxy_transition_duration`.
- `game_mode_changed` still drives mode entry/exit; `galactic_map_toggled(open)` stays the UI-facing signal (§14).
- `GalaxyStar` nodes remain children of `StarContainer`; positions stay local (`position`, never `global_position`).
- Selection / reachability / warp (`select_star`, `_is_reachable`, `warp_destination_selected`) are untouched (§13).

---

## 4. New Config Values

Add these to [`GalaxyMapCameraConfig`](../../core/resources/GalaxyMapCameraConfig.gd) and its `.tres` (`world_cfg.galaxy_camera`). No values may be hardcoded in `.gd` files.

| Property | Type | Default | Purpose |
|---|---|---|---|
| `transition_duration` | float | `2.5` | Pilot ↔ galaxy-map zoom-out/zoom-in (ascent/descent) duration, seconds — the overall transition speed. Sourced here, not on `GameCamera`. |
| `pilot_offset_distance` | float | `50.0` | Tiny height above the play plane (along the tilted up-axis) where the current system's galaxy star is anchored (§6). Makes the galaxy star sit just over the sun so the crossfade is coincident. |
| `system_tilt_max_degrees` | float | `20.0` | Maximum random tilt magnitude for the per-system visual tilt (§5). `0.0` disables tilt. |
| `crossfade_duration` | float | `0.6` | Duration of the sun ↔ galaxy-star crossfade, in seconds. Must be ≤ `transition_duration`. |
| `container_drag_speed` | float | `1.0` | Translation speed when the player drags the container on its XZ plane. |
| `container_rotation_speed` | float | `0.005` | Yaw speed when the player rotates the container. |
| `container_zoom_speed` | float | `0.1` | Container Y-translation step per scroll notch (zoom feel). |
| `container_zoom_min` | float | `50.0` | Closest the container may sit below the fixed camera (Y clamp). |
| `container_zoom_max` | float | `10000.0` | Farthest the container may sit below the fixed camera (Y clamp). |
| `container_drag_damping` | float | `4.0` | Momentum decay rate (units = 1/seconds; higher = faster stop). Applied to translation and rotation independently after input ends. |

**Reused, do not duplicate:** `GameCamera.galaxy_entry_height` (map camera height + ascent target). Transition *timing* now lives in this config: `transition_duration` (speed) + `crossfade_duration` (fade) — `GameCamera` reads them from `world_cfg.galaxy_camera`; the old `GameCamera.galaxy_transition_duration` @export was removed so all transition tuning is in one place (`galaxy_camera_config.tres`).

> **Decision — `container_drag_damping` is a rate, not a duration.** The original draft was ambiguous ("momentum damping" vs "decelerates over N seconds"). It is an exponential decay rate applied as `velocity *= exp(-damping * delta)`.

---

## 5. Per-System Tilt

Each solar system has a fixed, deterministic visual tilt — a `Basis` derived purely from the system's identity. It is **visual only**: it tilts the *galaxy container backdrop*, never the play plane.

> **Hard constraint interaction.** Gameplay stays on the XZ plane at Y = 0. The tilt must **only** rotate `GalaxyContainer`. Ships, projectiles, and the solar system are never tilted. Do not apply the tilt to any gameplay node.

**Derivation (deterministic, no cross-system call):**

```
seed   = StarField.current_system.id          # SFStarRecord.id — stable per system
rng    = RandomNumberGenerator (seeded with `seed`)
axis   = rng-random unit vector on the XZ-ish hemisphere
angle  = rng.randf_range(0, deg_to_rad(system_tilt_max_degrees))
tilt   = Basis(axis, angle)
```

`GalaxyContainer` computes this itself from `StarField.current_system` — it must **not** reach into `SolarSystem` (cross-system boundary). `SolarSystem` requires no changes for this feature. Cache the basis; recompute only when `current_system` changes (the container already listens for `system_transition_complete`).

If `current_system` is null, tilt is `Basis.IDENTITY`.

> **Replaces** the original draft's `system_up`-read-from-`SolarSystem` plan, which would have required either an unimplemented property or a cross-system reference. Deterministic derivation gives the same per-system stability with no coupling.

---

## 6. Pilot-Mode Field — Follow-Camera + Per-System Tilt

> **Decision — world-pinned (Option B) ABANDONED; pilot uses follow-camera + tilt.**
> Option B was implemented and tested and does not work, for two reasons proven at
> runtime (see decisions_log 2026-06-06 addendum):
> 1. The galaxy billboard field is an **infinite skybox** — `galaxy_billboard.gdshader`
>    pins every star's depth to the far plane and keeps a constant *screen* size. A
>    skybox cannot show meaningful parallax and cannot be "pinned" to a world point.
> 2. Pinning the field over the sun (world origin) makes it a **compact clump**. The
>    player spawns ~5000 units from the sun; from there the clump projects off-screen
>    (measured: 0 of 1600 sampled billboards inside the viewport). The field no longer
>    surrounds the camera, so there is no backdrop.
>
> Therefore pilot mode uses a **camera-bound skybox** (the field translates with the
> camera on **all** axes, so it never drifts as the ship moves or zooms), **anchored on
> the current system's star** and tilted per-system.

**Pilot-mode transform** (`PILOT_LOCK`, recomputed each frame), with `B = tilt basis`
and `current_star_local = _scaled_pos(StarField.current_system)`:

```
anchor = B * (current_star_local + Vector3(0, pilot_offset_distance, 0))
container.global_transform = Transform3D(B, camera.global_position - anchor)
```

The container origin is `camera_position − constant`, so the field is **fully bound to the
camera** (XZ *and* Y). This is essential: binding only XZ leaves the field at a fixed Y and
the stars parallax/drift as the camera zooms (camera Y changes). Full binding makes it a
true skybox — verified: a billboard's screen position is identical at camera Y = 200 and
Y = 480 (0 px drift).

The offset places the **current system's galaxy star a tiny distance `pilot_offset_distance`
below the camera** (along the tilted up-axis), so:

- It reads at **screen centre** (the camera looks down its own axis at it) → the straight-up
  ascent leaves the camera directly above the current system, so the map **opens centred on
  you** (verified: ~0.25 px from screen centre at handoff), no separate handoff-centering.
- It stays a **constant, close distance below the camera at any zoom** (verified: 49.95 below
  at both heights), so the marker ring / close-detail read at a sensible size in map mode —
  the field rides up with the camera rather than parking far below it.
- The sun↔galaxy-star crossfade is **screen-coincident** when the camera is above the sun
  (both project to centre). Not 3D-coincident (the star sits below the camera, not on the
  play plane), but the fade is cosmetic so this reads fine.

> **Anchor offset is relative to the camera, not the sun's world position.** Pinning to the
> sun's world XZ would be pixel-exact for the crossfade but reintroduces the world-pin failure
> (field off-screen when far from the sun) and the zoom-drift. Camera-bound keeps the backdrop
> always visible and stable.

The current system's billboard is **hidden in pilot** (alpha 0 — the sun stands in) and
crossfades in with the marker during the transition (§10).

This pilot-mode transform runs only in the `PILOT_LOCK` state (§7). It stops the instant the transition begins.

---

## 7. Container State Machine

`GalaxyContainer` runs one of three states (replace the bare `_follow_camera` bool with an explicit state; keep `_follow_camera` semantics where other code reads it, or migrate callers):

| State | Who drives the transform | When |
|---|---|---|
| `PILOT_LOCK` | `GalaxyContainer._process()` — applies §6 follow-camera + tilt each frame | Pilot / tactical mode |
| `TRANSITION` | `GameCamera` tween — keeps the field following the camera (`pin_to_camera()`) on the way up; interpolates it back to the follow pose on the way down | During enter/exit ascent/descent |
| `MAP_FREE` | Player input (§11) + momentum | Galaxy map mode, after handoff |

The container's `_process` follow logic runs **only** in `PILOT_LOCK`. In `TRANSITION` the camera owns the motion; in `MAP_FREE` the navigation handler owns it.

---

## 8. Phase 1 — Current System Indicator

**Goal:** the current system's galaxy star can be identified and marked.

**Implement:**
- Create [`ui/galactic_map/CurrentSystemMarker.tscn`](../../ui/galactic_map/) — a flat ring `MeshInstance3D` (or distinct emissive override) clearly visible from camera height, on **render layer 2 (backdrop layer)** — see the rendering note below.
- Parent it to the current system's `GalaxyStar` node, or position it at `_scaled_pos(StarField.current_system)` within the container.
- Invisible in pilot mode; visible in galaxy map mode.
- The marker may reuse the existing `GalaxyStar.set_selected()` highlight rather than a separate node if that reads clearly — implementer's choice, documented in the decisions log.

**What to test:**
- [ ] Enter galaxy map mode → a visible ring appears on exactly one star.
- [ ] The marked star is the current system (verify by catalog position / color).
- [ ] Return to pilot mode → the marker is invisible.

---

## 9. Phase 2 — Pilot-Mode Follow + Tilt

**Goal:** in `PILOT_LOCK`, the field follows the camera (visible backdrop) with the per-system tilt applied (§6).

**Implement:**
- In `GalaxyContainer._process()`, when state is `PILOT_LOCK`, set `global_transform = Transform3D(B, camera.global_position)` every frame.
- Compute and cache the tilt basis per §5; recompute on `system_transition_complete` **and `system_loaded`** (the starting system only fires `system_loaded`).

**What to test:**
- [ ] In pilot mode the star field is visible all around (a backdrop), not a clump off-screen.
- [ ] The field is visibly tilted by the system tilt; a different system shows a different, stable tilt. (Magnitude scales with `system_tilt_max_degrees`; small systems may read subtle.)
- [ ] Changing `system_tilt_max_degrees` in the `.tres` takes effect with no code change.

---

## 10. Phase 3 — Enter Transition (Crossfade + Ascent)

**Goal:** modify the existing ascent so the field keeps following the camera up while the sun crossfades into its galaxy-map star (+ marker).

**Initiation:** existing path — player presses the galaxy map key; `game_mode_changed("pilot", "galaxy_map")` is emitted; `GameCamera._start_enter_galaxy_map()` runs. Set the container state to `TRANSITION` at the start.

**Ascent (modify existing tween in `_start_enter_galaxy_map`):**
- Keep the straight-up Y lerp to `galaxy_entry_height` over `transition_duration` (from config), XZ held. **Orientation is slerped from the pilot pose to straight-down** across the ascent so the handoff to the fixed top-down map camera has no rotation snap (the original "orientation held + snap at top" would pop a ~45° view rotation at altitude). The position still rises straight up.
- **Keep the field bound to the camera:** call `GalaxyContainer.pin_to_camera()` each tween step (inline, zero-lag — its own `_process` is suspended in `TRANSITION`). `pin_to_camera()` applies the §6 camera-bound anchor, so the field rides up with the camera and the current galaxy star stays a constant distance directly below it (screen centre) the whole way up.

**Crossfade (sun ↔ galaxy star + marker):**
- Runs in the **first `crossfade_duration` seconds** of the transition.
- **Sun fades out:** `StarBody.set_fade_alpha(1 → 0)` on every star in the `stars` group. The star owns its own corona/light/fire fade; `GalaxyContainer`/`GameCamera` must **not** poke its shader uniforms.
- **Galaxy star + marker fade in:** `GalaxyContainer.set_current_star_crossfade(0 → 1)` raises the current system's billboard alpha *and* the marker alpha. The §6 anchor keeps that galaxy star directly below the camera (screen centre), so when the camera is above the sun the swap is screen-coincident.
- Orchestrated by `GameCamera` (it owns the tween timeline, holds `_galaxy_container`, and reaches the stars via the `stars` group).
- The existing late hide of the *rest* of the solar system (planets, etc.) stays.

The crossfade is cosmetic. If the ship is far from the sun when the map opens, the sun may already be off-screen and the swap is only approximate; that is acceptable.

**What to test:**
- [ ] Pressing the map key starts the transition; the camera ascends to `galaxy_entry_height`.
- [ ] The field rides the camera up with no snap at frame one.
- [ ] The system tilt is preserved through the ascent; orientation eases to straight-down (no snap at the top).
- [ ] In the first `crossfade_duration` seconds the sun fades out and the marker fades in.
- [ ] Changing `galaxy_transition_duration` / `crossfade_duration` retunes timing with no code change.

---

## 11. Phase 4 — Handoff + Container Navigation

**Goal:** at the top of the ascent, detach and let the player move the container under a fixed top-down camera.

**Handoff — in `_finish_enter_galaxy_map()` (define the deferred "part two"), in this order:**
1. Set the camera to a fixed **straight-down** orientation (`rotation = Vector3(-PI/2, 0, 0)`). The camera does not move again until exit.
2. Call `_galaxy_container.activate_map_rendering()` (existing seam) — this sets the container out of `PILOT_LOCK` into `MAP_FREE`, shows `StarContainer`, and spawns close-detail stars. The container keeps its current `global_transform` (no move on handoff).
3. Show `CurrentSystemMarker`.
4. Show `GalaxyMapUI`.
5. Emit `galactic_map_toggled(true)` (§14).

`BillboardField.populate()` is **not** called here — billboards were populated at `_ready()` and are already live.

**Container navigation (`MAP_FREE`):** the camera is stationary; all input drives `GalaxyContainer.global_transform`.

| Input | Action |
|---|---|
| Left mouse drag | Translate the container on its XZ plane (`container_drag_speed`) |
| Right mouse drag | Yaw the container around world Y (`container_rotation_speed`) |
| Scroll wheel | Translate the container along world Y, clamped to `[container_zoom_min, container_zoom_max]` below the camera (`container_zoom_speed`) — zoom feel |

Movement has momentum: when input ends, translation and rotation velocities decay independently as `v *= exp(-container_drag_damping * delta)`. All values from `GalaxyMapCameraConfig`.

**What to test:**
- [ ] At the top of the ascent the camera is fixed and facing straight down.
- [ ] `StarContainer` becomes visible; close-detail stars spawn; no position pop on handoff.
- [ ] `CurrentSystemMarker` and `GalaxyMapUI` become visible; `galactic_map_toggled(true)` fires.
- [ ] Left drag slides stars; right drag rotates them; scroll moves them nearer/farther (clamped).
- [ ] Releasing input coasts and slows; `container_drag_speed` / `container_rotation_speed` / `container_drag_damping` retune with no code change.
- [ ] `populate()` is **not** re-called on handoff.

---

## 12. Phase 5 — Exit Transition (Reverse)

**Goal:** reverse cleanly back to pilot mode.

**Order of operations (in `_start_exit_galaxy_map()` / `_finish_exit_galaxy_map()`):**
1. `game_mode_changed("galaxy_map", "pilot")` (existing path).
2. Stop container navigation input; set container state to `TRANSITION`.
3. Hide `GalaxyMapUI` and `CurrentSystemMarker`; emit `galactic_map_toggled(false)`.
4. Tear down close-detail stars (existing exit code already hides `StarContainer` and clears mesh nodes).
5. Descend: keep the existing Y-down + XZ-back-above-ship **camera** tween over `galaxy_transition_duration`. In parallel, **interpolate the container from its current (player-navigated) pose to the live follow pose** — `c_from.interpolate_with(GalaxyContainer.get_pilot_lock_transform(), t)`, where `get_pilot_lock_transform()` is read **each frame** so it tracks the descending camera. At `t = 1` the container is exactly the follow pose, so `PILOT_LOCK` resumes with no pop regardless of where the player moved the field during `MAP_FREE`.
6. **Crossfade back** in the final `crossfade_duration` of the descent: sun fades in (`StarBody.set_fade_alpha(0 → 1)`) and the marker fades out (`set_current_star_crossfade(1 → 0)`); restore the solar system visibility (existing). No coincident star swap (§6).
7. At completion: restore camera to pilot orientation and `follow(player_ship)` (existing). Set container state to `PILOT_LOCK` so §6 resumes.

The pilot height and orientation come from `GameCamera`'s existing pilot config — do not hardcode.

**What to test:**
- [ ] Map key in galaxy map mode starts the return; camera descends and re-follows the ship.
- [ ] The container rides the camera down with no pop; pilot offset+tilt is re-established.
- [ ] Galaxy star fades out / sun fades in, coincident, near the end of the descent.
- [ ] Ship is controllable again afterward.
- [ ] Opening and closing the map ten times produces no cumulative drift, position error, or console error.

---

## 13. Removed and Deferred

**Removed (dormant focus-orbit / free-flight navigation in `GameCamera.gd`):** delete or disable `_process_focused`, `_process_unfocused`, `_orbit_offset`, `_focus_on_star`/`_unfocus`/`_cycle_focus`, the WASD/Q-E/orbit branches of `_galaxy_map_input` and `_galaxy_map_process`, and the `_galaxy_focused` / `_focus_*` / `_free_flight_*` state. Map-mode navigation is now container navigation (§11). Remove now-unused `GalaxyMapCameraConfig` free-flight/focus fields only if nothing else reads them — otherwise leave and note in the decisions log.

**Deferred — selection and warp (out of scope for this spec):** `select_star`, `get_active_selection`, `clear_selection`, `_is_reachable`, and `warp_destination_selected` stay as-is and are not wired into the new navigation here. **Open problem for the follow-up spec:** selection currently raycasts from the camera in `_galaxy_map_input` (`_try_select_or_focus` / `_try_warp_select`); with a now-fixed top-down camera and a moving container the raycast still works geometrically, but focusing no longer means orbiting. A follow-up spec must define how the player picks and confirms a warp destination in the fixed-camera / movable-container model. Until then the map is navigation-only. Leave the existing selection raycast handlers in place but inert, or guard them — do not silently delete them.

---

## 14. Signals

No new signals are required. Reconcile against the existing catalog:

| Signal | Use here |
|---|---|
| `game_mode_changed(old, new)` | Drives transition entry/exit (existing). |
| `galactic_map_toggled(open: bool)` | Emit `true` at handoff completion (§11), `false` at exit start (§12). This is the UI-facing signal; do not add `galaxy_map_transition_complete` / `pilot_mode_transition_complete`. |
| `system_transition_complete(system_id)` | Container already listens; use it to recompute the tilt basis and current-star cache (§5). |
| `warp_destination_selected(system_id)` | Untouched — deferred (§13). |

> If a future need arises for a precise "transition fully complete" hook beyond `galactic_map_toggled`, add it then with a named single emitter. The original draft's two new signals are not introduced.

---

## 15. Files to Create or Modify

| File | Action | What changes |
|---|---|---|
| [`ui/galactic_map/GalaxyContainer.gd`](../../ui/galactic_map/GalaxyContainer.gd) | Modify | State machine (§7); pilot offset+tilt (§6); tilt derivation (§5); delta-ride hook; marker show/hide; galaxy-star crossfade alpha. |
| [`gameplay/camera/GameCamera.gd`](../../gameplay/camera/GameCamera.gd) | Modify | Delta-ride during ascent/descent; define "part two" in `_finish_enter_galaxy_map` (fixed top-down, `activate_map_rendering`, UI/marker, `galactic_map_toggled`); crossfade orchestration; container navigation input + momentum; remove focus-orbit/free-flight (§13). |
| [`gameplay/world/Star.gd`](../../gameplay/world/Star.gd) (`StarBody`) | Modify | Add `set_fade_alpha(a: float)` owning the corona/light fade. |
| [`core/resources/GalaxyMapCameraConfig.gd`](../../core/resources/GalaxyMapCameraConfig.gd) | Modify | Add §4 exported properties. |
| [`data/galaxy_camera_config.tres`](../../data/galaxy_camera_config.tres) | Modify | Set defaults for the new `galaxy_camera` properties. (This is the resource `world_config.tres` references as `galaxy_camera`; `world_config.tres` itself needs no edit.) |
| [`ui/galactic_map/CurrentSystemMarker.tscn`](../../ui/galactic_map/) | Create | Ring/marker mesh on layer 1, toggled by mode. |

Do not create new autoloads. Do not reparent nodes. `GameEventBus` is at [`core/GameEventBus.gd`](../../core/GameEventBus.gd) — no new signals needed (§14).

---

## 15a. Rendering layers (discovered in testing)

Two cameras render the world: the gameplay camera (layer 1, `far = 4000`) and the
scene/backdrop camera (layer 2, `far = 2e6`, composited behind gameplay). Pick the
layer per node by how it renders:

- **`GalaxyBillboardField` → layer 1.** The billboards are an additive, **depth-pinned**
  skybox (`galaxy_billboard.gdshader` forces depth to the far plane), so the gameplay
  camera's `far = 4000` never clips them regardless of distance, and additive blend
  stays bright. Routing them through the backdrop subviewport would dim them (additive
  colour accumulates almost no alpha, so the `blend_mix` composite drops it). In the
  follow-camera model (§6) there are always near billboards, so they read as a backdrop.
- **`CurrentSystemMarker` and close-detail `GalaxyStar` meshes → layer 2.** These are
  ordinary (non-depth-pinned) geometry. In map mode the camera is fixed at
  `galaxy_entry_height` (500000) with the field far below it — on layer 1 they would be
  clipped by `far = 4000`. The scene camera (`far = 2e6`) renders them. They are opaque/
  emissive, so the backdrop composite keeps them visible. Selection still uses the
  `GalaxyStar` Area3D's physics `collision_layer` (1), independent of the visual layer.

(Original mistake during this work: assuming the *billboards* were far-plane-clipped and
moving them to layer 2. They were not — the shader pins depth; the real bug was the
world-pinned field projecting off-screen. See §6 and the decisions log.)

---

## 16. Constraints

- **Y = 0 for gameplay.** The per-system tilt rotates `GalaxyContainer` only. No gameplay node is ever tilted (§5).
- `GalaxyContainer` is never reparented — the state machine / `_follow_camera` mechanism stays (§7).
- `BillboardField.populate()` stays a single `_ready()` call; do not make it per-session.
- `GalaxyStar` positions use local `position`, never `global_position`.
- No balance-relevant literals in `.gd` files — all tunables in `GalaxyMapCameraConfig` (§4) or the reused camera `@export`s.
- The tilt basis is derived from `StarField.current_system.id` only — no cross-system reference to `SolarSystem`.
- The crossfade goes through `StarBody.set_fade_alpha()` — never poke the star's shader uniforms from another system.
- Selection/warp code is left intact but inert — not deleted (§13).

---

## 17. Success Criteria — Full Feature

- [ ] All per-phase criteria above pass.
- [ ] Pilot → galaxy map → pilot can be repeated ten times with no drift, position error, or console error.
- [ ] In pilot mode the current system's galaxy star is coincident with the sun and the field is tilted per system.
- [ ] The enter transition keeps the existing ascent and adds: delta-ride lock (no pop), straight-down map camera, sun↔star crossfade.
- [ ] In map mode the camera is stationary and the player moves/rotates/zooms the container with momentum.
- [ ] Focus-orbit / free-flight navigation is gone; selection/warp code remains intact but inert.
- [ ] All new config values are Inspector-editable in `world_config.tres` (`galaxy_camera`) and take effect without code changes.
- [ ] No new autoloads, no reparenting, no new signals; `galactic_map_toggled` carries map open/close.
- [ ] No hardcoded durations, heights, speeds, distances, or tilt magnitudes in `.gd` files.
