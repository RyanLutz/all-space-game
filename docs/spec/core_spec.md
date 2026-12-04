# Deep March — Core Specification

*Tier 1 — Technical Authority. Rarely changes. No code. No internal variable names.*

---

## 1. Tech Stack

| Concern | Choice | Notes |
|---|---|---|
| Engine | Godot 4.7 (4.7.2 stable) | Upgrade to 4.8 only after 4.8 stable, in its own step |
| Primary language | GDScript | All game systems except where noted |
| Performance-critical | C# | ProjectileManager only |
| Physics backend | Jolt (Godot default) | Full 3D physics; applies natively to all 3D nodes |
| Ship physics node | `RigidBody3D` | Force/torque applied each frame; Jolt integrates |
| Play plane | XZ (Y = 0) | All ships, projectiles, and gameplay at Y = 0 |
| Camera | `Camera3D`, perspective | Height above the XZ plane controls zoom; tilt follows a curve from 45° (close) to 90° top-down (far) |
| Data format | `.tres` Resource files | Default for all tunable content; see Section 4 |
| .NET | `net10.0` | C# target framework |
| Inter-system comms | `GameEventBus.gd` (global) + `LocationEventBus` (per instance) | No direct cross-system references; see Section 5 |
| Multiplayer | Godot high-level multiplayer | Integrated server. `OfflineMultiplayerPeer` (single player), `ENetMultiplayerPeer` (hosted). See Section 9 |
| Implementation tool | Claude Code | Agent context via `CLAUDE.md`, `docs/agent_brief.md` and the system specs |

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

`Vector2` and `Vector2i` are banned for any world-space position, velocity, or grid value. `Vector2` is permitted only for screen-space UI coordinates. (The former `Vector2i` chunk-grid exception is removed: chunk streaming no longer exists. Amended 2026-11-24, revision plan D2.)

---

## 3. Architecture Rules

These rules apply to every system, every agent session, and every implementation. They are non-negotiable.

1. **No hardcoded values.** Anything tunable belongs in a Resource file under `/content/` or `/data/`. Stats, ranges, timings, damage values — all in Resources.

2. **No direct cross-system references.** Systems communicate through event buses (Section 5). A system may hold a reference to its own components; it may not reach into another system's internals. Global node groups and `instance_from_id()` are not cross-system channels: entities are found through the instance `EntityRegistry` by `net_id` (Section 9).

3. **PerformanceMonitor instrumentation is required.** Every system spec includes a Performance Instrumentation section. Every implementation follows it. See Section 7.

4. **One system per agent session.** Do not mix concerns in a single session. Context overload is the enemy of correctness.

5. **Specs are authoritative.** Deviation requires user notification before proceeding. User-confirmed deviations trigger an immediate spec update before development resumes. A feature is not complete until code and spec reflect the same reality.

6. **C# only for ProjectileManager.** All other game systems are GDScript.

7. **No 2D physics nodes.** See Section 2.

8. **Enforce Y = 0.** Any system that moves entities must ensure `position.y = 0` after every physics update.

9. **One Ship.tscn for all ship types.** Configuration happens at spawn time from data. No per-type scene variants.

10. **Build for the editor.** Every tunable value is an `@export` property with a type hint. A system is not complete until a designer can adjust values and read scene state in the Inspector without opening a script.

11. **Composition over inheritance.** Complex objects are built by nesting scenes. No deep class hierarchies.

12. **Server authority.** Only the server writes simulation state (forces, damage, spawns, AI). Every simulation write is guarded by `multiplayer.is_server()` or runs only in server-owned nodes. Clients send commands and requests; they never write simulation state.

13. **No gameplay script reads `Input`.** Player input becomes a `ShipCommand` on the client (see `system-netcode/system-command_input.md`). Camera and UI scripts may read `Input`; they never touch the simulation.

14. **Instance isolation.** Gameplay state belongs to exactly one location instance. No signal, projectile, query, or node reference crosses from one instance to another (see `system-netcode/system-instance_isolation.md`).

*Rollout:* the 2026-11-24 additions (rules 12–14, rule 2 groups / `instance_from_id`) are live in the code since the revision phases P2–P5 (`docs/plan/revision_plan.md` §8).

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

**Cross-system communication:** Use an event bus when the sender has no business knowing who listens, or the listener lives in a completely separate scene branch. Use the bus of the signal's scope (Section 5.1).

Defaulting to the bus when a signal would do creates unnecessary indirection. Specs must be explicit about which to use.

### 5.1 Bus scoping (amended 2026-11-24, revision plan §3.4)

