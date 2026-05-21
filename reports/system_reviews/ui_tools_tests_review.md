# UI, Tools, and Tests — System Review

*Review date: 2026-05-16*
*Scope: All UI scripts, dev tools (Ship Viewer), and test scenes under `/test/`*

---

## System Overview

### UI Layer

| File | Responsibility | Architecture Fit |
|---|---|---|
| `ui/UITokens.gd` | Design token autoload. Exports all color constants (grey scale, accents, status, surfaces), typography sizes, geometry values, and font-loading helpers with graceful fallback when font files are absent. | Central authority for all UI styling. Every UI scene must derive values from here. Registered as autoload in `project.godot`. |
| `ui/ModeSwitch.gd` | Always-visible mode toggle. Listens for the `"toggle_mode"` input action (Tab) and emits `GameEventBus.game_mode_changed(old, new)`. | Thin controller. No direct references to PilotHUD or TacticalHUD — event-only coupling per architecture rules. |
| `ui/PilotHUD.gd` | **Canonical** Pilot mode HUD. Five panels (Mode Tag, Target Lock, Vessel Status, Weapon Systems, Radar) + full-screen hit-flash overlay. All built programmatically in `_ready()`. Subscribes to `player_ship_changed`, `game_mode_changed`, `ship_damaged`. Per-frame updates wrapped in `PerformanceMonitor.begin/end("UI.pilot_hud_update")`. | Lives in a `CanvasLayer`. Polls ship state (hull, shield, power) and hardpoint heat directly from the bound ship — acceptable because these are the ship's own child nodes, not cross-system calls. |
| `ui/pilot/PilotHUD.gd` | **Deprecated** simple HUD. Basic speed label + two `ProgressBar` nodes for hull/shield. Created before the spec-compliant rewrite. | Superseded by `ui/PilotHUD.gd`. Still referenced by `test/PilotHudTest.gd` (see Dead Code). |
| `ui/debug/PerformanceOverlay.gd` | F3-toggle debug overlay. Reads `PerformanceMonitor.get_all_metrics()` and formats timings/counts into a monospace label. Includes human-readable display-name map for canonical metric keys. | Standalone `CanvasLayer` scene. No dependencies on gameplay systems. |
| `ui/radar/Radar.gd` | Circular radar display using `_draw()`. Animated sweep wedge + line, range rings, crosshair, player dot (center), enemy dots (scene-tree group query). Orientation: X→right, -Z→up. | Embedded inside PilotHUD's bottom-right container. Read-only `get_tree().get_nodes_in_group("ships")` query is acceptable per architecture rules. |
| `ui/tactical/WarpPlotMenu.gd` | Right-click popup menu for warp destination plotting. Emits `GameEventBus.warp_destination_plotted(destination)`. | Thin `PopupMenu`. Minimal surface area. |
| `ui/tactical/EscortPanel.gd` | Escort queue display + stance selector (Hold / Def / Agg). Rebuilds ship-name list on `escort_queue_changed`. | Anchored to top-right of tactical UI canvas. Uses `instance_from_id()` to resolve ship names from queued IDs. |
| `ui/tactical/ContextMenu.gd` | Right-click context menu for fleet ships. Two submenus: Stance (Hold Fire / Defensive / Aggressive) and Escort (Add / Remove). Dynamically disables items based on queue membership and player-ship self-reference. | Listens to `context_menu_requested` bus event. Emits `request_tactical_set_stance` and `request_tactical_add/remove_from_escort`. |
| `ui/galactic_map/GalaxyContainer.gd` | 3D galaxy rendering root. Manages billboard tier (`MultiMeshInstance3D`) and mesh-star tier (`GalaxyStar` nodes). Handles LOD population, crossfade blending, spatial-grid queries, camera-follow vs world-aligned modes. | Reads catalog from `StarField` autoload. Drives `GalaxyBillboardField` and `GalaxyStar` tiers. Performance-monitored under `GalaxyMap.*` metrics. |
| `ui/galactic_map/GalaxyBillboardField.gd` | `MultiMeshInstance3D` manager for all billboard-tier stars. Populates instance transforms, colors, and custom data (destination flag). Provides `set_instance_alpha()` for crossfade. | Owned by `GalaxyContainer`. Uses custom shader `galaxy_billboard.gdshader`. |
| `ui/galactic_map/GalaxyStar.gd` | Individual mesh-star node (`Area3D` + `MeshInstance3D` + `CollisionShape3D`). Emissive sphere. Selectable via ray pick. Tracks blend alpha, reachability, and selection state. | Owned by `GalaxyContainer`. Appears only in galaxy-map mode within `lod_mesh_distance` range. |

