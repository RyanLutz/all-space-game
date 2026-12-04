# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## First Actions Every Session

1. Read `docs/agent_brief.md` — build status, protocols, and recent decisions are there.
2. Check `graphify-out/` — if it exists, read `graphify-out/GRAPH_REPORT.md` before opening any source file. If `graphify-out/wiki/index.md` exists, navigate it instead of reading raw files. Only fall back to grep/read if the graph is missing or doesn't answer the question.

## Commands

**Syntax check (headless):**
```
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --check-only --script res://path/to/File.gd
```
Autoload names (e.g. `GameEventBus`) show as false "not declared" errors in this mode; ignore those. The check and a running game write the same `user://logs/godot.log`; do not tail it during a check.

**Live editor testing:** the `godot-ai` MCP server (editor must be open) runs scenes, reads game logs, takes screenshots, and simulates input (`project_run`, `logs_read`, `editor_screenshot`, `game_manage`). Always stop the game when done.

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
- `test/LocationWarpTest.tscn` — location warps, system jump, escorts, edge hold and loss (test-only small radius)
- `test/InstanceIsolationTest.tscn` — AI battle in one location while the player flies in another; checks isolation
- `test/NetLagTest.tscn` — integrated server under artificial lag/loss (P5 exit run)
- `test/LocationSeedCheck.tscn` — headless check that authored locations do not change seeded generation
- `test/GuidedHitCheck.tscn` — headless check that a guided missile hits and damages a ship
- `test/PhysicsOnlyCheck.tscn` — headless guard: fails on new ship-motion writes (position / rotation / velocity) past the reviewed per-file counts
- `test/PhysicsMotionCheck.tscn` — runtime guard: wraps another test (`-- --target res://test/X.tscn [--max-sec N]`) and fails when a ship changes position, yaw or velocity by more than one physics step allows
- `test/UIStyleCheck.tscn` — headless guard: fails on new color literals, own style boxes or number font sizes in UI files past the reviewed per-file counts
- `test/GroupMoveCheck.tscn` — headless check of group moves (speed, formation, obstacle path, follower dodge, player-only order, stop)
- `test/GroupMoveLiveTest.tscn` — Main + warp to a belt + Tactical group move of the player and escorts (path line, formation)
- `test/HostedSessionTest.tscn` — 2-player hosted session: run the host in the editor, then start a client with `/Applications/Godot_mono.app/Contents/MacOS/Godot --path . res://test/HostedSessionTest.tscn -- --join 127.0.0.1 --bot`

- `test/StressTest.tscn` — budget run (1000 entities, 250 AI ships): `--server` on one process, `--join 127.0.0.1 --bot` on the others

**Multiplayer:** command-line flags `--host`, `--server` (dedicated, no local player), `--join <ip>`, `--port` (default 7777), `--scene <res://…>`, `--sim-latency`, `--sim-jitter`, `--sim-loss` (after `--`). Server and clients must run the same scene. In game, F2 shows the session panel (HOST / JOIN by direct IP).

**Dedicated server export:**
```
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path . --export-release "macOS Dedicated Server" build/server/AllSpaceServer.app
"build/server/AllSpaceServer.app/Contents/MacOS/All Space" --headless -- --server
```

## Architecture

