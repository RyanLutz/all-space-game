# Feature Spec — Pilot ↔ Galaxy Map Transition
*All Space · Tier 3 · Feature Implementation*

> **As built (rewritten 2026-11-28, R3, C-3 / C-9).** Q3 (2026-11-26, user decision,
> `docs/plan/pre_merge_polish.md` §2): the galaxy map opens and closes **instantly**. The camera
> ascent / descent, the sun ↔ galaxy-star crossfade over time, the container `TRANSITION` state,
> `Star.gd` / `StarBody` and `SolarSystem` are gone. Star selection and the jump confirm are built
> (`system-galaxy_map.md §11`). Pilot ↔ Tactical keeps its zoom transition (system-camera.md).

---

## 1. Overview

This spec covers:

1. **Map-mode navigation model.** In galaxy map mode the camera is **stationary** (straight down at
   `galaxy_entry_height`) and the `GalaxyContainer` moves. The player drags, rotates and zooms the
   container (§11).
2. **Pilot-mode container pose + per-system tilt.** In Pilot and Tactical the container is bound to
   the camera (a skybox), anchored on the current system's galaxy star, and tilted by a
   deterministic per-system basis (§5, §6).
3. **The switch between the two**, which is instant (§10, §12).

`GalaxyContainer` is never reparented; it sets its own `global_transform` (`PILOT_LOCK`) or
the camera's input moves it (`MAP_FREE`).

---

## 4. New Config Values

These are in [`GalaxyMapCameraConfig`](../../core/resources/GalaxyMapCameraConfig.gd) and `data/galaxy_camera_config.tres` (`world_cfg.galaxy_camera`).

| Property | Type | Default | Purpose |
|---|---|---|---|
| `pilot_offset_distance` | float | `50.0` | Distance below the camera (along the tilted up-axis) where the current system's galaxy star is anchored (§6), so it reads at screen centre. |
| `system_tilt_max_degrees` | float | `20.0` | Maximum random tilt magnitude for the per-system visual tilt (§5). `0.0` disables tilt. |
| `container_drag_speed` | float | `1.0` | Translation speed when the player drags the container on its XZ plane. |
| `container_rotation_speed` | float | `0.005` | Yaw speed when the player rotates the container. |
| `container_zoom_speed` | float | `0.1` | Container Y-translation step per scroll notch (zoom feel). |
| `container_zoom_min` | float | `50.0` | Closest the container may sit below the fixed camera (Y clamp). |
| `container_zoom_max` | float | `10000.0` | Farthest the container may sit below the fixed camera (Y clamp). |
| `container_drag_damping` | float | `4.0` | Momentum decay rate (units = 1/seconds; higher = faster stop). Applied to translation and rotation independently after input ends. |
| `route_width` | float | `0.004` | Width of the route line to a selected reachable star (Q5, `system-galaxy_map.md §11`). |

**Reused, do not duplicate:** `GameCamera.galaxy_entry_height` (map camera height). `transition_duration` and `crossfade_duration` were removed in Q3 (the switch is instant).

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

`GalaxyContainer` computes this itself from `StarField.current_system` (no cross-system call).
The basis is cached and recomputed on `shown_location_changed` (the current system may have
changed after a warp or jump).

If `current_system` is null, tilt is `Basis.IDENTITY`.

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

- It reads at **screen centre** (the camera looks down its own axis at it), so the map **opens
  centred on you** (the open places the field at this pose for the map camera, §10).
- It stays a **constant, close distance below the camera at any zoom** (verified: 49.95 below
  at both heights), so the marker ring / close-detail read at a sensible size in map mode —
  the field rides up with the camera rather than parking far below it.

> **Anchor offset is relative to the camera, not the sun's world position.** Pinning to the
> sun's world XZ would be pixel-exact for the crossfade but reintroduces the world-pin failure
> (field off-screen when far from the sun) and the zoom-drift. Camera-bound keeps the backdrop
> always visible and stable.