### Reusable Components

| File | Responsibility |
|---|---|
| `ui/components/WeaponSlot.gd` | Single weapon slot panel. Header row (slot num / weapon name / ammo) + `HeatBar`. Active/inactive/empty visual states. Top accent bar (2px) when active. |
| `ui/components/StatBar.gd` | Filled bar (hull / power). `ProgressBar` with `StyleBoxFlat` track and fill overrides. Value label shifts to `STATUS_CRITICAL` on `mark_critical()`. |
| `ui/components/SegBar.gd` | Segmented bar (shields). 10 `ColorRect` segments in `HBoxContainer`. `set_ratio()` lights `floor(ratio * 10)` segments. |
| `ui/components/RosterRow.gd` | Fleet roster row. Icon placeholder, ship name/class labels, 3px HP bar (color by hull ratio), status string. Selected state shifts name/icon to `TAC_ACCENT`. |
| `ui/components/HeatBar.gd` | Heat bar with three flat states (cool/warm/critical). Critical runs a sin-wave pulse in `_process()`. `set_heat()` triggers instant state swap. |

### Dev Tools

| File | Responsibility |
|---|---|
| `scenes/tools/ShipViewer.gd` | Standalone dev scene. Discovers ships from `content/ships/`, loads scenes into a 3D stage, drives vertex-color material parameters, damage particle levels, rotation, and weapon firing. Wraps ship load in `PerformanceMonitor.begin/end("ShipViewer.load_ship")`. |
| `scenes/tools/ViewerCamera.gd` | Orbit camera. Right-mouse drag to orbit, scroll wheel to zoom. Clamps pitch to `[-80, 80]`. Never parents itself to the ship. |
| `scenes/tools/ui/ControlPanel.gd` | Color pickers (base/accent/glow/window), damage slider, rotation sliders (x/y/z), fire button. Emits signals upward to `ShipViewer`. |
| `scenes/tools/ui/ShipGrid.gd` | Scrollable thumbnail grid. Auto-generates placeholder triangle icons when thumbnails are missing. Emits `ship_selected` with the full definition dictionary. |

### Test Scenes

