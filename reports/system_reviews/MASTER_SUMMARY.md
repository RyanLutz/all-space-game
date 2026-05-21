# All Space — Master System Review Summary

**Review Date:** 2026-05-16  
**Scope:** All 17 specs + 55+ implementation files across 7 system domains  
**Reports:** 7 detailed sub-reports + this master summary

---

## Reports Generated

| Report | File | Scope |
|---|---|---|
| Core Infrastructure | `reports/system_reviews/core_infrastructure_review.md` | GameBootstrap, ServiceLocator, GameEventBus, PerformanceMonitor, ContentRegistry, PlayerState |
| Physics & Ship | `reports/system_reviews/physics_ship_review.md` | SpaceBody, Ship, ShipFactory, Ship.tscn, NavigationController spec |
| Weapons & VFX | `reports/system_reviews/weapons_vfx_review.md` | WeaponComponent, HardpointComponent, ProjectileManager.cs, GuidedProjectilePool, VFX systems |
| AI, Fleet & Camera | `reports/system_reviews/ai_fleet_camera_review.md` | AIController, GameCamera, Fleet Command systems |
| World & Galaxy | `reports/system_reviews/world_galaxy_review.md` | ChunkStreamer, SolarSystem, Asteroid/Debris, Star/Planet/Station, OriginShifter, WarpDrive, StarField |
| UI, Tools & Tests | `reports/system_reviews/ui_tools_tests_review.md` | All UI scripts, ShipViewer, 13 test scenes |
| Spec Compliance | `reports/system_reviews/spec_compliance_review.md` | Cross-cutting spec-to-impl compliance audit |

---

## Critical Bugs (Fix Immediately)

| # | Issue | Location | Impact |
|---|---|---|---|
| 1 | **Corvette fire groups broken** — `corvette_patrol/ship.json` uses 0-based `[0]`, but `ShipFactory` subtracts 1 expecting 1-based, producing invalid `[-1]` indices. Corvette fore hardpoints never fire. | `content/ships/corvette_patrol/ship.json`, `gameplay/entities/ShipFactory.gd:58` | Combat MVP broken for corvette |
| 2 | **Beam DPS not frame-rate independent** — Full `damage_per_second` applied every physics frame (~60× intended damage at 60fps). | `gameplay/weapons/WeaponComponent.gd`, `ProjectileManager.cs` | Massive combat balance breakage |
| 3 | **OriginShifter sign inversion** — Passes `-offset` instead of `+offset`, breaking `get_belt_context_at()` after every origin shift. | `gameplay/world/OriginShifter.gd:54` | Wrong asteroid belt density forever after first shift |
| 4 | **Debris shared material bug** — All debris instances share one material; fading one fades all simultaneously. | `gameplay/world/Debris.gd:20–22` | Visual corruption |
| 5 | **FormationController mirrors formation horizontally** — `Vector3.UP.cross(forward)` gives left, not right. Wingman port appears on starboard. | `gameplay/fleet_command/FormationController.gd` | Fleet formations inverted |
| 6 | **PlayerState crash** — Accesses `ship.display_name` on a `RigidBody3D`, which lacks that property. | `core/services/PlayerState.gd:20` | Runtime crash |
| 7 | **Hardpoint damage silently discarded** — `Ship.apply_damage()` takes `component_ratio` but never calls `_apply_hardpoint_damage_at()`. | `gameplay/entities/Ship.gd:240` | Hardpoint damage system non-functional |
| 8 | **Asteroid apply_damage signature mismatch** — `SpaceBody` accepts 4 args; `Asteroid` accepts 5. Runtime arg-count error if passed. | `gameplay/world/Asteroid.gd:46` vs `SpaceBody.gd:51` | Runtime crash on asteroid damage |

---

## Architecture Violations

| Violation | Files | Rule Broken |
|---|---|---|
| `Vector2` used for world-space | `Star.gd`, `WarpDrive.gd`, `SolarSystem.gd`, `OriginShifter.gd`, `TacticalInputHandler.gd` | "Vector2 banned for world-space" |
| `linear_velocity.y` not zeroed | `SpaceBody.enforce_play_plane()` | Spec requires explicit backstop |
| Camera variable tilt angle | `GameCamera.gd` | Spec mandates fixed 25° angle |
| Missing cursor offset lead | `GameCamera.gd` | Spec requires camera lead toward cursor |
| C# beyond ProjectileManager | `ServiceLocator.cs` | "C# only for ProjectileManager" — though this is borderline (infrastructure, not gameplay) |
| ChunkStreamer registers monitors locally | `ChunkStreamer.gd:43–48` | Centralization contract: registrations belong in `GameBootstrap` |

---

## Major Missing Implementations

