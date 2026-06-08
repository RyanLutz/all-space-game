# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## First Actions Every Session

1. Read `docs/agent_brief.md` — build status, protocols, and recent decisions are there.
2. Check `graphify-out/` — if it exists, read `graphify-out/GRAPH_REPORT.md` before opening any source file. If `graphify-out/wiki/index.md` exists, navigate it instead of reading raw files. Only fall back to grep/read if the graph is missing or doesn't answer the question.

## Commands

**Syntax check (headless):**
```
godot-mono --headless --check-only --quit res://path/to/File.gd
```

**Update knowledge graph after code changes:**
```
graphify update .
```

**Run a test scene (requires desktop Godot):** Open the project in the Godot editor and run `test/<TestScene>.tscn`. Key test scenes:
- `test/PilotLoopTest.tscn` — player vs AI, full Pilot + Tactical mode loop
- `test/ShipFactoryTest.tscn` — ship assembly, AI attach
- `test/ShipPhysicsTest.tscn` — physics / thruster budget
- `test/CombatTest.tscn` — weapons and VFX
- `test/StarFieldTest.tscn` — galaxy skybox; Space = warp, R = regenerate

## Architecture

**Engine:** Godot 4.6, GDScript everywhere except `gameplay/weapons/ProjectileManager.cs` (C# only, performance-critical). Renderer: Forward+.

**Play plane:** All gameplay lives on the XZ plane at Y = 0. Velocities are `Vector3` with Y always 0. Rotations are Y-axis only (yaw). Ship forward is `-transform.basis.z`.

**Autoloads** (registered in `project.godot`, available globally by name):
- `PerformanceMonitor` — timing/count instrumentation; always bootstrapped first
- `GameEventBus` — all cross-system signals; the only legal channel between systems
- `ContentRegistry` — scans `/content/` at startup; indexes ships, weapons, modules, effects
- `PlayerState` — player ship reference and status
- `EffectsService` — effect pool orchestration (replaces the former VFXManager)
- `StanceController` — fleet combat stance
- `ProjectileManager` — C# dumb + guided projectile pools
- `DamageResolver` — sole subscriber to `projectile_impact`; turns hits into `apply_damage()` calls. Without it in the tree, nothing takes weapon damage
- `GameBootstrap` — registers custom Performance monitors
- `UITokens` — design tokens for UI
- `StarField` — galaxy catalog, skybox, nebulae

**Directory map:**
```
core/           GameEventBus, GameBootstrap, PerformanceMonitor, StarField, ContentRegistry, PlayerState
gameplay/       All game systems — ai/, camera/, entities/, fleet_command/, physics/, vfx/, weapons/, world/
content/        Per-item content folders (ships, weapons, modules, effects) — one folder per item, .tres files
data/           Global config .tres files (factions, AI profiles, damage types, world_config)
ui/             UI scenes and UITokens
test/           Standalone test scenes
docs/spec/      Authoritative system specs — read before implementing any system
assets/         Shaders, fonts, Blender source files
```

**Content pattern:** Adding a ship, weapon, or module requires only a new folder under `/content/<type>/<id>/` containing a `<type>.tres` file (e.g., `content/ships/my-ship/ship.tres`). No code changes needed. ContentRegistry auto-discovers it.

**Cross-system communication:** `GameEventBus` signals only. No `get_node()` across system boundaries, no direct references between systems. Local parent-child signals are fine within a scene. Full signal catalog: `docs/spec/system-game_event_bus/system-game_event_bus.md`.

**Data format:** `.tres` Resource files are the default. JSON requires a stated justification (external tooling, batch pipelines). All tunables use `@export` properties with type hints so they're inspector-editable.

**PerformanceMonitor:** Every system with significant work wraps it in `_perf.begin("MetricName")` / `_perf.end("MetricName")`. Canonical metric name strings are in `docs/spec/core_spec.md §7`. Never instrument inside inner loops.

## Hard Constraints

- **No 2D nodes** — `Node2D`, `RigidBody2D`, `Area2D`, `Camera2D`, etc. are banned entirely
- **No `Vector2` for world-space** — `Vector2i` is permitted for chunk grid coordinates only
- **Y = 0 always** — enforce explicitly after every physics update
- **No hardcoded values** — everything tunable goes in `.tres` files under `/content/` or `/data/`
- **No direct cross-system calls** — `GameEventBus` signals only
- **`Ship.gd` never writes velocity/position for motion** — Jolt forces only; only exception is zeroing `position.y`
- **C# only for `ProjectileManager`** — everything else is GDScript

## Protocols

**Deviation protocol:** If a spec cannot be followed as written (Godot API limitation, logical conflict), stop and report in this format before writing any code:
```
[DEVIATION REQUIRED]
Spec:     <filename> §<section>
Problem:  <what the spec says and exactly why it cannot be followed>
Options:
  A. <description> — <tradeoffs>
  B. <description> — <tradeoffs>
Recommendation: A because <reason>
```
After confirmation: implement, update the spec, append to `docs/decisions_log.md`.

**Living spec protocol:** Any decision affecting a system's behavior, data format, signals, or algorithms that deviates from a spec requires a spec update in the same session BEFORE any development is done. Code change and spec update are one atomic commit.

**Spec-before-code protocol:** If working on a spec and making a decision that changes behavior — update the spec markdown before writing any code.

## Key Docs

| File | Purpose |
|---|---|
| `docs/agent_brief.md` | Build status table, session-end checklist, recent decisions |
| `docs/spec/core_spec.md` | Architecture rules, data format policy, PerformanceMonitor contract |
| `docs/decisions_log.md` | Full history — append only, never edit existing entries |
| `docs/SYSTEMS.md` | System lookup: build step → spec file, PerformanceMonitor metrics |
| `docs/spec/system-game_event_bus/SIGNAL_CATALOG.md` | Complete signal list |
| `docs/spec/system-*/system-*.md` | Per-system specs (authoritative for each system) |

## Session End Checklist

1. Run `graphify update .`
2. Update build status table in `docs/agent_brief.md`
3. Append decisions to `docs/decisions_log.md` with `Spec updated: yes/no/pending`