| File | Responsibility |
|---|---|
| `test/WeaponTest.gd` | **Temporary bootstrapper** for Phase 7 weapon/hardpoint testing. Manually assembles `HardpointComponent` and `WeaponComponent` nodes from JSON data. Temporary — to be deleted when ShipFactory is fully operational. |
| `test/WarpDriveTest.gd` | Solar system + warp drive integration test. Top-down camera, system cycling (R/N/B keys), warp status overlay. |
| `test/StarSystemTest.gd` | Fly-camera traversal of star-system LOD bands (galaxy → mid → close). Bookmarks (1-4), debug overlay with `PerformanceMonitor` counters. |
| `test/StarFieldTest.gd` | Galaxy catalog preview via `MultiMeshInstance3D`. Renders all stars as colored quads. Toggle destination-only view, nebula preview. |
| `test/SolarSystemTest.gd` | Solar system generation test. Archetype cycling, deterministic generation verification, play plane visualization. |
| `test/SolarPlayTest.gd` | Full-system play test. Combines SolarSystem + ChunkStreamer + Pilot/Tactical mode + Fleet Command (EscortQueue, FormationController, StanceController). Spawns player ship + fleet ships. |
| `test/ShipPhysicsTest.gd` | Ship physics + AI autopilot test. Fighter/corvette/destroyer stat presets. Right-click to set autopilot destination. |
| `test/ShipFactoryTest.gd` | ShipFactory pipeline verification. Spawns player and AI ships, prints hardpoint/weapon diagnostics. |
| `test/PilotLoopTest.gd` | Step 12-15 integration test. Player vs AI combat, mode toggle (Tab), fleet selection, move/attack orders, escort formation, chunk streaming. |
| `test/PilotHudTest.gd` | Extends `PilotLoopTest`, layers the **deprecated** `ui/pilot/PilotHUD.gd` on top via `CanvasLayer`. |
| `test/PerformanceMonitorTest.gd` | Simulates fake workloads to exercise `PerformanceMonitor` rolling averages and count metrics. Spawns the `PerformanceOverlay` and toggles with F3. |
| `test/CombatTest.gd` | Combat balancing scene. Player with mixed loadout + 2 enemies with varied weapons + stationary dummy target. Full debug UI panel (HP, shields, power, hardpoint heat, projectile counts, input state, FPS). |
| `test/CameraTest.gd` | Manual verification harness for `GameCamera` Pilot mode. Spawns ship, drives thrust/aim inputs, prints success-criteria checklist to console. |

---

## Dead Code Analysis

### Entire Files

| File | Status | Notes |
|---|---|---|
| `ui/pilot/PilotHUD.gd` | **Dead / Superseded** | Decisions log (2026-04-29) explicitly states this is superseded by `ui/PilotHUD.gd`. Left in place to avoid breaking `test/PilotHudTest.gd`. **Action required:** update `PilotHudTest.gd` to use the new event-bus-based HUD, then delete this file. |

### Dead Variables / Nodes (in living files)

| File | Line | Item | Issue |
|---|---|---|---|
| `ui/PilotHUD.gd` | 174–206 | `_target_lock` panel and all inner nodes (`_tgt_name_label`, `_tgt_hull_value`, `_tgt_dist_value`, `_tgt_threat_value`) | Panel is created with `visible = false` and never shown. No targeting system exists to drive the readouts. `_make_stat_readout()` returns labels that are never updated. Acknowledged in decisions log as "ready for wiring" but is effectively dead UI until targeting system is specced. |
| `scenes/tools/ShipViewer.gd` | 17 | `_ship_stage: Node3D` | Assigned via `@onready` (`$ShipStage`) but **never used**. The loaded ship is parented to `_ship_pivot` (line 158), not `_ship_stage`. |
| `ui/tactical/RosterRow.gd` | 139–143 | `_process()` HP bar resize logic | `current_ratio := _hp_fill.size.x / _hp_track.size.x` followed by `_hp_fill.size.x = _hp_track.size.x * current_ratio` is a **no-op** — it reassigns the same value. Intended to preserve ratio on track resize, but the math collapses to identity. Ratio should be cached as a member variable. |
| `test/PerformanceMonitorTest.gd` | 46, 53, 59 | `total` accumulator | Assigned inside simulation loops but never read. Harmless (work is still done to prevent optimization), but semantically dead. |

### Potentially Ineffective Code

| File | Line | Issue |
|---|---|---|
| `scenes/tools/ShipViewer.gd` | 284–287 | `_input()` returns early when hovering a GUI control, but does **not** call `get_viewport().set_input_as_handled()`. The event will still propagate to `ViewerCamera._input()`, so orbit may still trigger when the mouse is over UI panels. |

---

## Spec Deviations

### UI Design Spec (`feature_spec-ui_design.md`)

