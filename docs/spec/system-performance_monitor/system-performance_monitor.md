# PerformanceMonitor — System Specification
*Tier 2 · Cross-Cutting Observability Service*

---

## Overview

`PerformanceMonitor` is an always-on observability service that provides per-system timing data, custom metric tracking, and an in-game debug overlay. It is the first system initialized and the last dependency any other system spec needs to satisfy before declaring itself complete.

**Design goals:**
- A single, consistent instrumentation contract across all systems
- Overhead low enough to leave enabled in release builds
- Surfaces data inside both the in-game overlay and Godot's built-in Performance debugger graphs
- One authoritative table of canonical metric names — no system invents its own

---

## Scene Tree Position

`PerformanceMonitor` is the first autoload in `project.godot`, so it is ready before any other system. It has no parent gameplay node and is never a child of a scene that can be unloaded. `GameBootstrap` (also an autoload) registers the Godot custom monitors.

`PerformanceOverlay` is a `CanvasLayer` scene. `Main.tscn` and some test scenes instance it at the scene root, never under a gameplay node.

---

## Canonical Metric Names

All metric names use the format `"System.method"`. These exact strings must be used everywhere — in instrumentation calls, in the overlay display table, and in Godot custom monitor registrations.

The canonical table is `core_spec.md §7`. This spec does not repeat it. New systems must add their metric names to that table — with an accepted spec update — before implementation begins.

---

## Public API

`PerformanceMonitor` exposes three categories of calls. These are the only ways any
other system interacts with it.

**Timing** — wraps a named critical section and records elapsed time.
- `begin(metric)` / `end(metric)`

**Counters** — sets the current value of a named count metric.
- `set_count(metric, value)`
- `add_count(metric, delta)` — for counts several instances share (P4): each writer adds the change of its own part

**Query** — returns rolling average, peak, or current count for a named metric.
- `get_avg_ms(metric)`, `get_peak_ms(metric)`, `get_count(metric)`
- `get_total_ms(metric)` — cumulative ms of every `begin`/`end` pair since start (P7). A
  caller takes the difference over a window and divides by the frames in it: for per-instance
  metrics (one call per ship or weapon) this is the per-frame sum, which the 60-sample
  average cannot give (`test/StressTest.gd`)

Rolling averages are computed over a 60-frame window. Peak values persist until
`reset_peaks()`. `get_all_metrics()` returns every timing and count for the overlay.

---

## Godot Custom Monitors

Custom monitors appear in the debugger's graph panel under the `DeepMarch/` namespace. `GameBootstrap._register_custom_monitors()` registers 18 of them once at startup; `GalaxyContainer` registers the 3 galaxy-map monitors (guarded by `has_custom_monitor`).

| Godot Monitor Name | Backing Metric |
|---|---|
| `DeepMarch/projectiles_active` | `ProjectileManager.dumb_active_count` + `ProjectileManager.guided_active_count` |
| `DeepMarch/ai_ships_active` | `AIController.active_count` |
| `DeepMarch/ships_active` | `Ships.active_count` |
| `DeepMarch/location_entities` | `LocationManager.entity_count` |
| `DeepMarch/location_ships` | `LocationManager.ship_count` |
| `DeepMarch/projectile_ms` | `ProjectileManager.dumb_update` (avg) |
| `DeepMarch/ai_ms` | `AIController.state_updates` (avg) |
| `DeepMarch/physics_ms` | `Physics.thruster_allocation` (avg) |
| `DeepMarch/ship_assembly_ms` | `ShipFactory.assemble` (avg) |
| `DeepMarch/content_load_ms` | `ContentRegistry.load` (avg) |
| `DeepMarch/fx_active_atoms` | `EffectsService.active_atoms` |
| `DeepMarch/fx_active_sustained` | `EffectsService.active_sustained` |
| `DeepMarch/fx_pool_build_ms` | `EffectsService.pool_build` (avg) |
| `DeepMarch/fx_pool_reclaim_ms` | `EffectsService.pool_reclaim` (avg) |
| `DeepMarch/fx_composite_spawn_ms` | `EffectsService.composite_spawn` (avg) |
| `DeepMarch/star_count` | `StarField.system_count` |
| `DeepMarch/location_instances_active` | `LocationManager.active_instances` |
| `DeepMarch/location_activate_ms` | `LocationManager.activate` (avg) |
| `DeepMarch/galaxy_mesh_stars` | `GalaxyMap.mesh_star_nodes` |
| `DeepMarch/galaxy_billboard_stars` | `GalaxyMap.billboard_instances` |
| `DeepMarch/galaxy_population_ms` | `GalaxyMap.population_update` (avg) |

---

## In-Game Debug Overlay

`PerformanceOverlay` is toggled by **F3**. It renders live metrics over the game view
without affecting gameplay. Display format shows metric name, active count, average
time, and peak time per metric, plus a frame-budget summary line.

**Overlay constraints:**
- Must use a monospace font; proportional fonts break column alignment.
- Every entry must have a unique display string to avoid ambiguous rows.

The overlay lists every timing metric (average, plus peak when peak > 1.5 × average) and
every count metric from `get_all_metrics()`. `METRIC_DISPLAY_NAMES` in
`PerformanceOverlay.gd` gives the display string; a metric without an entry shows its raw name.
The last line is the sum of the averages against the frame budget (1000 / `Engine.max_fps`, 60 when 0).

---

## Integration Contract

**Every system spec must include a "Performance Instrumentation" section** that specifies:

1. Which `begin()` / `end()` pairs to add, and the call site within the system
2. Which `set_count()` calls to add, and when in the frame they fire
3. Whether the system owns a count metric that requires a Godot custom monitor registration

**Instrumentation rules:**
- Only instrument operations expected to take more than 0.1ms
- Wrap the entire critical loop — never instrument individual iterations inside it
- `begin()` and `end()` calls must always be paired; ensure pairing holds under error conditions
- Use only canonical metric names from `core_spec.md §7`

---

## Files

```
/core/services/
    PerformanceMonitor.gd

/ui/debug/
    PerformanceOverlay.tscn
    PerformanceOverlay.gd
```

---

## Dependencies

- None. `PerformanceMonitor` is the first autoload and initializes first

---

## Success Criteria

- [ ] `PerformanceMonitor` is registered before any other system initializes
- [ ] All custom monitors are visible in Godot's Performance debugger graph panel under `DeepMarch/`
- [ ] F3 toggles the overlay on and off without affecting gameplay or physics
- [ ] All subsequent system specs include a Performance Instrumentation section
- [ ] Overhead of the monitor itself is below 0.05ms per frame with all systems reporting
