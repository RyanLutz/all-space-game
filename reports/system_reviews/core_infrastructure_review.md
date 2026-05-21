# Core Infrastructure Code Review Report

**Project:** All Space — Space Combat Simulation  
**Scope:** Core Infrastructure Systems  
**Date:** 2026-05-16  
**Reviewer:** Code Review Agent  

---

## System Overview

### ServiceLocator (`core/services/ServiceLocator.cs`)

A C# autoload singleton that acts as the global service registry. It provides:

- **`Register(name, service)`** — Called by `GameBootstrap` during startup to register each core service.
- **`GetService(name)`** — Instance method for GDScript systems to retrieve services.
- **`Get(name)`** — Static helper for C# systems to look up services without holding an instance reference.

**Responsibilities:** Decouples service creation from consumption. Every system looks up its dependencies through the registry rather than hardcoding node paths or using `get_node()`.  
**Architecture Fit:** Lowest-level dependency. Registered as Godot autoload #1 in `project.godot`.

### GameBootstrap (`core/GameBootstrap.gd`)

A GDScript autoload that orchestrates startup order. It instantiates each core service, adds it to the scene tree as a child of itself, and registers it with `ServiceLocator`.  

**Responsibilities:**
1. Wires up `PerformanceMonitor`, `ContentRegistry`, `GameEventBus`, `PlayerState`, `ProjectileManager`, and `VFXManager`.
2. Registers all Godot `Performance.add_custom_monitor()` calls in one place to avoid duplicate-registration errors.

**Architecture Fit:** Sits just above `ServiceLocator` in the bootstrap hierarchy. All other systems depend on the services it creates.

### PerformanceMonitor (`core/services/PerformanceMonitor.gd`)

A lightweight instrumentation service providing per-call timing (rolling 60-frame window) and integer count tracking.

**Responsibilities:**
- `begin(metric)` / `end(metric)` — Wrap critical loops to measure execution time.
- `set_count(metric, value)` — Report entity counts each frame.
- Query methods: `get_avg_ms()`, `get_peak_ms()`, `get_count()`.
- `reset_peaks()` — Clear peak values.
- `get_all_metrics()` — Returns a dictionary of all tracked timings and counts (used by the debug overlay).

**Architecture Fit:** Cross-cutting concern. Every system is expected to instrument operations > 0.1ms. The monitor is registered first in the bootstrap sequence.

### GameEventBus (`core/GameEventBus.gd`)

A signal-only singleton containing zero logic and zero state. All cross-system communication goes through its signals.

**Responsibilities:**
- Defines 40+ signals grouped by category: Combat, Requests, Ship State, AI, World, Game Mode, Tactical Orders, Escort & Formation, Damage, Solar System, Warp, Station, Player State, Cinematics, Debug.
- Systems connect to signals in their own `_ready()` and emit via the shared reference obtained from `ServiceLocator`.

**Architecture Fit:** The lowest-level dependency in the project after `ServiceLocator`. No system should call methods on another system directly.

### ContentRegistry (`core/services/ContentRegistry.gd`)

A content indexing service that scans `/content/` folders at startup and builds in-memory dictionaries of ships, weapons, modules, and effects. Also loads `/data/factions.json` and `/data/ai_profiles.json`.

**Responsibilities:**
- `_scan_directory()` — Iterates folder-per-item structure, reads JSON, indexes by folder name.
- `_load_json()` — File I/O with parse error handling.
- Public API: `get_ship()`, `get_weapon()`, `get_module()`, `get_effect()`, `get_faction()`, `get_ai_profile()`, `get_all_ids()`, `get_asset_path()`, `get_variant()`, `get_class_for_variant()`.

**Architecture Fit:** Must exist before any ship spawns. Enables data-driven design — adding a new ship requires only a new folder, no code changes.

### PlayerState (`core/services/PlayerState.gd`)

A small service that tracks the currently active player ship.

**Responsibilities:**
- `set_active_ship(ship)` — Updates `active_ship` and emits `player_ship_changed` on `GameEventBus`.
- `get_active_ship()` — Returns the current ship.
- `clear_active_ship()` — Clears the reference and emits `null`.

**Architecture Fit:** Decouples camera, input, and UI from hardcoded ship references. All systems listen to `player_ship_changed` rather than polling.

### PerformanceOverlay (`ui/debug/PerformanceOverlay.gd` + `.tscn`)

An in-game debug overlay (CanvasLayer, layer 100) toggled by **F3**. Displays live performance stats in a monospace font.