| Feature | Spec | Status |
|---|---|---|
| NavigationController.gd | `feature_spec-nav_controller.md` | **Dissolved** — folded into AIController (deprecated per spec header) |
| Tactical HUD | `feature_spec-ui_design.md` | **Missing entirely** — no `ui/TacticalHUD.tscn` or `.gd` |
| World-space tactical overlays | `feature_spec-ui_design.md` | **Missing** — selection rings, attack vectors, formation lines |
| Target Lock panel backend | `feature_spec-ui_design.md` | **Missing** — panel built but never shown; no targeting system |
| `HitDetection` component | `feature_spec-weapons_and_projectiles.md` | **Missing** — damage splitting by hardpoint region not implemented |
| `damage_types.json` consumption | `feature_spec-weapons_and_projectiles.md` | **Missing** — `ProjectileManager` hardcodes damage type mapping |
| Warp `min_distance` validation | `feature_spec-solar_system.md` | **Missing** — any destination accepted |
| Warp energy-depletion interrupt | `feature_spec-solar_system.md` | **Missing** — ACTIVE state does not check power drain |
| Star SDF shader rendering | `feature_spec-solar_system.md` | **Missing** — uses `SphereMesh` + `StandardMaterial3D` instead of `QuadMesh` + `solar_star_sdf.gdshader` |
| `track_cursor` missile guidance | `feature_spec-weapons_and_projectiles.md` | **Stub** — falls back to dumb-fire |
| `click_lock` missile guidance | `feature_spec-weapons_and_projectiles.md` | **Stub** — treated as `auto_lock` |
| `_filter_capable()` in TacticalInputHandler | `feature_spec-fleet_command.md` | **Missing** — attack/mine orders sent to full selection |

---

## Spec Deviations (Non-Critical)

| Spec | Deviation | Severity |
|---|---|---|
| `feature_spec-camera_system.md` — Fixed 25° angle | Dynamic tilt 45°→90° based on height | Medium |
| `feature_spec-camera_system.md` — Cursor offset lead | No cursor offset logic at all | High |
| `feature_spec-ai_patrol_behavior.md` — Data-driven `TRANSITIONS` dict | Hardcoded `if` chains in state process functions | Medium |
| `feature_spec-weapons_and_projectiles.md` — Guided missile stats from JSON | Hardcoded in `WeaponComponent._get_weapon_stats()` | High |
| `feature_spec-weapons_and_projectiles.md` — `hardpoint_destroyed` signal | Emits `hardpoint_state_changed` with `"destroyed"` arg instead | Medium |
| `feature_spec-ship_system.md` — `max_speed` soft cap | Property exists but never enforced | Medium |
| `feature_spec-physics_and_movement.md` — `Physics.active_bodies` count | Group name mismatch (`physics_bodies` vs `space_bodies`); count never set | Low |
| `feature_spec-combat_vfx.md` — Y=0 enforcement | `VFXManager` spawns at `y = 0.5` | Low |
| `feature_spec-game_event_bus_signals.md` — Signal contract | 5 undocumented signals exist in code (`shield_hit`, `star_exclusion_entered`, `galactic_map_toggled`, `warp_destination_selected`, `warp_destination_plotted`) | Medium |
| `feature_spec-solar_system.md` — Star type diversity | `yellow_dwarf` hardcoded for single stars | Low |

---

## Dead Code Summary

| File | Dead Symbol | Notes |
|---|---|---|
| `core/services/PlayerState.gd` | `display_name` access | Crash-prone dead access pattern |
| `core/services/PerformanceMonitor.gd` | `reset_peaks()` | Never called |
| `core/GameEventBus.gd` | `shield_hit`, `star_exclusion_entered`, `galactic_map_toggled`, `warp_destination_selected`, `warp_destination_plotted` | Undocumented, some never emitted |
| `gameplay/physics/SpaceBody.gd` | `max_speed`, `velocity_xz`, `yaw_rate`, `apply_impulse_at()` | Declared but never read/called |
| `gameplay/weapons/WeaponComponent.gd` | `_perf`, `_fire_hitscan_beam(_delta)` param, `damage_per_second` property | Assigned but unused |
| `gameplay/vfx/VFXManager.gd` | `_ship_shield_cache: Dictionary` | Populated/erased but never read |
| `gameplay/vfx/ShieldEffectPlayer.gd` | `_flash_duration` | Loaded from JSON but never read |
| `gameplay/vfx/BeamRenderer.gd` | `set_visual_params()` | Never called; `visual` block in weapon.json never consumed |
| `gameplay/camera/GameCamera.gd` | `get_follow_target()` | Defined but never called |
| `gameplay/world/GameOrchestrator.gd` | `_in_galaxy_map`, `_setup_input()`, `_input()` | Empty/unused |
| `core/starfield/StarRecord.gd` | `sky_direction`, `faction_id` | Never set or read |
| `ui/pilot/PilotHUD.gd` | **Entire file** | Superseded by `ui/PilotHUD.gd`; still referenced by `test/PilotHudTest.gd` |
| `ui/PilotHUD.gd` | Target Lock panel + readout labels | Built but never shown |
| `scenes/tools/ShipViewer.gd` | `_ship_stage` | Never used |
| `ui/components/RosterRow.gd` | `_process()` resize math | No-op (reassigns same value) |

---

## Priority Recommendations

