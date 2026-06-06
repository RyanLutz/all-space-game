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
| Pilot-mode container transform | Camera-locked, identity basis, no offset | Camera-tracked but **offset + tilted** so current star sits at the offset point |
| Per-system orientation | None | Deterministic random tilt (`Basis`), visual only |
| Ascent container lock | Snaps to `Transform3D(IDENTITY, cam_pos)` each frame | **Delta ride** — preserves the pilot offset+tilt while riding the camera up |
| Transition completion | Deferred — galaxy stays glued, no handoff | At top of ascent: detach (`activate_map_rendering()`), camera fixed top-down, player drives container |
| Map-mode navigation | Dormant focus-orbit / free-flight (camera moves) | Player moves the **container** under a stationary camera |
| Map-mode camera orientation | Held at ascent-start pose | **Straight down** (top-down) |
| Sun → galaxy-star handoff | Hard hide of solar system late in ascent | **Crossfade** (sun out / galaxy star in) at the coincident end of the transition |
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
| `pilot_offset_distance` | float | `50.0` | Height above the play plane where the offset point sits, in world units. Small — just enough to make the current system's galaxy star read as coincident with the sun. |
| `system_tilt_max_degrees` | float | `20.0` | Maximum random tilt magnitude for the per-system visual tilt (§5). `0.0` disables tilt. |
| `crossfade_duration` | float | `0.6` | Duration of the sun ↔ galaxy-star crossfade, in seconds. Must be ≤ `galaxy_transition_duration`. |
| `container_drag_speed` | float | `1.0` | Translation speed when the player drags the container on its XZ plane. |
| `container_rotation_speed` | float | `0.005` | Yaw speed when the player rotates the container. |
| `container_zoom_speed` | float | `0.1` | Container Y-translation step per scroll notch (zoom feel). |
| `container_zoom_min` | float | `50.0` | Closest the container may sit below the fixed camera (Y clamp). |
| `container_zoom_max` | float | `10000.0` | Farthest the container may sit below the fixed camera (Y clamp). |
| `container_drag_damping` | float | `4.0` | Momentum decay rate (units = 1/seconds; higher = faster stop). Applied to translation and rotation independently after input ends. |

**Reused, do not duplicate:** `GameCamera.galaxy_entry_height` (map camera height + ascent target) and `GameCamera.galaxy_transition_duration` (enter and exit durations).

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

## 6. The Offset Point and Pilot-Mode Lock

In pilot mode the container must be positioned and oriented so the current system's galaxy star appears at the **offset point**:

```
offset_point = Vector3(0, pilot_offset_distance, 0)
```

(The sun sits at the system origin; the offset point is just above it on the play plane normal. `pilot_offset_distance` from config.)

The current galaxy star's position inside the container is `current_star_local = _scaled_pos(StarField.current_system)` — constant for a given system.

**Pilot-mode transform**, recomputed each frame, with `B = tilt basis` (§5):

```
container.global_transform.basis  = B
container.global_transform.origin = offset_point - B * current_star_local
```

This pins the current galaxy star to `offset_point` in world space and orients the field by the system tilt. The container is rigid, so all other stars keep their relative positions; the field shifts as a whole.

> **Decision — Option B (world-pinned), locked.** The container is pinned so the current galaxy star holds a fixed world point over the sun, rather than riding the camera. Consequence: the background field drifts slightly as the ship moves — the current system's star stays anchored over the sun while the rest of the sky parallaxes. This is intentional: it makes the sun and its galaxy-star read as one object, which is what keeps the crossfade seamless. It **supersedes** the pre-existing camera-locked (no-parallax) pilot behavior. The offset is tiny relative to galaxy scale, so the drift is subtle; tune via `pilot_offset_distance`.
>
> The rejected alternative was a camera-XZ-anchored hybrid (no drift, but the current star only aligns with the sun when the ship is near it). If the world-pinned drift proves objectionable in motion, reverting to the hybrid is a behavior change that must go through the Deviation Protocol and a spec update — it is **not** a silent runtime toggle.

This pilot-mode transform runs only in the `PILOT_LOCK` state (§7). It stops the instant the transition begins.

---

## 7. Container State Machine

`GalaxyContainer` runs one of three states (replace the bare `_follow_camera` bool with an explicit state; keep `_follow_camera` semantics where other code reads it, or migrate callers):

| State | Who drives the transform | When |
|---|---|---|
| `PILOT_LOCK` | `GalaxyContainer._process()` — applies §6 offset+tilt each frame | Pilot / tactical mode |
| `TRANSITION` | `GameCamera` tween — rides the container by the camera's per-step delta (§9) | During enter/exit ascent/descent |
| `MAP_FREE` | Player input (§11) + momentum | Galaxy map mode, after handoff |

The container's `_process` follow logic runs **only** in `PILOT_LOCK`. In `TRANSITION` the camera owns the motion; in `MAP_FREE` the navigation handler owns it.

---

## 8. Phase 1 — Current System Indicator

**Goal:** the current system's galaxy star can be identified and marked.

