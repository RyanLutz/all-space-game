# Cross-Cutting Spec Compliance Review

**Review Date:** 2026-05-16  
**Scope:** All 17 spec files + 9 key implementation files  
**Reviewer:** Code Review Agent  

---

## 1. Global Compliance Issues

### G1. `Vector2` Used for World-Space Distance Calculations (Multiple Systems)

**Violation:** `Vector2` is banned for any world-space position or velocity value per Core Spec §6 and Skill Rules. Despite this, five gameplay systems use `Vector2(..., ...)` to compute flat XZ distances:

| File | Line | Usage |
|---|---|---|
| `gameplay/world/Star.gd` | 97–103 | `Vector2(global_position.x, global_position.z)` for exclusion-zone distance |
| `gameplay/world/WarpDrive.gd` | 305 | `Vector2(...)` for flat distance check |
| `gameplay/world/SolarSystem.gd` | 187 | `Vector2(abs_pos.x, abs_pos.z).length()` for belt context |
| `gameplay/world/OriginShifter.gd` | 39 | `Vector2(_player.global_position.x, ...)` for shift check |
| `gameplay/fleet_command/TacticalInputHandler.gd` | 156 | `Vector2(destination.x - ...)` for move distance |

**Impact:** Medium — these are temporary values, but the spec is unambiguous: *"Vector2 is banned for any world-space position or velocity value."* The canonical replacement is `Vector3.distance_to()` (Y is always 0, so the result is identical).

**Fix:** Replace all with `Vector3.distance_to()` on the original vectors, or compute `sqrt(dx*dx + dz*dz)` inline.

---

### G2. GameEventBus Signal Name Mismatch — `star_exclusion_entered` vs `exclusion_zone_entered`

**Violation:** `core/GameEventBus.gd` defines `star_exclusion_entered(star_id: int, ship_id: int)` (line 39), but the authoritative GameEventBus Signal Contract (updated 2026-05-14) and Solar System spec both mandate `exclusion_zone_entered(ship: Node, star_index: int)`. The signature and name are both wrong.

**Impact:** High — any listener expecting the spec-compliant signal will never fire. `Star.gd` likely emits the outdated signal, so the entire exclusion-zone event pipeline is disconnected from spec-compliant consumers.

**Fix:** Rename the signal in `GameEventBus.gd`, update `Star.gd` emitter, and audit all listeners.

---

### G3. Missing PerformanceMonitor Count Metrics

**Violation:** The canonical metric table (Core Spec §10) requires these counts, but they are never set in the implementation:

| Metric | Canonical Name | Where It Should Be Set | Status |
|---|---|---|---|
| Active AI ships | `AIController.active_count` | `AIController._ready()` / `_exit_tree()` or spawner | **Missing** |
| Active physics bodies | `Physics.active_bodies` | Scene manager or `SpaceBody` base class | **Missing** |

`GameBootstrap` registers custom monitors for both (`AllSpace/ai_ships_active`, `AllSpace/physics_bodies` is absent entirely), but no code calls `_perf.set_count(...)` for `AIController.active_count`. `Ships.active_count` *is* set in `Ship.gd` correctly.

**Fix:** Add `_active_ai_count` static var to `AIController` (mirroring `Ship._active_ship_count`) and set it in `_ready()`/`_exit_tree()` or in the AI spawner. Add `Physics.active_bodies` tracking in `SpaceBody` or a scene-manager loop.

---

### G4. ChunkStreamer Registers Custom Monitors Locally

**Violation:** `ChunkStreamer.gd` lines 43–48 call `Performance.add_custom_monitor(...)` inside its own `_ready()`. The PerformanceMonitor spec explicitly states: *"Godot-facing Performance.add_custom_monitor registrations are owned by GameBootstrap._register_custom_monitors() to avoid duplicate-registration errors when multiple instances of a system exist."*

**Impact:** Low at current scale (only one ChunkStreamer instance), but violates the centralization contract and risks duplication if ChunkStreamer is ever reinstantiated.

**Fix:** Move the three monitor registrations to `GameBootstrap._register_custom_monitors()`.

---

### G5. Camera Implementation Deviates from Camera Spec

**Violation:** `GameCamera.gd` has three significant deviations from `feature_spec-camera_system.md`:

1. **No cursor offset.** The spec mandates a cursor-direction offset that leads the view toward the aim point (`max_cursor_offset`, scaled by zoom). `GameCamera._compute_desired_position()` contains the comment `# No cursor offset - fixed position relative to target` and omits the entire cursor-lead algorithm.