| Spec Requirement | Implementation | Deviation |
|---|---|---|
| **Corner-clip polygons** (§Panel Conventions) — `polygon(...)` clip paths per quadrant, 14px clip size. | `StyleBoxFlat` with `set_corner_radius_all(0)` (square corners). | **Deviation.** The spec's angular "utilitarian" clipped-corner aesthetic is not implemented. Godot's `StyleBoxFlat` cannot reproduce arbitrary polygon clips; this requires custom `PanelContainer` drawing or `NinePatchRect` textures. Currently all panels are simple rectangles. |
| **Tactical HUD** — `ui/TacticalHUD.tscn` / `.gd` with Fleet Selection, Sector Info, Fleet Roster, Order Toolbar panels. | Files do not exist. | **Missing.** Entire Tactical HUD scene and controller are absent. |
| **World-space overlays** — Selection rings, attack vectors, formation lines, patrol route, ship labels (§World-Space Overlays). | Not implemented anywhere. | **Missing.** No tactical world-space drawing exists. |
| **Weapon slots — exactly 4** at MVP (§Assumptions). | Dynamic slot count based on actual hardpoint discovery. | **Deviation (acceptable).** More flexible than spec but breaks the "exactly 4" assumption. Spec says ships with fewer than 4 leave remaining slots empty; implementation just creates as many slots as hardpoints. |
| **UITheme.tres font references** — "All token values implemented once in UITheme.tres... font: font-data" (§Godot Theme Resource). | `UITheme.tres` exists but has no font references. Fonts are applied programmatically via `UITokens.apply_font_label/data()`. | **Partial deviation.** Justified by "fonts not yet imported" (decisions log). Should be migrated to theme once font assets are in place. |
| **Target Lock panel visibility** — "Visible when a target is locked. Hidden otherwise." | `visible = false` hardcoded at build time. No targeting system signal exists. | **Partially implemented.** Panel structure is spec-compliant but has no data source. Decisions log acknowledges this as "ready for wiring." |
| **Performance: UI update < 0.5ms** | `PerformanceMonitor` instrumentation present. No profiling data included in this review. | Cannot verify from code alone. |

### Ship Viewer Spec (`feature_spec-ship_viewer.md`)

| Spec Requirement | Implementation | Deviation |
|---|---|---|
| **No dependency on gameplay systems** — "no dependency on GameEventBus, GameBootstrap, or any gameplay systems." | Uses `Engine.get_singleton("ServiceLocator")` to fetch `PerformanceMonitor`. | **Minor deviation.** Does not use `GameEventBus`, but does depend on `ServiceLocator` + `PerformanceMonitor` autoload. Acceptable per spec's own dependency table which lists `PerformanceMonitor` as required. |
| **Ship discovery from `content/ships/`** | Implementation adds auto-detection of `scene_path` if missing, thumbnail fallback, and scene validation. | **Extension, not deviation.** Goes beyond spec but improves robustness. |
| **Vertex color material application** | Spec shows only canonical shader (`ship_vertex_color.gdshader`). Implementation adds `_convert_standard_material()` for `StandardMaterial3D` → `ShaderMaterial` conversion. | **Extension.** Useful for ships that don't yet use the canonical shader. |
| **Rotation controls** | Not mentioned in spec. | **Extra feature.** Sliders for X/Y/Z rotation added in `ControlPanel.gd` and handled in `ShipViewer.gd`. |
| **Fire button disabled when WeaponSystem absent** | `_control_panel.set_fire_enabled(false)` + tooltip text set. | **Implemented correctly.** |
| **Material duplication confirmed** | `_apply_colors()` duplicates `ShaderMaterial` before mutation. | **Implemented correctly.** |
| **Weapon firing direction** | Spec: `Vector3.ZERO + ship.forward * 100.0`. Code: `_ship_pivot.global_position + (-_ship_pivot.global_transform.basis.z * 100.0)`. | **Minor deviation.** Uses `_ship_pivot` instead of `current_ship_node`. Functionally equivalent since ship is child of pivot, but spec did not mention a pivot node. |

---

## Opportunities for Improvement

### Code Quality & Maintainability