**Responsibilities:**
- `_input()` — Toggles visibility on F3.
- `_process()` — Queries `PerformanceMonitor.get_all_metrics()` each frame and formats a text report with timings, counts, and frame-budget percentage.
- `METRIC_DISPLAY_NAMES` — Maps canonical metric names to human-readable labels.

**Architecture Fit:** Observability from day one. Survives scene changes if added as a root child. The overlay itself has no gameplay impact.

---

## Dead Code Analysis

| Location | Issue | Notes |
|---|---|---|
| `PerformanceMonitor.gd:49` | `reset_peaks()` | Defined but never called by any reviewed system. |
| `GameEventBus.gd:5` | `signal shield_hit(ship: Node3D, hit_position_local: Vector3)` | Not documented in `feature_spec-game_event_bus_signals.md`. No emitter or listener is listed. |
| `GameEventBus.gd:39` | `signal star_exclusion_entered(star_id: int, ship_id: int)` | Undocumented in spec. Duplicates `exclusion_zone_entered` (line 74) but with `int` IDs instead of `Node` refs, violating the spec's type contract. |
| `GameEventBus.gd:45-46` | `galactic_map_toggled`, `warp_destination_selected` | Undocumented signals. No emitter/listener documented. |
| `GameEventBus.gd:80` | `signal warp_destination_plotted(destination: Vector3)` | Undocumented signal. No emitter/listener documented. |
| `ContentRegistry.gd:136-145` | `get_variant()`, `get_class_for_variant()` | Extended API beyond spec. Not dead, but undocumented. |
| `PerformanceOverlay.gd:15` | `font.font_names` setup | Runs every `_ready()`, but font is only needed if label exists. Minor overhead. |

**Note on `projectile_spawned`:** The spec explicitly marks this signal as "defined but not yet emitted" — this is intentional reservation, not dead code.

---

## Spec Deviations

### 1. PerformanceMonitor Custom Monitor Registration Location

**Spec says (`feature_spec-performance_monitor.md` lines 135-148):**
> Register these in `_ready()` so they appear in Godot's built-in debugger graphs.

**Code does:**
Custom monitors are registered in `GameBootstrap._register_custom_monitors()` (line 75 of `GameBootstrap.gd`), not in `PerformanceMonitor._ready()`.

**Impact:** Low. The deviation is explicitly justified by a comment in `GameBootstrap.gd` (lines 70-74): "to avoid duplicate-registration errors when systems with multiple instances each try to register their own monitor." This is a valid architectural decision, but the spec should be updated to reflect it.

### 2. PerformanceMonitor API Extension

**Spec API (lines 57-75):** Does not include `get_all_metrics()`.

**Code does:** `PerformanceMonitor.gd:52-64` adds `get_all_metrics()` returning a structured Dictionary of timings and counts.

**Impact:** Low. The method is used by `PerformanceOverlay` and is a reasonable convenience. The spec should be updated.

### 3. GameEventBus Undocumented Signals

**Spec requires:** All signals listed in the document must be defined in `GameEventBus.gd`, and adding a new signal requires a row in the document.

**Code has these signals NOT in the spec:**
- `shield_hit` (line 5)
- `star_exclusion_entered` (line 39) — also uses `int` IDs instead of `Node` references, violating Section "Type Contract"
- `galactic_map_toggled` (line 45)
- `warp_destination_selected` (line 46)
- `warp_destination_plotted` (line 80)

**Impact:** Medium. Undocumented signals create invisible dependencies. Future refactoring may break unknown listeners.

### 4. GameEventBus `star_exclusion_entered` vs `exclusion_zone_entered`

**Spec defines (line 390):** `exclusion_zone_entered(ship: Node, star_index: int)`  
**Code also has:** `star_exclusion_entered(star_id: int, ship_id: int)` (line 39)

The spec's type contract (lines 30-31) says: "Entity references use `Node` (not `Node3D` or `CharacterBody2D`)." The `star_exclusion_entered` signal uses raw `int` IDs, which forces every listener to call `instance_from_id()` and null-check. This is both a spec deviation and a code-smell duplicate.

**Recommendation:** Remove `star_exclusion_entered` and use only `exclusion_zone_entered`.

### 5. GameBootstrap Autoload Double-Instantiation

**Spec says (core_spec.md line 142):** `ServiceLocator` is a C# autoload registry. `PerformanceMonitor` is registered before any other system via `GameBootstrap.gd`.

