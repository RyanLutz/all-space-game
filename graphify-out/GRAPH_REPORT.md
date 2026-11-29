# Graph Report - all-space-game  (2026-07-11)

## Corpus Check
- 84 files · ~331,126 words
- Verdict: corpus is large enough that graph structure adds value.

## Summary
- 2072 nodes · 1711 edges · 459 communities (133 shown, 326 thin omitted)
- Extraction: 99% EXTRACTED · 1% INFERRED · 0% AMBIGUOUS · INFERRED: 22 edges (avg confidence: 0.76)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `27efd3e4`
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
- plugin
- All Space
- Session 1 Opus — VFX core, pools, GameBootstrap monitors
- new-ship.md
- 2. Architecture
- 6. JSON Data Format
- 7. Ship Naming
- dependencies
- All Space — Agent Instructions
- All Space — Core Specification
- Star System — Tuning Guide
- 5. Parts GLB Structure
- 9. Ship Spawning Flow
- VFXManager combat visual effects (Step 17)
- Phase Plan — Combat VFX System
- Share Tech Mono OFL.txt — SIL OFL 1.1
- 2026-05-30 — Galaxy map opens into focused orbit on the current system
- graph.html — interactive vis.js network viewer
- clear_godot_cache.sh
- All Space — Decisions Log
- code:bash (curl -LsSf https://astral.sh/uv/install.sh | sh)
- All Space — Project Vision & Goals
- code:powershell (powershell -ExecutionPolicy ByPass -c "irm https://astral.sh)
- code:bash (brew install uv)
- code:bash (pipx install uv)
- backup_error
- bridge_version_mismatch
- All Space — Agent Brief
- dap_invalid_session_state
- dap_invalid_settings
- dap_limit_exceeded
- dap_response_failed
- All Space — Development Guide
- dap_unavailable
- dir_error
- 2026-05-02 — Star System Phase 5: LOD Crossfade + Performance Validation
- invalid_argument
- invalid_working_directory
- missing_executable
- parse_error
- permission_denied
- precheck_read_error
- project_run_marker_validation_requires_async
- prompt_not_found
- resource_not_found
- run_log_failure_marker_matched
- run_log_marker_timeout
- All Space — Agent Instructions
- 2026-04-19 — Phase 13: Tactical mode camera + input layer
- 2026-04-20 — Phase 14: Fleet Command — selection, orders, stance, escort queue
- 2026-05-10 — Main Scene Integration: GameOrchestrator + Warp Transitions
- runtime_bridge_unavailable
- runtime_capture_failed
- runtime_command_timeout
- runtime_control_disabled
- runtime_not_running
- 2026-04-19 — Phase 10: GameCamera — Pilot mode
- 2026-04-19 — Phase 11: AIController + NavigationController integration
- 2026-04-29 — UI Session 1: Foundation Layer
- 2026-04-29 — UI Session 2: Pilot HUD
- 2026-05-05 — SolarSystem Session A: Generator + Flyable Test Scene
- 2026-05-05 — StarField S4: Galactic Map Nebula + Polish
- Systems catalog
- Q: Why does GameEventBus signal contract specification bridge agent workflow, combat VFX, and graphify?
- 2026-04-21 — Phase 15: ChunkStreamer + Asteroid + Debris
- 2026-04-21 — Phase 16: GameEventBus signal audit
- 2026-05-05 — StarField S2: Galactic Map UI Layer
- runtime_session_lost
- tool_execution_failed
- tool_load_failed
- Autoloads (registered in project.godot / GameBootstrap.gd)
- tool_runtime_missing
- 2026-04-25 — Phase 17 Session 2: Local Effect Players
- write_error
- protocol_version
- server_name
- Effects System
- error_codes
- Fleet Command & Tactical Mode
- Weapons & Projectiles System
- Ship System
- Spec Deviations
- Spec Deviations
- Combat VFX System
- 1. Global Compliance Issues
- Physics & Movement System
- server_version
- tool_schema_version
- code:text (https://godotengine.org/asset-library/asset/4923)
- System Spec — Galaxy Map
- GameEventBus — Signal Contract
- Cross-Cutting Issues
- ChunkStreamer System
- 1. System Overview
- AI Behavior — System Specification
- code:text (addons/godot_dotnet_mcp)
- 2. Critical Issues (Fix in Order)
- Camera System
- System Spec — Solar System
- UI, Tools, and Tests — System Review
- code:text (GET http://127.0.0.1:3000/health)
- Weapons — Heat, Power & Framerate Independence
- World Configuration
- code:text (GET http://127.0.0.1:3000/api/tools)
- System Review: AI, Fleet Command, Camera
- code:text (POST http://127.0.0.1:3000/mcp)
- AI Pilot — System Specification
- code:text (addons/godot_dotnet_mcp)
- code:text (GET http://127.0.0.1:3000/health)
- code:text (GET http://127.0.0.1:3000/api/tools)
- code:text (POST http://127.0.0.1:3000/mcp)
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
- $schema
- Galaxy Map
- Sky Shader
- Starfield
- 2026-04-29 UI Session 2 Pilot HUD + Radar
- code:block1 ([DEVIATION REQUIRED])
- Cross-system comms only via GameEventBus signals
- Step 17 Combat VFX — in progress
- Step 18 UI Foundation — implemented
- Step 19 Pilot HUD — implemented
- code:gdscript (# BEFORE:)
- code:gdscript (# BEFORE:)
- code:gdscript (const _SHIELD_MESH_SCENE := preload("res://gameplay/entities)
- code:block20 ([DEVIATION REQUIRED])
- Tier 2 → Tier 3 Spec Breakdown Plan
- plugin
- code:gdscript (func _ready() -> void:)
- code:gdscript (escort_panel.anchor_left = 1.0)
- code:gdscript (func _setup_fleet_command() -> void:)
- code:gdscript (# BEFORE:)
- code:gdscript (# BEFORE:)
- code:gdscript (extends Resource)
- code:gdscript (func _scan_directory(base_path: String, target: Dictionary, )
- code:gdscript (func _load_ship_json(path: String) -> ShipDefinition:)
- code:gdscript (var _config: WorldConfig = ResourceLoader.load("res://data/w)
- code:gdscript (# BEFORE:)
- code:block5 (PerformanceMonitor="*res://core/services/PerformanceMonitor.)
- code:block14 (FleetCommandLayer (Node)          ← FleetCommandLayer.gd scr)
- GameEventBus Signal Catalog
- Architecture Overhaul — Godot Anti-Pattern Fixes
- Pilot HUD Layout
- code:gdscript (# BEFORE:)
- code:gdscript (# BEFORE:)
- code:gdscript (# BEFORE:)
- 3. The Three Modes of Play
- Tactical HUD Layout
- code:gdscript (# BEFORE (in every _ready()):)
- code:gdscript (_service_locator.Register("StanceController", stance_control)
- code:gdscript (var star := Node3D.new())
- code:gdscript (const _STAR_SCENE := preload("res://gameplay/world/Star.tscn)
- code:block1 (## YYYY-MM-DD — Short title)
- 10. PerformanceMonitor Contract
- 12. Ship System Summary
- Design Tokens
- World-Space Overlays — Tactical Mode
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
- 9. Entity Overview
- Panel Conventions
- Indicator Components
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
- Resources Defined
- Files created
- Files created
- 11. Content Architecture
- 13. Physics Summary
- 6. The 3D Play Plane Contract
- 8. Project Structure
- todo.md
- Files created
- Godot .NET MCP
- Files modified
- code:text (https://godotengine.org/asset-library/asset/4923)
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
- 14. Weapons Summary
- 15. AI Summary
- 16. Camera Summary
- 17. World Streaming Summary
- 18. Spec Format
- 19. Build Order
- 1. What This Game Is
- 20. What the MVP Establishes
- 22. What the MVP Is Not
- 2. Core Philosophy
- 4. The Four Phases of Play
- 5. Tech Stack
- 7. Architecture Rules
- code:block1 (/all_space/)
- code:gdscript (var plane = Plane(Vector3.UP, 0.0))
- code:block3 (/all_space/)
- code:gdscript (func apply_damage(amount: float, damage_type: String,)
- code:block5 (RigidBody3D (axis-locked to XZ plane))
- code:gdscript (PerformanceMonitor.begin("System.method"))
- code:block7 (/content/)
- Entity Types
- Hardpoint Types
- Mode Transitions
- Modular Parts
- NavigationController
- One Ship.tscn
- Pilot Mode
- Ship Definition vs Loadout
- SpaceBody Contract
- Tactical Mode
- Unified Ship Input Interface
- Usage Pattern
- Weapon Fire Groups
- 15a. Rendering layer (discovered in testing)
- 6. The Offset Point and Pilot-Mode Lock
- 9. Phase 2 — Pilot-Mode Offset + Tilt
- code:block1 (pilot → [crossfade sun↔galaxy star] → [camera ascends, conta)
- code:block2 (seed   = StarField.current_system.id          # SFStarRecord)
- code:block3 (anchor = B * (current_star_local + Vector3(0, pilot_offset_d)
- code:block4 (container.global_transform.basis  = B)
- code:block1 (Any Autonomous Ship (RigidBody3D))
- code:block2 (┌──────────────────────────────────────────┐)
- code:block3 (/gameplay/ai/)
- code:block1 (Any Ship (RigidBody3D))
- code:block2 (/gameplay/ai/)
- code:block1 (Main Scene)
- code:block2 (/core/)
- code:block1 (ChunkStreamer (Node3D — child of the world root; NOT an auto)
- code:block2 (/core/)
- code:block1 (Main.tscn)
- code:block2 (Layer 1 — Galaxy rendering)
- code:gdscript (# core/GameEventBus.gd)
- code:block1 (/core/)
- code:block1 (/core/services/)
- code:block1 (ContentRegistry (autoload))
- code:block2 (RigidBody3D)
- code:block3 (/gameplay/)
- code:block1 (ContentRegistry (autoload))
- code:block2 (/content/)
- code:block3 (# corvette_patrol/parts.glb contains:)
- code:block4 (HardpointEmpty_hull_slim_hp_fore_port_small (Node3D))
- code:block5 (/core/)
- 10. Dependencies
- 11. Success Criteria
- 4. Resources
- 5. Hand-Authored Override (JSON)
- 6. Observable Behavior
- 7. Signals
- 8. Performance Instrumentation
- 9. Scene and Data Files
- code:block1 (SolarSystem (Node3D))
- code:block2 (IDLE → CHARGING → READY → ACTIVE → DECELERATING → IDLE)
- code:block1 (Scene Root)
- code:block2 (/core/)
- code:block1 (Main Scene)
- code:block2 (┌───────────────────────────────────────────────────────────)
- code:block3 (┌───────────────────────────────────────────────────────────)
- code:block1 (GameEventBus)
- code:block2 (/core/)
- code:block1 (GameEventBus)
- code:block2 (/core/)
- code:block1 (ProjectileManager.cs          GuidedProjectilePool.gd)
- code:gdscript (func _on_projectile_impact(position: Vector3, weapon_id: Str)
- code:block1 (Ship.gd _physics_process)
- code:gdscript (# In WeaponComponent._physics_process(delta))
- code:gdscript (# In HardpointComponent._physics_process(delta))
- code:block1 (Ship (RigidBody3D))
- code:block2 (/content/weapons/)
- code:block3 (HardpointEmpty_{part}_{id}_{size})
- code:block4 (/core/)
- code:block1 (# [System] — [Phase/Feature Name])
- code:block2 (/docs/spec/)
- code:block1 (Far away  ──────────────────────────────────────────  Close)
- code:json ("min_pixel_radius": 2.0)
- code:json ("glow_world_radius_multiplier": 3.0)
- code:json ("glow_max_pixel_radius": 64.0)
- code:json ("glow_intensity": 1.5)
- code:json ("glow_core_radius": 0.15)
- code:json ("screen_pass_max_stars": 256)
- code:json ("core_radius_scale": 1.0)
- code:json ("surface_noise_scale": 2.5)
- code:json ("atmosphere_inner_alpha": 0.55)
- code:json ("corona_intensity": 1.8)
- code:json ("seed": 8675309)
- code:json ("light_attenuation": 1.0)
- code:json ("star_count": 5000,)
- code:json ("star_count": 800,)
- code:json ("lod1_distance": 40000.0)
- code:json ("lod_crossfade_frames": 10)
- code:json ("glow_world_radius_multiplier": 5.0,)
- code:json ("surface_flow_speed": 0.20,)
- code:json ("corona_scale": 5.0,)
- code:json ("star_count": 3000)
- code:json ("galaxy_radius": 500000.0)
- code:json ("destination_y_threshold": 1200.0)
- code:json ("exclusion_margin": 1.4)
- code:json ("star_type_weights": {)
- code:json ("yellow_dwarf": {)
- code:json ("lod1_distance": 80000.0)
- ProjectileManager
- Projectile trails excluded from phase — deferred
- Proposed ship_spawned signal for explosion_id cache
- code:json ({)
- code:gdscript (var dist := Vector2(destination.x - player_ship.global_posit)
- code:gdscript (var dist := Vector3(destination.x - player_ship.global_posit)
- code:gdscript (var ship := instance_from_id(ship_id) as Node3D)
- code:gdscript (_event_bus.request_tactical_set_stance.emit(ship_id, -1)  # )
- code:gdscript (print("[PlayerState] Active ship set: %s" % (ship.display_na)
- code:gdscript (var _visible: bool = false)
- code:gdscript (# Fire groups: convert from 1-based JSON to 0-based internal)
- code:gdscript (PerformanceMonitor.set_count("Physics.active_bodies",)
- code:gdscript (hull_hp -= amount * (1.0 - component_ratio))
- code:gdscript ("primary": scheme.get("primary", ...))
- code:gdscript (var attacker_node := instance_from_id(attacker_id) if attack)
- code:gdscript (var _cached_hull_ratio: float = 1.0)
- code:gdscript (for u in shader.get_shader_uniform_list():)
- code:gdscript (@onready var _mesh: MeshInstance3D = $MeshInstance3D)
- All Space — Top-Down 3D Space Simulation Vision
- Streaming Map — Chunk-Based Seamless World

## God Nodes (most connected - your core abstractions)
1. `All Space — Decisions Log` - 61 edges
2. `ProjectileManager` - 24 edges
3. `GameEventBus — Signal Contract` - 24 edges
4. `GameEventBus — Signal Contract` - 24 edges
5. `AI & Patrol Behavior System Specification` - 20 edges
6. `Ship System Specification` - 20 edges
7. `Feature Spec — Pilot ↔ Galaxy Map Transition` - 19 edges
8. `Ship System` - 19 edges
9. `System Spec — Galaxy Map` - 18 edges
10. `UI Design System` - 18 edges

## Surprising Connections (you probably didn't know these)
- `CLAUDE.md — Cursor project context` --includes--> `AGENTS.md — project structure notes`  [EXTRACTED]
  CLAUDE.md → AGENTS.md
- `Read docs/agent_brief.md before other work` --references--> `agent_brief.md — read-first agent context`  [EXTRACTED]
  CLAUDE.md → docs/agent_brief.md
- `Session end: update agent_brief build status + decisions_log` --updates--> `agent_brief.md — read-first agent context`  [EXTRACTED]
  CLAUDE.md → docs/agent_brief.md
- `Session end: update agent_brief build status + decisions_log` --updates--> `decisions_log.md — append-only decision history`  [EXTRACTED]
  CLAUDE.md → docs/decisions_log.md
- `Deviation protocol — written report before spec deviation` --requires_append_to--> `decisions_log.md — append-only decision history`  [EXTRACTED]
  docs/agent_brief.md → docs/decisions_log.md

## Import Cycles
- None detected.

## Hyperedges (group relationships)
- **Stacked icon composition: panel, mascot fill, eye detail** — icon_rounded_panel, icon_mascot_vector_group, icon_ocular_detail_group [EXTRACTED 1.00]
- **Red UV islands forming a coordinated accent graphic set on the fighter sheet** — assets_blender_fighter_base_color_vertical_stripe_island, assets_blender_fighter_base_color_chevron_trim_islands, assets_blender_fighter_base_color_arc_crescent_island, assets_blender_fighter_base_color_circular_solid_island, assets_blender_fighter_base_color_red_accent_paint [INFERRED 0.83]
- **Fighter hull: flat albedo + implied material stack** — assets_blender_textures_fighter_base_color_albedo_texture_file, assets_blender_textures_fighter_base_color_uniform_charcoal_surface, assets_blender_textures_fighter_base_color_neutral_pbr_foundation [INFERRED 0.72]
- **Red livery graphic elements on hull texture** — content_ships_axum_fighter_1_model_fighter_base_color_vertical_stripe, content_ships_axum_fighter_1_model_fighter_base_color_circular_element, content_ships_axum_fighter_1_model_fighter_base_color_crescent_element, content_ships_axum_fighter_1_model_fighter_base_color_symmetrical_angled_pairs, content_ships_axum_fighter_1_model_fighter_base_color_bright_red_markings [INFERRED 0.84]
- **GameBootstrap autoload cluster — core services through VFX (AGENTS)** — agents_autoload_servicelocator, agents_autoload_gameeventbus, agents_autoload_contentregistry, agents_autoload_projectilemanager, agents_autoload_vfxmanager [INFERRED 1.00]

## Communities (459 total, 326 thin omitted)

### Community 0 - "ProjectileManager"
Cohesion: 0.10
Nodes (20): bool, AllSpace, Dictionary, DumbProjectile, float, DumbProjectile, HitscanRequest, ProjectileManager (+12 more)

### Community 1 - "phase_plan-combat_vfx.md — Step 17 execution plan"
Cohesion: 0.67
Nodes (3): 2026-04-25 Phase 17 Session 2 local effect players, phase_plan-combat_vfx.md — Step 17 execution plan, Phase plan cites feature_spec-combat_vfx.md

### Community 2 - "Orbitron OFL.txt — SIL Open Font License 1.1"
Cohesion: 0.67
Nodes (3): Orbitron OFL.txt — SIL Open Font License 1.1, Reserved Font Name: Orbitron, Orbitron README — variable font wght axis

### Community 3 - "Weapons & Projectiles System Specification"
Cohesion: 0.04
Nodes (47): 10. Damage Type Matrix, 11. JSON Data Formats, 12. Performance Instrumentation, 13. Files, 14. Dependencies, 15. Assumptions, 16. Success Criteria, 1. Overview (+39 more)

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
Cohesion: 0.14
Nodes (13): GODOT_PATH, command, enabled, environment, type, .opencode/plugins/graphify.js, mcp, godot (+5 more)

### Community 34 - "Ship System Specification"
Cohesion: 0.17
Nodes (11): 12. ContentRegistry, 13. PlayerState, 14. Ship Classes, 15. Performance Instrumentation, 16. Files, 17. Dependencies, 18. Assumptions, 19. Success Criteria (+3 more)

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

### Community 52 - "plugin"
Cohesion: 0.40
Nodes (4): .opencode/plugins/graphify.js, plugin, $schema, /plugins/graphify.js

### Community 53 - "All Space"
Cohesion: 0.50
Nodes (4): All Space, net8.0, net9.0, Godot.NET.Sdk/4.7.0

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

### Community 59 - "dependencies"
Cohesion: 0.50
Nodes (3): @opencode-ai/plugin, dependencies, @opencode-ai/plugin

### Community 61 - "All Space — Core Specification"
Cohesion: 0.17
Nodes (11): 1. Tech Stack, 2. The 3D Play Plane Contract, 3. Architecture Rules, 4. Data Format, 5. Cross-System Communication, 6. Project Structure, 7. PerformanceMonitor Contract, 8. System Specs (+3 more)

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

### Community 72 - "All Space — Decisions Log"
Cohesion: 0.04
Nodes (44): 2026-04-16 — Pre-implementation spec audit and 3D cleanup, 2026-04-17 — Custom monitor registration moved to GameBootstrap, 2026-04-17 — DumbProjectile struct stores combat values directly, 2026-04-17 — Fire group indexing: 1-based in JSON, 0-based internally, 2026-04-17 — Hitscan requests queued for physics tick, 2026-04-17 — input_forward sign convention: positive = forward, 2026-04-17 — NavigationController monitor registration in PerformanceMonitor, 2026-04-17 — NavigationController tuning in base_stats (flat schema) (+36 more)

### Community 74 - "All Space — Project Vision & Goals"
Cohesion: 0.09
Nodes (21): All Space — Project Vision & Goals, Core Philosophy, Design Principles, For the Full Game, For the MVP, Observability From Day One, Phase 1 — Personal Pilot, Phase 2 — Small Fleet Commander (+13 more)

### Community 81 - "All Space — Agent Brief"
Cohesion: 0.09
Nodes (23): AGENTS.md — project structure notes, CLAUDE.md — Cursor project context, graphify-first recon: GRAPH_REPORT.md then graph.json, Read docs/agent_brief.md before other work, Session end: update agent_brief build status + decisions_log, 2026-04-21 Phase 16 GameEventBus spec reconciled with code, Agent Tiers, All Space — Agent Brief (+15 more)

### Community 86 - "All Space — Development Guide"
Cohesion: 0.20
Nodes (9): All Space — Development Guide, Ordered build steps 1–17 with spec references, development_guide.md — build order & session workflow, How to Use This Document, Model Decision Rule (quick reference), Next Steps — SolarSystem (step 26 in project build order), Next Steps — StarField System (step 25 in project build order), Session Checklist (+1 more)

### Community 89 - "2026-05-02 — Star System Phase 5: LOD Crossfade + Performance Validation"
Cohesion: 0.25
Nodes (8): 2026-05-02 — Star System Phase 5: LOD Crossfade + Performance Validation, All four overlay metrics confirmed, Crossfade state machine (StarRegistry._update_lod), Crossfade weight routing, Frustum-cull stub, mix() in all four shaders, Performance optimisation, `StarRecord` additions

### Community 102 - "2026-04-19 — Phase 13: Tactical mode camera + input layer"
Cohesion: 0.40
Nodes (5): 2026-04-19 — Phase 13: Tactical mode camera + input layer, Deviation, Modified files, New files, Not yet implemented (later phases)

### Community 103 - "2026-04-20 — Phase 14: Fleet Command — selection, orders, stance, escort queue"
Cohesion: 0.40
Nodes (5): 2026-04-20 — Phase 14: Fleet Command — selection, orders, stance, escort queue, Deviations, Key design decisions, Modified files, New files

### Community 104 - "2026-05-10 — Main Scene Integration: GameOrchestrator + Warp Transitions"
Cohesion: 0.40
Nodes (5): 2026-05-10 — Main Scene Integration: GameOrchestrator + Warp Transitions, Files created, Files modified, Key discoveries (deviations from brief assumptions), Success criteria verified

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

### Community 116 - "Systems catalog"
Cohesion: 0.67
Nodes (3): How to update, Lookup table, Systems catalog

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

### Community 131 - "Effects System"
Cohesion: 0.08
Nodes (26): 10. Files, 11. Dependencies, 12. Assumptions, 13. Success Criteria, 1. Overview, 2. Architecture, 3. The Atom Model, 4. Resource Definitions (+18 more)

### Community 133 - "Fleet Command & Tactical Mode"
Cohesion: 0.05
Nodes (40): 10. Assumptions, 11. Success Criteria, 1. Overview, 2. Architecture, 3. Resource Definitions, 4. Data Model, 5.1 Mode Transition (Tab Key), 5.2 Drag-Box Selection (+32 more)

### Community 134 - "Weapons & Projectiles System"
Cohesion: 0.05
Nodes (38): 10. Damage Resolution Pipeline, 11. Damage Type Matrix, 12. Signals, 13. Performance Instrumentation, 14. Files, 15. Dependencies, 16. Assumptions, 17. Success Criteria (+30 more)

### Community 135 - "Ship System"
Cohesion: 0.07
Nodes (29): 10. ContentRegistry, 11. PlayerState, 12. Signals, 13. Ship Classes, 14. Performance Instrumentation, 15. Files, 16. Dependencies, 17. Assumptions (+21 more)

### Community 136 - "Spec Deviations"
Cohesion: 0.06
Nodes (32): 1. ContentRegistry Directory Handle Leak, 1. PerformanceMonitor Custom Monitor Registration Location, 2. PerformanceMonitor API Extension, 2. PerformanceOverlay Missing Display Names, 3. GameEventBus Undocumented Signals, 3. PerformanceOverlay Not Instantiated at Runtime, 4. GameBootstrap Missing Null Guard for Custom Monitors, 4. GameEventBus `star_exclusion_entered` vs `exclusion_zone_entered` (+24 more)

### Community 137 - "Spec Deviations"
Cohesion: 0.07
Nodes (29): 10. WarpDrive Attached to All Ships, 11. `_dominant_part_category` Heuristic Simplified, 12. Color Scheme Key Mapping Deviation, 13. `arrival_distance` / `brake_safety_margin` Absent from Ship JSON, 1. NavigationController.gd — File Missing, 2. Fire Group Indexing — Data/Code Mismatch (Bug), 3. `max_angular_accel` — Not Derived, 4. `velocity` / `yaw_rate` Getter Naming (+21 more)

### Community 138 - "Combat VFX System"
Cohesion: 0.07
Nodes (29): 10. Assumptions, 11. Success Criteria, 1. Overview, 2. Architecture, 3. Resource Definitions, 4. Effect Categories, 5. Key Behaviors, 6. Signals (+21 more)

### Community 139 - "1. Global Compliance Issues"
Cohesion: 0.06
Nodes (30): 1. Global Compliance Issues, 2. Spec-to-Implementation Matrix, 3. Inter-Spec Conflicts, 4. Architecture Violations, 5. Recommendations, C1. Ship System "One Ship.tscn" vs Ship Viewer Per-Ship Scenes, C2. Fleet Command Spec Stale NavigationController References, C3. Core "All JSON" Rule vs Camera `@export` Tunables (+22 more)

### Community 140 - "Physics & Movement System"
Cohesion: 0.08
Nodes (26): 10. Asteroids and Debris, 11. Signals, 12. Performance Instrumentation, 13. Files, 14. Dependencies, 15. Assumptions, 16. Success Criteria, 1. Overview (+18 more)

### Community 144 - "System Spec — Galaxy Map"
Cohesion: 0.09
Nodes (23): 10. Navigation — Focused Orbit, 11. Star Selection, 12. Signals, 13. Dependencies, 14. Performance Instrumentation, 15. Files, 16. Constraints and Invariants, 17. Success Criteria (+15 more)

### Community 145 - "GameEventBus — Signal Contract"
Cohesion: 0.08
Nodes (24): AI Signals, Audit Log, Cinematic Signals, Combat Signals, Damage Signals, Debug Signals, Dependencies, Escort & Formation Signals (+16 more)

### Community 146 - "Cross-Cutting Issues"
Cohesion: 0.10
Nodes (19): 1. ECS-Style Instance ID Tracking (Severity: **HIGH**), 2. Hardcoded Stance Enum (Severity: **HIGH**), 3. `Vector2` for World-Space (Severity: **CRITICAL**), 4. Direct Cross-System References (Severity: **CRITICAL**), 5. Hardcoded Tunables (Severity: MEDIUM), 6. `instance_from_id()` Node Resolution (Severity: **HIGH**), 7. Missing `is_instance_valid()` on Cached System References (Severity: LOW), 8. Magic Number `-1` for Stance Clear (Severity: MEDIUM) (+11 more)

### Community 147 - "ChunkStreamer System"
Cohesion: 0.09
Nodes (22): 10. Assumptions, 11. Future Extension Points, 12. Success Criteria, 1. Overview, 2. Architecture, 3. Resource Definitions, 4. Chunk Coordinate System, 5. Key Behaviors (+14 more)

### Community 148 - "1. System Overview"
Cohesion: 0.08
Nodes (23): 1. System Overview, 2. Dead Code Analysis, 3.1 ChunkStreamer, 3.2 Solar System / Star Rendering, 3.3 WarpDrive, 3.4 GameEventBus Signals, 3. Spec Deviations, 4.1 Critical Bugs (+15 more)

### Community 149 - "AI Behavior — System Specification"
Cohesion: 0.10
Nodes (20): 10. Spawning and Patrol Regions, 11. Signals Emitted, 12. Signals Consumed, 13. Performance Instrumentation, 14. Files, 15. Dependencies, 16. Success Criteria, 1. Overview (+12 more)

### Community 151 - "2. Critical Issues (Fix in Order)"
Cohesion: 0.09
Nodes (22): 1. Goal, 2. Critical Issues (Fix in Order), 3. Additional Godot Anti-Patterns to Fix, 4. Test Plan — Run the Game, 5. Build Order, 6. Definition of Done, Chunk Streamer Tests, Code Cleanup Spec — Critical Issues (+14 more)

### Community 152 - "Camera System"
Cohesion: 0.09
Nodes (22): 10. Success Criteria, 1. Overview, 2. Architecture, 3. Resource Definitions, 4. Key Behaviors, 5. Signals, 6. Performance Instrumentation, 7. Files (+14 more)

### Community 153 - "System Spec — Solar System"
Cohesion: 0.06
Nodes (30): 10. Scene and Data Files, 11. Dependencies, 12. Success Criteria, 1. Overview, 2. Scene Tree, 3. Coordinate Systems and the Visual Plane, 4. Visual Rendering Layers, 5. Resources (+22 more)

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
Cohesion: 0.14
Nodes (14): 10. Performance Instrumentation, 11. Files, 12. Dependencies, 13. Success Criteria, 1. Overview, 2. Scene Tree, 3. Unified Ship Input Interface, 4. Goal Types (+6 more)

### Community 167 - "Weapons — Damage Resolution Pipeline"
Cohesion: 0.15
Nodes (12): Algorithm, Architecture, Assumptions, Dependencies, Files, Overview, Performance Instrumentation, Prerequisites (+4 more)

### Community 168 - "All Space — Master System Review Summary"
Cohesion: 0.13
Nodes (14): All Space — Master System Review Summary, Architecture Violations, Conclusion, Critical Bugs (Fix Immediately), Dead Code Summary, Implementation Status Matrix, Major Missing Implementations, P0 — Fix Before Combat MVP Ships (+6 more)

### Community 169 - "Weapons & VFX Systems — Code Review Report"
Cohesion: 0.13
Nodes (14): Bugs / Functional Issues, Code Quality / Maintainability, Combat VFX, Combat VFX Spec, Dead Code Analysis, File Inventory, Missing Implementations, Opportunities for Improvement (+6 more)

### Community 174 - "PerformanceMonitor — System Specification"
Cohesion: 0.18
Nodes (11): Canonical Metric Names, Dependencies, Files, Godot Custom Monitors, In-Game Debug Overlay, Integration Contract, Overview, PerformanceMonitor — System Specification (+3 more)

### Community 175 - "UI Design System"
Cohesion: 0.17
Nodes (11): Constraints, Dependencies, Events Consumed from GameEventBus, File Map, Mode Transition, Overview, Performance Instrumentation, Scene Tree Position (+3 more)

### Community 198 - "Tier 2 → Tier 3 Spec Breakdown Plan"
Cohesion: 0.22
Nodes (8): File Structure, How Tier 2 Specs Will Be Cleaned, Next Steps, Recommended Build Priority, Specs Requiring Breakdown, Tier 2 → Tier 3 Spec Breakdown Plan, Tier 3 Spec Template, Why This Is Needed

### Community 212 - "GameEventBus Signal Catalog"
Cohesion: 0.25
Nodes (7): AI State Values, GameEventBus Signal Catalog, Hardpoint State Values, Signal Definitions, Stance Enum Values, Surface Type Values, Warp State Values

### Community 213 - "Architecture Overhaul — Godot Anti-Pattern Fixes"
Cohesion: 0.06
Nodes (35): Acceptance criteria, Acceptance criteria, Acceptance criteria, Acceptance criteria, Acceptance criteria, Acceptance criteria (if approved), Architecture Overhaul — Godot Anti-Pattern Fixes, Background (+27 more)

### Community 214 - "Pilot HUD Layout"
Cohesion: 0.29
Nodes (7): Hit Flash Overlay, Mode Tag — top-left, Pilot HUD Layout, Radar — bottom-right, Target Lock — top-center, Vessel Status — bottom-left, Weapon Systems — bottom-center

### Community 219 - "Tactical HUD Layout"
Cohesion: 0.33
Nodes (6): Fleet Roster — bottom-left, Fleet Selection — top-center, Mode Tag — top-left, Order Toolbar — bottom-center, Sector Info — top-right, Tactical HUD Layout

### Community 227 - "Design Tokens"
Cohesion: 0.33
Nodes (6): Accent Colors — Mode Identity, Design Tokens, Grey Scale — Primary Text System, Status Colors — Game State, Surfaces, Typography

### Community 228 - "World-Space Overlays — Tactical Mode"
Cohesion: 0.33
Nodes (6): Attack Vectors, Formation Lines, Patrol Route, Selection Rings, Ship Labels, World-Space Overlays — Tactical Mode

### Community 234 - "Feature Spec — Pilot ↔ Galaxy Map Transition"
Cohesion: 0.09
Nodes (21): 10. Phase 3 — Enter Transition (Crossfade + Ascent), 11. Phase 4 — Handoff + Container Navigation, 12. Phase 5 — Exit Transition (Reverse), 13. Removed and Deferred, 14. Signals, 15. Files to Create or Modify, 15a. Rendering layers (discovered in testing), 16. Constraints (+13 more)

### Community 242 - "Panel Conventions"
Cohesion: 0.40
Nodes (5): Background, Border, Padding, Panel Conventions, Shape

### Community 243 - "Indicator Components"
Cohesion: 0.40
Nodes (5): Filled Bar — Hull and Power, Heat Bar — Weapons, Indicator Components, Roster HP Bar — Tactical Mode, Segmented Bar — Shields

### Community 255 - "Resources Defined"
Cohesion: 0.67
Nodes (3): Resources Defined, UITheme (`UITheme.tres`), UITokens Resource (`UITokens.tres`)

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
- **1655 isolated node(s):** `$schema`, `/plugins/graphify.js`, `.opencode/plugins/graphify.js`, `@opencode-ai/plugin`, `net8.0` (+1650 more)
  These have ≤1 connection - possible missing edges or undocumented components.
- **326 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `System Spec — Galaxy Map` connect `System Spec — Galaxy Map` to `SYSTEMS.md`?**
  _High betweenness centrality (0.010) - this node is a cross-community bridge._
- **Why does `UI Design System` connect `UI Design System` to `Design Tokens`, `World-Space Overlays — Tactical Mode`, `Panel Conventions`, `Indicator Components`, `Pilot HUD Layout`, `Tactical HUD Layout`, `Resources Defined`?**
  _High betweenness centrality (0.008) - this node is a cross-community bridge._
- **Why does `AI Behavior — System Specification` connect `AI Behavior — System Specification` to `SYSTEMS.md`?**
  _High betweenness centrality (0.008) - this node is a cross-community bridge._
- **What connects `$schema`, `/plugins/graphify.js`, `.opencode/plugins/graphify.js` to the rest of the system?**
  _1655 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `ProjectileManager` be split into smaller, more focused modules?**
  _Cohesion score 0.09747899159663866 - nodes in this community are weakly interconnected._
- **Should `Weapons & Projectiles System Specification` be split into smaller, more focused modules?**
  _Cohesion score 0.041666666666666664 - nodes in this community are weakly interconnected._
- **Should `UI Design Specification` be split into smaller, more focused modules?**
  _Cohesion score 0.043478260869565216 - nodes in this community are weakly interconnected._