1. **Delete deprecated `ui/pilot/PilotHUD.gd`** after updating `test/PilotHudTest.gd` to use the canonical `ui/PilotHUD.gd` event-bus pattern (`player_ship_changed` instead of `set_player_ship()`).

2. **RosterRow HP bar resize bug** (`ui/components/RosterRow.gd:139–143`). The `_process()` resize logic is a no-op. Cache the hull ratio as a `float` member variable and apply it in `_process()`:
   ```gdscript
   var _cached_hull_ratio: float = 1.0
   # in _update_hp_bar(): _cached_hull_ratio = clamped
   # in _process(): _hp_fill.size.x = _hp_track.size.x * _cached_hull_ratio
   ```

3. **ShipViewer unused `_ship_stage`** (`scenes/tools/ShipViewer.gd:17`). Remove the `@onready` reference or use it as intended (parent the pivot to the stage, not root).

4. **ShipViewer shader parameter detection is brittle** (`_shader_has_param()` at line 213). String-searches shader source code for parameter names. In Godot 4, use `shader.get_shader_uniform_list()` instead:
   ```gdscript
   for u in shader.get_shader_uniform_list():
       if u["name"] == param_name: return true
   ```

5. **ShipViewer mouse-over-UI guard is ineffective** (`_input()` at line 284). Should call `get_viewport().set_input_as_handled()` when over UI to block `ViewerCamera._input()` from also receiving the event and orbiting.

6. **ContextMenu stance submenu logic is confusing** (`ui/tactical/ContextMenu.gd:62–63`). The `pass` statement with comment "Still show the menu for stance changes" is ambiguous. Refactor to explicit early-return or clear conditional branches.

7. **ModeSwitch mode validation** (`ui/ModeSwitch.gd:41`). `set_mode()` accepts any string without validation. Should assert `mode in [MODE_PILOT, MODE_TACTICAL]` or reject invalid values.

### Performance

8. **GalaxyContainer config re-parsing** (`ui/galactic_map/GalaxyContainer.gd:416–426`). `_get_config_float()` opens and parses `world_config.json` on every mode transition. Cache the parsed dictionary as a member variable after first read.

9. **Radar enemy query** (`ui/radar/Radar.gd:91`). `get_tree().get_nodes_in_group("ships")` iterates ALL ships every frame. For large battles this could be expensive. Consider narrowing to an "enemy_ships" group or caching the list with dirty-flag invalidation.

10. **GalaxyContainer._process() follow mode** (`ui/galactic_map/GalaxyContainer.gd:76–84`). Sets `global_transform` every frame to camera position. This is necessary for the visual effect, but ensure `top_level = true` is set so parent transforms don't compound.

### Architectural / Cross-System

11. **Missing Tactical HUD** is the largest gap. The spec defines 5 panels (Mode Tag, Fleet Selection, Sector Info, Fleet Roster, Order Toolbar) plus world-space overlays. None exist. This blocks full Tactical mode UI completion.

12. **Target Lock panel wiring** requires a targeting system spec and `GameEventBus` signals (e.g., `target_locked`, `target_lost`). The panel structure is ready but the backend system is not specced.

13. **CombatTest loadout comment mismatch** (`test/CombatTest.gd:401–406`). Comment says "port=autocannon LMB, stbd=pulse laser RMB" but code assigns `pulse_laser` to port and `beam_laser` to stbd. Comment should be updated to match code.

14. **WeaponTest uses direct `ServiceLocator.GetService()` call** (`test/WeaponTest.gd:15`). Most other files use `Engine.get_singleton("ServiceLocator")` then `.GetService()`. While this may work if the class is registered as a singleton, it's inconsistent and may fail if the singleton name differs from the class name.

15. **EscortPanel uses `instance_from_id()`** (`ui/tactical/EscortPanel.gd:85`). If a ship is freed, `instance_from_id()` can return a dangling reference. The code checks `is_instance_valid()`, which is good, but relying on Object IDs for long-lived UI is fragile. Consider using weak references or re-querying from a registry.