2. **Variable tilt angle during zoom.** The spec says: *"The tunable angle remains fixed during zoom; only height changes."* `GameCamera._get_tilt_for_height()` lerps tilt from 45° to 90° based on `_current_height`, directly contradicting the fixed-angle rule.

3. **Missing `camera_angle` @export.** The spec defines `@export var camera_angle: float = 25.0`. GameCamera has no such property; it uses `_get_tilt_for_height()` instead.

**Impact:** High — the camera feel is materially different from what was specced. The missing cursor offset removes a key Pilot-mode feature.

**Fix:** Implement `_compute_desired_position()` per the spec's cursor-offset algorithm. Replace `_get_tilt_for_height()` with a fixed `camera_angle` export (or load from JSON). Set default to 25°.

---

### G6. Hardcoded Tunable Values in ProjectileManager.cs

**Violation:** Core Spec Rule 1: *"No hardcoded values. Anything tunable belongs in JSON."* `ProjectileManager.cs` has:

- `DumbPoolCapacity = 1024`
- `DebugMeshCount = 128`
- `ProjectileRenderRadius = 1.5f`
- Projectile material colors (`Color(1.0f, 0.85f, 0.3f)`, etc.)

These are not loaded from any JSON file. The Weapons & Projectiles spec says *"All weapon stats in weapon.json — no recompile for balance passes"* but these are engine/pool tunables, not weapon stats.

**Impact:** Low — these are engine constants, but they are still tunable values that require a recompile to change.

**Fix:** Add a `projectile_engine.json` under `/data/` or extend `world_config.json` with a `projectiles` block.

---

### G7. `Navigation.update` Metric Still Referenced in Spec Ecosystem

**Violation:** `feature_spec-nav_controller.md` is marked deprecated, and `feature_spec-ai_flight_refactor.md` says the `Navigation.update` metric is retired. However, `feature_spec-fleet_command.md` still references `NavigationController` in its Responsibility Split table (line 94: "Destination → ship input | NavigationController") and in signal flow diagrams. The Fleet Command spec was not updated after the refactor.

**Impact:** Medium — future implementers may be confused about which system owns flight routing.

**Fix:** Update `feature_spec-fleet_command.md` to replace all `NavigationController` references with `AIController`.

---

### G8. Y=0 Enforcement Missing for `linear_velocity.y`

**Violation:** Core Spec §6: *"All velocities are Vector3 with velocity.y = 0 at all times for ships and projectiles. Enforce this explicitly after every physics update."* `SpaceBody.enforce_play_plane()` only checks `global_position.y`, not `linear_velocity.y`. While Jolt's `axis_lock_linear_y = true` should prevent Y velocity, the spec demands explicit enforcement as a backstop.

**Impact:** Low — Jolt axis locks handle this in practice, but the belt-and-suspenders backstop is missing.

**Fix:** Add `if absf(linear_velocity.y) > 0.0001: linear_velocity.y = 0.0` to `enforce_play_plane()`.

---

### G9. Extra / Undocumented GameEventBus Signal

**Violation:** `GameEventBus.gd` defines `galactic_map_toggled(open: bool)` (line 45). This signal is **not present** in the authoritative GameEventBus Signal Contract spec. Adding signals without documenting them creates invisible dependencies.

**Impact:** Low — the signal may have no listeners, but undocumented signals violate the bus contract.

**Fix:** Either add it to the spec with emitter/listener documentation, or remove it if unused.

---

### G10. GameCamera Tunables Are `@export` Not JSON

**Violation:** Core Spec Rule 1: *"Anything tunable belongs in JSON."* GameCamera has extensive `@export` tunables (`height_min`, `height_max`, `smoothing_speed`, `tactical_height`, `pan_speed`, etc.). The Camera spec shows them as `@export` and says they are *"tunable in editor"*, which is a permitted deviation from the core JSON rule for scene-specific visual tuning, but it creates inconsistency with the hard constraint.

**Impact:** Low — camera values are scene-specific and `@export` is appropriate, but the core spec doesn't grant exceptions.

**Fix:** Load camera defaults from `data/world_config.json` (the galaxy_map block already lives there) and apply them in `_ready()`, keeping `@export` as overrides.

---

## 2. Spec-to-Implementation Matrix

