# Code Review Report: World, Chunk Streaming, and Galaxy/Starfield Systems

**Review Date:** 2026-05-16
**Reviewer:** Code Review Agent
**Scope:** ChunkStreamer, SolarSystem/Generator, Asteroid/Debris, Star/Planet/Station, OriginShifter, GameOrchestrator, WarpDrive, StarField/StarRecord/NebulaVolume, plus their associated specs and data files.

---

## 1. System Overview

### ChunkStreamer (`gameplay/world/ChunkStreamer.gd`)
A scene-node streaming system (not an autoload) that maintains a 5×5 square of loaded chunks around a follow target (player ship). Each chunk is a `Node3D` container holding procedurally generated asteroids and AI spawn-point markers. Chunk content is deterministic — seeded by `hash(coord)`. Integrates with `SolarSystem` to query belt density multipliers per chunk, increasing asteroid spawn rates inside belt regions.

### SolarSystem + SolarSystemGenerator (`gameplay/world/SolarSystem.gd`, `SolarSystemGenerator.gd`)
`SolarSystem` is the scene manager for a star system. It instantiates visual nodes (stars, planets, moons, stations) from a manifest produced by `SolarSystemGenerator`. The generator supports **hand-authored override** (`content/systems/<id>/system.json`) and **procedural generation** from archetypes (`data/solar_system_archetypes.json`). Deterministic: same `system_id` + `galaxy_seed` always yields the same layout.

### Asteroid + Debris (`gameplay/world/Asteroid.gd`, `Debris.gd`, `Debris.tscn`)
`Asteroid` extends `SpaceBody` (`RigidBody3D`) with Jolt axis locks to keep it on the XZ plane. It has `apply_damage()` and spawns `Debris` fragments on destruction. `Debris` is a lightweight `Node3D` with manual velocity integration and alpha fade over lifetime.

### Star + Planet + Station (`gameplay/world/Star.gd`, `Planet.gd`, `Station.gd`)
Visual backdrop nodes. `Star` renders a glowing sphere below the play plane, emits `OmniLight3D`, and tracks ships inside its exclusion zone for heat damage. `Planet` orbits the system center (or a parent planet if `moon_mode`). `Station` is a placement stub with a hardcoded box mesh offset.

### OriginShifter (`gameplay/world/OriginShifter.gd`)
Floating-origin manager. When the player drifts beyond a threshold, it shifts all `physics_bodies` group members and the solar-system visual root back toward world origin, emitting `origin_shifted(offset)` so `SolarSystem` can track the cumulative offset.

### GameOrchestrator (`gameplay/world/GameOrchestrator.gd`)
System coordinator. Loads the starting system, spawns player and enemy ships from `spawn_zones`, wires fleet-command subsystems, and executes cinematic warp transitions between systems.

### WarpDrive (`gameplay/world/WarpDrive.gd`)
Ship component implementing a dual-mode warp state machine (`IDLE → CHARGING → READY/ACTIVE → DECELERATING → IDLE`). Supports plotted (destination + autopilot) and manual (hold key) modes. Overrides ship thruster force and linear damp while active.

### StarField + StarRecord + NebulaVolume (`core/starfield/StarField.gd`, `StarRecord.gd`, `NebulaVolume.gd`)
`StarField` is an autoload that generates the full galaxy catalog on startup. Every star is a visitable system — there are no backdrop-only stars. Stars are placed via four-zone weighted rejection sampling (core, outer core, spiral arms, disc). `StarRecord` and `NebulaVolume` are plain data classes (`RefCounted`).

**Config structure (post-refactor):**
- `GalaxyDataConfig` — what the galaxy *is* (seed, system count, zones, star types, nebulae, warp ranges)
- `GalaxySceneConfig` — how it is *presented* in 3D (scale, billboards, LOD, procedural backdrop)
- `GalaxyMapCameraConfig` — camera behavior and interaction in map mode only

---