**Engine:** Godot 4.7 (.NET, net10.0), GDScript everywhere except `gameplay/weapons/ProjectileManager.cs` (C# only, performance-critical). Renderer: Forward+.

**Play plane:** All gameplay lives on the XZ plane at Y = 0. Velocities are `Vector3` with Y always 0. Rotations are Y-axis only (yaw). Ship forward is `-transform.basis.z`.

**Autoloads** (registered in `project.godot`, available globally by name):
- `PerformanceMonitor` — timing/count instrumentation; always bootstrapped first
- `GameEventBus` — global (session, UI, mode, map, local-player) signals and the client mirror of the shown instance's signals. Instance-scoped signals live on each location's `LocationEventBus` (core_spec §5.1)
- `ContentRegistry` — scans `/content/` at startup; indexes ships, weapons, modules, effects, locations
- `PlayerState` — local player view only (shown ship, mode). Ship identity and loadout live in `PlayerRecord` on the server
- `EffectsService` — effect pool orchestration (replaces the former VFXManager)
- `Session` — integrated server: transport (OfflineMultiplayerPeer in single player), PlayerRecords, RequestRouter (ownership checks), snapshots, per-player fleet layer
- `GameBootstrap` — registers custom Performance monitors
- `UITokens` — design tokens for UI
- `StarField` — galaxy catalog, skybox, nebulae
- `MCPRuntimeBridge`, `_mcp_game_helper` — editor-tooling autoloads from the `godot_ai` addon (live testing only; no game logic; the dedicated-server export leaves addons out)

**Per-instance services** (nodes under each `LocationInstance`, not autoloads): `LocationEventBus`, `ProjectileManager` (C# dumb pool), `GuidedProjectilePool`, `DamageResolver` (sole subscriber to its instance bus's `projectile_impact`; without it nothing in that instance takes weapon damage). A scene with no `LocationInstance` (e.g. older test scenes) becomes a default instance and gets these services on first use.

**Directory map:**
```
core/           GameEventBus, GameBootstrap, services/ (PerformanceMonitor, ContentRegistry, PlayerState), resources/ (Resource scripts), starfield/
gameplay/       All game systems — ai/, camera/, effects/, entities/, fleet_command/, net/, physics/, weapons/, world/
content/        Per-item content folders (ships, weapons, modules, effects, locations) — one folder per item, .tres files
data/           Global config .tres files (factions, AI profiles, damage types, world_config)
ui/             UI scenes and UITokens
test/           Standalone test scenes
docs/spec/      Authoritative system specs — read before implementing any system
assets/         Shaders, fonts, Blender source files
```

**Content pattern:** Adding a ship, weapon, or module requires only a new folder under `/content/<type>/<id>/` containing a `<type>.tres` file (e.g., `content/ships/my-ship/ship.tres`). No code changes needed. ContentRegistry auto-discovers it. Authored locations follow the same pattern: `content/locations/<id>/location.tres`. Location kinds too: `content/location_kinds/<id>/kind.tres` (generation rules, spawn tables, background layers, lighting override; a new kind with an existing placement strategy needs no code).

**World model:** a system is a set of locations (100 km radius each). `LocationManager` (in the main scene) owns location instances; players warp between locations from the system map (Y) and between systems from the galaxy map (M). No chunk streaming, no origin shifting.

**Cross-system communication:** signals only, on the correct bus (core_spec §5.1). Systems inside a location instance use that instance's `LocationEventBus`, found through the instance root, never under `/root`. Global and client systems use `GameEventBus`; client systems never connect to a `LocationEventBus` (the `InstanceRelay` mirrors the shown instance onto `GameEventBus`). No `get_node()` across system boundaries, no direct references between systems. Local parent-child signals are fine within a scene. Instance systems get their bus with `LocationEventBus.of(self)`; client systems listen to the mirrored signals on `GameEventBus`. Each signal's scope is in `docs/spec/system-game_event_bus/system-game_event_bus.md` and `SIGNAL_CATALOG.md`.

**Data format:** `.tres` Resource files are the default. JSON requires a stated justification (external tooling, batch pipelines). All tunables use `@export` properties with type hints so they're inspector-editable.

**PerformanceMonitor:** Every system with significant work wraps it in `_perf.begin("MetricName")` / `_perf.end("MetricName")`. Canonical metric name strings are in `docs/spec/core_spec.md §7`. Never instrument inside inner loops.

## Hard Constraints

- **No 2D nodes** — `Node2D`, `RigidBody2D`, `Area2D`, `Camera2D`, etc. are banned entirely
- **No `Vector2` or `Vector2i` for world-space**
- **Y = 0 always** — enforce explicitly after every physics update
- **No hardcoded values** — everything tunable goes in `.tres` files under `/content/` or `/data/`
- **No direct cross-system calls** — signals only, on the scoped bus (`LocationEventBus` per instance, `GameEventBus` global)
- **Only physics moves ships (core principle, user 2026-11-28)** — no code anywhere (Ship.gd, AI, warp, form-up, arrival, transfer, fleet command) writes a ship's position, rotation or velocity for motion; ships move and turn only through thruster forces/torque from the unified input interface. Allowed exceptions: initial spawn placement of a new ship, zeroing `position.y`, and client replicas copying the server's physics state. Warp departure and arrival must be flown with thrust (no teleport into place, no snapping headings)
- **UI uses the design system** — use `UITokens` and its shared styles; no colors, font sizes or style boxes of your own in UI files. Read `docs/spec/system-ui/system-ui_design.md` (Design Tokens) before UI work
- **C# only for `ProjectileManager`** — everything else is GDScript
- **Resource paths in exported builds** — use `ResourceLoader.exists` / `ResourceLoader.list_directory` for `res://` resources, never `FileAccess.file_exists` / `DirAccess` (exports remap files)
- **Never save project settings from an editor session that predates a `project.godot` change** — restart the editor first, or it writes its stale in-memory settings back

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