| Spec | Implementation Status | Notes |
|---|---|---|
| `core_spec.md` | **Partial** | Architecture rules followed; Y=0 backstop incomplete; Vector2 ban violated |
| `feature_spec-performance_monitor.md` | **Partial** | PM service correct; missing `AIController.active_count` and `Physics.active_bodies`; ChunkStreamer local registrations |
| `feature_spec-physics_and_movement.md` | **Partial** | Physics layer correct; assisted steering and thruster allocation match spec; missing explicit velocity.y zeroing |
| `feature_spec-ship_system.md` | **Partial** | One Ship.tscn rule followed in gameplay; Ship Viewer spec contradicts it |
| `feature_spec-weapons_and_projectiles.md` | **Partial** | ProjectileManager.cs correct; hardcoded pool/material values; GuidedProjectilePool not in key files |
| `feature_spec-camera_system.md` | **Partial** | Spring follow and zoom work; **missing cursor offset**; **variable tilt violates fixed-angle rule** |
| `feature_spec-ai_patrol_behavior.md` | **Partial** | State machine matches; flight logic folded into AIController correctly; detection uses Area3D |
| `feature_spec-ai_flight_refactor.md` | **Mostly Full** | NavigationController deleted; AIController owns flight; metric retired; ShipFactory not verified |
| `feature_spec-nav_controller.md` | **N/A — Superseded** | Marked deprecated; no implementation found |
| `feature_spec-chunk_streamer.md` | **Mostly Full** | Chunk loading, deterministic seed, asteroid population match; local monitor registration |
| `feature_spec-fleet_command.md` | **Not Found** | Fleet command system files not in key read list; spec has stale NavigationController refs |
| `feature_spec-game_event_bus_signals.md` | **Partial** | Signal definitions mostly match; `star_exclusion_entered` outdated; `galactic_map_toggled` undocumented |
| `feature_spec-galaxy_map.md` | **Partial** | Galaxy map code in GameCamera; GameCamera implements galaxy controls; `GalaxyContainer` not in key files |
| `feature_spec-solar_system.md` | **Partial** | Star, SolarSystem, OriginShifter referenced by ChunkStreamer and GameCamera; not directly reviewed |
| `feature_spec-ui_design.md` | **Not Found** | UI files exist (PilotHUD, TacticalHUD, etc.) but were not in key read list; UITokens.gd exists |
| `feature_spec-combat_vfx.md` | **Partial** | VFXManager registered in GameBootstrap; MuzzleFlashPlayer, BeamRenderer not in key read list |
| `feature_spec-ship_viewer.md` | **Partial** | Dev tool exists; contradicts One Ship.tscn rule |

---

## 3. Inter-Spec Conflicts

### C1. Ship System "One Ship.tscn" vs Ship Viewer Per-Ship Scenes

- **Ship System Spec §2:** *"One `Ship.tscn` for every ship type — configuration at spawn time from data."*
- **Ship Viewer Spec §5:** Requires each ship JSON to have a `scene_path` pointing to an individual `.tscn` file (e.g. `viper_mk1.tscn`).

**Resolution needed:** Ship Viewer is a dev tool, but it institutionalizes per-ship scene files that the main game architecture explicitly forbids. The viewer should instantiate `Ship.tscn` and configure it via `ShipFactory`, or the One Ship.tscn rule needs a documented exception for dev tools.

---

### C2. Fleet Command Spec Stale NavigationController References

- **AI Flight Refactor Spec §7:** Lists `feature_spec-fleet_command.md` as a file to modify — *"update flight-routing description."*
- **Fleet Command Spec §4.6:** Still says *"NavigationController listens and sets the destination"* for formation following.

**Resolution needed:** Update Fleet Command spec to replace all `NavigationController` references with `AIController`.

---

### C3. Core "All JSON" Rule vs Camera `@export` Tunables

- **Core Spec Rule 1:** *"Anything tunable belongs in JSON."*
- **Camera Spec §Core Properties:** Shows camera tunables as `@export var` with the note *"tunable in editor."*

**Resolution needed:** Either grant Camera a documented exception (scene-specific visual tuning is appropriately `@export`), or move defaults to `world_config.json` and load them at runtime.

---

### C4. Camera Spec Fixed Angle vs GameCamera Variable Tilt

- **Camera Spec:** *"The tunable angle remains fixed during zoom; only height changes."*
- **GameCamera Implementation:** `_get_tilt_for_height()` varies tilt from 45° to 90° dynamically.

**Resolution needed:** The implementation intentionally uses a top-down transition (45°→90°). The spec should be updated to reflect this design change, or the implementation should be reverted to fixed-angle.

---

## 4. Architecture Violations