---

## Missing Implementations

| Item | Spec Reference | Status |
|---|---|---|
| `ui/TacticalHUD.tscn` / `ui/TacticalHUD.gd` | §Tactical HUD Layout | **Missing** — entire scene absent |
| Tactical world-space overlays (selection rings, attack vectors, formation lines, patrol route, ship labels) | §World-Space Overlays | **Missing** |
| Targeting system backend (signals for target lock/unlock) | §Target Lock | **Not specced yet** — panel structure exists but has no data source |
| `UITheme.tres` font references | §Godot Theme Resource | **Partial** — fonts applied programmatically until font assets imported |
| Tactical mode PerformanceMonitor instrumentation (`UI.tactical_hud_update`) | §Performance Instrumentation | **Missing** (because Tactical HUD is missing) |
| Kill feed component | §Assumptions | **Deferred per spec** |
| Font override verification test | §Success Criteria | **Not implemented** (test that sets a third font in theme and verifies nothing changes) |

---

## File Inventory

| File | Status | Notes |
|---|---|---|
| `docs/spec/feature_spec-ui_design.md` | Spec | Authoritative source of truth for UI layer |
| `docs/spec/feature_spec-ship_viewer.md` | Spec | Authoritative source for dev tool |
| `ui/UITokens.gd` | ✅ Implemented | All constants match spec. Font helpers have graceful fallback. |
| `ui/UITheme.tres` | ✅ Implemented | No font references yet (deferred until fonts imported). |
| `ui/ModeSwitch.gd` | ✅ Implemented | Clean event-only coupling. Could validate mode strings. |
| `ui/PilotHUD.gd` | ✅ Implemented | Five panels + hit flash. Target Lock panel is built but invisible (no targeting system yet). |
| `ui/PilotHUD.tscn` | ✅ Implemented | Minimal scene; all layout done in script. |
| `ui/pilot/PilotHUD.gd` | 🔴 Superseded / Dead | Should be deleted after `test/PilotHudTest.gd` is updated. |
| `ui/debug/PerformanceOverlay.gd` | ✅ Implemented | Clean metric display. Pad functions are primitive but functional. |
| `ui/radar/Radar.gd` | ✅ Implemented | `_draw()`-based. Matches spec colors and dimensions. |
| `ui/radar/Radar.tscn` | ✅ Implemented | Minimal container scene. |
| `ui/tactical/WarpPlotMenu.gd` | ✅ Implemented | Thin popup. Could use named constants for menu IDs instead of magic numbers. |
| `ui/tactical/EscortPanel.gd` | ✅ Implemented | Functional. Ship-name resolution via `instance_from_id()` is fragile. |
| `ui/tactical/ContextMenu.gd` | ✅ Implemented | Dynamic submenu population works. Self-reference guard for player ship is present. |
| `ui/tactical/TacticalHUD.gd` | ❌ Missing | Entire file absent per spec |
| `ui/tactical/TacticalHUD.tscn` | ❌ Missing | Entire file absent per spec |
| `ui/galactic_map/GalaxyContainer.gd` | ✅ Implemented | Complex LOD + crossfade logic. Config re-parsing on mode change is inefficient. |
| `ui/galactic_map/GalaxyBillboardField.gd` | ✅ Implemented | Clean `MultiMeshInstance3D` manager. |
| `ui/galactic_map/GalaxyStar.gd` | ✅ Implemented | Simple emissive sphere. Selectable. |
| `ui/components/WeaponSlot.gd` | ✅ Implemented | Matches spec active/inactive/empty states. |
| `ui/components/StatBar.gd` | ✅ Implemented | Filled bar with critical color override. |
| `ui/components/SegBar.gd` | ✅ Implemented | 10-segment shield bar. Matches spec exactly. |
| `ui/components/RosterRow.gd` | ✅ Implemented | HP bar resize logic in `_process()` is buggy (no-op). |
| `ui/components/HeatBar.gd` | ✅ Implemented | Three-state + pulse. Matches spec thresholds and timing exactly. |
| `scenes/tools/ShipViewer.gd` | ✅ Implemented | Extra features: auto scene-path detection, `StandardMaterial3D` conversion, rotation sliders. Unused `_ship_stage` node. |
| `scenes/tools/ViewerCamera.gd` | ✅ Implemented | Clean orbit math. Clamps pitch correctly. |
| `scenes/tools/ui/ControlPanel.gd` | ✅ Implemented | Thin signal-emitter. Well-structured. |
| `scenes/tools/ui/ShipGrid.gd` | ✅ Implemented | Auto-generated placeholder icons are a nice touch. |
| `test/WeaponTest.gd` | ✅ Implemented | Temporary bootstrapper. Marked for deletion when ShipFactory is complete. |
| `test/WarpDriveTest.gd` | ✅ Implemented | Warp-specific overlay. System cycling. |
| `test/StarSystemTest.gd` | ✅ Implemented | Fly-camera + bookmarks + LOD debug. |
| `test/StarFieldTest.gd` | ✅ Implemented | MultiMesh galaxy preview. Nebula rendering. |
| `test/SolarSystemTest.gd` | ✅ Implemented | Archetype cycling. Play plane visualization. |
| `test/SolarPlayTest.gd` | ✅ Implemented | Full integration. Creates Tactical UI canvas but no Tactical HUD scene. |
| `test/ShipPhysicsTest.gd` | ✅ Implemented | Preset switching + autopilot destination setting. |
| `test/ShipFactoryTest.gd` | ✅ Implemented | Prints hardpoint diagnostics. Clean verification scene. |
| `test/PilotLoopTest.gd` | ✅ Implemented | Comprehensive integration test with checklist comments. |
| `test/PilotHudTest.gd` | ⚠️ Partial | Uses deprecated `ui/pilot/PilotHUD.gd`. Needs migration. |
| `test/PerformanceMonitorTest.gd` | ✅ Implemented | Fake workload simulation. Exercises all canonical metric names. |
| `test/CombatTest.gd` | ✅ Implemented | Rich debug UI. Loadout comment does not match code. |
| `test/CameraTest.gd` | ✅ Implemented | Manual verification checklist printed to console. |