**Implement:**
- Create [`ui/galactic_map/CurrentSystemMarker.tscn`](../../ui/galactic_map/) — a flat ring `MeshInstance3D` (or distinct emissive override) clearly visible from camera height, on render layer 1 (galaxy layer).
- Parent it to the current system's `GalaxyStar` node, or position it at `_scaled_pos(StarField.current_system)` within the container.
- Invisible in pilot mode; visible in galaxy map mode.
- The marker may reuse the existing `GalaxyStar.set_selected()` highlight rather than a separate node if that reads clearly — implementer's choice, documented in the decisions log.

**What to test:**
- [ ] Enter galaxy map mode → a visible ring appears on exactly one star.
- [ ] The marked star is the current system (verify by catalog position / color).
- [ ] Return to pilot mode → the marker is invisible.

---

## 9. Phase 2 — Pilot-Mode Offset + Tilt

**Goal:** in `PILOT_LOCK`, the container is positioned and oriented per §6 so the current galaxy star sits at the offset point with the system tilt applied.

**Implement:**
- In `GalaxyContainer._process()`, when state is `PILOT_LOCK`, apply the §6 transform every frame.
- Compute and cache the tilt basis per §5; recompute on `system_transition_complete`.
- Add a dev-only debug marker at `offset_point` in world space, visible only with the debug layer active, to confirm coincidence without entering the map.

**What to test:**
- [ ] In pilot mode the debug marker sits at `(0, pilot_offset_distance, 0)`.
- [ ] The current galaxy star (Phase 1) is coincident with the debug marker.
- [ ] As the ship moves, the container repositions each frame; the current star stays at the offset point; the field stays rigid (no internal star drift).
- [ ] The field is visibly tilted by the system tilt; a different system shows a different, stable tilt.
- [ ] Changing `pilot_offset_distance` or `system_tilt_max_degrees` in the `.tres` takes effect with no code change.

---

## 10. Phase 3 — Enter Transition (Crossfade + Ascent)

**Goal:** modify the existing ascent so the container preserves its pilot offset+tilt while riding the camera, and the sun crossfades into the galaxy star.

**Initiation:** existing path — player presses the galaxy map key; `game_mode_changed("pilot", "galaxy_map")` is emitted; `GameCamera._start_enter_galaxy_map()` runs. Set the container state to `TRANSITION` at the start.

**Ascent (modify existing tween in `_start_enter_galaxy_map`):**
- Keep the straight-up Y lerp to `galaxy_entry_height` over `galaxy_transition_duration`, XZ and orientation held.
- **Change the container lock from snap to delta ride.** Instead of `container.global_transform = Transform3D(IDENTITY, camera.global_position)`, apply the camera's per-step position delta to the container origin:
  `container.global_transform.origin += camera_position_delta` (basis unchanged). This preserves the §6 offset+tilt established in pilot mode — the field rides the camera up with no snap/pop.

**Crossfade (new):**
- Runs in the **first `crossfade_duration` seconds** of the transition, while the camera is still low and the galaxy star is coincident with the sun.
- **Sun fades out:** call `StarBody.set_fade_alpha(1 → 0)` on the primary star over `crossfade_duration`. Add `set_fade_alpha(a: float)` to `StarBody` if absent — it owns its own corona/light fade internally. `GalaxyContainer`/`GameCamera` must **not** poke `StarBody` shader uniforms directly.
- **Galaxy star fades in:** the current star's billboard alpha via `GalaxyBillboardField.set_instance_alpha(id, 0 → 1)`, plus the `CurrentSystemMarker` alpha.
- Orchestrated by `GameCamera` (it owns the tween timeline, already holds `_galaxy_container`, and already accesses the solar system via the `solar_systems` group).
- The existing late hide of the *rest* of the solar system (planets, etc.) may stay; the **star** is handled by the crossfade, not the hard hide.

The crossfade is cosmetic — it only needs to look non-jarring while the bodies are coincident. If the ship is far from the sun when the map opens, the sun may be off-screen; that is acceptable.

**What to test:**
- [ ] Pressing the map key starts the transition; the camera ascends to `galaxy_entry_height`.
- [ ] The field rides the camera up with no snap at frame one and no parallax pop.
- [ ] The system tilt is preserved through the ascent.
- [ ] In the first `crossfade_duration` seconds the sun fades out and the galaxy star fades in, coincident, no jarring jump.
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
5. Descend: keep the existing Y-down + XZ-back-above-ship tween over `galaxy_transition_duration`; ride the container by camera delta (same delta-ride as §10, reversed).
6. **Crossfade back** in the final `crossfade_duration` of the descent (camera low again, bodies coincident): galaxy star fades out, sun fades in (`StarBody.set_fade_alpha(0 → 1)`); restore the solar system visibility (existing).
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
| [`data/world_config.tres`](../../data/world_config.tres) | Modify | Set defaults for the new `galaxy_camera` properties. |
| [`ui/galactic_map/CurrentSystemMarker.tscn`](../../ui/galactic_map/) | Create | Ring/marker mesh on layer 1, toggled by mode. |

Do not create new autoloads. Do not reparent nodes. `GameEventBus` is at [`core/GameEventBus.gd`](../../core/GameEventBus.gd) — no new signals needed (§14).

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
