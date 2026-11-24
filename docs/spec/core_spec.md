# All Space — Core Specification

*Tier 1 — Technical Authority. Rarely changes. No code. No internal variable names.*

---

## 1. Tech Stack

| Concern | Choice | Notes |
|---|---|---|
| Engine | Godot 4.6 | — |
| Primary language | GDScript | All game systems except where noted |
| Performance-critical | C# | ProjectileManager only |
| Physics backend | Jolt (Godot 4.6 default) | Full 3D physics; applies natively to all 3D nodes |
| Ship physics node | `RigidBody3D` | Force/torque applied each frame; Jolt integrates |
| Play plane | XZ (Y = 0) | All ships, projectiles, and gameplay at Y = 0 |
| Camera | `Camera3D`, perspective | Top-down, fixed angle; height above XZ plane controls zoom |
| Data format | `.tres` Resource files | Default for all tunable content; see Section 4 |
| Inter-system comms | `GameEventBus.gd` | No direct cross-system references; see Section 5 |
| Implementation tool | OpenCode | Agent context via `docs/agents.md` and tier 2/3 specs |

---

## 2. The 3D Play Plane Contract

**This is the most important architectural constraint in the project. Every system must respect it.**

- All ship and entity positions live at **Y = 0** in world space. No entity voluntarily leaves this plane.
- All velocities are `Vector3` with the Y component always 0. Enforce this explicitly after every physics update.
- All ship rotations use the **Y axis only (yaw)**. X and Z rotation are always 0.
- Ship forward direction is **`-transform.basis.z`** — Godot's default 3D forward.
- Mouse-to-world requires a ray from the camera intersected with the Y = 0 plane. `get_global_mouse_position()` does not exist in 3D.
- Distance checks use `Vector3.distance_to()`. Since Y is always 0, this is equivalent to 2D distance.
- Detection volumes use `Area3D` with `SphereShape3D`.
- Collision volumes use `CollisionShape3D` with appropriate 3D shapes.

**These node types do not exist in this project:**
`CharacterBody2D`, `RigidBody2D`, `Area2D`, `CollisionShape2D`, `Camera2D`, `Node2D`.

`Vector2` is banned for any world-space position or velocity value. `Vector2i` is permitted for chunk grid coordinates only.

---

## 3. Architecture Rules

These rules apply to every system, every agent session, and every implementation. They are non-negotiable.

1. **No hardcoded values.** Anything tunable belongs in a Resource file under `/content/` or `/data/`. Stats, ranges, timings, damage values — all in Resources.

2. **No direct cross-system references.** Systems communicate through `GameEventBus`. A system may hold a reference to its own components; it may not reach into another system's internals.

3. **PerformanceMonitor instrumentation is required.** Every system spec includes a Performance Instrumentation section. Every implementation follows it. See Section 7.

4. **One system per agent session.** Do not mix concerns in a single session. Context overload is the enemy of correctness.

5. **Specs are authoritative.** Deviation requires user notification before proceeding. User-confirmed deviations trigger an immediate spec update before development resumes. A feature is not complete until code and spec reflect the same reality.

6. **C# only for ProjectileManager.** All other game systems are GDScript.

7. **No 2D physics nodes.** See Section 2.

8. **Enforce Y = 0.** Any system that moves entities must ensure `position.y = 0` after every physics update.

9. **One Ship.tscn for all ship types.** Configuration happens at spawn time from data. No per-type scene variants.

10. **Build for the editor.** Every tunable value is an `@export` property with a type hint. A system is not complete until a designer can adjust values and read scene state in the Inspector without opening a script.

11. **Composition over inheritance.** Complex objects are built by nesting scenes. No deep class hierarchies.

---

## 4. Data Format

**Resources (`.tres`) are the default data format for all tunable game content.**

Resource subclass scripts define `@export` properties with type hints, ranges, and editor groups. The Godot Inspector generates the editing UI automatically. Resources are inspector-editable, hot-reloadable, type-safe, and natively serialized.

JSON is the exception. Using JSON in a system spec requires a stated reason. Acceptable reasons include external tooling requirements or batch generation pipelines that cannot reasonably run inside Godot.

**Content resources** (ship stats, weapon definitions, module data, AI profiles) live in `/content/` under a folder-per-item structure.

**Configuration tables** (damage type matrices, faction definitions, world configuration) live in `/data/`.

---

## 5. Cross-System Communication

**Local communication:** Use Godot signals when both nodes share a scene or have a clear parent-child relationship and the sender has few known listeners.

**Cross-system communication:** Use `GameEventBus.gd` when the sender has no business knowing who listens, or the listener lives in a completely separate scene branch.

Defaulting to the bus when a signal would do creates unnecessary indirection. Specs must be explicit about which to use.

`GameEventBus.gd` is an autoload. It owns the full catalog of cross-system signals. See `docs/spec/system-game_event_bus/system-game_event_bus.md` for the complete signal list.

---

## 6. Project Structure