---

## Summary

**Strengths:**
- The token-driven UI architecture is clean and strictly followed. No hardcoded colors or fonts in any component.
- `PilotHUD.gd` is a well-structured programmatic UI with proper event-bus coupling and PerformanceMonitor instrumentation.
- Reusable components (`StatBar`, `SegBar`, `HeatBar`, `WeaponSlot`, `RosterRow`) are self-contained and spec-compliant.
- The Ship Viewer dev tool exceeds the spec in robustness (auto scene-path detection, fallback material conversion).
- Test scenes are comprehensive and include manual verification checklists in comments.

**Critical Gaps:**
1. **Tactical HUD is entirely missing** — this is the largest blocker for Tactical mode completeness.
2. **Deprecated `ui/pilot/PilotHUD.gd` still exists** and `test/PilotHudTest.gd` depends on it.
3. **Corner-clip polygon panel shapes** are not implemented — all panels are rectangles.
4. **Target Lock panel** has no backend targeting system to drive it.

**Recommended Priority:**
1. Build `ui/TacticalHUD.gd` + `.tscn` (Fleet Roster, Order Toolbar, Fleet Selection, Sector Info).
2. Migrate `test/PilotHudTest.gd` to canonical `ui/PilotHUD.gd`, then delete `ui/pilot/PilotHUD.gd`.
3. Implement tactical world-space overlays (selection rings, attack vectors) or spec them separately.
4. Fix `RosterRow` `_process()` HP bar resize logic.
5. Cache `world_config.json` in `GalaxyContainer` instead of re-parsing on every mode transition.