### P0 — Fix Before Combat MVP Ships
1. Fix corvette fire group indexing (0-based vs 1-based mismatch).
2. Fix beam DPS frame-rate independence (`damage_per_second * delta`).
3. Fix `Ship.apply_damage()` to call `_apply_hardpoint_damage_at()`.
4. Fix Asteroid `apply_damage()` signature to match `SpaceBody`.

### P1 — Fix Before Playtest
5. Fix OriginShifter sign inversion (`-offset` → `+offset`).
6. Fix Debris shared-material bug (duplicate material per instance).
7. Fix FormationController cross product direction (`UP.cross(forward)` → `forward.cross(UP)`).
8. Fix PlayerState `display_name` crash.
9. Remove or fix `Vector2` world-space usage across 5 files.
10. Implement missing `linear_velocity.y = 0` backstop in `SpaceBody`.

### P2 — Polish & Compliance
11. Implement camera cursor offset and fixed-angle tilt per spec.
12. Move ChunkStreamer custom monitor registrations to `GameBootstrap`.
13. Remove dead `_ship_shield_cache` from `VFXManager`.
14. Parse guided missile stats from JSON instead of hardcoding.
15. Add `AIController.active_count` and `Physics.active_bodies` PerformanceMonitor counts.
16. Delete deprecated `ui/pilot/PilotHUD.gd` and update `test/PilotHudTest.gd`.
17. Clean up undocumented GameEventBus signals (merge or document).

### P3 — Missing Features
18. Build Tactical HUD scene and controller.
19. Implement world-space tactical overlays (selection rings, vectors, lines).
20. Implement `HitDetection` component for hardpoint region damage.
21. Consume `damage_types.json` in `ProjectileManager`.
22. Add warp `min_distance` validation and energy-depletion interrupt.
23. Implement star SDF shader rendering.
24. Wire `track_cursor` and `click_lock` missile guidance to `PlayerState`.
25. Implement `_filter_capable()` in `TacticalInputHandler`.

---

## Implementation Status Matrix

| System | Spec | Implementation | Status |
|---|---|---|---|
| PerformanceMonitor | ✅ | ✅ Mostly | Partial — overlay exists but not auto-instantiated; some counts missing |
| ServiceLocator + GameEventBus + GameBootstrap | ✅ | ✅ | Complete — minor signal drift |
| ContentRegistry | ✅ | ✅ | Complete — minor API beyond spec |
| PlayerState | ✅ | ✅ | Complete — latent crash bug |
| SpaceBody + Ship (physics) | ✅ | ✅ Mostly | Partial — missing `linear_velocity.y` backstop, `max_speed` unenforced |
| NavigationController | ✅ | ❌ N/A | Dissolved into AIController |
| ProjectileManager (C#) | ✅ | ✅ | Complete — hardcoded engine constants, missing custom monitors |
| WeaponComponent + HardpointComponent | ✅ | ✅ Mostly | Partial — guided stats hardcoded, beam DPS bug, dead code |
| GuidedProjectilePool | ✅ | ✅ Mostly | Partial — guidance modes stubbed |
| ShipFactory + Ship visual assembly | ✅ | ✅ Mostly | Partial — fire group bug, hardpoint damage missing |
| GameCamera | ✅ | ✅ Mostly | Partial — missing cursor offset, variable tilt, no instrumentation |
| AIController | ✅ | ✅ Mostly | Partial — no data-driven transitions, `delta` param mismatch |
| Fleet Command | ✅ | ✅ Mostly | Partial — `_filter_capable` missing, formation bug, `Vector2` violation |
| Tactical mode camera + input | ✅ | ✅ | InputManager supports it; Tactical HUD missing |
| ChunkStreamer + Asteroid + Debris | ✅ | ✅ Mostly | Partial — OriginShifter sign bug, Debris material bug, monitors local |
| SolarSystem + Generator | ✅ | ✅ Mostly | Partial — SDF shader missing, star types hardcoded |
| StarField + Galaxy Map | ✅ | ✅ | Complete — minor dead fields in StarRecord |
| WarpDrive | ✅ | ✅ Mostly | Partial — missing min_distance, energy interrupt |
| VFX System | ✅ | ✅ Mostly | Partial — Y=0.5 instead of 0, dead cache, monitors missing |
| UI (PilotHUD, Radar, etc.) | ✅ | ✅ Mostly | Partial — Tactical HUD missing, target lock dead, corner clips missing |
| Ship Viewer (dev tool) | ✅ | ✅ | Complete — minor dead code |
| Test Scenes | — | ✅ | Comprehensive coverage |

---

## Conclusion

The All Space MVP is **structurally sound** with clean separation of concerns, good use of the event bus, comprehensive test coverage, and solid data-driven content architecture. However, there are **8 critical bugs** that should be fixed before the combat MVP is considered stable, plus several architecture violations (notably `Vector2` world-space usage and camera spec deviations) that erode the project's hard constraints. The most impactful gaps are in the Tactical HUD (completely missing) and several weapon/VFX spec deviations that affect combat balance and feel.