| Hard Constraint | Status | Evidence |
|---|---|---|
| **No 2D physics nodes** | ✅ Pass | No `CharacterBody2D`, `RigidBody2D`, `Area2D`, `Camera2D`, `Node2D` found in `.gd` files |
| **`Vector2` banned for world-space** | ❌ Fail | `Star.gd`, `WarpDrive.gd`, `SolarSystem.gd`, `OriginShifter.gd`, `TacticalInputHandler.gd` |
| **Y = 0 enforced after physics** | ⚠️ Partial | `position.y` enforced in `SpaceBody.enforce_play_plane()`; `velocity.y` not explicitly zeroed |
| **Yaw only (rotation.x/z = 0)** | ✅ Pass | Axis locks in Jolt; no direct rotation.x/z writes found |
| **Ship forward = `-transform.basis.z`** | ✅ Pass | Used consistently in Ship.gd, SpaceBody.gd, AIController.gd |
| **Mouse-to-world via ray-plane** | ✅ Pass | `GameCamera.get_cursor_world_position()` uses `Plane(Vector3.UP, 0.0)` |
| **GameCamera never child of ship** | ✅ Pass | GameCamera is root-level sibling in Main.tscn architecture |
| **One Ship.tscn** | ✅ Pass (gameplay) | ShipFactory uses shared `Ship.tscn`; Ship Viewer dev tool is the exception |
| **C# only for ProjectileManager** | ✅ Pass | Only `.cs` files: `ProjectileManager.cs` and `ServiceLocator.cs` |
| **No direct cross-system refs** | ⚠️ Partial | AIController accesses `WarpDrive` via `get_node_or_null("WarpDrive")` on parent ship (same entity, arguably acceptable) |
| **GameEventBus for cross-system** | ✅ Pass | All cross-system comms go through bus; no `get_node()` across system boundaries observed |
| **PerformanceMonitor required** | ⚠️ Partial | Most systems instrumented; missing `AIController.active_count`, `Physics.active_bodies` counts |
| **No hardcoded tunables** | ⚠️ Partial | ProjectileManager pool/colors hardcoded; Camera values are `@export` |

---

## 5. Recommendations

### P1 — Fix GameEventBus Signal Mismatch (High Priority)
- Rename `star_exclusion_entered` → `exclusion_zone_entered` in `GameEventBus.gd`
- Update `Star.gd` emitter signature to `(ship: Node, star_index: int)`
- Audit all listeners for the old signal

### P2 — Implement Camera Cursor Offset (High Priority)
- Add `max_cursor_offset` and cursor-world computation to `GameCamera._compute_desired_position()` per Camera Spec §Key Algorithms
- Decide: either restore fixed `camera_angle` (25° default) or update Camera Spec to match the variable-tilt design

### P3 — Add Missing PerformanceMonitor Counts (Medium Priority)
- `AIController.active_count`: track active AIControllers with a static counter in `_ready()` / `_exit_tree()`
- `Physics.active_bodies`: track in `SpaceBody` `_ready()` / `_exit_tree()` or via `get_tree().get_nodes_in_group("physics_bodies").size()` in a manager loop

### P4 — Eliminate Vector2 from World-Space Calculations (Medium Priority)
- Replace all `Vector2(x, z)` distance shortcuts with `Vector3.distance_to()` or inline `sqrt(dx*dx + dz*dz)`
- Files: `Star.gd`, `WarpDrive.gd`, `SolarSystem.gd`, `OriginShifter.gd`, `TacticalInputHandler.gd`

### P5 — Centralize Performance Monitor Registrations (Medium Priority)
- Move ChunkStreamer's `Performance.add_custom_monitor` calls into `GameBootstrap._register_custom_monitors()`
- Add the VFX and Solar System metrics there as well if they aren't already

### P6 — Update Stale Spec References (Medium Priority)
- Update `feature_spec-fleet_command.md` to replace `NavigationController` with `AIController`
- Update `feature_spec-camera_system.md` to reflect actual variable-tilt behavior, or fix implementation

### P7 — Remove or Document Extra Bus Signal (Low Priority)
- Either add `galactic_map_toggled` to GameEventBus Signal Contract spec, or remove it from `GameEventBus.gd` if unused

### P8 — Add Velocity.Y Backstop (Low Priority)
- Extend `SpaceBody.enforce_play_plane()` to also zero `linear_velocity.y` if non-negligible

### P9 — Move ProjectileManager Tunables to JSON (Low Priority)
- Add `data/projectile_engine.json` or extend `world_config.json` with `DumbPoolCapacity`, `DebugMeshCount`, `ProjectileRenderRadius`, and default material colors

### P10 — Reconcile Ship Viewer with One Ship.tscn Rule (Low Priority)
- Modify Ship Viewer to instantiate `Ship.tscn` and configure via `ShipFactory.spawn_ship()` instead of loading per-ship `.tscn` files
- Or document a formal exception for dev tools

---

*End of Review*