Several location instances run in one process (Section 9). One global bus would let a
`projectile_impact` in location A reach the damage resolver of location B. There are
therefore two kinds of bus:

| Bus | Count | Carries | Found through |
|---|---|---|---|
| `LocationEventBus` | One per location instance | All combat, ship, AI, weapon, damage, warp-drive, fleet and tactical-order signals | The instance root. Systems inside an instance never look under `/root` for it |
| `GameEventBus` (autoload) | One per process | Session, UI, game-mode, galaxy-map, system-map, warp-transition and "local player" signals, plus the client mirror of shown-instance signals | Autoload name |

Rules:

- A system that runs inside an instance emits and listens only on its own instance's `LocationEventBus`.
- Client systems (HUD, EffectsService, Radar, camera) never connect to a `LocationEventBus`. One client relay, `InstanceRelay`, connects to the **shown** instance and re-emits the client-relevant signals on `GameEventBus` with the same names and arguments (the *client mirror*). When the shown instance changes, the relay disconnects from the old one first.
- From P5, the relay's source is the server event stream (snapshots and reliable events), not the server's `LocationEventBus`. Client systems do not change.
- "Signals are the only channel between systems" still holds. Only the scope of the bus changes.
- Each signal's scope (instance, global, or instance with client mirror) is listed in `docs/spec/system-game_event_bus/system-game_event_bus.md` and `SIGNAL_CATALOG.md`.

Code status: live from P4 (2026-11-24). `LocationEventBus.of(node)` returns the bus of the instance that holds `node`; single-scene test scenes run as one default instance (`system-netcode/system-instance_isolation.md §2`). From P5 (2026-11-24) the relay's source is the server event stream, `G→I` requests reach the instance buses only through `RequestRouter` (ownership check), and the per-player fleet-command layer (EscortQueue, FormationController, StanceController) lives in the server `PlayerRecord` (`system-netcode/system-netcode.md §3.1, §4`). From P6 (2026-11-25) remote clients receive the same stream over ENet and draw replicas in a replica instance; the host simulates every instance a player is in (`system-netcode.md §3.1.1, §5.3`).

`GameEventBus.gd` is an autoload. See `docs/spec/system-game_event_bus/system-game_event_bus.md` for the complete signal list and scopes.

---

## 6. Project Structure

```
/all-space-game/
    CLAUDE.md                              ← agent instructions (commands, architecture, hard constraints)
    /docs/
        agent_brief.md                     ← build status, protocols, recent decisions
        decisions_log.md                   ← append-only decision and session history
        SYSTEMS.md                         ← system lookup: build step → spec, data, metrics
        todo.md                            ← deferred features
        /spec/
            core_spec.md                   ← this file
            feature_spec-pilot_galaxy_transition.md
            /.archive/                     ← superseded specs (historical only)
            system-performance_monitor/    system-performance_monitor.md
            system-physics/                system-physics_and_movement.md
            system-ship/                   system-ship.md
            system-weapons/                system-weapons_and_projectiles.md, phase-damage_resolution.md, phase-heat_power_timing.md
            system-camera/                 system-camera.md
            system-ai/                     system-ai_behavior.md, system-ai_pilot.md
            system-locations/              system-locations.md, system-warp_transition.md
            system-netcode/                system-netcode.md, system-instance_isolation.md, system-command_input.md
            system-tactical_mode/          system-fleet_command.md
            system-game_event_bus/         system-game_event_bus.md, SIGNAL_CATALOG.md
            system-vfx/                    system-effects.md
            system-galaxy_map/             system-galaxy_map.md
            system-solar_system/           system-solar_system.md
            system-ui/                     system-ui_design.md
    /core/
        GameEventBus.gd, GameBootstrap.gd
        /services/                         PerformanceMonitor.gd, ContentRegistry.gd, PlayerState.gd
        /resources/                        Resource scripts (ShipDefinition, WeaponDefinition, AIProfile, LocationDefinition, ...)
        /starfield/                        StarField.gd, StarRecord.gd, NebulaVolume.gd
    /gameplay/
        /physics/                          SpaceBody.gd
        /entities/                         Ship.gd, Ship.tscn, ShipFactory.gd, ShieldMesh
        /ai/                               AIController.gd/.tscn, AIPilot.gd, GroupPath.gd
        /weapons/                          ProjectileManager.cs, GuidedProjectilePool.gd, WeaponComponent.gd, HardpointComponent.gd, DamageResolver.gd
        /camera/                           GameCamera.gd/.tscn
        /effects/                          EffectsService.gd, EffectPool.gd, atom nodes, effect players, WarpEffect, WarpStreakView, FoldCharge
        /fleet_command/                    FleetCommandLayer, InputManager, TacticalInputHandler, SelectionState, EscortQueue, FormationController, StanceController, GroupMove
        /net/                              Session.gd, PlayerRecord.gd, RequestRouter.gd, CommandSender.gd, ShipCommand.gd, SnapshotServer.gd, SnapshotClient.gd, InstanceRelay.gd
        /world/                            LocationManager, LocationInstance, LocationEventBus, EntityRegistry, LocationDirectory, LocationSpawner, LocationBoundary, LocationBackdrop, WarpDrive, WarpTransit, WarpFormUp, SolarSystemGenerator, GameOrchestrator, Asteroid, Debris, Planet, Station
    /content/
        /ships/                            ← one folder per ship (ship.tres)
        /weapons/                          ← one folder per weapon (weapon.tres)
        /modules/                          ← one folder per module (module.tres)
        /effects/                          ← atoms/<id>/atom.tres, composites/<id>/effect.tres
        /formations/                       ← one folder per formation (formation.tres)
        /systems/                          ← one folder per hand-authored star system (system.tres)
        /locations/                        ← one folder per hand-authored location (location.tres)
        /location_kinds/                   ← one folder per location kind (kind.tres)
    /data/
        world_config.tres, locations_config.tres, warp_config.tres, net_config.tres, galaxy_*_config.tres, ...
        /ai_profiles/  /damage_types/  /factions/
    /ui/
        UITokens.gd, PilotHUD.gd/.tscn, ModeSwitch
        /components/  /radar/  /pilot/  /tactical/  /system_map/  /galactic_map/  /net/
        /debug/                            PerformanceOverlay.gd/.tscn
    /assets/
        /shaders/  /fonts/  /textures/  /blender/
    /test/                                 standalone test scenes and headless checks
```

