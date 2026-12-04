# Graph Report - ui-design-system  (2026-12-04)

## Corpus Check
- 96 files · ~273,338 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 1426 file(s) not represented in the graph (top: .uid 583, .gd 558, .tres 105)
- WARNING: 1426 of 1537 files seen (93%) have no supported extractor and are missing from this graph entirely. It may look complete while representing only part of the codebase.

## Summary
- 2203 nodes · 2209 edges · 239 communities (129 shown, 110 thin omitted)
- Extraction: 94% EXTRACTED · 6% INFERRED · 0% AMBIGUOUS · INFERRED: 122 edges (avg confidence: 0.88)
- Token cost: 168,663 input · 20,233 output

## Graph Freshness
- Built from commit: `579828ab`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- ProjectileManager
- phase_plan-combat_vfx.md — Step 17 execution plan
- Orbitron OFL.txt — SIL Open Font License 1.1
- Weapons & Projectiles System Specification
- UI Design Specification
- Accent marking color (high-chroma red)
- AI Flight Refactor — Feature Specification
- Neutral dark gray base color field (~#444444)
- Fleet Command & Tactical Mode — Feature Specification
- Four Phases of Play (Personal Pilot → Fleet → Infrastructure → Galactic)
- Scaled path group: robot head, gear crown, blue face plate (#478cbf), white gear outline
- Uniform dark charcoal gray surface (~#444444 RGB)
- content/effects/ JSON effect definitions
- Core Philosophy: Complexity On Demand
- Y=0 play plane for positions and velocities
- Combat MVP — 3D Top-Down Space Combat Simulator
- 2026-04-16 pre-implementation spec audit & 3D cleanup
- Combat VFX System Specification
- Sim-Lite Physics — Mass, Momentum, Angular Inertia
- Observability From Day One — PerformanceMonitor
- Data-Driven Everything — JSON Configuration Files
- Modularity as Development Forcing Function — Agent Sessions Stay Focused
- Feature Spec — Galaxy Map
- Feature Spec — Solar System
- Physics & Movement System Specification
- AI & Patrol Behavior System Specification
- Chunk Streamer System Specification
- Camera System Specification
- GameEventBus — Signal Contract
- Ship Viewer — Feature Spec
- All Space — Project Skill
- All Space — Project Skill
- PerformanceMonitor System Specification
- godot
- Ship System Specification
- SYSTEMS.md
- Sky Dome LOD 0 Refactor
- CLAUDE.md
- Archetype schemas
- spec-nav-controller.md
- 8. Key Algorithms
- spec-fleet-command.md
- session-end.md
- 3. Core Properties / Data Model
- 10. Blueprint and Discovery System
- 11. Colorization System
- Debug Grid Texture
- ServiceLocator singleton registry
- ContentRegistry JSON content loader
- ProjectileManager C# projectile pool
- No 2D nodes; Vector2 banned for world-space
- Ship.gd never writes velocity/position for motion — Jolt only
- .opencode/opencode.json
- All Space
- Session 1 Opus — VFX core, pools, GameBootstrap monitors
- new-ship.md
- 2. Architecture
- 6. JSON Data Format
- 7. Ship Naming
- All Space — Revision Plan: Instanced Locations + Integrated Server
- All Space — Agent Instructions
- All Space — Core Specification
- Star System — Tuning Guide
- 5. Parts GLB Structure
- 9. Ship Spawning Flow
- VFXManager combat visual effects (Step 17)
- Phase Plan — Combat VFX System
- Share Tech Mono OFL.txt — SIL OFL 1.1
- 2026-05-30 — Galaxy map opens into focused orbit on the current system
- Combat VFX System
- Locations System
- clear_godot_cache.sh
- All Space — Decisions Log
- Needs Decision
- All Space — Project Vision & Goals
- Netcode — Integrated Server and Hosted Sessions
- 2. Critical Issues (Fix in Order)
- ChunkStreamer System
- Warp Transition
- Instance Isolation
- Pre-merge polish — decisions and plan
- All Space — Agent Brief
- spec_review.md
- Command Input
- independent_station_wave2.py
- Tier 2 → Tier 3 Spec Breakdown Plan
- All Space — Development Guide
- Phase 2 — ServiceLocator → Godot Autoloads
- Future design notes (out of scope for the instanced-multiplayer series)
- 2026-05-02 — Star System Phase 5: LOD Crossfade + Performance Validation
- ProjectileManager.cs
- Docking (first iteration)
- Building Ship Parts in Blender
- 4. Hardpoints
- 5. Key Behaviors
- Stations System
- ProjectileManager.OnRequestFireHitscan
- 3. Data
- 11. AI and fleet flow
- 12. Player flow
- 16. Phase plan
- All Space — Agent Instructions
- 2026-04-19 — Phase 13: Tactical mode camera + input layer
- 2026-04-20 — Phase 14: Fleet Command — selection, orders, stance, escort queue
- 2026-05-10 — Main Scene Integration: GameOrchestrator + Warp Transitions
- 4. Geometry
- 6. Server logic
- 7. Server rules
- 8. Requests, signals and network
- 9. Undock procedure
- 2026-04-19 — Phase 10: GameCamera — Pilot mode
- 2026-04-19 — Phase 11: AIController + NavigationController integration
- 2026-04-29 — UI Session 1: Foundation Layer
- 2026-04-29 — UI Session 2: Pilot HUD
- 2026-05-05 — SolarSystem Session A: Generator + Flyable Test Scene
- 2026-05-05 — StarField S4: Galactic Map Nebula + Polish
- 5. Weapon Archetypes
- Q: Why does GameEventBus signal contract specification bridge agent workflow, combat VFX, and graphify?
- 2026-04-21 — Phase 15: ChunkStreamer + Asteroid + Debris
- 2026-04-21 — Phase 16: GameEventBus signal audit
- 2026-05-05 — StarField S2: Galactic Map UI Layer
- 13. Interaction with existing systems and the physics-only rule
- Autoloads (registered in project.godot / GameBootstrap.gd)
- 2026-04-25 — Phase 17 Session 2: Local Effect Players
- Effects System
- Fleet Command & Tactical Mode
- Weapons & Projectiles System
- Ship System
- Spec Deviations
- Spec Deviations
- 1. Global Compliance Issues
- Physics & Movement System
- System Spec — Galaxy Map
- GameEventBus — Signal Contract
- Cross-Cutting Issues
- 1. System Overview
- AI Behavior — System Specification
- Camera System
- System Spec — Solar System
- UI, Tools, and Tests — System Review
- Weapons — Heat, Power & Framerate Independence
- World Configuration
- System Review: AI, Fleet Command, Camera
- AI Pilot — System Specification
- Weapons — Damage Resolution Pipeline
- All Space — Master System Review Summary
- Weapons & VFX Systems — Code Review Report
- GameEventBus cross-system signal bus
- assets/shaders/shield_ripple.gdshader
- Authoritative Sources
- PerformanceMonitor — System Specification
- UI Design System
- code:block1 (godot-mono --headless --check-only --quit res://path/to/File)
- code:block2 (graphify update .)
- code:block3 (core/           GameEventBus, GameBootstrap, PerformanceMoni)
- code:block4 ([DEVIATION REQUIRED])
- Mandatory Protocols
- 2026-04-29 UI Session 2 Pilot HUD + Radar
- code:block1 ([DEVIATION REQUIRED])
- Cross-system comms only via GameEventBus signals
- Step 17 Combat VFX — in progress
- Step 18 UI Foundation — implemented
- Step 19 Pilot HUD — implemented
- GameEventBus Signal Catalog
- Architecture Overhaul — Godot Anti-Pattern Fixes
- code:block1 (## YYYY-MM-DD — Short title)
- Decisions made
- Decisions made
- Decisions made
- Deviations
- 2026-04-18 — Phase 9: ShipFactory + Ship visual assembly implementation
- Feature Spec — Pilot ↔ Galaxy Map Transition
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Deviations
- Files created
- Files created
- Files created
- Files created
- Files created
- todo.md
- Files created
- Godot .NET MCP
- Files modified
- Godot AI
- Files modified
- Files modified
- 2026-06-06 — Pilot ↔ Galaxy Map transition: implement modify-and-extend model
- Implementation notes
- Implementation notes
- Implementation notes
- Key decisions
- Key decisions
- Key decisions
- Key decisions
- Key decisions
- Key decisions
- Modified files
- Modified files
- Modified files
- New files
- New files
- New files
- Spec compliance
- Spec compliance
- Spec compliance
- What was built
- What was built
- What was built
- What was built
- What was built
- What was built
- Step 17 Combat VFX — feature_spec-combat_vfx.md
- code:json ("effects": {)
- code:block10 (| 17 | ✅ | Combat VFX System | spec/feature_spec-combat_vfx.)
- code:json ("effects": {)
- code:gdscript (# core/GameEventBus.gd — under "Ship State" category)
- code:json ({)
- code:json ({)
- code:json ({)
- code:json ("effects": {)
- Projectile trails excluded from phase — deferred
- Proposed ship_spawned signal for explosion_id cache
- All Space — Top-Down 3D Space Simulation Vision
- Streaming Map — Chunk-Based Seamless World

## God Nodes (most connected - your core abstractions)
1. `All Space — Decisions Log` - 61 edges
2. `ProjectileManager` - 59 edges
3. `GameEventBus — Signal Contract` - 24 edges
4. `GameEventBus — Signal Contract` - 24 edges
5. `Mesh` - 23 edges
6. `Part` - 21 edges
7. `AI & Patrol Behavior System Specification` - 20 edges
8. `Ship System Specification` - 20 edges
9. `Docking (first iteration)` - 20 edges
10. `Ship System` - 19 edges

## Surprising Connections (you probably didn't know these)
- `Background` --references--> `ProjectileManager`  [INFERRED]
  docs/architecture-overhaul-prompt.md → gameplay/weapons/ProjectileManager.cs
- `What to do` --references--> `ProjectileManager`  [INFERRED]
  docs/architecture-overhaul-prompt.md → gameplay/weapons/ProjectileManager.cs
- `3.3 Autoload audit` --references--> `ProjectileManager`  [INFERRED]
  docs/plan/revision_plan.md → gameplay/weapons/ProjectileManager.cs
- `P4 — Instance isolation` --references--> `ProjectileManager`  [INFERRED]
  docs/plan/revision_plan.md → gameplay/weapons/ProjectileManager.cs
- `9. Assumptions` --references--> `ProjectileManager`  [INFERRED]
  docs/spec/.archive/feature_spec-combat_vfx.md → gameplay/weapons/ProjectileManager.cs

## Import Cycles
- None detected.

## Hyperedges (group relationships)
- **Stacked icon composition: panel, mascot fill, eye detail** — icon_rounded_panel, icon_mascot_vector_group, icon_ocular_detail_group [EXTRACTED 1.00]
- **Fighter hull: flat albedo + implied material stack** — assets_blender_textures_fighter_base_color_albedo_texture_file, assets_blender_textures_fighter_base_color_uniform_charcoal_surface, assets_blender_textures_fighter_base_color_neutral_pbr_foundation [INFERRED 0.72]
- **Red UV islands forming a coordinated accent graphic set on the fighter sheet** — assets_blender_fighter_base_color_vertical_stripe_island, assets_blender_fighter_base_color_chevron_trim_islands, assets_blender_fighter_base_color_arc_crescent_island, assets_blender_fighter_base_color_circular_solid_island, assets_blender_fighter_base_color_red_accent_paint [INFERRED 0.83]
- **Red livery graphic elements on hull texture** — content_ships_axum_fighter_1_model_fighter_base_color_vertical_stripe, content_ships_axum_fighter_1_model_fighter_base_color_circular_element, content_ships_axum_fighter_1_model_fighter_base_color_crescent_element, content_ships_axum_fighter_1_model_fighter_base_color_symmetrical_angled_pairs, content_ships_axum_fighter_1_model_fighter_base_color_bright_red_markings [INFERRED 0.84]
- **GameBootstrap autoload cluster — core services through VFX (AGENTS)** — agents_autoload_servicelocator, agents_autoload_gameeventbus, agents_autoload_contentregistry, agents_autoload_projectilemanager, agents_autoload_vfxmanager [INFERRED 1.00]

## Communities (239 total, 110 thin omitted)

### Community 0 - "ProjectileManager"
Cohesion: 0.14
Nodes (4): ProjectileManager, WeaponCacheEntry, Code Quality / Maintainability, Weapons & Projectiles Spec

### Community 1 - "phase_plan-combat_vfx.md — Step 17 execution plan"
Cohesion: 0.67
Nodes (3): 2026-04-25 Phase 17 Session 2 local effect players, phase_plan-combat_vfx.md — Step 17 execution plan, Phase plan cites feature_spec-combat_vfx.md

### Community 2 - "Orbitron OFL.txt — SIL Open Font License 1.1"
Cohesion: 0.67
Nodes (3): Orbitron OFL.txt — SIL Open Font License 1.1, Reserved Font Name: Orbitron, Orbitron README — variable font wght axis

### Community 3 - "Weapons & Projectiles System Specification"
Cohesion: 0.07
Nodes (26): 10. Damage Type Matrix, 11. JSON Data Formats, 12. Performance Instrumentation, 13. Files, 14. Dependencies, 15. Assumptions, 16. Success Criteria, 1. Overview (+18 more)

### Community 4 - "UI Design Specification"
Cohesion: 0.04
Nodes (45): Accent Colors — Mode Identity, Architecture, Assumptions, Attack Vectors, Background, Border, Dependencies, Design Tokens (+37 more)

### Community 5 - "Accent marking color (high-chroma red)"
Cohesion: 0.33
Nodes (10): Base color (albedo) texture map, Axum-class fighter surface livery, Accent marking color (high-chroma red), Solid circular red hull mark, Crescent or jagged-bottom red marking, Primary hull base color (matte dark gray field), Minimalist high-contrast industrial sci-fi look, Mirrored angled line pairs (lower layout) (+2 more)

### Community 6 - "AI Flight Refactor — Feature Specification"
Cohesion: 0.05
Nodes (40): 10. Success Criteria, 1. Overview, 2. Architecture, 3. Core Properties / Data Model, 4.1 Flight Update (called each physics frame, replaces NavigationController.update), 4.2 Rotation Toward Destination, 4.3 State Integration Example, 4.4 Tactical Order Mode (Player + AI) (+32 more)

### Community 7 - "Neutral dark gray base color field (~#444444)"
Cohesion: 0.53
Nodes (9): Small horizontal arc or crescent marking (irregular top edge), Symmetric angled chevron or open-diamond trim pair, Solid circular red island (upper-right), Fighter Base Color diffuse (albedo) texture map, Minimal high-contrast sci-fi vehicle livery (gray + red), Neutral dark gray base color field (~#444444), Bright red accent paint on hull markings, UV island layout on a single base-color sheet (+1 more)

### Community 8 - "Fleet Command & Tactical Mode — Feature Specification"
Cohesion: 0.05
Nodes (39): 10. Success Criteria, 1. Overview, 2. Architecture, 3.1 InputManager, 3.2 SelectionState, 3.3 EscortQueue, 3.4 StanceController, 3.5 FormationController (+31 more)

### Community 10 - "Scaled path group: robot head, gear crown, blue face plate (#478cbf), white gear outline"
Cohesion: 0.50
Nodes (5): Semantic association: standard Godot Engine editor / project joystick-robot logo, Scaled path group: robot head, gear crown, blue face plate (#478cbf), white gear outline, Eye layer: two dark gray circles (#414042) for pupils, Rounded rectangle frame (#363d52 fill, #212532 stroke, rx=14), SVG application icon 128×128 (Godot-style brand mark)

### Community 11 - "Uniform dark charcoal gray surface (~#444444 RGB)"
Cohesion: 0.50
Nodes (5): Fighter Base Color texture (Blender albedo map), Dark utilitarian / industrial hull color direction, Featureless albedo (no gradients, noise, or markings), Neutral base layer for PBR (detail likely in roughness/normal/metallic), Uniform dark charcoal gray surface (~#444444 RGB)

### Community 17 - "Combat VFX System Specification"
Cohesion: 0.07
Nodes (27): 10. Success Criteria, 1. Overview, 2. Architecture, 3. Core Properties / Data Model, 4. Key Algorithms, 5. JSON Data Format, 6. Performance Instrumentation, 7. Files (+19 more)

### Community 22 - "Feature Spec — Galaxy Map"
Cohesion: 0.07
Nodes (27): 10. Assumptions, 11. Success Criteria, 1. Overview, 2. Architecture, 3. Core Properties / Data Model, 4.1 Galaxy coordinate scaling, 4.2 MultiMesh population — once per galaxy map session, 4.3 Mode transition (+19 more)

### Community 23 - "Feature Spec — Solar System"
Cohesion: 0.07
Nodes (27): 10. Dependencies, 11. Assumptions, 12. Success Criteria, 1. Overview, 2. Architecture, 3. Core Properties / Data Model, 4.1 System generation pipeline, 4.2 Exclusion zone damage (+19 more)

### Community 24 - "Physics & Movement System Specification"
Cohesion: 0.07
Nodes (26): Angular Inertia by Ship Mass, Assisted Steering (Target Torque), Assumptions (Revisit During Balancing), Asteroids, Core Properties / Data Model, Debris, Debris and Asteroids, Dependencies (+18 more)

### Community 25 - "AI & Patrol Behavior System Specification"
Cohesion: 0.08
Nodes (25): AI & Patrol Behavior System Specification, Aim Prediction, Applying Nav Inputs, Architecture, Assumptions (Revisit During Balancing), Behavior Profile (JSON), Dependencies, Detection System (+17 more)

### Community 26 - "Chunk Streamer System Specification"
Cohesion: 0.08
Nodes (25): AI Spawn Point Population, Architecture, Assumptions, Asteroid, Asteroid Destruction and Debris Spawning, Asteroid Field Population, Asteroid Jolt Configuration, Chunk Coordinate ↔ World Position (+17 more)

### Community 27 - "Camera System Specification"
Cohesion: 0.08
Nodes (24): Architecture, Assumptions, Camera Geometry, Camera Orientation, Camera System Specification, Core Properties / Data Model, Critically Damped Spring Follow, Dependencies (+16 more)

### Community 28 - "GameEventBus — Signal Contract"
Cohesion: 0.08
Nodes (24): AI Signals, Audit Log, Cinematic Signals, Combat Signals, Damage Signals, Debug Signals, Dependencies, Escort & Formation Signals (+16 more)

### Community 29 - "Ship Viewer — Feature Spec"
Cohesion: 0.10
Nodes (20): 10. Success Criteria, 1. Overview, 2. Architecture, 3. Core Properties / Data Model, 4.1 Ship Discovery, 4.2 Ship Loading, 4.3 Vertex Color Material Application, 4.4 Ship Shader (canonical vertex color blending) (+12 more)

### Community 30 - "All Space — Project Skill"
Cohesion: 0.10
Nodes (19): All Space — Project Skill, Architecture Rules, Build Order, CLAUDE.md Template, Content Architecture, For More Detail, Hard Constraints — Never Violate, Key Design Decisions (+11 more)

### Community 31 - "All Space — Project Skill"
Cohesion: 0.10
Nodes (19): All Space — Project Skill, Architecture Rules, Build Order, CLAUDE.md Template, Content Architecture, For More Detail, Hard Constraints — Never Violate, Key Design Decisions (+11 more)

### Community 32 - "PerformanceMonitor System Specification"
Cohesion: 0.12
Nodes (15): API, Architecture, Canonical Metric Names, Counters (set each frame), Files, Godot Custom Monitors, Implementation, In-Game Debug Overlay (+7 more)

### Community 33 - "godot"
Cohesion: 0.20
Nodes (9): GODOT_PATH, command, enabled, environment, type, mcp, godot, plugin (+1 more)

### Community 34 - "Ship System Specification"
Cohesion: 0.17
Nodes (11): 12. ContentRegistry, 13. PlayerState, 14. Ship Classes, 15. Performance Instrumentation, 16. Files, 17. Dependencies, 18. Assumptions, 19. Success Criteria (+3 more)

### Community 35 - "SYSTEMS.md"
Cohesion: 0.20
Nodes (3): How to update, Lookup table, Systems catalog

### Community 36 - "Sky Dome LOD 0 Refactor"
Cohesion: 0.18
Nodes (10): 1. [`core/stars/StarRecord.gd`](core/stars/StarRecord.gd), 2. [`core/stars/StarRegistry.gd`](core/stars/StarRegistry.gd), 3. [`core/stars/star_screen_pass.gdshader`](core/stars/star_screen_pass.gdshader), 4. [`core/stars/star_point.gdshader`](core/stars/star_point.gdshader), Core idea, Files changed, Sky Dome LOD 0 Refactor, Star count budget (+2 more)

### Community 37 - "CLAUDE.md"
Cohesion: 0.22
Nodes (7): Architecture, Commands, First Actions Every Session, Hard Constraints, Key Docs, Protocols, Session End Checklist

### Community 38 - "Archetype schemas"
Cohesion: 0.22
Nodes (8): Archetype schemas, ballistic, energy_beam, energy_pulse, missile_dumb, missile_guided, Rules to follow, What to do

### Community 39 - "spec-nav-controller.md"
Cohesion: 0.25
Nodes (7): Algorithms to specify, Before you write anything, Constraints, Context, Interface (already established — do not change these), Spec format, What NavigationController does

### Community 40 - "8. Key Algorithms"
Cohesion: 0.25
Nodes (8): 8. Key Algorithms, Damage Resolution, Hardpoint Configuration, Hardpoint Discovery, Mouse-to-World (Pilot Mode), Part Assembly, Physics Update Loop, Stat Resolution

### Community 41 - "spec-fleet-command.md"
Cohesion: 0.29
Nodes (6): Before you write anything, Constraints, Context, Spec format, What Tactical mode is, What this spec must cover

### Community 42 - "session-end.md"
Cohesion: 0.33
Nodes (5): Step 1 — Report what happened, Step 2 — Update build status, Step 3 — Update Recent Decisions in agent_brief.md, Step 4 — Append to decisions log, Step 5 — Confirm

### Community 43 - "3. Core Properties / Data Model"
Cohesion: 0.33
Nodes (6): 3. Core Properties / Data Model, HardpointComponent.gd Properties, Module Slots, Ship.gd Properties, Unified Input Interface, Weapon Fire Groups

### Community 44 - "10. Blueprint and Discovery System"
Cohesion: 0.40
Nodes (5): 10. Blueprint and Discovery System, ContentRegistry Variant Query, No Starting Blueprints, Unlock Flow, What Gets Unlocked

### Community 45 - "11. Colorization System"
Cohesion: 0.40
Nodes (5): 11. Colorization System, Application, Color Resolution, Shader Logic (GLSL sketch), Vertex Color Channels

### Community 53 - "All Space"
Cohesion: 0.50
Nodes (4): All Space, net10.0, net9.0, Godot.NET.Sdk/4.7.2

### Community 55 - "new-ship.md"
Cohesion: 0.50
Nodes (3): Rules to follow, ship.json schema, What to do

### Community 56 - "2. Architecture"
Cohesion: 0.50
Nodes (4): 2. Architecture, 3D Play Plane, No 2D Nodes, Physics Execution Model

### Community 57 - "6. JSON Data Format"
Cohesion: 0.50
Nodes (4): 6. JSON Data Format, factions.json, Key Concepts, ship.json

### Community 58 - "7. Ship Naming"
Cohesion: 0.50
Nodes (4): 7. Ship Naming, Effect in the World, Resolution Order, Vocabulary Fallback Algorithm

### Community 59 - "All Space — Revision Plan: Instanced Locations + Integrated Server"
Cohesion: 0.06
Nodes (32): 10. Out of Scope (this revision), 1. Locked Decisions, 2. Vocabulary, 3.1 Layers, 3.2 Node tree (server side), 3.3 Autoload audit, 3.4 GameEventBus scoping — **amends core_spec §5**, 3.5 Input → Command refactor (+24 more)

### Community 61 - "All Space — Core Specification"
Cohesion: 0.15
Nodes (13): 1. Tech Stack, 2. The 3D Play Plane Contract, 3. Architecture Rules, 4. Data Format, 5.1 Bus scoping (amended 2026-11-24, revision plan §3.4), 5. Cross-System Communication, 6. Project Structure, 7. PerformanceMonitor Contract (+5 more)

### Community 62 - "Star System — Tuning Guide"
Cohesion: 0.12
Nodes (15): Atmosphere layers, Close-Range Mesh (LOD 2), Corona halo, Dynamic light, Galaxy Layout, Glow Appearance (LOD 0 + LOD 1), LOD Distances and Crossfade, Per-Type Properties (+7 more)

### Community 63 - "5. Parts GLB Structure"
Cohesion: 0.67
Nodes (3): 5. Parts GLB Structure, Hardpoint Empties Live Inside Part Meshes, Weapon Model Scene Structure

### Community 64 - "9. Ship Spawning Flow"
Cohesion: 0.67
Nodes (3): 9. Ship Spawning Flow, Signature, Steps Inside spawn_ship

### Community 66 - "Phase Plan — Combat VFX System"
Cohesion: 0.07
Nodes (28): 0. Architecture Decisions, 1. Pre-Conditions, 2. Session Breakdown, 3. Complete File Inventory, 4. Signal Contract Changes, 5. Data Schema Quick Reference, 6. Test & Verification Plan, 7. Success Criteria Checklist (+20 more)

### Community 69 - "Combat VFX System"
Cohesion: 0.09
Nodes (22): 10. Assumptions, 11. Success Criteria, 1. Overview, 2. Architecture, 3. Resource Definitions, 4. Effect Categories, 6. Signals, 7. Performance Instrumentation (+14 more)

### Community 70 - "Locations System"
Cohesion: 0.07
Nodes (28): 10. Files, 11. Dependencies, 12. Assumptions, 13. Success Criteria, 1. Overview, 2. Vocabulary, 3.1 Implementation (P3 shared world, P4 isolation) — updated 2026-11-24, P4, 3. Architecture (+20 more)

### Community 72 - "All Space — Decisions Log"
Cohesion: 0.04
Nodes (44): 2026-04-16 — Pre-implementation spec audit and 3D cleanup, 2026-04-17 — Custom monitor registration moved to GameBootstrap, 2026-04-17 — DumbProjectile struct stores combat values directly, 2026-04-17 — Fire group indexing: 1-based in JSON, 0-based internally, 2026-04-17 — Hitscan requests queued for physics tick, 2026-04-17 — input_forward sign convention: positive = forward, 2026-04-17 — NavigationController monitor registration in PerformanceMonitor, 2026-04-17 — NavigationController tuning in base_stats (flat schema) (+36 more)

### Community 73 - "Needs Decision"
Cohesion: 0.08
Nodes (24): Audit Findings — Revision Plan Pass, Fixed, Found during P3 (2026-11-24), N-01 — Shield bleed-through formula (affects P1, combat balance), N-02 — Location size and boundary (affects P1, P3), N-03 — Warp travel time between locations (affects P3), N-04 — Empty location retention (affects P3, P4), N-05 — Planets: orbit or static (affects P3) (+16 more)

### Community 74 - "All Space — Project Vision & Goals"
Cohesion: 0.09
Nodes (21): All Space — Project Vision & Goals, Core Philosophy, Design Principles, For the Full Game, For the MVP, Observability From Day One, Phase 1 — Personal Pilot, Phase 2 — Small Fleet Commander (+13 more)

### Community 75 - "Netcode — Integrated Server and Hosted Sessions"
Cohesion: 0.08
Nodes (24): 10. Files, 11. Risks, 12. Success Criteria, 13. Budget Measurement (P7, 2026-11-25), 1. Overview, 2. Layers, 3.1.1 As built in P6 (2026-11-24), 3.1.2 Dedicated server (P7, 2026-11-25) (+16 more)

### Community 76 - "2. Critical Issues (Fix in Order)"
Cohesion: 0.09
Nodes (22): 1. Goal, 2. Critical Issues (Fix in Order), 3. Additional Godot Anti-Patterns to Fix, 4. Test Plan — Run the Game, 5. Build Order, 6. Definition of Done, Chunk Streamer Tests, Code Cleanup Spec — Critical Issues (+14 more)

### Community 77 - "ChunkStreamer System"
Cohesion: 0.09
Nodes (22): 10. Assumptions, 11. Future Extension Points, 12. Success Criteria, 1. Overview, 2. Architecture, 3. Resource Definitions, 4. Chunk Coordinate System, 5. Key Behaviors (+14 more)

### Community 78 - "Warp Transition"
Cohesion: 0.11
Nodes (17): 10. Success Criteria, 1. Overview, 2.1 In-system transit (Q4), 2.2 Streak view (client, owner), 2.3 System map during transit, 2.4 Fold (interstellar jump, Q5), 2.5 Forming up (pre-merge fix, user decision 2026-11-27), 2. Flow (+9 more)

### Community 79 - "Instance Isolation"
Cohesion: 0.13
Nodes (14): 1. Overview, 2.1 Rendering, 2.2 PROTOTYPE-VERIFY (first task of P4) — result 2026-11-24: PASS, 2. Node Tree (server), 3. `LocationEventBus`, 4.1 `net_id`, 4.2 `EntityRegistry`, 4. `net_id` and `EntityRegistry` (+6 more)

### Community 80 - "Pre-merge polish — decisions and plan"
Cohesion: 0.14
Nodes (13): 1. Star light and backgrounds, 2. Map transitions, 3. In-system warp, 4. Interstellar jump, 5. Start location and neutral faction, 6. Arrival banner, 7. Pips and selection, 8. Arrival rule (+5 more)

### Community 81 - "All Space — Agent Brief"
Cohesion: 0.09
Nodes (23): AGENTS.md — project structure notes, CLAUDE.md — Cursor project context, graphify-first recon: GRAPH_REPORT.md then graph.json, Read docs/agent_brief.md before other work, Session end: update agent_brief build status + decisions_log, 2026-04-21 Phase 16 GameEventBus spec reconciled with code, Agent Tiers, All Space — Agent Brief (+15 more)

### Community 82 - "spec_review.md"
Cohesion: 0.17
Nodes (11): Claude decisions (technical), R1a results (weapons, core, world, UI) — 2026-11-28, R1b results (AI, fleet, input) — 2026-11-28, R2 results (physics-only audit, reduced scope) — 2026-11-28, R3 results (spec drift, documentation only) — 2026-11-28, Review A (core, bus, perf) — 26 findings (0H 13M 13L). All 73 signals match catalog; no rule violations of 2D/JSON/velocity/bus., Review B (AI, ship, fleet, physics, input) — 32 findings (2H 16M 14L), Review C (world, net, camera) — 27 findings (3H 10M 14L), 0 ask user. Core rules match Q0-Q7/F1-F5. (+3 more)

### Community 83 - "Command Input"
Cohesion: 0.22
Nodes (9): 1. Overview, 2. `ShipCommand`, 3. Flow, 4. Other Input, 5. Data, 6. Performance Instrumentation, 7. Files, 8. Success Criteria (+1 more)

### Community 84 - "independent_station_wave2.py"
Cohesion: 0.06
Nodes (22): build(), circ(), core_citadel(), core_outpost(), factory(), finish(), fuel_depot(), landing_pad() (+14 more)

### Community 85 - "Tier 2 → Tier 3 Spec Breakdown Plan"
Cohesion: 0.22
Nodes (8): File Structure, How Tier 2 Specs Will Be Cleaned, Next Steps, Recommended Build Priority, Specs Requiring Breakdown, Tier 2 → Tier 3 Spec Breakdown Plan, Tier 3 Spec Template, Why This Is Needed

### Community 86 - "All Space — Development Guide"
Cohesion: 0.20
Nodes (9): All Space — Development Guide, Ordered build steps 1–17 with spec references, development_guide.md — build order & session workflow, How to Use This Document, Model Decision Rule (quick reference), Next Steps — SolarSystem (step 26 in project build order), Next Steps — StarField System (step 25 in project build order), Session Checklist (+1 more)

### Community 87 - "Phase 2 — ServiceLocator → Godot Autoloads"
Cohesion: 0.18
Nodes (6): Acceptance criteria, Background, Goal, Phase 2 — ServiceLocator → Godot Autoloads, Spec updates needed, What to do

### Community 88 - "Future design notes (out of scope for the instanced-multiplayer series)"
Cohesion: 0.33
Nodes (5): Escorts after the owner dies, Friendly, Future design notes (out of scope for the instanced-multiplayer series), Pirate presence (replaces fixed respawn rules), Player death and respawn

### Community 89 - "2026-05-02 — Star System Phase 5: LOD Crossfade + Performance Validation"
Cohesion: 0.25
Nodes (8): 2026-05-02 — Star System Phase 5: LOD Crossfade + Performance Validation, All four overlay metrics confirmed, Crossfade state machine (StarRegistry._update_lod), Crossfade weight routing, Frustum-cull stub, mix() in all four shaders, Performance optimisation, `StarRecord` additions

### Community 91 - "Docking (first iteration)"
Cohesion: 0.18
Nodes (10): 10. Edge cases, 14. Performance, 15. Tests, 17. Risks, 18. Owner decisions (2026-12-02), 19. Changes to other specs, 1. Overview and goals, 2. Vocabulary (+2 more)

### Community 92 - "Building Ship Parts in Blender"
Cohesion: 0.33
Nodes (5): Building Ship Parts in Blender, Engine points, Painting in Vertex Paint mode, Part file layout, Vertex colour codes

### Community 93 - "4. Hardpoints"
Cohesion: 0.20
Nodes (10): 4. Hardpoints, Aim Direction Algorithm, Fire Groups, Hardpoint Damage States, Hardpoint JSON (in ship.json), Hardpoint Ownership, Hardpoint Types and Fire Arcs, Weapon Colorization (+2 more)

### Community 94 - "5. Key Behaviors"
Cohesion: 0.29
Nodes (7): 5. Key Behaviors, Beam Rendering, Explosion Sequencing, Impact Spawn, Muzzle Flash, Pool Construction, Projectile Trails

### Community 95 - "Stations System"
Cohesion: 0.04
Nodes (46): 10.1 Docking, first iteration (not built), 10.2 Ship size classes, 10. Docks and yards, 11. Physics-only rule, 12. Moving parts (looks only), 13.1 Replication, 13.2 Signals (scope per `core_spec §5.1`), 13.3 PerformanceMonitor metrics (add to `core_spec §7` when built) (+38 more)

### Community 96 - "ProjectileManager.OnRequestFireHitscan"
Cohesion: 0.23
Nodes (7): 7. Projectile Management, Dumb Pool (Ballistic + Dumb Rocket), GuidedProjectilePool (GDScript), Hitscan (Beam and Pulse), ProjectileManager (C#), DumbProjectile, HitscanRequest

### Community 97 - "3. Data"
Cohesion: 0.29
Nodes (7): 3.1 `ShipDefinition.size_class` (new), 3.2 `StationConfig` — new group "Docking" (`data/station_config.tres`), 3.3 `BerthDefinition` — one new static helper (no new fields), 3.4 Berth runtime data (in `Station`, server and client), 3.5 Stored-ship record, 3.6 `PlayerRecord.docked_at` (new, server), 3. Data

### Community 98 - "11. AI and fleet flow"
Cohesion: 0.40
Nodes (5): 11.1 AIPilot dock goal (DOCK_APPROACH), 11.2 Escort procession, 11.3 Player ship autopilot and the command path, 11.4 Tactical, 11. AI and fleet flow

### Community 99 - "12. Player flow"
Cohesion: 0.40
Nodes (5): 12.1 Keys (`project.godot` InputMap, new actions), 12.2 HUD on approach (`ui/pilot/DockPanel.gd`, new, child of `PilotHUD`), 12.3 Services screen (docked), 12.4 Undock, 12. Player flow

### Community 100 - "16. Phase plan"
Cohesion: 0.40
Nodes (5): 16. Phase plan, D1 — Server core (no flight, no UI) — BUILT 2026-12-02, D2 — AI flight and procession — built 2026-12-03, D3 — Player input and approach HUD — built 2026-12-04, D4 — Services screen, undock, polish, hosted

### Community 102 - "2026-04-19 — Phase 13: Tactical mode camera + input layer"
Cohesion: 0.40
Nodes (5): 2026-04-19 — Phase 13: Tactical mode camera + input layer, Deviation, Modified files, New files, Not yet implemented (later phases)

### Community 103 - "2026-04-20 — Phase 14: Fleet Command — selection, orders, stance, escort queue"
Cohesion: 0.40
Nodes (5): 2026-04-20 — Phase 14: Fleet Command — selection, orders, stance, escort queue, Deviations, Key design decisions, Modified files, New files

### Community 104 - "2026-05-10 — Main Scene Integration: GameOrchestrator + Warp Transitions"
Cohesion: 0.40
Nodes (5): 2026-05-10 — Main Scene Integration: GameOrchestrator + Warp Transitions, Files created, Files modified, Key discoveries (deviations from brief assumptions), Success criteria verified

### Community 105 - "4. Geometry"
Cohesion: 0.40
Nodes (5): 4.1 Berth choice (server, at the request), 4.2 Speed band, 4.3 Lane mouth and reachability, 4.4 Column (wait points), 4. Geometry

### Community 106 - "6. Server logic"
Cohesion: 0.40
Nodes (5): 6.1 Where it runs, 6.2 State, 6.3 Ticks, 6.4 Performance metrics (add to `core_spec.md §7`), 6. Server logic

### Community 107 - "7. Server rules"
Cohesion: 0.40
Nodes (5): 7.1 Request, 7.2 Lane grant (single-ship-lane rule), 7.3 Hold test (dock), 7.4 Who ticks what, 7. Server rules

### Community 108 - "8. Requests, signals and network"
Cohesion: 0.40
Nodes (5): 8.1 Requests (client → server), 8.2 Instance signals (server), 8.3 Owner events (server → owning client), 8.4 What each peer sees, 8. Requests, signals and network

### Community 109 - "9. Undock procedure"
Cohesion: 0.40
Nodes (5): 9.1 Order, 9.2 Spawn (the only body write, spawn state), 9.3 Docked player view, 9.4 Exit blocked, 9. Undock procedure

### Community 110 - "2026-04-19 — Phase 10: GameCamera — Pilot mode"
Cohesion: 0.50
Nodes (4): 2026-04-19 — Phase 10: GameCamera — Pilot mode, Files created, Implementation notes, Spec compliance

### Community 111 - "2026-04-19 — Phase 11: AIController + NavigationController integration"
Cohesion: 0.50
Nodes (4): 2026-04-19 — Phase 11: AIController + NavigationController integration, Files touched / created, Implementation notes, Spec compliance

### Community 112 - "2026-04-29 — UI Session 1: Foundation Layer"
Cohesion: 0.50
Nodes (4): 2026-04-29 — UI Session 1: Foundation Layer, Decisions made, Deviations, What was built

### Community 113 - "2026-04-29 — UI Session 2: Pilot HUD"
Cohesion: 0.50
Nodes (4): 2026-04-29 — UI Session 2: Pilot HUD, Decisions made, Deviations, What was built

### Community 114 - "2026-05-05 — SolarSystem Session A: Generator + Flyable Test Scene"
Cohesion: 0.50
Nodes (4): 2026-05-05 — SolarSystem Session A: Generator + Flyable Test Scene, Files created, Key decisions, Prerequisites added

### Community 115 - "2026-05-05 — StarField S4: Galactic Map Nebula + Polish"
Cohesion: 0.50
Nodes (4): 2026-05-05 — StarField S4: Galactic Map Nebula + Polish, Files modified, Key decisions, Success criteria status

### Community 116 - "5. Weapon Archetypes"
Cohesion: 0.33
Nodes (6): 5. Weapon Archetypes, Ballistic, Energy — Continuous Beam, Energy — Rapid Pulse, Missile — Dumb Rocket, Missile — Guided

### Community 117 - "Q: Why does GameEventBus signal contract specification bridge agent workflow, combat VFX, and graphify?"
Cohesion: 0.50
Nodes (3): Answer, Q: Why does GameEventBus signal contract specification bridge agent workflow, combat VFX, and graphify?, Source Nodes

### Community 118 - "2026-04-21 — Phase 15: ChunkStreamer + Asteroid + Debris"
Cohesion: 0.67
Nodes (3): 2026-04-21 — Phase 15: ChunkStreamer + Asteroid + Debris, Deviations, What was built

### Community 119 - "2026-04-21 — Phase 16: GameEventBus signal audit"
Cohesion: 0.67
Nodes (3): 2026-04-21 — Phase 16: GameEventBus signal audit, Changes to spec, Deviations

### Community 120 - "2026-05-05 — StarField S2: Galactic Map UI Layer"
Cohesion: 0.67
Nodes (3): 2026-05-05 — StarField S2: Galactic Map UI Layer, Files created / modified, Key decisions

### Community 121 - "13. Interaction with existing systems and the physics-only rule"
Cohesion: 0.67
Nodes (3): 13.1 Every body write, 13.2 Existing systems, 13. Interaction with existing systems and the physics-only rule

### Community 131 - "Effects System"
Cohesion: 0.08
Nodes (26): 10. Files, 11. Dependencies, 12. Assumptions, 13. Success Criteria, 1. Overview, 2. Architecture, 3. The Atom Model, 4. Resource Definitions (+18 more)

### Community 133 - "Fleet Command & Tactical Mode"
Cohesion: 0.05
Nodes (41): 10. Assumptions, 11. Success Criteria, 1. Overview, 2. Architecture, 3. Resource Definitions, 4. Data Model, 5.10 Group Move (F4, user decisions 2026-11-27), 5.1 Mode Transition (Tab Key) (+33 more)

### Community 134 - "Weapons & Projectiles System"
Cohesion: 0.05
Nodes (38): 10. Damage Resolution Pipeline, 11. Damage Type Matrix, 12. Signals, 13. Performance Instrumentation, 14. Files, 15. Dependencies, 16. Assumptions, 17. Success Criteria (+30 more)

### Community 135 - "Ship System"
Cohesion: 0.06
Nodes (30): 10. ContentRegistry, 11. PlayerState, 12. Signals, 13. Ship Classes, 14. Performance Instrumentation, 15. Files, 16. Dependencies, 17. Assumptions (+22 more)

### Community 136 - "Spec Deviations"
Cohesion: 0.06
Nodes (32): 1. ContentRegistry Directory Handle Leak, 1. PerformanceMonitor Custom Monitor Registration Location, 2. PerformanceMonitor API Extension, 2. PerformanceOverlay Missing Display Names, 3. GameEventBus Undocumented Signals, 3. PerformanceOverlay Not Instantiated at Runtime, 4. GameBootstrap Missing Null Guard for Custom Monitors, 4. GameEventBus `star_exclusion_entered` vs `exclusion_zone_entered` (+24 more)

### Community 137 - "Spec Deviations"
Cohesion: 0.07
Nodes (29): 10. WarpDrive Attached to All Ships, 11. `_dominant_part_category` Heuristic Simplified, 12. Color Scheme Key Mapping Deviation, 13. `arrival_distance` / `brake_safety_margin` Absent from Ship JSON, 1. NavigationController.gd — File Missing, 2. Fire Group Indexing — Data/Code Mismatch (Bug), 3. `max_angular_accel` — Not Derived, 4. `velocity` / `yaw_rate` Getter Naming (+21 more)

### Community 139 - "1. Global Compliance Issues"
Cohesion: 0.06
Nodes (30): 1. Global Compliance Issues, 2. Spec-to-Implementation Matrix, 3. Inter-Spec Conflicts, 4. Architecture Violations, 5. Recommendations, C1. Ship System "One Ship.tscn" vs Ship Viewer Per-Ship Scenes, C2. Fleet Command Spec Stale NavigationController References, C3. Core "All JSON" Rule vs Camera `@export` Tunables (+22 more)

### Community 140 - "Physics & Movement System"
Cohesion: 0.07
Nodes (28): 10. Asteroids and Debris, 11. Signals, 12. Performance Instrumentation, 13. Files, 14. Dependencies, 15. Assumptions, 16. Success Criteria, 1. Overview (+20 more)

### Community 144 - "System Spec — Galaxy Map"
Cohesion: 0.08
Nodes (25): 10. (Removed) Focused Orbit, 11. Star Selection, 12. Signals, 13. Dependencies, 14. Performance Instrumentation, 15. Files, 16. Constraints and Invariants, 17. Success Criteria (+17 more)

### Community 145 - "GameEventBus — Signal Contract"
Cohesion: 0.08
Nodes (25): AI Signals, Audit Log, Bus Scope (added 2026-11-24 — revision plan §3.4, `core_spec.md §5.1`), Cinematic Signals, Combat Signals, Damage Signals, Debug Signals, Dependencies (+17 more)

### Community 146 - "Cross-Cutting Issues"
Cohesion: 0.10
Nodes (19): 1. ECS-Style Instance ID Tracking (Severity: **HIGH**), 2. Hardcoded Stance Enum (Severity: **HIGH**), 3. `Vector2` for World-Space (Severity: **CRITICAL**), 4. Direct Cross-System References (Severity: **CRITICAL**), 5. Hardcoded Tunables (Severity: MEDIUM), 6. `instance_from_id()` Node Resolution (Severity: **HIGH**), 7. Missing `is_instance_valid()` on Cached System References (Severity: LOW), 8. Magic Number `-1` for Stance Clear (Severity: MEDIUM) (+11 more)

### Community 148 - "1. System Overview"
Cohesion: 0.08
Nodes (23): 1. System Overview, 2. Dead Code Analysis, 3.1 ChunkStreamer, 3.2 Solar System / Star Rendering, 3.3 WarpDrive, 3.4 GameEventBus Signals, 3. Spec Deviations, 4.1 Critical Bugs (+15 more)

### Community 149 - "AI Behavior — System Specification"
Cohesion: 0.09
Nodes (22): 10. Spawning and Patrol Regions, 11. Signals Emitted, 12. Signals Consumed, 13. Performance Instrumentation, 14. Files, 15. Dependencies, 16. Success Criteria, 1. Overview (+14 more)

### Community 152 - "Camera System"
Cohesion: 0.09
Nodes (23): 10. Success Criteria, 1. Overview, 2. Architecture, 3. Tunables, 4. Key Behaviors, 5. Signals, 6. Performance Instrumentation, 7. Files (+15 more)

### Community 153 - "System Spec — Solar System"
Cohesion: 0.12
Nodes (15): 1. Overview, 2. Generation, 3.1 Bake, 3.2 Shading model, 3.2a Close-range detail (user decision 2026-11-30), 3.3 Atmosphere, 3. Planet Visuals, 4. Resources (+7 more)

### Community 154 - "UI, Tools, and Tests — System Review"
Cohesion: 0.10
Nodes (20): Architectural / Cross-System, Code Quality & Maintainability, Dead Code Analysis, Dead Variables / Nodes (in living files), Dev Tools, Entire Files, File Inventory, Missing Implementations (+12 more)

### Community 156 - "Weapons — Heat, Power & Framerate Independence"
Cohesion: 0.12
Nodes (15): Algorithm, Architecture, Assumptions, Beam Integration, Cooldown Integration, Dependencies, Files, Heat Integration (+7 more)

### Community 157 - "World Configuration"
Cohesion: 0.10
Nodes (20): AI Spawn Points, Asteroid Fields, Asteroid Stats, Chunk Streaming, Colors, Debris, File Layout, Galaxy Data (+12 more)

### Community 159 - "System Review: AI, Fleet Command, Camera"
Cohesion: 0.11
Nodes (18): AI System (`AIController.gd`), AIController, Architectural Smells, Camera System (`GameCamera.gd` / `.tscn`), Code Quality, Dead Code Analysis, Error Handling, File Inventory (+10 more)

### Community 161 - "AI Pilot — System Specification"
Cohesion: 0.12
Nodes (16): 10. Performance Instrumentation, 11. Files, 12. Dependencies, 13. Success Criteria, 1. Overview, 2. Scene Tree, 3. Unified Ship Input Interface, 4.1 Group move (F4, 2026-11-27) (+8 more)

### Community 167 - "Weapons — Damage Resolution Pipeline"
Cohesion: 0.18
Nodes (11): Algorithm, Architecture, Assumptions, Dependencies, Files, Overview, Performance Instrumentation, Resource Schema (+3 more)

### Community 168 - "All Space — Master System Review Summary"
Cohesion: 0.13
Nodes (14): All Space — Master System Review Summary, Architecture Violations, Conclusion, Critical Bugs (Fix Immediately), Dead Code Summary, Implementation Status Matrix, Major Missing Implementations, P0 — Fix Before Combat MVP Ships (+6 more)

### Community 169 - "Weapons & VFX Systems — Code Review Report"
Cohesion: 0.15
Nodes (12): Bugs / Functional Issues, Combat VFX, Combat VFX Spec, Dead Code Analysis, File Inventory, Missing Implementations, Opportunities for Improvement, Performance (+4 more)

### Community 174 - "PerformanceMonitor — System Specification"
Cohesion: 0.18
Nodes (11): Canonical Metric Names, Dependencies, Files, Godot Custom Monitors, In-Game Debug Overlay, Integration Contract, Overview, PerformanceMonitor — System Specification (+3 more)

### Community 175 - "UI Design System"
Cohesion: 0.05
Nodes (41): Arrival Banner (both modes), Attack Vectors, Buttons and fields, Constraints, Dependencies, Design Tokens, Dock panel (`ui/pilot/DockPanel.gd`, system-docking.md §12), Events Consumed from GameEventBus (+33 more)

### Community 212 - "GameEventBus Signal Catalog"
Cohesion: 0.18
Nodes (10): AI State Values, Block A — `core/GameEventBus.gd` (global + client mirror), Block B — `LocationEventBus` (one per instance, from P4), GameEventBus Signal Catalog, Hardpoint State Values, Removed, Signal Definitions, Stance Enum Values (+2 more)

### Community 213 - "Architecture Overhaul — Godot Anti-Pattern Fixes"
Cohesion: 0.07
Nodes (29): Acceptance criteria, Acceptance criteria, Acceptance criteria, Acceptance criteria, Acceptance criteria (if approved), Architecture Overhaul — Godot Anti-Pattern Fixes, Context, Design decision required before starting (+21 more)

### Community 234 - "Feature Spec — Pilot ↔ Galaxy Map Transition"
Cohesion: 0.12
Nodes (17): 10. Phase 3 — Enter (instant, Q3), 11. Container Navigation (`MAP_FREE`), 12. Phase 5 — Exit (instant, Q3), 13. Removed, 14. Signals, 15. Files, 15a. Rendering layers (discovered in testing), 16. Constraints (+9 more)

### Community 262 - "todo.md"
Cohesion: 0.13
Nodes (14): Cleanup, Data Structure, Discovery, Fleet Command, Galaxy Map, Physics (core principle: only physics moves ships), Project docs, Settings (+6 more)

### Community 264 - "Godot .NET MCP"
Cohesion: 0.06
Nodes (30): 1. Start the local service, 2. Connect a client, 3. Verify the connection, 4. Read the latest project runtime state, Current Boundaries, Docs, Godot .NET MCP, Installation (+22 more)

### Community 267 - "Godot AI"
Cohesion: 0.33
Nodes (5): Documentation, Godot AI, License, Quick Start, Requirements

### Community 270 - "2026-06-06 — Pilot ↔ Galaxy Map transition: implement modify-and-extend model"
Cohesion: 0.40
Nodes (5): 2026-06-06 (addendum 2) — World-pin abandoned; pilot = follow-camera + tilt, 2026-06-06 (addendum 3) — Anchor field on current system (camera-XZ) + transition tuning in config, 2026-06-06 (addendum 4) — Bind the skybox to the camera on all axes (incl. Y), 2026-06-06 (addendum) — Galaxy field must render on the backdrop layer (layer 2), 2026-06-06 — Pilot ↔ Galaxy Map transition: implement modify-and-extend model

## Knowledge Gaps
- **119 isolated node(s):** `net10.0`, `net9.0`, `Godot.NET.Sdk/4.7.2`, `All Space — Agent Instructions`, `Autoloads (registered in project.godot / GameBootstrap.gd)` (+114 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 1741 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **110 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `ProjectileManager` connect `ProjectileManager` to `ProjectileManager.OnRequestFireHitscan`, `Weapons & Projectiles System Specification`, `Effects System`, `Combat VFX System`, `Locations System`, `Weapons & Projectiles System`, `Spec Deviations`, `All Space — Master System Review Summary`, `Weapons & VFX Systems — Code Review Report`, `Netcode — Integrated Server and Hosted Sessions`, `Physics & Movement System`, `Instance Isolation`, `Combat VFX System Specification`, `Phase 2 — ServiceLocator → Godot Autoloads`, `Physics & Movement System Specification`, `ProjectileManager.cs`, `All Space — Revision Plan: Instanced Locations + Integrated Server`, `5. Key Behaviors`?**
  _High betweenness centrality (0.100) - this node is a cross-community bridge._
- **Are the 29 inferred relationships involving `ProjectileManager` (e.g. with `Background` and `What to do`) actually correct?**
  _`ProjectileManager` has 29 INFERRED edges - model-reasoned connections that need verification._
- **What connects `net10.0`, `net9.0`, `Godot.NET.Sdk/4.7.2` to the rest of the system?**
  _119 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `ProjectileManager` be split into smaller, more focused modules?**
  _Cohesion score 0.14130434782608695 - nodes in this community are weakly interconnected._
- **Why does `Weapons & Projectiles System Specification` connect `Weapons & Projectiles System Specification` to `ProjectileManager.OnRequestFireHitscan`, `5. Weapon Archetypes`, `4. Hardpoints`?**
  _High betweenness centrality (0.031) - this node is a cross-community bridge._
- **Should `Weapons & Projectiles System Specification` be split into smaller, more focused modules?**
  _Cohesion score 0.07407407407407407 - nodes in this community are weakly interconnected._
- **Why does `2. Architecture` connect `Weapons & Projectiles System Specification` to `ProjectileManager`?**
  _High betweenness centrality (0.029) - this node is a cross-community bridge._