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

`PerformanceMonitor` is registered as a global service via `ServiceLocator` during `GameBootstrap`, before any other system initializes. It has no parent gameplay node and is never a child of a scene that can be unloaded.

`PerformanceOverlay` is a `CanvasLayer` added as a direct child of the root scene. It is never parented to a gameplay node, so it survives scene transitions.

---

## Canonical Metric Names

All metric names use the format `"System.method"`. These exact strings must be used everywhere — in instrumentation calls, in the overlay display table, and in Godot custom monitor registrations. Consistency is required for overlay alignment and debugger graph continuity.

| System | Metric Name |
|---|---|
| Dumb projectile pool update | `ProjectileManager.dumb_update` |
| Guided projectile pool update | `ProjectileManager.guided_update` |
| Projectile collision checks | `ProjectileManager.collision_checks` |
| AI state machine updates | `AIController.state_updates` |
| Ship thruster allocation (integrate\_forces) | `Physics.thruster_allocation` |
| Hit detection / component resolve | `HitDetection.component_resolve` |
| ~~Chunk load~~ | ~~`ChunkStreamer.load`~~ (removed in P3) |
| ~~Chunk unload~~ | ~~`ChunkStreamer.unload`~~ (removed in P3) |
| Active dumb projectiles (count, summed over instances) | `ProjectileManager.dumb_active_count` |
| Active guided projectiles (count, summed over instances) | `ProjectileManager.guided_active_count` |
| Active AI ships (count) | `AIController.active_count` |
| Active physics bodies (count) | `Physics.active_bodies` |
| Active ships (count) | `Ships.active_count` |
| ~~Loaded chunks (count)~~ | ~~`ChunkStreamer.loaded_chunks`~~ (removed in P3) |

Revision metrics (`LocationManager.*`, `Net.*`, split projectile counts) are listed in
`core_spec.md §7`, which is the canonical table.
| Content registry startup scan | `ContentRegistry.load` |

New systems must add their metric names to this table — with an accepted spec update — before implementation begins.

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
explicitly reset. Full method signatures and implementation details live in
`phase-performance_overlay.md` (tier 3 — not yet written).

---

## Godot Custom Monitors

On initialization, `PerformanceMonitor` registers a set of custom monitors with Godot's `Performance` singleton. These appear in the debugger's graph panel under the `AllSpace/` namespace and update every frame automatically.

| Godot Monitor Name | Backing Metric |
|---|---|
| `AllSpace/projectiles_active` | `ProjectileManager.dumb_active_count` + `ProjectileManager.guided_active_count` |
| `AllSpace/ai_ships_active` | `AIController.active_count` |
| `AllSpace/location_entities` | `LocationManager.entity_count` |
| `AllSpace/location_ships` | `LocationManager.ship_count` |
| `AllSpace/location_instances_active` | `LocationManager.active_instances` |
| `AllSpace/location_activate_ms` | `LocationManager.activate` (avg) |
| `AllSpace/projectile_ms` | `ProjectileManager.dumb_update` (avg) |
| `AllSpace/ai_ms` | `AIController.state_updates` (avg) |
| `AllSpace/physics_ms` | `Physics.thruster_allocation` (avg) |

---

## In-Game Debug Overlay

`PerformanceOverlay` is toggled by **F3**. It renders live metrics over the game view
without affecting gameplay. Display format shows metric name, active count, average
time, and peak time per metric, plus a frame-budget summary line.

**Overlay constraints:**
- Must use a monospace font; proportional fonts break column alignment.
- Every entry must have a unique display string to avoid ambiguous rows.

Full overlay layout, font configuration, and column padding logic live in
`phase-performance_overlay.md` (tier 3 — not yet written).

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
- Use only canonical metric names from the table above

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

- `ServiceLocator` must exist and be ready before `GameBootstrap` registers `PerformanceMonitor`
- No other system dependency — `PerformanceMonitor` initializes first

---

## Success Criteria

- [ ] `PerformanceMonitor` is registered before any other system initializes
- [ ] All custom monitors are visible in Godot's Performance debugger graph panel under `AllSpace/`
- [ ] F3 toggles the overlay on and off without affecting gameplay or physics
- [ ] All subsequent system specs include a Performance Instrumentation section
- [ ] Overhead of the monitor itself is below 0.05ms per frame with all systems reporting