**Content folder rule:** If it is something the player can see, equip, or interact with → `/content/`. If it is a system configuration table → `/data/`.

**Adding a new ship, weapon, module, authored location, or location kind (with an existing placement strategy) requires only creating a new content folder. No code changes.**

---

## 7. PerformanceMonitor Contract

`PerformanceMonitor` is registered before any other system via `GameBootstrap.gd`. It is built first, always. See `docs/spec/system-performance_monitor/system-performance_monitor.md` for the full API.

**Every system spec must include a Performance Instrumentation section. Every implementation must follow it.**

### Canonical Metric Names

This is the one canonical table. Use exactly these strings. New systems must add their metric names to this table before implementation begins. `system-performance_monitor.md` and `docs/SYSTEMS.md` point here and do not repeat it.

| Metric | Name |
|---|---|
| Dumb projectile pool update | `ProjectileManager.dumb_update` |
| Guided projectile pool update | `ProjectileManager.guided_update` |
| Projectile collision checks | `ProjectileManager.collision_checks` |
| Active dumb projectiles (count) | `ProjectileManager.dumb_active_count` |
| Active guided projectiles (count) | `ProjectileManager.guided_active_count` |
| AI state machine updates | `AIController.state_updates` |
| Active AI ships (count) | `AIController.active_count` |
| Group path planning + avoidance checks (F4) | `AIPilot.path_plan` |
| Ship thruster allocation | `Physics.thruster_allocation` |
| Active physics bodies (count; nodes in group `physics_bodies`, all instances, sampled 1 Hz by GameBootstrap) | `Physics.active_bodies` |
| Mode switch (`game_mode_changed` emission with its listeners) | `FleetCommand.mode_switch` |
| Tactical right-click classification and dispatch | `FleetCommand.right_click_dispatch` |
| Escort queue add / remove / stance | `FleetCommand.escort_queue_op` |
| Formation tick (one per-member pass) | `FleetCommand.formation_tick` |
| Defensive fan-out response | `FleetCommand.stance_response` |
| Selected ships (count, client) | `FleetCommand.selection_size` |
| Escort queue size (count, local player) | `FleetCommand.escort_queue_size` |
| Active ships (count) | `Ships.active_count` |
| Hit detection / component resolve (wraps `DamageResolver._on_projectile_impact`, per hit, R1a) | `HitDetection.component_resolve` |
| Weapon component update, per weapon (P7) | `Weapons.update` |
| Content registry startup scan | `ContentRegistry.load` |
| Ship assembly | `ShipFactory.assemble` |
| Camera update (wraps `GameCamera._physics_process`, R1a) | `Camera.update` |
| Galaxy catalog systems (count) | `StarField.system_count` |
| Galaxy catalog generation | `StarField.generate` |
| Effect pool build (startup) | `EffectsService.pool_build` |
| Effect pool reclaim pass (per frame) | `EffectsService.pool_reclaim` |
| Composite effect spawn | `EffectsService.composite_spawn` |
| Active effect atoms (count) | `EffectsService.active_atoms` |
| Active sustained effects (count) | `EffectsService.active_sustained` |
| Engine streamer ribbon rebuild (per streamer) | `EngineStreamer.update` |
| Galaxy map star population update | `GalaxyMap.population_update` |
| Galaxy map mesh-star crossfade pass (only when the star set updates) | `GalaxyMap.crossfade_update` |
| Galaxy map mesh stars (count) | `GalaxyMap.mesh_star_nodes` |
| Galaxy map billboard stars (count) | `GalaxyMap.billboard_instances` |
| Pilot HUD update (per frame) | `UI.pilot_hud_update` |
| Location instance activation (generate + spawn) | `LocationManager.activate` |
| Location instance sleep / free | `LocationManager.deactivate` |
| Location backdrop build (lights + background layers, Q2) | `LocationBackdrop.build` |
| Warp transition server work (remove, activate, place) | `LocationManager.warp_transfer` |
| Active location instances (count) | `LocationManager.active_instances` |
| Sleeping location instances (count) | `LocationManager.sleeping_instances` |
| Physics entities in the shown instance (count) | `LocationManager.entity_count` |
| Active ships in the shown instance (count) | `LocationManager.ship_count` |
| Docking server pass, per physics frame, per instance (hold tests, grants, undock spawns, clear tests) | `Docking.update` |
| One dock or undock transfer (capture + free, or rebuild) | `Docking.transfer` |
| Dock / undock request handling (berth choice for a procession) | `Docking.request` |
| Stored ships, all instances (count) | `Docking.stored_count` |
| Server tick: apply commands to ships | `Net.apply_commands` |
| Server tick: build and send snapshots | `Net.snapshot_build` |
| Client: apply snapshot + interpolate | `Net.snapshot_apply` |
| Snapshot size, last sent, bytes | `Net.snapshot_bytes` |
| Outgoing bandwidth, bytes per second | `Net.bytes_out_per_sec` |
| Incoming bandwidth, bytes per second | `Net.bytes_in_per_sec` |
| Connected peers (count) | `Net.peer_count` |
| Round-trip time to server, ms (client) | `Net.rtt_ms` |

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
| Weapons: damage resolution, heat / power timing | `system-weapons/phase-damage_resolution.md`, `system-weapons/phase-heat_power_timing.md` |
| Locations | `system-locations/system-locations.md` |
| Warp Transition | `system-locations/system-warp_transition.md` |
| Netcode / Integrated Server | `system-netcode/system-netcode.md` |
| Instance Isolation | `system-netcode/system-instance_isolation.md` |
| Command Input | `system-netcode/system-command_input.md` |
| Fleet Command & Tactical Mode | `system-tactical_mode/system-fleet_command.md` |
| GameEventBus Signals | `system-game_event_bus/system-game_event_bus.md` |
| Effects (VFX) | `system-vfx/system-effects.md` |
| Galaxy Map | `system-galaxy_map/system-galaxy_map.md` |
| Solar System | `system-solar_system/system-solar_system.md` |
| UI Design | `system-ui/system-ui_design.md` |
| Pilot ↔ Galaxy Map transition | `feature_spec-pilot_galaxy_transition.md` |

Superseded specs are in `docs/spec/.archive/` (historical only).

---

## 9. Instances and the Integrated Server (added 2026-11-24)

A star system is a set of **locations**. Play happens only in an occupied location. Each
running location is an **instance** with its own physics space, its own `LocationEventBus`,
and its own `EntityRegistry`. There is no chunk streaming and no origin shifting.

The game always runs through a server, also in single player. In single player, the server
and the only client run in one process over `OfflineMultiplayerPeer`; commands and snapshots
use the same API as a hosted game. Peer 1 is the server.

Authoritative detail:

- Locations, generation, lifecycle, boundary: `system-locations/system-locations.md`
- Warp between locations and systems: `system-locations/system-warp_transition.md`
- Session, replication, snapshots, fire events: `system-netcode/system-netcode.md`
- Instance roots, `LocationEventBus`, `EntityRegistry`, `net_id`: `system-netcode/system-instance_isolation.md`
- `ShipCommand` input path: `system-netcode/system-command_input.md`