## 2. Dead Code Analysis

| File | Item | Line(s) | Notes |
|---|---|---|---|
| `GameOrchestrator.gd` | `_in_galaxy_map` | 22 | Declared `bool` but never read or written to in the file. |
| `GameOrchestrator.gd` | `_setup_input()` | 156–158 | Empty method body; `_input()` (161–164) is also empty. |
| `GameEventBus.gd` | `star_exclusion_entered` | 39 | Signal defined but **never emitted** anywhere in the reviewed code. `Star.gd` emits `exclusion_zone_entered` instead. |
| `StarRecord.gd` | `sky_direction` | 11 | Declared but never set or consumed by `StarField` or any other reviewed file. |
| `StarRecord.gd` | `faction_id` | 32 | Declared but never set or consumed. Deferred to Economy spec but currently dead. |
| `ChunkStreamer.gd` | `_system_streaming_gate` logic around `player_ship_changed` | 56–62 | Sets gate to `false` if a solar system exists but `_solar_system` is null. This branch is technically reachable, but the gate pattern itself is fragile (see Opportunities). |

---

## 3. Spec Deviations

### 3.1 ChunkStreamer

| Spec Requirement | Implementation | Deviation |
|---|---|---|
| Find follow target via `get_tree().get_first_node_in_group("player")` in `_ready()` (spec §Dependencies). | Uses `set_follow_target()` externally and listens to `player_ship_changed` signal. | **Improved over spec**, but still a deviation. |
| `apply_damage` signature identical to `Ship` (4 params: amount, damage_type, hit_pos, component_ratio). | `Asteroid.apply_damage` adds a 5th param `_attacker_id: int = 0`. | **Signature mismatch** with `SpaceBody.apply_damage` (4 params). If hit pipeline casts to `SpaceBody`, passing `attacker_id` will cause a runtime argument-count error. |
| All debris config values loaded from `world_config.json`. | Debris counts/speeds/lifetime are set on each Asteroid instance by `ChunkStreamer._spawn_asteroid` from config. | **Compliant**. |

### 3.2 Solar System / Star Rendering

| Spec Requirement | Implementation | Deviation |
|---|---|---|
| `Star.gd` must use `QuadMesh` billboard + `solar_star_sdf.gdshader` for SDF sphere rendering. | Uses `SphereMesh` (48 radial segments, 24 rings) with `StandardMaterial3D` (unshaded, emission). | **Major deviation**. Spec cites no polygon faceting, cheaper cost, and corona bleed as key reasons for SDF. Current implementation will show faceting and is more expensive. |
| Generator should produce diverse star types (`yellow_dwarf`, `red_giant`, `neutron`, etc.) based on config. | `_generate_stars` hardcodes `yellow_dwarf` for single systems and `binary_primary`/`binary_secondary` for binary. | **Deviation** — no star type diversity from `star_type_weights`. |
| `OriginShifter` should call `_solar_system.update_world_origin(offset)` and emit `origin_shifted(offset)`. | Calls `update_world_origin(-offset)` and emits `origin_shifted(-offset)`. | **Critical sign deviation** — breaks `SolarSystem.get_belt_context_at()` after every origin shift (see §4). |
| `Planet` depth constraint: `visual_radius < planet_depth` enforced by generator. | Generator uses `minf(vr, depth * 0.90)` — **compliant**. |

### 3.3 WarpDrive

| Spec Requirement | Implementation | Deviation |
|---|---|---|
| Interrupt on energy depletion during ACTIVE state. | `_update_active` does **not** check power drain; only charging/ready states do. | **Missing interrupt** — ship can run warp indefinitely if it entered active with enough power. |
| Enforce `min_distance` before plotting a warp course. | `_on_destination_plotted` accepts any destination without distance validation. | **Missing enforcement**. |

### 3.4 GameEventBus Signals