**Code does:** `project.godot` lists `PerformanceMonitor` as an autoload **before** `GameBootstrap`. This means Godot instantiates it once as an autoload node, then `GameBootstrap` instantiates a **second** instance and registers that one with `ServiceLocator`. The first instance is orphaned.

**Impact:** Medium. Wastes one node instance and is confusing. Either remove `PerformanceMonitor` from `project.godot` autoloads (recommended), or have `GameBootstrap` look up the existing autoload instead of `.new()`-ing it.

### 6. ContentRegistry Data Loading Scope

**Spec says (core_spec.md Section 11):** `ContentRegistry` scans `/content/` at startup and indexes everything.

**Code does:** Also loads `factions.json` and `ai_profiles.json` from `/data/` (lines 27-28, 79-90).

**Impact:** Low. The spec's rule of thumb (line 429-430) says system config tables go in `/data/`, so loading them is reasonable. However, it is an undocumented extension.

### 7. ContentRegistry Error Handling Gap

**Code:** `_load_json()` returns `{}` on parse error. `_scan_directory()` checks `if data != null`, but since `{}` is not `null`, it proceeds to index an empty dictionary.

**Impact:** Low. An empty dictionary will still be stored under the content ID, which could cause downstream crashes when systems expect required keys.

### 8. PlayerState `display_name` Assumption

**Code (`PlayerState.gd:20`):**
```gdscript
print("[PlayerState] Active ship set: %s" % (ship.display_name if ship else "null"))
```

`active_ship` is typed as `RigidBody3D`. `RigidBody3D` does not have a `display_name` property. If a non-null ship is passed, this line will crash at runtime.

**Impact:** Medium. This is a latent runtime error. Should use `ship.get("display_name")` or type `active_ship` as the project's `Ship` class.

### 9. PerformanceOverlay `visible` Shadow Variable

**Code (`PerformanceOverlay.gd:16`):**
```gdscript
var _visible: bool = false
```

`CanvasLayer` already inherits a `visible` property. The script declares a shadow variable `_visible`, then in `_input` sets `visible = _visible` (the node property). In `_process` it checks `if not _visible` (the script variable). This works by accident but is fragile.

**Impact:** Low. Should rename to `_overlay_visible`.

---

## Opportunities for Improvement

### 1. ContentRegistry Directory Handle Leak

**Location:** `ContentRegistry.gd:43-58`  
**Issue:** `DirAccess.list_dir_begin()` is not paired with `list_dir_end()`.  
**Fix:** Add `dir.list_dir_end()` after the while loop.

### 2. PerformanceOverlay Missing Display Names

**Location:** `PerformanceOverlay.gd:18-37` (`METRIC_DISPLAY_NAMES`)  
**Issue:** Many custom monitors registered in `GameBootstrap._register_custom_monitors()` (lines 95-112) lack display names. The overlay will show raw metric strings for:
- `VFXManager.active_effects`, `VFXManager.pool_reclaim`, `VFXManager.explosion_spawn`
- `SolarSystem.planet_count`, `SolarSystem.belt_count`, `SolarSystem.station_count`, `SolarSystem.orbit_update`, `SolarSystem.origin_shift`
- `StarField.star_count`

**Fix:** Add entries to `METRIC_DISPLAY_NAMES` or ensure all registered monitors have human-readable mappings.

### 3. PerformanceOverlay Not Instantiated at Runtime

**Issue:** `PerformanceOverlay.tscn` exists, but no reviewed file actually instantiates it or adds it to the scene tree. It is not an autoload in `project.godot`.

**Fix:** Either add it as an autoload in `project.godot`, or instantiate it in `GameBootstrap._ready()`.

### 4. GameBootstrap Missing Null Guard for Custom Monitors

**Location:** `GameBootstrap.gd:76`  
**Issue:** `var perf = _service_locator.GetService("PerformanceMonitor")` is not null-checked before being passed to `Performance.add_custom_monitor()`. If registration failed earlier, this will crash.

**Fix:** Add `if perf == null: push_error(...); return`.

### 5. ContentRegistry Weapons Double-Key Edge Case

**Location:** `ContentRegistry.gd:54-57`  
**Issue:** If a weapon's `weapon_id` differs from its folder name, the same Dictionary object is stored under two keys. Mutating one will mutate the other (reference sharing). This is likely intentional, but if one is ever duplicated later (e.g., via `duplicate()`), they will diverge silently.

**Fix:** Document the aliasing behavior in a comment, or store a shallow copy for the alias.

### 6. PerformanceMonitor O(n) Average Calculation