```
/all_space/
    /docs/
        agents.md                          ← universal agent brief: build status, rules, deviation protocol
        decisions_log.md                   ← append-only decision and session history
        spec_format.md                     ← spec authoring guide; read before writing any spec
        /spec/
            core_spec.md                               ← this file
            system-performance_monitor/
                system-performance_monitor.md
            system-physics/
                system-physics_and_movement.md
            system-ship/
                system-ship.md
            system-weapons/
                system-weapons_and_projectiles.md
            system-camera/
                system-camera.md
            system-ai/
                system-ai_behavior.md
                system-ai_pilot.md
            system-chunk_streamer/
                system-chunk_streamer.md
            system-tactical_mode/
                system-fleet_command.md
            system-game_event_bus/
                system-game_event_bus.md
            system-vfx/
                system-combat_vfx.md
            system-galaxy_map/
                system-galaxy_map.md
            system-solar_system/
                system-solar_system.md
            system-ui/
                system-ui_design.md
    /core/
        GameEventBus.gd
        GameBootstrap.gd
        /services/
            ServiceLocator.cs
            PerformanceMonitor.gd
    /gameplay/
        /physics/
            SpaceBody.gd
        /entities/
            Ship.gd
            Ship.tscn
            ShipFactory.gd
            Asteroid.gd
            Debris.gd
        /ai/
            AIController.gd
            AIController.tscn
        /weapons/
            ProjectileManager.cs
            GuidedProjectilePool.gd
            WeaponComponent.gd
            HardpointComponent.gd
        /camera/
            GameCamera.gd
            GameCamera.tscn
        /parts/
    /content/
        /ships/                            ← one folder per ship
        /weapons/                          ← one folder per weapon
        /modules/                          ← one folder per module
    /data/
        damage_types.tres
        world_config.tres
    /ui/
        UITokens.gd
        /debug/
            PerformanceOverlay.tscn
            PerformanceOverlay.gd
    /assets/
        /shaders/
    /test/
        TestScene.tscn
```

**Content folder rule:** If it is something the player can see, equip, or interact with → `/content/`. If it is a system configuration table → `/data/`.

**Adding a new ship, weapon, or module requires only creating a new content folder. No code changes.**

---

## 7. PerformanceMonitor Contract

`PerformanceMonitor` is registered before any other system via `GameBootstrap.gd`. It is built first, always. See `docs/spec/system-performance_monitor/system-performance_monitor.md` for the full API.

**Every system spec must include a Performance Instrumentation section. Every implementation must follow it.**

### Canonical Metric Names

Use exactly these strings. New systems must add their metric names to this table before implementation begins.

| Metric | Name |
|---|---|
| Dumb projectile pool update | `ProjectileManager.dumb_update` |
| Guided projectile pool update | `ProjectileManager.guided_update` |
| Projectile collision checks | `ProjectileManager.collision_checks` |
| Active projectiles (count) | `ProjectileManager.active_count` |
| AI state machine updates | `AIController.state_updates` |
| Active AI ships (count) | `AIController.active_count` |
| Ship thruster allocation | `Physics.thruster_allocation` |
| Active physics bodies (count) | `Physics.active_bodies` |
| Active ships (count) | `Ships.active_count` |
| Hit detection / component resolve | `HitDetection.component_resolve` |
| Chunk load | `ChunkStreamer.load` |
| Chunk unload | `ChunkStreamer.unload` |
| Loaded chunks (count) | `ChunkStreamer.loaded_chunks` |
| Content registry startup scan | `ContentRegistry.load` |
| Ship assembly | `ShipFactory.assemble` |
| Camera update | `Camera.update` |
| Galaxy catalog systems (count) | `StarField.system_count` |

### Usage Rules

- Only instrument operations expected to take > 0.1ms
- Never instrument inside inner loops — wrap the whole loop
- `begin()` / `end()` must always be paired

---

## 8. System Specs

All system specs live in `docs/spec/`. They are the authoritative source for every system's behavior, scene structure, signals, and Resource definitions. This document does not duplicate their content.

| System | Spec File |
|---|---|
| PerformanceMonitor | `system-performance_monitor/system-performance_monitor.md` |
| Physics & Movement | `system-physics/system-physics_and_movement.md` |
| Ship System | `system-ship/system-ship.md` |
| Weapons & Projectiles | `system-weapons/system-weapons_and_projectiles.md` |
| Camera System | `system-camera/system-camera.md` |
| AI & Patrol Behavior | `system-ai/system-ai_behavior.md` |
| AI Pilot | `system-ai/system-ai_pilot.md` |
| ChunkStreamer | `system-chunk_streamer/system-chunk_streamer.md` |
| Fleet Command & Tactical Mode | `system-tactical_mode/system-fleet_command.md` |
| GameEventBus Signals | `system-game_event_bus/system-game_event_bus.md` |
| Combat VFX | `system-vfx/system-combat_vfx.md` |
| Galaxy Map | `system-galaxy_map/system-galaxy_map.md` |
| Solar System | `system-solar_system/system-solar_system.md` |
| UI Design | `system-ui/system-ui_design.md` |