| Spec Requirement | Implementation | Deviation |
|---|---|---|
| Solar system spec §7 lists `exclusion_zone_entered(ship: Node, star_index: int)`. | Signal exists and is emitted by `Star.gd`. | **Compliant**. |
| Solar system spec §7 lists `star_exclusion_entered` — not present in that spec, but `GameEventBus` defines a similarly named `star_exclusion_entered(star_id: int, ship_id: int)`. | Never emitted by `Star.gd`. | **Dead signal** (see §2). |

---

## 4. Opportunities for Improvement

### 4.1 Critical Bugs

1. **OriginShifter sign inversion breaks belt detection** (`OriginShifter.gd:54`, `SolarSystem.gd:202`)
   - After an origin shift, `_world_origin` accumulates the negative of the shift offset. `get_belt_context_at()` adds `_world_origin` to `world_pos` to recover absolute position, so the sign error causes belt queries to return wrong regions. **Fix:** change `update_world_origin(-offset)` to `update_world_origin(offset)` and emit `origin_shifted(offset)`.

2. **Shared material in Debris causes global alpha fade** (`Debris.gd:20–22`, `Debris.tscn:8–13`)
   - `Debris.tscn` defines `StandardMaterial3D_1` as a subresource. All instantiated `Debris` nodes share this material reference. `Debris._process` modifies `mat.albedo_color.a` every frame, so **one dying debris piece fades every debris piece in the scene**.
   - **Fix:** In `Debris._ready()`, duplicate the material:
     ```gdscript
     @onready var _mesh: MeshInstance3D = $MeshInstance3D
     func _ready() -> void:
         var mat := _mesh.get_active_material(0).duplicate()
         _mesh.material_override = mat
     ```

3. **`apply_damage` signature mismatch between `SpaceBody` and `Asteroid`** (`SpaceBody.gd:51`, `Asteroid.gd:46`)
   - `SpaceBody` accepts 4 args. `Asteroid` accepts 5. If the projectile system holds a `SpaceBody` reference and passes `attacker_id`, GDScript will raise a runtime error.
   - **Fix:** Add `attacker_id: int = 0` to `SpaceBody.apply_damage` so the base signature matches subclasses.

### 4.2 Performance & Architecture

4. **Star uses SphereMesh instead of SDF billboard** (`Star.gd:38–43`)
   - 48×24 = 1,152 triangles per star. With binary systems and OmniLight3D shadow casting (if enabled), this is unnecessary overhead. The spec's `QuadMesh` + SDF shader is one quad (2 triangles) and analytically perfect.
   - **Fix:** Implement `solar_star_sdf.gdshader` and switch `Star._build_visuals()` to `QuadMesh` as specified.

5. **ChunkStreamer sets `global_position` after `add_child`** (`ChunkStreamer.gd:162–163`)
   - The chunk node is added to the tree at `(0,0,0)` then teleported to origin in the same frame. If `OriginShifter` fires on the same frame, the node may briefly render at the wrong position.
   - **Fix:** Set `chunk_node.position = origin` (local) before `add_child`, or use `call_deferred`.

6. **SolarSystemGenerator hardcodes star types** (`SolarSystemGenerator.gd:76–87`)
   - Single stars are always `yellow_dwarf`. The archetype config has no effect on star type selection.
   - **Fix:** Sample star types from `star_type_weights` in `world_config.json` or `solar_system_archetypes.json` based on the archetype.

### 4.3 Code Quality & Error Handling

7. **WarpDrive `_restore_stats` uses `> 0` sentinel** (`WarpDrive.gd:286–292`)
   - If a ship's legitimate base `thruster_force` is `0.0`, `_restore_stats` will fail to restore it after warp ends.
   - **Fix:** Track restoration with a `bool _stats_saved` flag or use a sentinel like `-1.0`.

8. **WarpDrive missing `min_distance` validation** (`WarpDrive.gd:133–138`)
   - The spec requires rejecting plotted destinations that are too close. Currently any distance is accepted.
   - **Fix:** Add `if (_plotted_destination - _ship.global_position).length() < min_distance: return`.