**Location:** `PerformanceMonitor.gd:35-41`  
**Issue:** `get_avg_ms()` sums the entire 60-element array every call. With 60 frames this is negligible, but if the window grows or many metrics are queried per frame, it adds up.

**Fix:** Cache the running sum and update it on `end()`. Not urgent at WINDOW_SIZE=60.

### 7. GameEventBus Signal Name Consistency

**Issue:** The spec's naming convention (past tense for events, present tense for requests) is mostly followed, but `star_exclusion_entered` should be `exclusion_zone_entered` to match the documented signal.

### 8. ServiceLocator C# `Get()` Static Helper Nullability

**Location:** `ServiceLocator.cs:41-50`  
**Issue:** `Get()` returns `null` if the singleton isn't found, but C# callers may not null-check. The method signature returns `Node`, not `Node?`, but Godot's C# bindings may not enforce nullability.

**Fix:** Document the null-return contract in XML doc comments (already partially done).

---

## Missing Implementations

| Item | Spec Reference | Status |
|---|---|---|
| `PerformanceOverlay` runtime instantiation | `feature_spec-performance_monitor.md` lines 173-174 | **Missing** — Scene exists but is not added to the tree by any reviewed file. |
| `PerformanceMonitor` removal from `project.godot` autoloads | Core Spec build order | **Missing** — Double-instantiation bug. |
| `GameEventBus` signal audit & cleanup | `feature_spec-game_event_bus_signals.md` lines 427-437 | **Partial** — Several undocumented signals exist in code. |
| `ContentRegistry` `list_dir_end()` | Resource management best practice | **Missing** — Directory handle leak. |
| `PlayerState` safe `display_name` access | `PlayerState.gd:20` | **Missing** — Will crash on non-null ships without `display_name`. |
| `GameBootstrap` null-check for `PerformanceMonitor` service | Defensive programming | **Missing** — Unprotected custom monitor registration. |

---

## File Inventory

| File | Status | Notes |
|---|---|---|
| `docs/spec/core_spec.md` | ✅ Reviewed | Authoritative architecture document |
| `docs/spec/feature_spec-performance_monitor.md` | ✅ Reviewed | Performance instrumentation contract |
| `docs/spec/feature_spec-game_event_bus_signals.md` | ✅ Reviewed | Signal catalog |
| `core/services/ServiceLocator.cs` | ✅ Implemented | C# autoload; clean and minimal |
| `core/GameBootstrap.gd` | ✅ Implemented | Startup orchestration; has minor null-safety gaps |
| `core/GameEventBus.gd` | ✅ Implemented | Contains undocumented signals (see Deviations) |
| `core/services/PerformanceMonitor.gd` | ✅ Implemented | Matches spec API; adds `get_all_metrics()` |
| `core/services/ContentRegistry.gd` | ✅ Implemented | Extended beyond spec (factions, AI profiles); minor leak |
| `core/services/PlayerState.gd` | ✅ Implemented | Latent crash on `display_name` access |
| `ui/debug/PerformanceOverlay.gd` | ✅ Implemented | Shadow variable issue; missing display names |
| `ui/debug/PerformanceOverlay.tscn` | ✅ Implemented | Scene not instantiated at runtime |
| `data/factions.json` | ✅ Present | 3 factions, well-structured |
| `data/damage_types.json` | ✅ Present | 4 damage types with shield/hull multipliers |
| `data/ai_profiles.json` | ✅ Present | 2 profiles (default, fleet_default) |
| `data/world_config.json` | ✅ Present | Extensive tuning for chunks, starfield, galaxy map, warp, orchestrator |
| `data/solar_system_archetypes.json` | ✅ Present | 5 archetypes with generation and visual params |

---

## Summary

The core infrastructure is **solid and well-architected**. The separation of concerns between `ServiceLocator`, `GameBootstrap`, `GameEventBus`, `PerformanceMonitor`, and `ContentRegistry` is clean, and the data-driven content model is correctly implemented. The primary issues are:

1. **Spec-code drift** in `GameEventBus` — several signals exist in code but not in the spec.
2. **A latent runtime crash** in `PlayerState` assuming `display_name` on `RigidBody3D`.
3. **A resource leak** in `ContentRegistry` missing `list_dir_end()`.
4. **A missing integration** — `PerformanceOverlay` is built but never instantiated.
5. **A double-instantiation bug** — `PerformanceMonitor` is both an autoload and manually instantiated by `GameBootstrap`.

All issues are fixable with small, targeted changes. No architectural redesign is needed.
