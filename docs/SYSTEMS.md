# Systems catalog

Quick lookup: build step → authoritative spec, JSON ownership, PerformanceMonitor metrics.

## How to update

- Add a row when a new system is specced and built.
- Keep JSON ownership accurate: if you add a new data file, add it here.
- PM metrics: use exactly the canonical strings from [`system-performance_monitor/system-performance_monitor.md`](spec/system-performance_monitor/system-performance_monitor.md).
- Signals: do not list them here. See [`system-game_event_bus/system-game_event_bus.md`](spec/system-game_event_bus/system-game_event_bus.md).
- This file is navigation only. Specs are authoritative.

## Lookup table

| Step | System | Spec | JSON ownership | PM metrics |
|------|--------|------|----------------|------------|
| 1 | PerformanceMonitor | [`system-performance_monitor/system-performance_monitor.md`](spec/system-performance_monitor/system-performance_monitor.md) | — | *(is the monitor)* |
| 2 | ServiceLocator + GameEventBus + GameBootstrap | [`core_spec.md`](spec/core_spec.md) | — | — |
| 3 | ContentRegistry | [`system-ship/system-ship.md`](spec/system-ship/system-ship.md) | `/content/**` (scan) | `ContentRegistry.load` |
| 4 | SpaceBody + Ship | [`system-physics/system-physics_and_movement.md`](spec/system-physics/system-physics_and_movement.md) | — | `Physics.thruster_allocation`, `Physics.active_bodies`, `Ships.active_count` |
| 6 | ProjectileManager | [`system-weapons/system-weapons_and_projectiles.md`](spec/system-weapons/system-weapons_and_projectiles.md) | — | `ProjectileManager.dumb_update`, `ProjectileManager.guided_update`, `ProjectileManager.collision_checks`, `ProjectileManager.active_count` |
| 7 | WeaponComponent + HardpointComponent | [`system-weapons/system-weapons_and_projectiles.md`](spec/system-weapons/system-weapons_and_projectiles.md) | `/content/weapons/*/weapon.json` | `HitDetection.component_resolve` |
| 8 | GuidedProjectilePool | [`system-weapons/system-weapons_and_projectiles.md`](spec/system-weapons/system-weapons_and_projectiles.md) | — | `ProjectileManager.guided_update` |
| 9 | ShipFactory | [`system-ship/system-ship.md`](spec/system-ship/system-ship.md) | `/content/ships/*/ship.json` | `ShipFactory.assemble` |
| 10 | GameCamera | [`system-camera/system-camera.md`](spec/system-camera/system-camera.md) | — | `Camera.update` |
| 11 | AIController (flight + state machine) | [`system-ai/system-ai_behavior.md`](spec/system-ai/system-ai_behavior.md), [`system-ai/system-ai_pilot.md`](spec/system-ai/system-ai_pilot.md) | `/data/ai_profiles.json` | `AIController.state_updates`, `AIController.active_count` |
| 14 | Fleet Command | [`system-tactical_mode/system-fleet_command.md`](spec/system-tactical_mode/system-fleet_command.md) | `/data/factions.json` | — |
| 15 | ChunkStreamer + Asteroid + Debris | [`system-chunk_streamer/system-chunk_streamer.md`](spec/system-chunk_streamer/system-chunk_streamer.md) | `/data/world_config.json` | `ChunkStreamer.load`, `ChunkStreamer.unload`, `ChunkStreamer.loaded_chunks` |
| 17 | Effects System (atoms + compositor; supersedes Combat VFX) | [`system-vfx/system-effects.md`](spec/system-vfx/system-effects.md) | `/content/effects/atoms/*/atom.tres`, `/content/effects/composites/*/effect.tres` | `EffectsService.pool_build`, `EffectsService.pool_reclaim`, `EffectsService.composite_spawn`, `EffectsService.active_atoms`, `EffectsService.active_sustained` |
| 18–19 | UI Foundation + Pilot HUD | [`system-ui/system-ui_design.md`](spec/system-ui/system-ui_design.md) | `/data/damage_types.json` (display only) | — |
| *(20–24)* | *(Star System — old spec, superseded)* | *[`system-solar_system/system-solar_system.md`](spec/system-solar_system/system-solar_system.md) — see `.archive/feature_spec-star_system.md` for historical reference* | *`data/world_config.json` (galaxy block)* | *`StarRegistry.lod_update`, `StarRegistry.generate`, `StarRegistry.screen_pass_count`, `StarRegistry.active_meshes`* |
| 25 | StarField — galaxy, skybox, galactic map | [`system-galaxy_map/system-galaxy_map.md`](spec/system-galaxy_map/system-galaxy_map.md) | `data/world_config.json` (starfield block) | `StarField.generate`, `StarField.rebuild_skybox`, `StarField.backdrop_count`, `StarField.destination_count` |
| 26 | SolarSystem + WarpDrive + OriginShifter | [`system-solar_system/system-solar_system.md`](spec/system-solar_system/system-solar_system.md) | `data/solar_system_archetypes.json`, `content/systems/*/system.json` | `SolarSystem.generate`, `SolarSystem.orbit_update`, `SolarSystem.origin_shift`, `SolarSystem.planet_count`, `SolarSystem.station_count`, `SolarSystem.belt_count` |

> Signal contracts are not listed here — see [`system-game_event_bus/system-game_event_bus.md`](spec/system-game_event_bus/system-game_event_bus.md) for the full emitter/listener table.