9. **ChunkStreamer `_load_config` silent fallback** (`ChunkStreamer.gd:80–96`)
   - Missing keys fall back to hardcoded defaults without warnings. This makes debugging JSON typos difficult.
   - **Fix:** Log warnings when expected config blocks (`asteroid_fields`, `debris`, etc.) are missing.

10. **Station.gd Y-offset violation** (`Station.gd:21`)
     - `_mesh_instance.position = Vector3(800.0, 50.0, 0.0)` places the station 50 units above `Y = 0`. The project hard constraint says "enforce `position.y = 0` after every physics update."
     - **Fix:** Use `Y = 0` for the station mesh offset (or negative for visual depth below the play plane if intended).

11. **SolarSystem `_build_stars` sets script at runtime** (`SolarSystem.gd:113–114`)
     - `star.set_script(load("res://gameplay/world/Star.gd"))` bypasses the scene system. It works for simple nodes but prevents exported variables and `@onready` from functioning correctly if `Star.gd` ever adds them.
     - **Fix:** Create a `Star.tscn` packed scene and instantiate it instead.

12. **No `is_instance_valid` on `_event_bus` before some emits** (`ChunkStreamer.gd:173–174`, `177–178`)
     - The code does check `_event_bus`, so this is actually fine. But `ChunkStreamer` and `Asteroid` both fetch the event bus independently. If `ServiceLocator` lookup fails, signals are silently dropped. A null-safe wrapper or assertion on startup would be cleaner.

---

## 5. Missing Implementations

| Feature | Spec Reference | Status | Notes |
|---|---|---|---|
| `solar_star_sdf.gdshader` | `feature_spec-solar_system.md` §5 | **Missing** | Star.gd uses SphereMesh + StandardMaterial3D instead. |
| `galaxy_star_sdf.gdshader` | `feature_spec-galaxy_map.md` §5 | **Not reviewed** | Galaxy map files were outside review scope. |
| Galaxy map UI / camera free flight | `feature_spec-galaxy_map.md` §4.6–4.7 | **Not reviewed** | `GalaxyContainer.gd`, `GalaxyBillboardField.gd`, etc. not in file list. |
| WarpDrive `min_distance` enforcement | `feature_spec-solar_system.md` §4.5 | **Missing** | Code accepts any plotted destination. |
| WarpDrive energy-depletion interrupt during ACTIVE | `feature_spec-solar_system.md` §4.5 | **Missing** | Only charging/ready check power. |
| Star type diversity in generation | `feature_spec-solar_system.md` §3 / §4.1 | **Missing** | Always `yellow_dwarf` or binary placeholders. |
| Station docking / trading logic | `feature_spec-solar_system.md` §3 | **Deferred** | Station.gd is an acknowledged stub. |
| Chunk persistence (asteroid damage on revisit) | `feature_spec-chunk_streamer.md` §Assumptions | **Deferred** | Explicitly post-MVP. |
| Nebula sky shader / volume rendering | `data/world_config.tres` starfield block | **Removed** | `nebula_sky_shader` sub-block was dead config (no shader consumed it). Removed during config cleanup. |
| AI spawner reacting to `chunk_loaded` | `feature_spec-chunk_streamer.md` §SpawnPoint Marker | **Not reviewed** | Spawn points are placed, but no AI spawner file was in scope. |
| `StarRecord.faction_id` economy integration | `StarRecord.gd` comment | **Deferred** | Field exists but is unused. |

---

## 6. File Inventory