The current system's billboard and the marker are **hidden in pilot** (alpha 0 — the location
backdrop's star body stands in) and shown on open (`set_current_star_crossfade(1)`, §10).

This pilot-mode transform runs only in the `PILOT_LOCK` state (§7).

---

## 7. Container State Machine

`GalaxyContainer` runs one of two states:

| State | Who drives the transform | When |
|---|---|---|
| `PILOT_LOCK` | `GalaxyContainer._process()` — applies §6 follow-camera + tilt each frame | Pilot / tactical mode |
| `MAP_FREE` | Player input (§11) + momentum | Galaxy map mode |

The container's `_process` follow logic runs **only** in `PILOT_LOCK`; in `MAP_FREE` the navigation handler owns it. (The `TRANSITION` state was removed in Q3: the switch is instant.)

---

## 8. Current System Indicator

`ui/galactic_map/CurrentSystemMarker.tscn` — a ring `MeshInstance3D` on **visual layer 2** (§15a),
a child of the container at `_scaled_pos(StarField.current_system)`. It is hidden in pilot mode
(alpha 0) and shown in galaxy map mode; it moves on `shown_location_changed`.

**What to test:**
- [ ] Enter galaxy map mode → a visible ring appears on exactly one star, the current system.
- [ ] Return to pilot mode → the marker is invisible.

---

## 9. Pilot-Mode Follow + Tilt

In `PILOT_LOCK`, `GalaxyContainer._process()` sets the §6 transform every frame. The tilt basis
(§5) is recomputed on `shown_location_changed`.

**What to test:**
- [ ] In pilot mode the star field is visible all around (a backdrop), not a clump off-screen.
- [ ] The field is visibly tilted by the system tilt; a different system shows a different, stable tilt.
- [ ] Changing `system_tilt_max_degrees` in the `.tres` takes effect with no code change.

---

## 10. Phase 3 — Enter (instant, Q3)

`game_mode_changed(*, "galaxy_map")` → `GameCamera._enter_galaxy_map()`, all in one frame:
1. `release()` the ship; from Tactical, Tactical is left (the map always returns to Pilot).
2. Camera to `galaxy_entry_height` above its current XZ, straight down.
3. Hide the location backdrop (`backdrop` registry entries) and fade its lights out (`LocationBackdrop.set_fade_alpha(0)`).
4. `GalaxyContainer.activate_map_rendering()`: places the field at the §6 pose for the new camera
   pose, enters `MAP_FREE`, shows the close-detail tier, shows the current star + marker
   (`set_current_star_crossfade(1)`).
5. Container zoom limits (`container_zoom_min` / `max`); emit `galactic_map_toggled(true)`.

**What to test:**
- [ ] M opens the galaxy map in the same frame, on the current system, with the marker shown.
- [ ] Ship input stops; star hover and selection work at once.

---

## 11. Container Navigation (`MAP_FREE`)

The camera is stationary; all input drives `GalaxyContainer.global_transform`
(`GameCamera._galaxy_map_input` / `_galaxy_map_process`). `BillboardField.populate()` is not
called on open — billboards were populated at `_ready()`.

| Input | Action |
|---|---|
| Left mouse drag (past 20 px) | Translate the container on its XZ plane (`container_drag_speed`) |
| Right mouse drag | Yaw the container around the vertical axis through screen centre (`container_rotation_speed`) |
| Scroll wheel | Translate the container along world Y, clamped to `[container_zoom_min, container_zoom_max]` below the camera (`container_zoom_speed`) |

Movement has momentum: when input ends, translation and rotation velocities decay independently
as `v *= exp(-container_drag_damping * delta)`. A left click (under 20 px of drag) selects a star
(`system-galaxy_map.md §11`).

**What to test:**
- [ ] Left drag slides stars; right drag rotates them; scroll moves them nearer/farther (clamped).
- [ ] Releasing input coasts and slows; the speed and damping values retune with no code change.

---

## 12. Phase 5 — Exit (instant, Q3)

