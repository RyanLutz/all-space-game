# All Space — Agent Brief
*Read this first. Every session. Every agent.*

---

## What This Project Is

A top-down 3D space combat game built in Godot 4.6 / GDScript (C# for ProjectileManager
and ServiceLocator only). Ships, projectiles, and debris are full 3D physics objects
constrained to the XZ plane (Y = 0). The camera is top-down perspective. There is no
2D physics layer anywhere.

Full design intent: `docs/spec/core_spec.md`

---

## Tech Stack

| Concern | Choice |
|---|---|
| Engine | Godot 4.6 |
| Primary language | GDScript |
| Performance-critical | C# — ProjectileManager only |
| Physics | Jolt (Godot 4.6 default) — `RigidBody3D` |
| Play plane | XZ (Y = 0) — all ships, projectiles, gameplay |
| Camera | `Camera3D`, perspective, top-down |
| Data / tuning | `.tres` Resource files under `/content/` and `/data/` (JSON only with stated justification — see `core_spec.md` §4) |
| Cross-system comms | `GameEventBus.gd` signals only |
| Service registry | `ServiceLocator` (C# autoload) |

---

## Hard Constraints

Non-negotiable rules for every system, every session:

- No 2D nodes (`Node2D`, `CharacterBody2D`, `RigidBody2D`, `Area2D`, `Camera2D`, etc.) — banned entirely
- No `Vector2` for world-space — banned. `Vector2i` OK only for chunk grid (integer indices)
- Y = 0 always — every entity position and velocity. Enforce explicitly after every physics update
- No hardcoded values — all tunables in `.tres` Resource files under `/content/` or `/data/` (JSON only with stated justification per `core_spec.md` §4)
- Cross-system comms via `GameEventBus` signals only — no direct cross-system calls or `get_node()` across boundaries
- `Ship.gd` never writes velocity/position for motion — forces to Jolt only; only exception: zero `position.y` backstop
- C# only for `ProjectileManager` and `ServiceLocator` — everything else is GDScript
- `PerformanceMonitor` `begin()`/`end()` required on every system that does significant work

---

## Build Status

From `docs/spec/core_spec.md` §19. Update this table at the end of every session.

| Step | System | Status |
|---|---|---|
| 1 | PerformanceMonitor | Implemented |
| 2 | ServiceLocator + GameEventBus + GameBootstrap | Implemented |
| 3 | ContentRegistry | Implemented |
| 4 | SpaceBody + Ship (physics only, no weapons) | Implemented |
| 5 | ~~NavigationController~~ | Dissolved — folded into AIController (see step 11) |
| 6 | ProjectileManager (C#, dumb pool) | Implemented |
| 7 | WeaponComponent + HardpointComponent | Implemented |
| 8 | GuidedProjectilePool | Implemented |
| 9 | ShipFactory + ship assembly (GLB parts + `-colonly` → RigidBody3D collision) | Implemented |
| 10 | GameCamera — Pilot mode | Implemented |
| 11 | AIController (flight + state machine, post-refactor) | Implemented |
| 12 | Test scene: player vs AI, full Pilot mode loop | Implemented |
| 13 | Tactical mode camera + input layer | Implemented |
| 14 | Fleet Command — selection, orders, stance, escort queue | Implemented |
| 15 | ChunkStreamer + Asteroid + Debris | Implemented |
| 16 | GameEventBus signal audit | Implemented |
| 17 | Combat VFX System (Session 1: VFX core + pools; Session 2: local players) | In progress |
| 18 | UI Foundation (UITokens, UITheme, StatBar, SegBar, HeatBar, WeaponSlot, RosterRow, ModeSwitch) | Implemented |
| 19 | Pilot HUD (PilotHUD, Radar — five panels, hit flash, event subscriptions) | Implemented |
| 20 | Star System — Phase 1 (StarRecord, StarRegistry skeleton, catalog generation, LOD 0 MultiMesh point shader, `world_config.galaxy` block) | Implemented |
| 21 | Star System — Phase 2 (LOD 1 fullscreen-quad screen-pass glow shader, `_update_shader_uniforms`, closest-N cap, camera-attach lifecycle) | Implemented |
| 22 | Star System — Phase 3 (LOD 2 `StarMesh.tscn`, `star_surface.gdshader`, `star_corona.gdshader`, `_spawn_mesh` lifecycle, `StarRecord.light_range`, backdrop-clamp fix, `galaxy.star_mesh` tunables) | Implemented |
| 23 | Star System — Phase 4 (`star_exclusion_entered` signal in GameEventBus, `StarMesh` ExclusionArea live, collision_mask=1, body_entered handler filters to Ship, emits signal) | Implemented |
| 24 | Star System — Phase 5 (per-star `blend_alpha` + `lod_prev_state` on `StarRecord`; `mix()` crossfade in all four shaders; delayed LOD 2 despawn; frustum-cull stub; `distance_squared_to()` perf optimisation; all four `StarRegistry.*` metrics) | Implemented |

> **Steps 20–24 reference code has been deleted.** `core/stars/` directory removed in spec correction pass. The superseded `feature_spec-star_system.md` remains in `docs/spec/` for historical reference only.

| 25 | StarField S1–S4 complete: galaxy catalog, galactic map UI, galaxy sky shader, nebula map zoom wiring. All four PerformanceMonitor metrics in overlay. | Implemented |
| 26 | SolarSystem A–D complete. | Implemented |
| 27 | Main Scene Integration — `Main.tscn`, `GameOrchestrator.gd`, warp transitions, hand-authored `sol_start` system. | Implemented |
| 28 | Performance: removed superseded `StarRegistry` autoload, fixed `star_point.gdshader` `INSTANCE_CUSTOM` → `INSTANCE_CUSTOM_DATA`. | Implemented |
| — | Galaxy Map (3D, camera-attached; opens into focused orbit on current system) | Implemented |
| — | Scene camera (celestial SubViewport, Layer 2 backdrop) + star rework (corona haze + proximity wall of fire, SDF removed) | Implemented — needs in-editor visual verification |
| — | Scene camera (celestial SubViewport, Layer 2 backdrop) + star rework (corona haze + proximity wall of fire, SDF removed) | Implemented — needs in-editor visual verification |

**Status values:** `Not started` / `In progress` / `Implemented` / `Tested ✓`

---

## Graphify-First Protocol

**Mandatory before any codebase exploration — no exceptions.**

1. Check if `graphify-out/` exists.
2. If yes, read `graphify-out/GRAPH_REPORT.md` first — god nodes and community structure tell you where things live.
3. If `graphify-out/wiki/index.md` exists, use it to navigate rather than reading raw files.
4. Only fall back to glob/grep/read if the graph is missing, stale, or doesn't answer the question.

**After modifying code files, run `graphify update .` before ending the session.**
This is AST-only — no API cost. It keeps the graph current for the next agent.

---

## Living Spec Protocol

**Any decision that affects a system's behavior, data format, signals, or algorithms requires a spec update in the same session.**

The spec update and the code change are one atomic unit — commit them together.

- If you change how a signal is emitted or what parameters it carries → update `docs/spec/system-game_event_bus/system-game_event_bus.md`
- If you change a Resource (`.tres`) or JSON schema → update the owning spec (see `docs/SYSTEMS.md` data ownership column)
- If you change physics behavior → update `docs/spec/system-physics/system-physics_and_movement.md`
- If you add or remove a PerformanceMonitor metric → update both `docs/spec/system-performance_monitor/system-performance_monitor.md` and `docs/SYSTEMS.md`

`Spec updated: no` in `decisions_log.md` is acceptable only for implementation details that are genuinely internal and invisible to other systems. When in doubt, update the spec.

---

## Spec-Before-Code Protocol

If you are working on a spec and make a decision that changes behavior, data format, signals, or algorithms — **update the spec BEFORE writing code.**

- A spec change is not "done" until the markdown is updated and saved
- Development on that feature cannot continue until the spec reflects the new reality
- If a session ends mid-spec-update, note `Spec updated: pending` in decisions_log.md and complete it at the start of the next session

---

## Deviation Protocol

If you encounter a situation where following a spec as written is not possible — a
Godot API limitation, a logical conflict, a missing dependency, a discovered error —
**stop before writing any code that deviates from the spec.**

Write a deviation report in this format and wait for confirmation:

```
[DEVIATION REQUIRED]
Spec:     <filename> §<section>
Problem:  <what the spec says and exactly why it cannot be followed>
Options:
  A. <description> — <tradeoffs>
  B. <description> — <tradeoffs>
Recommendation: A because <reason>
```

Do not implement until the user confirms an option. Once confirmed:
1. Implement the confirmed approach
2. Update the spec to reflect the decision
3. Append an entry to `docs/decisions_log.md`
4. Update the build status table above

---

## Clean Code Protocol

Unused legacy code wastes tokens and causes confusion. Every session:

- Before reading code, check if the file is actively referenced (imported, instantiated, or autoloaded)
- If you encounter dead code (unreferenced files, commented-out legacy, superseded implementations), note it in the session summary — do not leave it silently
- If you delete a file as part of cleanup, remove all references to it (imports, autoloads, scene dependencies) in the same commit
- Superseded specs (e.g., `feature_spec-star_system.md`) may remain in `docs/spec/` with a header note but should never be treated as authoritative

---

## Session End Checklist

Before ending any session, in order:

1. **Run `graphify update .`** — keeps the knowledge graph current (AST-only, no API cost)
2. **Update build status** — update the table above to reflect what was completed
3. **Append to `docs/decisions_log.md`** — every decision made this session, with `Spec updated: yes/no/pending`
4. **If `Spec updated: pending`** — create a follow-up task note in the decisions entry so it isn't forgotten

---

## Agent Tiers

Not all tasks require the same agent. Match the task to the tool.

| Task type | Examples | Use |
|---|---|---|
| Architecture / spec changes | Redesigning a system, resolving conflicts | Claude Opus (Claude Code) |
| System implementation | Building Ship.gd, ProjectileManager.cs | Claude Sonnet (Cursor or Claude Code) |
| Mechanical / repetitive | Generating weapon JSON files, content stubs | Lighter agent / scripting |
| Doc updates | Updating build status, logging decisions | Any agent |

If a task feels architectural — it changes how systems relate, introduces a new pattern, or requires updating a spec — flag it rather than deciding yourself.

---

## Key Files

| File | Purpose |
|---|---|
| `docs/spec/core_spec.md` | Philosophy, architecture, cross-cutting rules |
| `docs/agent_brief.md` | This file — build status, protocols, deviation handling |
| `docs/decisions_log.md` | Full history of decisions and spec deviations |
| `docs/spec/system-*/system-*.md` | Per-system specifications (authoritative) |
| `docs/SYSTEMS.md` | Systems lookup — build step → spec, JSON ownership, PerformanceMonitor metrics |
| `data/` | Global config `.tres` files (damage types, AI profiles, world config, factions) |
| `content/` | Per-item content folders (ships, weapons, modules, effects) — `.tres` files with `@export` properties, inspector-editable |
| `core/` | Bootstrap, GameEventBus, ServiceLocator, StarField |
| `gameplay/` | All game systems |

---

## Recent Decisions

The most recent decisions are summarised here for quick context. Full history in
`docs/decisions_log.md`.

<!-- RECENT-DECISIONS-START -->
1. **2026-05-30 — Scene camera via SubViewport; star reworked to corona + wall of fire** — The solar-system §4 "depth-clear-only" two-camera pass is not buildable in Godot (no such Camera3D mode; one viewport = one camera). Resolved to a celestial `SubViewport` sharing the main `World3D`, with a scene camera mirroring the gameplay camera transform/FOV each frame and compositing behind gameplay (cull masks: gameplay=Layer 1, scene=Layer 2). The SDF/sphere star is abandoned: star = OmniLight3D + additive corona-haze billboard (Layer 2 landmark) + a proximity-driven wall of fire at the exclusion radius (Layer 1, visual-only, replaces the ring disc). Specs updated (`system-solar_system.md` §3/§4/§5/§6.3/§10/§12, `system-camera.md`). Code in progress. See decisions_log.md.
2. **2026-05-30 — Galaxy map opens into focused orbit on current system** — Opening the map from pilot mode now enters focused orbit (spec §10) on `StarField.current_system` immediately instead of free flight. The enter transition pins `GalaxyContainer` to the world origin and tweens the camera to `focus_default_distance` from the current star, looking at it; Esc drops to free flight. Added a shared `_orbit_offset()` helper so the transition and per-frame focused update match at handoff. Changes confined to `GameCamera.gd` and `GalaxyContainer.gd`. See decisions_log.md.
2. **2026-05-25 — Architecture Overhaul Phases 1–5 complete** — Signal cleanup (typed emit/connect), ServiceLocator deleted in favor of Godot autoloads, scene instantiation anti-patterns fixed (Star/Planet/Station/WarpDrive/ShieldMesh .tscn files), FleetCommandLayer.tscn replaces programmatic UI construction, WeaponComponent merged into _physics_process. Phase 6 (JSON→.tres) pending deviation approval. See decisions_log.md.
2. **2026-05-20 — Architecture overhaul: native Godot, `.tres` data, no forced ECS** — Abandoned forced ECS architecture in favor of native Godot patterns. `.tres` Resources are now the default data format (JSON requires stated justification). All new content uses `@export` properties with type hints. See `core_spec.md` §4. Agent brief updated. See decisions_log.md.
3. **2026-05-14 — Spec corrections from codebase audit** — Code authoritative in all cases: `projectile_hit` updated to VFX-notification signature, `ship_damaged` gained `amount` param, `ship_spawned`/`missile_detonated` documented, `lod_billboard_distance` removed from shader, `core/stars/` deleted. See decisions_log.md.
4. **2026-05-06 — SolarSystem Session D: Tuning + SolarPlayTest scene** — `interrupt_damage` key fix, `origin_shift_threshold` 1000→10000, hand-authored `content/systems/test_authored/system.json`, new `test/SolarPlayTest.tscn` for ongoing solar play testing. See decisions_log.md.
5. **2026-05-06 — SolarSystem Session C: OriginShifter + ChunkStreamer belt integration** — `OriginShifter.gd` created, `SolarSystem` emits `system_loaded`/`system_unloaded`, `ChunkStreamer` gates streaming on `system_loaded` and queries belt context per chunk. See decisions_log.md.
<!-- RECENT-DECISIONS-END -->