| File | Status | Notes |
|---|---|---|
| `docs/spec/feature_spec-chunk_streamer.md` | ✅ Spec | Authoritative; well-structured. |
| `docs/spec/feature_spec-galaxy_map.md` | ✅ Spec | Authoritative; supersedes old 2D canvas approach. |
| `docs/spec/feature_spec-solar_system.md` | ✅ Spec | Authoritative; Session A implemented, B–D partially. |
| `gameplay/world/ChunkStreamer.gd` | ✅ Implemented | Core streaming loop correct; solar-system integration present; sign bug in origin-shift coordination. |
| `gameplay/world/Asteroid.gd` | ✅ Implemented | Damage, destruction, debris spawn all work; `apply_damage` signature mismatched with `SpaceBody`. |
| `gameplay/world/Debris.gd` | ✅ Implemented | Manual velocity + fade correct; **shared material bug** causes global alpha corruption. |
| `gameplay/world/Debris.tscn` | ✅ Implemented | Scene correct; material needs `resource_local_to_scene = true` or runtime duplication. |
| `gameplay/world/SolarSystem.gd` | ✅ Implemented | Manifest instantiation, belt query, orbit batching all present. |
| `gameplay/world/SolarSystemGenerator.gd` | ✅ Implemented | Override path works; procedural generation deterministic; star types hardcoded. |
| `gameplay/world/Planet.gd` | ✅ Implemented | Orbital drift, moon mode, depth clamp all correct. |
| `gameplay/world/Star.gd` | ⚠️ Partial | Exclusion zone damage and OmniLight correct; **rendering uses SphereMesh instead of SDF billboard**. |
| `gameplay/world/Station.gd` | ⚠️ Partial | Stub only; Y-offset violates `Y=0` rule. |
| `gameplay/world/OriginShifter.gd` | ⚠️ Partial | Core logic present; **sign inversion breaks belt context after shift**. |
| `gameplay/world/GameOrchestrator.gd` | ✅ Implemented | System loading, spawning, warp transitions all present; `_in_galaxy_map` dead code. |
| `gameplay/world/WarpDrive.gd` | ⚠️ Partial | State machine complete; missing `min_distance` and active-state energy checks. |
| `core/starfield/StarField.gd` | ✅ Implemented | Galaxy catalog generation robust; four-zone rejection sampling present; all stars are visitable systems. |
| `core/starfield/StarRecord.gd` | ✅ Implemented | Data class correct; `is_destination` removed (all stars are destinations); `sky_direction` and `faction_id` currently unused. |
| `core/starfield/NebulaVolume.gd` | ✅ Implemented | Minimal data class; used by StarField. |
| `content/systems/sol_start/system.json` | ✅ Implemented | Hand-authored starting system; well-formed. |
| `content/systems/test_authored/system.json` | ✅ Implemented | Override-path verification content; well-formed. |
| `data/world_config.tres` | ✅ Implemented | Typed resource config: GalaxyDataConfig, GalaxySceneConfig, GalaxyMapCameraConfig. |
| `data/solar_system_archetypes.json` | ✅ Implemented | Archetypes, generation ranges, visual tuning, warp stats all present. |
| `core/GameEventBus.gd` | ✅ Implemented | Signals comprehensive; `star_exclusion_entered` dead. |
| `gameplay/physics/SpaceBody.gd` | ✅ Implemented | Base class correct; `apply_damage` signature needs `attacker_id` to match subclass. |

---

## Summary

The World, Chunk Streaming, and Galaxy/Starfield systems are **substantially implemented** and architecturally sound. The deterministic chunk generation, hand-authored system override path, and four-zone galaxy sampling are all well-executed.

**Three critical issues must be fixed before the build is stable:**

1. **OriginShifter sign inversion** — breaks asteroid belt density after origin shifts.
2. **Debris shared material** — causes all debris to fade simultaneously.
3. **`apply_damage` signature mismatch** — will cause runtime errors in the projectile hit pipeline.

**Two high-priority spec deviations:**

4. **Star rendering** — should switch from `SphereMesh` to `QuadMesh` + SDF shader.
5. **WarpDrive missing guards** — `min_distance` and active-state energy depletion.

Once the critical bugs are resolved and the SDF shader is implemented, these systems will be fully aligned with their specs.