`game_mode_changed("galaxy_map", *)` → `GameCamera._exit_galaxy_map()`, all in one frame:
1. Clear map input state (drag, momentum, hover, selection); emit `galactic_map_toggled(false)`.
2. Show the location backdrop again; lights back to full (`set_fade_alpha(1)`).
3. Pilot zoom limits and the stored Pilot height (`system-camera.md` Zoom per mode; `default_zoom_height_pilot` the first time); `follow(player_ship)` with a snap (no spring
   across the jump); pilot tilt.
4. `GalaxyContainer.set_state_pilot_lock()`: §6 follow pose, current star + marker hidden
   (`GalaxyContainer` also tears down the close-detail tier on the mode change).

**What to test:**
- [ ] M / Esc closes the map in the same frame; the camera is over the ship at pilot zoom.
- [ ] Ship is controllable at once; the backdrop and star lights are back.
- [ ] Opening and closing the map ten times produces no drift or console error.

---

## 13. Removed

- Focus-orbit / free-flight navigation in `GameCamera.gd` (removed). The free-flight / focus fields
  of `GalaxyMapCameraConfig` (`camera_rotation_speed`, `cluster_view_*`, `free_flight_*`, `pan_speed`,
  `focus_*`) are still declared but nothing reads them.
- The ascent / descent, the crossfade over time and the `TRANSITION` state (Q3).

Selection and the jump confirm are built (C-9): click selects, a second click on the selected
reachable star emits `warp_destination_selected` (`system-galaxy_map.md §11`).

---

## 14. Signals

| Signal | Use here |
|---|---|
| `game_mode_changed(old, new)` | Drives open / close. |
| `galactic_map_toggled(open: bool)` | `GameCamera` emits `true` on open (§10), `false` on close (§12). No listener yet. |
| `shown_location_changed(location_id)` | Container recomputes the current system, tilt and marker (§5, §8). |
| `warp_destination_selected(system_id)` | Jump confirm (`system-galaxy_map.md §11`). |

---

## 15. Files

| File | Role |
|---|---|
| [`ui/galactic_map/GalaxyContainer.gd`](../../ui/galactic_map/GalaxyContainer.gd) | State machine (§7); pilot pose + tilt (§5, §6); marker; current-star alpha; route line |
| [`gameplay/camera/GameCamera.gd`](../../gameplay/camera/GameCamera.gd) | Instant open / close (§10, §12); container navigation input + momentum (§11); selection |
| [`gameplay/world/LocationBackdrop.gd`](../../gameplay/world/LocationBackdrop.gd) | `set_fade_alpha(a)` for the location star lights |
| [`core/resources/GalaxyMapCameraConfig.gd`](../../core/resources/GalaxyMapCameraConfig.gd), [`data/galaxy_camera_config.tres`](../../data/galaxy_camera_config.tres) | §4 values |
| [`ui/galactic_map/CurrentSystemMarker.tscn`](../../ui/galactic_map/CurrentSystemMarker.tscn) | Marker mesh, visual layer 2 |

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
- `GalaxyContainer` is never reparented (§7).
- `BillboardField.populate()` stays a single `_ready()` call; do not make it per-session.
- `GalaxyStar` positions use local `position`, never `global_position`.
- No balance-relevant literals in `.gd` files — all tunables in `GalaxyMapCameraConfig` (§4) or the camera `@export`s.
- The tilt basis is derived from `StarField.current_system.id` only.
- The star light fade goes through `LocationBackdrop.set_fade_alpha()` — never poke its lights from another system.

---

## 17. Success Criteria — Full Feature

- [ ] All per-section criteria above pass.
- [ ] Pilot → galaxy map → pilot can be repeated ten times with no drift, position error, or console error.
- [ ] In pilot mode the field is bound to the camera, anchored on the current system and tilted per system.
- [ ] Open and close are instant (one frame).
- [ ] In map mode the camera is stationary and the player moves/rotates/zooms the container with momentum.
- [ ] All config values are Inspector-editable (`galaxy_camera_config.tres`) and take effect without code changes.
