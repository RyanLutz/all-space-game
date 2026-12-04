# All Space — Decisions Log

Append-only. One entry per decision. Do not edit existing entries.

**Entry format:**
```
## YYYY-MM-DD — Short title
Agent:   <which agent / tool made this decision>
System:  <which system is affected>
Spec:    <spec filename> §<section>
Problem: <what triggered the decision>
Decision: <what was decided>
Spec updated: yes / no / pending
```

---

## 2026-06-04 — Procedural planet visuals + planet/tactical render fixes
Agent:    Claude Opus 4.8 (Claude Code)
System:   Solar System (Planet), GameCamera (celestial backdrop, tactical transition)
Spec:     docs/spec/system-solar_system/system-solar_system.md §3 (Planet Representation)
Problem:  Planets were invisible, then rendered flat/unlit grey-on-top-of-galaxy; tactical
          mode snapped. User wants detailed, varied procedural planets (oceans, biomes, night
          cities, atmospheres, gas-giant storms) that respond to starlight.
Decision:
  1. Planet invisibility — root cause was the Forward+ opaque pass leaving framebuffer alpha 0
     in the celestial SubViewport, which `scene_backdrop.gdshader` (`ALPHA = sample.a`) reads as
     empty. Planet materials now write `ALPHA = 1.0` (transparent pass). The 2026-06-02
     `blend_mix` shader change was necessary but not sufficient; SubViewport world_3d wiring was
     fine (corona proved the pipeline). Closes that session's open follow-up.
  2. Compositing order — backdrop composite quad `render_priority` flipped −128 → 10 so planets
     draw over the Layer-1 transparent galaxy field (was under it). Opaque ships unaffected
     (opaque pass precedes transparent priorities).
  3. Procedural planets — new `planet_surface`, `planet_gas_giant`, `planet_atmosphere` shaders +
     shared `planet_noise.gdshaderinc` (3D gradient/FBM/ridged). Unshaded, lit manually via a
     `sun_direction` uniform (body → system star, horizontal), refreshed per orbit update.
     Surface mesh spins (surface only — moons/stations don't swing) so continents scroll through
     a world-fixed terminator. Features: oceans w/ specular sun-glint, elevation/biome land,
     noisy polar caps, night-side clustered city emission, molten lava glow, gas-giant
     domain-warped bands w/ differential rotation + drifting great-spot storm, fresnel
     atmosphere shell warming at the terminator w/ forward-scatter crescent.
  4. Data-driven variety — `PlanetVisualProfile` (per type) collected in `PlanetVisualLibrary`
     (`data/planet_visuals.tres`, 5 profiles), queried by `type_name`. `Planet.gd` derives a
     stable seed from orbit and jitters colours/noise/water/polar/city/band/storm params.
     `profiles` is an untyped Array to keep the hand-authored .tres parse robust. New look = new
     profile, no code change.
  5. Tactical transition — `_enter_tactical`/`_exit_tactical` now tween (reusing
     `_start_camera_tween` + `_is_transitioning`) instead of snapping, matching the galaxy-map
     transition. Mode flag flips on tween-finish.
Verification: headless harness loads `planet_visuals.tres` (5 profiles resolve, correct
          shader_kind) and all three shaders compile (Godot compiles on load). Planet.gd +
          resource scripts pass `--check-only` clean. In-editor visual verification pending
          (user iterating live). Note: stations are still placeholder grey `BoxMesh` (separate
          deferred Station spec).
Follow-up: Far/near star LOD, asteroid belts + cluster icons (user's #2/#3) not yet started.
Spec updated: yes — §3 Planet Representation added in this commit.

---

## 2026-06-03 — Effects parameterization: atom param contract + variant-composite collapse
Agent:    Claude Opus 4.8 (Claude Code)
System:   Effects (atoms, compositor, EffectsService), WeaponDefinition, ShipFactory, BeamRenderer, MuzzleFlashPlayer
Spec:     docs/spec/system-vfx/system-effects.md §4 (Dynamic Parameters, Additions), §6, §10
Problem:  `dynamic_params` was declared in the spec/Resource but never wired — atoms ignored
          the params dict. Effects that differed only by colour/size shipped as duplicate
          Resources (`beam_laser_blue`/`red`, `shield_ripple_light`/`heavy`,
          `explosion_small`/`medium`/`large`). `WeaponDefinition` split appearance across two
          dicts (`effects` + `visual`). Goal: make per-instance colour/alpha/size caller params
          and collapse the variant families — build the parameterization system fully, not just
          for beams.
Decision:
  1. Atom param contract — `MeshAtomNode`, `LightAtomNode`, `ParticleAtomNode` now read
     `color` / `alpha` / `energy` / `color_end` from the params dict each `play()` (placeholder
     material only; authored ShaderMaterials unaffected). Re-read every play so pooled reuse
     falls back to the Resource default.
  2. Master `scale` param — `EffectsService` multiplies each layer's authored scale by
     `params.scale`, preserving per-layer ratios. Lets one `explosion` composite drive all tiers.
  3. Collapsed composites/atoms: `beam_laser` (+ `mesh_beam`), `shield_ripple`, `explosion`.
     Deleted `beam_laser_red`, `mesh_beam_red`, `shield_ripple_heavy`, `explosion_medium`,
     `explosion_large`. ContentRegistry: 12→11 atoms, 17→13 composites. `dynamic_params`
     populated on the survivors.
  4. Effect-slot shape — slot value is a bare id String OR `{id, ...params}` Dictionary,
     resolved by new `EffectsUtils.resolve_slot()`. Consumers updated: `ShipFactory`
     (muzzle/beam), `MuzzleFlashPlayer` (new `effect_params`), `BeamRenderer` (new
     `set_color_override()`), `EffectsService` (`_ship_effect_slot` carries explosion `scale`).
  5. `WeaponDefinition.visual` removed. `beam_alpha` → `effects.beam.alpha`;
     `linger_duration` → `stats` (it is beam behaviour, not appearance).
  6. weapon.tres: beam_laser-small + pulse_laser-small restructured (nested effects, colour);
     autocannon + torpedo left as bare-string effects (no params needed). ship.tres: corvette
     explosion → `{id: explosion, scale: 1.5}`; both ships → `shield_ripple` / `explosion`.
Follow-up: Projectile trails remain unimplemented (declared-but-unconsumed `projectile_trail`
          keys + `trail_*` composites; no renderer reads them — confirmed in ProjectileManager.cs).
          Not built this session (separate feature). When trail rendering is added it picks up
          colour for free via `resolve_slot()`. Matches the existing §10 follow-up note.
Verification: headless boot clean — ContentRegistry loads 11 atoms + 13 composites, player
          spawns with beam_laser weapons (BeamRenderer colour-override path runs in `_ready`),
          no parse/load errors. (Trailing `corrupted size` is the known Jolt headless-teardown
          crash, post-quit.) In-editor visual verification of beam colour still pending.
Spec updated: yes — §4, §6, §10 updated in this commit.

---

## 2026-06-02 — Session: Pilot/solar system bug fixes (6 issues)
Agent:    Claude Sonnet 4.6 (Claude Code)
System:   ShipFactory, GameCamera, WarpDrive, Planet, scene_backdrop, factions
Result:   Implemented
Notes:
  1. ShieldMesh sphere — `ShipFactory._apply_material_recursive` now skips `ShieldMesh`
     nodes so the colorize shader no longer overwrites the shield ripple shader.
  2. Camera bounce on origin shift — `GameCamera` subscribes to `origin_shifted`,
     shifts `global_position` by the same offset and zeroes spring velocity.
  3. Faction colors grey — Created `data/factions/militia.tres` (green/gold).
     Orchestrator was using `"militia"` faction but no .tres existed; grey fallback applied.
  4. Camera wobble + cursor blend — `smoothing_speed` lowered 10→7; `_compute_desired_position`
     blends look-point toward cursor based on speed ratio (capped by `cursor_blend_cap` = 900 units).
     New export vars: `cursor_blend_max`, `cursor_blend_cap`.
  5. Warp requires full stop — `WarpDrive._on_destination_plotted` now queues destination
     while DECELERATING; `_enter_idle` auto-starts charging if a queued warp exists.
  6. Planet visibility — Added `blend_mix` to `scene_backdrop.gdshader` (was opaque, empty
     sky showed as solid black hiding backdrop); scene camera `far` now synced every frame;
     `Planet.setup()` calls `update_orbit(0.0)` so initial position is correct on frame one.
     If planets still invisible after this, SubViewport world_3d wiring may need investigation.
Spec updated: no (all fixes internal to existing systems; no behavior contracts changed)

---

## 2026-05-02 — Star System Phase 4: ExclusionArea + star_exclusion_entered signal

Agent:   Claude Sonnet (Cursor)
System:  StarMesh / GameEventBus
Spec:    docs/spec/feature_spec-star_system.md § "Exclusion Zone"
Problem: Phase 3 left ExclusionArea.monitoring = false. Phase 4 wires it.
Decision: Added `signal star_exclusion_entered(star_id: int, ship_id: int)` to
         `GameEventBus.gd` (World section). In `StarMesh.gd _configure_exclusion()`:
         `collision_mask = 1` (ships default to layer 1); `monitoring = true`;
         `monitorable = false` (other areas don't need to detect this one);
         `body_entered` connected to `_on_exclusion_body_entered`. The handler
         checks `body is Ship` to filter out asteroids and debris sharing the
         same collision layer, then emits
         `_event_bus.star_exclusion_entered.emit(star_id, body.get_instance_id())`.
         GameEventBus resolved via `ServiceLocator.GetService("GameEventBus")` in
         `configure()`. Boundary-force enforcement is flagged as an integration
         point for the physics and nav specs — this session delivers the emitter
         only.
Spec updated: yes — LOD 2 + ExclusionArea description updated to remove "Phase 3
         stub" language; LOD 2 + screen-pass coexistence note updated for the
         reversed-Z depth fix (z=0.0001, not z=0.999).

---

## 2026-05-02 — Star System Phase 2 depth fix: reversed-Z occlusion

Agent:   Claude Sonnet (Cursor)
System:  star_screen_pass.gdshader (LOD 1)
Spec:    docs/spec/feature_spec-star_system.md § "LOD 1 — Screen-Space Glow"
Problem: Stars (screen-pass glow) were rendering in front of opaque scene
         geometry. Phase 2 placed the fullscreen quad at clip z = 0.999,
         intending that to be "just inside the far plane" in standard forward-Z
         (near=0, far=1). However, Godot 4 Forward+ uses reversed-Z (near=1,
         far=0, clear=0). In reversed-Z, z=0.999 is near the NEAR plane,
         not the far plane. The implicit transparent-pass depth test was
         therefore unreliable for occlusion.
Decision: Two changes to star_screen_pass.gdshader:
         1. Vertex stage: POSITION.z changed from 0.999 to 0.0001 (just inside
            the far plane in reversed-Z).
         2. Fragment stage: add `uniform sampler2D depth_texture :
            hint_depth_texture`. At the start of fragment(), sample the depth
            buffer at SCREEN_UV; if the value > 0.00001 (geometry present —
            reversed-Z scene objects write depth > 0, empty sky clears to 0),
            discard immediately. This replaces the implicit depth test, which
            is not reliable for transparent-pass objects in reversed-Z Godot 4.
Spec updated: yes — docs/spec/feature_spec-star_system.md LOD 1 section updated with
         "Depth occlusion — manual depth texture check" paragraph explaining
         reversed-Z, the depth texture approach, and why z=0.999 was wrong.

---

## 2026-05-01 — Star System Phase 3: LOD 2 mesh, surface + corona shaders, light range plumbing

Agent:   Claude Opus (Cursor) — Star System Phase 3 session
System:  StarRegistry / StarMesh / star_surface + star_corona shaders (LOD 2)
Spec:    docs/spec/feature_spec-star_system.md § "LOD 2 — Mesh + Light (close range)"
Problem: Phase 2 left LOD 2 as a placeholder: `_spawn_mesh()` was a no-op,
         `StarRecord` had no light range field, and there was no
         `star_mesh` tunable block in `world_config.json`. Implementing Phase
         3 also surfaced two design questions: (1) should the LOD 2 surface
         and atmosphere layers reuse one shader or each have their own; (2)
         should LOD-2 stars stay in the screen-pass list.
Decision: Implemented LOD 2 as a single reusable `StarMesh.tscn` consisting
         of three concentric `SphereMesh` `MeshInstance3D` layers (core +
         two atmospheres) all running a shared `star_surface.gdshader`, plus
         one billboarded `QuadMesh` running `star_corona.gdshader`, plus an
         `OmniLight3D` and an `Area3D + SphereShape3D` exclusion stub.
         `StarMesh.gd` is the configuration entry point — it duplicates the
         per-layer SphereMesh and ShaderMaterial so per-layer parameters
         (alpha, flow speed, rotation direction, noise scale) don't stomp
         each other across simultaneously-spawned stars.
         Surface shader uses object-local 3D fBm so the plasma pattern is
         stable on the surface and only `TIME` advances it; hot peaks bias
         toward white-hot for inverse-sunspot look. Corona shader uses the
         standard Godot 4 billboard MODELVIEW idiom + two-component falloff
         that mirrors the LOD 1 screen-pass character (continuous LOD 1 → 2
         handoff). `OmniLight3D.omni_range` derived per star type from a new
         per-type `light_range_multiplier` JSON key, computed once at
         generation and stored on `StarRecord.light_range`.
         Decided LOD-2 stars **stay in the screen-pass list**: at the star
         center the opaque core writes depth so the screen-pass quad
         (clip z = 0.999, depth-test LESS) loses; only the corona edge —
         where no opaque depth was written — admits the screen-pass glow.
         This keeps Phase 5's planned alpha-crossfade implementation
         straightforward (both representations are already coexisting; only
         the per-star alpha needs to ramp).
         Also fixed a latent bug in `_update_lod()`: the prior `continue`
         on backdrop-tier within `lod2_spawn_distance` skipped LOD state
         updates entirely, so a backdrop star inside LOD 2 distance could
         be stuck rendering as LOD 0. Now backdrop tier clamps to LOD 1
         within that distance and only ever transitions through the
         {0, 1} states.
         New `galaxy.star_mesh` block in `data/world_config.json` carries
         all LOD 2 tunables (per-layer scales, surface noise/flow,
         atmosphere alphas, atmosphere rotation speeds, corona intensity
         and falloff radii, light attenuation). Phase 3 leaves
         `ExclusionArea.monitoring = false`; Phase 4 will flip that and
         wire the signal to GameEventBus.
Spec updated: yes — `docs/spec/feature_spec-star_system.md` LOD 2 section rewritten
         to describe the layered shader strategy, the screen-pass-stays-on
         decision, and the Phase 3 / Phase 4 boundary on `ExclusionArea`;
         data model expanded with `light_range`; JSON section gains the
         full `star_mesh` tunable block; Files table marks Phase 3 files
         done.

---

## 2026-05-01 — Star System Phase 2: fullscreen 3D quad replaces SubViewport for LOD 1

Agent:   Claude Opus (Cursor) — Star System Phase 2 session
System:  StarRegistry / star_screen_pass shader (LOD 1)
Spec:    docs/spec/feature_spec-star_system.md § "LOD 1 — Screen-Space Glow (mid range)"
Problem: Spec called for a "SubViewport full-screen shader" rendering "with no
         depth test — always behind scene geometry by compositing order." User
         initially approved a CanvasLayer (`layer = -1`) + ColorRect canvas-item
         shader implementation. Pre-implementation research surfaced that
         CanvasLayer with negative layer for rendering behind 3D content is a
         tracked, unresolved Godot 4.x regression (godotengine/godot#67633);
         WorldEnvironment.BG_CANVAS workarounds are also affected.
Decision: Implemented LOD 1 as a single `MeshInstance3D` fullscreen quad parented
         to the active `Camera3D`. Spatial shader writes `POSITION` directly in
         NDC at clip z = 0.999 so quad geometry is screen-locked and the default
         depth test (`LESS`) fails wherever scene geometry wrote a closer
         fragment — opaque ships occlude the glow naturally. `depth_draw_never`
         keeps subsequent transparent passes (combat VFX) compositing normally
         on top of the stars. Star world positions are projected in the fragment
         shader using built-in `PROJECTION_MATRIX * VIEW_MATRIX`, which Godot
         binds per rendered frame — eliminates the rotation lag a CPU-passed VP
         uniform would introduce when LOD updates run on physics tick. Per-frame
         star cap of 256 (`MAX_SCREEN_PASS_STARS`) with closest-N selection when
         exceeded; frustum culling deferred to Phase 5. New tunables added to
         `data/world_config.json` under `galaxy.lod`:
         `screen_pass_max_stars`, `glow_world_radius_multiplier`,
         `glow_min_pixel_radius`, `glow_max_pixel_radius`, `glow_intensity`,
         `glow_core_radius`. Phase 2 verification scene at `test/StarSystemTest.tscn`
         (fly-cam + occluder boxes + PerformanceMonitor overlay).
Spec updated: yes — `docs/spec/feature_spec-star_system.md` LOD 1 section rewritten to
         describe the fullscreen-quad mechanism and the rotation-lag-prevention
         rationale; Files table updated with `star_screen_pass.gdshader` (Phase
         2) and `StarSystemTest.tscn` paths; JSON section gains the new
         `screen_pass_*` and `glow_*` tunables.

---

## 2026-04-16 — Pre-implementation spec audit and 3D cleanup

Agent:   Claude Sonnet (Claude Code) — session review-core-spec-QSCaF
System:  All systems
Spec:    All feature specs
Problem: Full audit of all feature specs before implementation begins revealed
         ten issues ranging from runtime crashes to policy violations to
         internal inconsistencies. Corrected before any code is written.
Decision: All issues fixed in the specs directly. Summary of fixes:

  PerformanceMonitor spec:
  - Removed dead `Physics.move_and_slide` custom monitor (ships are RigidBody3D,
    move_and_slide does not exist in this project)
  - Added three missing metrics to canonical table: Navigation.update,
    Physics.active_bodies, Ships.active_count

  Physics spec:
  - Rewrote Three Layers section to explicitly describe each layer's
    responsibilities and what it is forbidden from doing
  - Removed Vector2 from apply_thrust_forces() — replaced with scalar/Vector3
    math. Vector2 is banned from the physics pipeline.
  - Added explicit rule: Ship.gd never writes linear_velocity, angular_velocity,
    position, or rotation to produce motion

  Ship spec:
  - Added Physics Execution Model section echoing the three-layer contract
  - Defined `velocity` as a getter for RigidBody3D.linear_velocity
  - Fixed angular_velocity — clarified as angular_velocity.y (a component of
    RigidBody3D's Vector3 property), not a separate float; ship never writes
    rotation.y directly to produce motion
  - Fixed 3D Play Plane note that incorrectly described angular velocity as
    "applied to rotation.y"

  Camera spec:
  - Fixed _update_orientation(): removed undefined `camera` reference.
    GameCamera.gd is attached to the Camera3D node itself — call look_at() on self
  - Fixed _on_player_ship_changed: argument was Dictionary but the
    player_ship_changed signal emits Node. Changed to (ship: Node)
  - Fixed free-pan extension note: replaced undefined _target_position with
    correct approach (move global_position directly when no follow target)

  AI spec:
  - Fixed ENGAGE state strafe orbit: was computing world-space right vector and
    extracting .x component (wrong for non-cardinal headings). input_strafe is a
    local-space scalar — replaced with _circle_direction * strafe_thrust_fraction

  Weapons spec:
  - Defined missing _get_aim_direction() algorithm. Function was called in the
    projectile spawn code but never specified. Added full arc-clamping
    implementation: fixed returns baked axis; gimbal/partial_turret clamp via
    slerp; full_turret unconstrained.

  Chunk Streamer spec:
  - Fixed Debris.gd fade: Node3D has no modulate property (CanvasItem only).
    Replaced modulate.a with MeshInstance3D material albedo_color.a; noted that
    material transparency must be enabled in Debris.tscn
  - Replaced _debris_count_range: Vector2i with _debris_count_min: int and
    _debris_count_max: int. Vector2i is permitted only for chunk grid coordinates.

Spec updated: yes — all fixes applied directly to spec files

---

## 2026-04-17 — Ship physics stats: physics spec authoritative for hull fields

Agent:   Claude Opus (Claude Code) — Phase 4 implementation
System:  Ship physics / ContentRegistry
Spec:    docs/spec/feature_spec-physics_and_movement.md §JSON Data Format, docs/spec/feature_spec-ship_system.md §3
Problem: The physics spec defines the canonical JSON schema for ship hull physics
         stats, including `angular_drag`, `max_torque`, and `alignment_drag_base`.
         The ship system spec's `base_stats` section is incomplete — it references
         `torque_thrust_ratio` but omits `angular_drag` and `max_torque`, and uses
         `alignment_drag` instead of `alignment_drag_base`.
Decision: Physics spec is authoritative for all hull physics fields. Added
         `angular_drag`, `max_torque`, and `alignment_drag_base` to `base_stats`
         in corvette_patrol/ship.json. Renamed `alignment_drag` to
         `alignment_drag_base` in both base_stats and part_stats. Ship system spec
         will need a reconciliation pass when Step 9 (ShipFactory) is implemented.
Spec updated: no — ship system spec reconciliation deferred to Step 9

---

## 2026-04-17 — input_forward sign convention: positive = forward

Agent:   Claude Opus (Claude Code) — Phase 4 implementation
System:  Ship physics
Spec:    docs/spec/feature_spec-physics_and_movement.md §Key Algorithms (Thruster Budget Allocation)
Problem: The physics spec's `apply_thrust_forces()` uses `var fwd := -input_forward`
         with the comment "positive = thrust forward". Tracing the math:
         heading = -basis.z, fwd = -input_forward, so input_forward = 1.0 produces
         force along +basis.z (backward). The negation appears to be a sign error
         in the spec — the comment describes the desired behavior but the code
         inverts it.
Decision: Ship.gd uses `var fwd := input_forward` (no negation). input_forward = 1.0
         means "go forward". This matches the intuitive convention and
         Input.get_axis("move_backward", "move_forward") producing positive for W.
         If playtesting reveals a sign flip is needed, it is trivial to fix.
Spec updated: no — will update spec after playtesting confirms the correct sign

---

## 2026-04-17 — NavigationController monitor registration in PerformanceMonitor

Agent:   Claude Opus (Claude Code) — Phase 5 implementation
System:  NavigationController / PerformanceMonitor
Spec:    docs/spec/feature_spec-nav_controller.md §6
Problem: The nav controller spec shows `Performance.add_custom_monitor` in
         NavigationController's `_ready()`. However, multiple ship instances would
         each have a NavigationController, causing repeated registration of the
         same monitor name. The existing project pattern registers all custom
         monitors centrally in PerformanceMonitor.gd.
Decision: Registered `AllSpace/nav_update_ms` in PerformanceMonitor.gd alongside
         all other monitors. NavigationController calls `_perf.begin/end` as
         specified. The metric is visible in the debugger and F3 overlay regardless
         of which node registers it.
Spec updated: no — minor implementation detail, spec intent fully satisfied
Superseded by: 2026-04-17 — Custom monitor registration moved to GameBootstrap (below)

---

## 2026-04-17 — Custom monitor registration moved to GameBootstrap

Agent:   Claude Opus (Cursor) — Phase 5 follow-up
System:  GameBootstrap / PerformanceMonitor / all systems that expose monitors
Spec:    docs/spec/feature_spec-nav_controller.md §6, docs/spec/feature_spec-performance_monitor.md
Problem: `Performance.add_custom_monitor` calls were living inside
         `PerformanceMonitor.gd::_ready()`. That is an instrumentation-layer
         service — adding Godot-debugger wiring there conflates two concerns
         (per-call timing/counts vs. exposing a metric to the debugger) and
         forces every future monitor addition to touch an instance class that
         does not otherwise own startup sequencing.
Decision: `Performance.add_custom_monitor` calls moved from individual system
         `_ready()` to `GameBootstrap._ready()` via a new
         `_register_custom_monitors()` step, to avoid duplicate registration
         errors when multiple instances exist (NavigationController, AIController,
         etc.). All systems continue to call `PerformanceMonitor.begin/end`
         per-instance as specified. GameBootstrap owns all custom monitor
         registration going forward. Retroactive audit of Step 4 confirmed
         Ship.gd and SpaceBody.gd do not call `add_custom_monitor`; no further
         cleanup needed.
Spec updated: no — implementation-layer ownership decision; spec intent fully
         satisfied (metrics still visible in debugger / F3 overlay).

---

## 2026-04-17 — NavigationController tuning in base_stats (flat schema)

Agent:   Claude Opus (Cursor) — Phase 5 follow-up
System:  NavigationController / ContentRegistry / Ship
Spec:    docs/spec/feature_spec-nav_controller.md §5
Problem: Nav controller spec §5 places `arrival_distance` and
         `brake_safety_margin` in a `hull` sub-block. The existing
         `content/ships/corvette_patrol/ship.json` schema — which ContentRegistry
         and ShipPhysicsTest were built against in Step 4 — uses a flat
         `base_stats` block for all hull-level physics fields.
Decision: NavigationController tuning fields (`arrival_distance`,
         `brake_safety_margin`) added to `base_stats` block (flat) to match the
         existing corvette_patrol/ship.json schema. Physics spec §5 shows a
         `hull` block — reconciliation of flat vs. nested schema deferred to
         Ship System spec implementation (Step 9).
Spec updated: no — reconciliation deferred to Step 9

---

## 2026-04-17 — ProjectileManager extends Node3D instead of Node

Agent:   Claude Opus (Claude Code) — Step 6 implementation
System:  ProjectileManager
Spec:    docs/spec/feature_spec-weapons_and_projectiles.md §7
Problem: ProjectileManager needs `GetWorld3D()` to access
         `PhysicsDirectSpaceState3D` for sweep raycasts and hitscan. `Node` does
         not expose `GetWorld3D()`; `Node3D` is the minimal base class that does.
Decision: ProjectileManager extends `Node3D`. It has no visual/spatial presence —
         the inherited transform is unused. This is the standard Godot pattern for
         manager nodes that need physics space access.
Spec updated: no — minor implementation detail

---

## 2026-04-17 — DumbProjectile struct stores combat values directly

Agent:   Claude Opus (Claude Code) — Step 6 implementation
System:  ProjectileManager
Spec:    docs/spec/feature_spec-weapons_and_projectiles.md §7
Problem: Spec struct shows `WeaponDataId: int` but the `request_spawn_dumb` signal
         passes `weapon_id: String`. Resolving weapon data per-collision via
         cross-language ContentRegistry calls would be expensive in the hot loop.
Decision: Struct stores `Damage`, `ComponentDamageRatio`, and `DamageType` directly.
         Weapon data is looked up once at spawn time via a `Dictionary<string,
         WeaponCacheEntry>` that caches ContentRegistry results per weapon_id. The
         signal contract and behavior are preserved; only the internal struct layout
         differs from the spec illustration.
Spec updated: no — signal contract unchanged; struct is internal implementation

---

## 2026-04-17 — Hitscan requests queued for physics tick

Agent:   Claude Opus (Claude Code) — Step 6 implementation
System:  ProjectileManager
Spec:    docs/spec/feature_spec-weapons_and_projectiles.md §7
Problem: `request_fire_hitscan` signal may be emitted during `_process()` by
         WeaponComponent. Physics raycasts via `PhysicsDirectSpaceState3D` are only
         valid during `_physics_process()`.
Decision: Hitscan requests are queued in a `List<HitscanRequest>` when the signal
         fires, then processed at the start of the next `_PhysicsProcess()`. Max
         one-frame delay; invisible for continuous beams which fire every frame.
Spec updated: no — implementation detail; spec's immediate-fire illustration is
         conceptual

---

## 2026-04-17 — Fire group indexing: 1-based in JSON, 0-based internally

Agent:   Claude Sonnet (Cursor) — Step 7 implementation
System:  HardpointComponent / Ship / Weapon system
Spec:    docs/spec/feature_spec-weapons_and_projectiles.md §4.2, docs/spec/feature_spec-ship_system.md §3
Problem: The weapons spec JSON examples use 1-based indexing ("groups": [1], "groups": [2])
         and the success criteria say "left click fires group 1." But the ship system
         spec defines `input_fire: Array[bool]` as 0-based ([group0_active, group1_active,
         group2_active]). These don't agree.
Decision: Use 1-based in JSON for human readability (matches UI convention where
         Group 1 = Primary, Group 2 = Secondary), convert to 0-based internally when
         HardpointComponent reads from JSON (subtract 1 from each group index).
         This keeps the array access correct while the JSON remains intuitive.
         Ship system spec's `input_fire` comment needs update to clarify mapping.
Spec updated: pending — ship system spec needs `input_fire` comment updated to
         document: "JSON uses 1-based (Group 1 = index 0), internal array is 0-based"

---

## 2026-04-18 — Phase 8: GuidedProjectilePool implementation

Agent:   Claude Sonnet (Cursor) — Step 8 implementation
System:  GuidedProjectilePool.gd, WeaponComponent.gd
Spec:    docs/spec/feature_spec-weapons_and_projectiles.md §7, §8
Problem: PlayerState system does not exist yet (scheduled for later phase), but
         guided missiles in `track_cursor` and `click_lock` modes require
         querying `PlayerState.get_active_ship().get_aim_world_pos()` for aim
         point resolution per the spec.
Decision: Implement target resolution with fallback behavior:
         - `track_cursor` mode (default): Falls back to projecting missile forward
           when PlayerState is unavailable. Target acquisition deferred to PlayerState
           implementation phase.
         - `auto_lock` mode: Fully implemented — acquires nearest enemy in forward
           cone at launch using `get_tree().get_nodes_in_group("ai_ships")`.
         - `click_lock` mode: Treated as `auto_lock` until PlayerState provides
           explicit lock target functionality.
         Area damage (blast_radius) implemented with distance-based falloff. Collision
         detection uses sweep raycast from previous to current position.
Spec updated: no — spec's PlayerState dependency remains valid; implementation
         provides graceful degradation until PlayerState exists

---

## 2026-04-18 — GuidedProjectilePool: Shadowing and type inference fixes

Agent:   Claude Sonnet (Cursor) — Step 8 implementation
System:  GuidedProjectilePool.gd
Problem: Linter reported errors: "Cannot infer the type" for `collider_pos` and
         `to_ship` variables. Warnings: `position` parameter shadows Node3D property.
Decision: Explicit type annotations added for GDScript type inference:
         - `var collider_pos: Vector3` with if/else assignment instead of ternary
         - `var to_ship: Vector3` explicit type on declaration
         - Renamed `position` parameters to `spawn_position` and `explosion_position`
           to avoid shadowing Node3D base class property
Spec updated: no — implementation detail only

---

## 2026-04-18 — Phase 9: ShipFactory + Ship visual assembly implementation

Agent:   Claude Sonnet (Cursor) — Phase 9 implementation
System:  ShipFactory.gd, ContentRegistry.gd, PlayerState.gd, ServiceLocator.cs, ship_colorize.gdshader
Spec:    docs/spec/feature_spec-ship_system.md §6, §8, §9, §11, §12
Problem: Phase 9 implementation required creating several new core services that
         were referenced but not yet implemented: ServiceLocator (C# singleton for
         service registry), ContentRegistry (content indexing), PlayerState (active
         ship tracking), and the ShipFactory itself with full part assembly pipeline.
Decision: Implemented all missing services following spec architecture:
         - ServiceLocator.cs: C# autoload singleton providing GetService() for both
           C# and GDScript systems via Engine.get_singleton()
         - ContentRegistry.gd: Scans /content/ directories at startup, indexes ships
           weapons, and modules by folder name with _base_path for asset resolution
         - PlayerState.gd: Tracks active player ship, emits player_ship_changed signal
         - ShipFactory.gd: Full spawn_ship() pipeline with stat resolution, part
           assembly from GLB, hardpoint discovery/configuration, name resolution,
           faction color material application, and weapon attachment
         - ship_colorize.gdshader: Vertex color-driven shader with 4 channels
           (R=primary, G=trim, B=accent, A=glow emission)
         - Added test weapons (autocannon_light, pulse_laser) for verification
         - Updated GameBootstrap to register PlayerState and added custom monitors
         - Updated Ship.gd to track active ship count for PerformanceMonitor
Spec updated: no — implementation matches spec as written

---

### 2026-04-18 — Hardpoint empty naming must include part name for uniqueness

**Context:** When multiple part meshes are assembled as siblings under `ShipVisual`,
their child empties all land in the same node tree. Two parts with a hardpoint at
the same conceptual location (e.g. both `appendage_1` and `appendage_2` having a
`hp_wing_port_small` empty) would collide — Godot renames one silently or errors.

**Decision:** The hardpoint empty naming convention is updated to include the part
node name as a prefix component:

  Old: `HardpointEmpty_{id}_{size}`
  New: `HardpointEmpty_{part}_{id}_{size}`

The parser (`_parse_hardpoint_name`) is unchanged — it already treats everything
between the `HardpointEmpty_` prefix and the trailing size token as the id. The id
is simply longer and globally unique:

  `HardpointEmpty_hull_slim_hp_fore_port_small`
  → id: "hull_slim_hp_fore_port", size: "small"

`ship.json` references the full id in `hardpoint_types`, `default_loadout.weapons`,
and `default_loadout.fire_groups`. No code changes required.

Spec updated: yes — `docs/spec/feature_spec-ship_system.md` §5 naming convention, examples,
and parser comment updated.

---

## 2026-04-19 — Phase 10: GameCamera — Pilot mode

**Session:** Phase 10 implementation
**Status:** Implemented — no deviations from spec

### Files created

| File | Purpose |
|---|---|
| `gameplay/camera/GameCamera.gd` | Camera script — extends Camera3D |
| `gameplay/camera/GameCamera.tscn` | Camera3D scene with script attached |
| `test/CameraTest.tscn` | Manual test scene |
| `test/CameraTest.gd` | Test harness — WASD + mouse drive spawned ship |
| `.cursor/rules/camera.mdc` | Camera conventions for future agents |

### Implementation notes

- **`extends Camera3D`** — script attaches directly to the Camera3D node; `self` is the camera, no child node needed.
- **ServiceLocator for GameEventBus** — matches project convention. GameEventBus is not a Godot autoload; fetched via `Engine.get_singleton("ServiceLocator").GetService("GameEventBus")`.
- **Signal chain**: `ShipFactory.spawn_ship(... is_player=true)` → `PlayerState.set_active_ship()` → `GameEventBus.player_ship_changed` → `GameCamera._on_player_ship_changed()` → `follow()`. Camera does not need to find the ship by group at spawn time because the signal arrives after `_ready()`.
- **Spring reset**: both `follow()` and `release()` reset `_spring_velocity` to `Vector3.ZERO` to prevent velocity carry-over when retargeting.
- **Zero-vector guard** in `_compute_desired_position()`: `to_cursor.normalized()` is only called when `to_cursor.length() > 0.001` to avoid NaN from normalizing a zero vector.
- **`_on_player_ship_changed` type guard**: checks `is Node3D` before calling `follow()`; calls `release()` when `null` is passed (e.g. `PlayerState.clear_active_ship()`).
- **No PerformanceMonitor instrumentation** — per spec, Camera.update is reserved but not registered by default at MVP.

### Spec compliance

All success criteria from `docs/spec/feature_spec-camera_system.md` are addressed by the implementation. No conflicts with core spec or other feature specs were found. No deviations required.

---

## 2026-04-19 — Phase 11: AIController + NavigationController integration

**Session:** Phase 11 implementation  
**Status:** Implemented

### Files touched / created

| File | Purpose |
|---|---|
| `gameplay/ai/AIController.gd` | State machine; drives `input_*` and NavigationController |
| `data/ai_profiles.json` | Profile definitions (e.g. detection range) |
| `core/services/ContentRegistry.gd` | Load profiles; `get_ai_profile(id)` |
| `gameplay/entities/ShipFactory.gd` | `_attach_ai_components` — nav, DetectionVolume, AIController |
| `gameplay/ai/NavigationController.gd` | Resolve ship via `get_parent()`; ServiceLocator via `Engine.get_singleton` |
| `core/services/ServiceLocator.cs` | `Engine.RegisterSingleton("ServiceLocator", this)` for GDScript access |
| `test/ShipFactoryTest.tscn` / `.gd` | Spawn config tweaks for axum fighter + AI opponent |

### Implementation notes

- **Ship reference:** NavigationController is parented under the ship by ShipFactory without setting `owner`; `get_parent()` is the supported path (tests that set `owner` manually still work for the ship node as parent).
- **Deferred `add_child`:** Ship is added to the scene root with `call_deferred` so children added before tree insert run `_ready()` after the ship is in the tree.
- **ServiceLocator:** C# registry registers itself as an engine singleton so GDScript can call `Engine.get_singleton("ServiceLocator").GetService(...)` consistently with Phase 10 camera code.

### Spec compliance

Aligned with `docs/spec/feature_spec-ai_patrol_behavior.md` intent; file any deviations in future sessions if spec audit finds gaps.

---

## 2026-04-19 — Step 12: Pilot loop integration test scene

**Decision:** Added `test/PilotLoopTest.tscn` and `test/PilotLoopTest.gd` as the Step 12 harness: `ShipFactory` spawns player + AI, `GameCamera` for Pilot follow + cursor aim, `InputMap` actions `move_*` for thrust, LMB/RMB for fire groups 1–2. Tunables (`class_id`, variant, faction, spawns, `ai_profile_id`) are `@export` fields, not magic numbers in code.

**Main scene:** `project.godot` `run/main_scene` now points at `res://test/PilotLoopTest.tscn` so Run Project exercises the full Pilot loop instead of `CameraTest.tscn`.

**Default AI loadout:** AI uses `axum-fighter-1` / `axum_fighter_patrol` / `pirate` so both ships resolve against the same `ship.json` (the `corvette_patrol_heavy` variant belongs to class `corvette_patrol`, not `axum-fighter-1`).

**Commit packaging:** This Step 12 deliverable was committed as one changeset: `test/PilotLoopTest.tscn`, `test/PilotLoopTest.gd`, `project.godot` main scene, and updates to `docs/development_guide.md`, `docs/agent_brief.md`, and this file. Unrelated local edits to Blender sources and ship GLBs under `assets/` and `content/` were left unstaged.

---

## 2026-04-19 — Phase 13: Tactical mode camera + input layer

Agent:   Claude Opus (Claude Code)
System:  Fleet Command (camera + input layer), GameCamera, GameEventBus
Spec:    `docs/spec/feature_spec-camera_system.md` §Future Extension, `docs/spec/feature_spec-fleet_command.md` §2–4

**Decision:** Implemented the tactical mode camera and input layer as Phase 13.

### New files
- `gameplay/fleet_command/InputManager.gd` — Tab key mode toggle (`game_mode_changed` signal), pilot input routing (WASD + mouse → ship unified input interface). In tactical mode, stops writing to ship inputs.
- `gameplay/fleet_command/SelectionState.gd` — Selection tracking by instance id. Click-select, shift-toggle, drag-box select, cleared on mode switch, pruned on `ship_destroyed`.
- `gameplay/fleet_command/TacticalInputHandler.gd` — Tactical-only input: left-click select, drag-box, right-click target classification (fleet → context menu, enemy → attack, asteroid → mine, empty → move), Stop key (Esc + S).

### Modified files
- `gameplay/camera/GameCamera.gd` — Added tactical mode: `game_mode_changed` listener, free-pan (WASD + edge scroll), zoom-out on enter tactical, re-follow player on exit, `set_zoom_limits()`, separate tactical zoom bounds. Orientation uses look-at-ground when no follow target.
- `core/GameEventBus.gd` — Added `queue_mode: String` param to `request_tactical_move/attack/mine`. New signals: `request_tactical_stop`, `request_tactical_set_stance`, `request_tactical_set_escort_stance`, `request_tactical_add_to_escort`, `request_tactical_remove_from_escort`, `context_menu_requested`, `escort_queue_changed`, `escort_stance_changed`, `request_formation_destination`, `ship_damaged`.
- `project.godot` — Added `toggle_mode` (Tab) and `tactical_stop` (Esc + S) input actions.
- `test/PilotLoopTest.gd` — Refactored: removed inline `_physics_process` and `_input` player routing; now creates InputManager, SelectionState, and TacticalInputHandler as children.

### Deviation
- **File location:** Spec says `systems/fleet_command/`; used `gameplay/fleet_command/` to match the existing project layout where all gameplay code lives under `gameplay/`.

### Not yet implemented (later phases)
- EscortQueue, FormationController, StanceController (fleet command internals)
- TacticalUI (SelectionBox visual, ContextMenu, EscortPanel)
- AI integration with stance system

---

## 2026-04-20 — Phase 14: Fleet Command — selection, orders, stance, escort queue

Agent:   Claude Opus (Claude Code)
System:  Fleet Command, NavigationController, AIController, Ship, ProjectileManager, GuidedProjectilePool, ShipFactory
Spec:    `docs/spec/feature_spec-fleet_command.md` §2–9

**Decision:** Implemented the full RTS command layer (Phase 14).

### New files
- `gameplay/fleet_command/EscortQueue.gd` — Ordered escort ship list with queue-shared stance, away-on-orders tracking, and automatic pruning on ship_destroyed.
- `gameplay/fleet_command/StanceController.gd` — Per-ship stance for non-escort ships, `get_effective_stance()` single call for AIController. Caches escort membership via signals (no direct EscortQueue reference). Defensive fan-out: when escort queue member is damaged and stance is DEFENSIVE, all queue members attack the aggressor.
- `gameplay/fleet_command/FormationController.gd` — Timer-based tick (~0.25s) pushes slot destinations for escort queue members in Pilot mode via `request_formation_destination` signal. Slot = player position + offset rotated by player yaw.
- `content/formations/v_wing/formation.json` — Default 4-slot V-Wing formation.
- `ui/tactical/ContextMenu.gd` — PopupMenu with Stance + Escort submenus; listens to `context_menu_requested`, emits stance/escort signals. Stance hidden when ship is in escort queue. Player ship cannot be added to own escort.
- `ui/tactical/EscortPanel.gd` — PanelContainer with stance selector buttons and queue member list. Visible only when queue is non-empty.

### Modified files
- `core/GameEventBus.gd` — Added `navigation_order_completed(ship_id: int)` signal.
- `gameplay/entities/Ship.gd` — `apply_damage()` gains optional `attacker_id: int = 0` param; emits `ship_damaged(self, attacker_node)` on all damage.
- `gameplay/weapons/ProjectileManager.cs` — `ApplyDamage()` threads `OwnerEntityId` as 5th arg to GDScript `apply_damage`.
- `gameplay/weapons/GuidedProjectilePool.gd` — Threads `owner_id` through `_apply_damage()` and `_trigger_explosion()` to `apply_damage`.
- `gameplay/entities/ShipFactory.gd` — Player ship gets `player_fleet` group and a NavigationController for tactical move orders.
- `gameplay/ai/NavigationController.gd` — Added `DriveMode` enum (EXTERNAL/TACTICAL_ORDER/FORMATION), signal listeners for `request_tactical_move`, `request_tactical_stop`, `request_formation_destination`, `_physics_process()` self-drive, `has_tactical_order()` query.
- `gameplay/ai/AIController.gd` — Added `TACTICAL_ATTACK` state, signal listeners for `request_tactical_attack`/`request_tactical_stop`, fleet-friendly detection (fleet ships target `enemies` group, not `player` group), stance check via StanceController (HOLD_FIRE suppresses fire), nav override check (`has_tactical_order()`). Renamed `_target_player`/`_player_detected` to `_target`/`_target_detected`.
- `data/ai_profiles.json` — Added `fleet_default` profile (small wander, obedient personality, no autonomous engagement).
- `test/PilotLoopTest.gd` — Wires all Phase 14 systems: EscortQueue, FormationController, StanceController (registered via ServiceLocator), TacticalUI (CanvasLayer with ContextMenu + EscortPanel). Spawns 2 fleet ships (player faction, fleet_default profile, player_fleet group) + 1 enemy (enemies group).

### Key design decisions
1. **NavigationController self-drive via DriveMode.** EXTERNAL = legacy (AIController calls `update()`), TACTICAL_ORDER/FORMATION = self-driving via `_physics_process`. AIController checks `has_tactical_order()` before overriding nav.
2. **StanceController signal-cached escort state.** Listens to `escort_queue_changed` and `escort_stance_changed` to avoid direct reference to EscortQueue. Registered via ServiceLocator for AIController access.
3. **Player ship attack orders = move-to-target only.** No AIController on player ship; no auto-fire. Player switches to pilot mode to fire.
4. **Fleet-friendly detection.** `_on_detection_volume_body_entered` checks `player_fleet` membership to avoid targeting friendlies.
5. **`ship_damaged` attacker threading.** Optional param on `apply_damage()` preserves backward compat across the C#/GDScript boundary.

### Deviations
- **File location:** Spec says `systems/fleet_command/` and `ui/tactical/`; used `gameplay/fleet_command/` and `ui/tactical/` matching existing layout.
- **TacticalUI.tscn not created.** UI components are instantiated programmatically in PilotLoopTest.gd, consistent with how all Phase 13 components are wired. A .tscn can be extracted later.
- **Stance submenu disabled (not hidden)** when ship is in escort queue. PopupMenu item hiding for submenu entries is complex; disabled state provides equivalent behavioral correctness. Visual polish deferred per spec §9.4.

Spec updated: no — implementation matches spec intent; file locations follow existing convention

---

## 2026-04-21 — Phase 15: ChunkStreamer + Asteroid + Debris

Agent:   Claude Opus (Claude Code)
System:  ChunkStreamer, Asteroid, Debris
Spec:    docs/spec/feature_spec-chunk_streamer.md

### What was built
1. **`data/world_config.json`** — all tunable values: chunk size (2000), load radius (2), asteroid field params, HP tiers, debris config.
2. **`gameplay/world/Debris.gd` + `Debris.tscn`** — lightweight Node3D with manual velocity integration, alpha fade over lifetime, queue_free on expiry. No physics body.
3. **`gameplay/world/Asteroid.gd`** — extends SpaceBody (RigidBody3D). Jolt axis locks (Y linear, XZ angular). apply_damage matching Ship signature. Destruction spawns debris fragments with non-deterministic RNG. Placeholder SphereMesh + CollisionShape3D created in setup_mesh(). Added to "asteroids" group.
4. **`gameplay/world/ChunkStreamer.gd`** — Node3D that tracks follow target, computes chunk neighborhood, loads/unloads on boundary crossing. Deterministic RNG per chunk coordinate via hash(Vector2i). Asteroid field clustering, AI spawn point markers in "ai_spawn_points" group. PerformanceMonitor instrumentation.
5. **PilotLoopTest.gd** — ChunkStreamer wired as child, follow target set to player ship.

### Deviations
- None. Implementation follows spec exactly. GameEventBus signals (chunk_loaded, chunk_unloaded, explosion_triggered) already existed.

Spec updated: no — no deviations

---

## 2026-04-21 — Phase 16: GameEventBus signal audit

Agent:   Claude Opus (Claude Code)
System:  GameEventBus (cross-cutting)
Spec:    docs/spec/feature_spec-game_event_bus_signals.md (all sections)
Problem: Spec was written before phases 12-15 and had drifted from reality. 12 signals
         existed in code but not in the spec. 3 signals had signature mismatches
         (missing queue_mode parameter). Emitter/listener columns were stale.

Decision: Update the spec to match the code (code is authoritative — it was tested
through phases 12-15). No code changes needed.

### Changes to spec
1. Added 12 signals to spec: request_tactical_stop, request_tactical_set_stance,
   request_tactical_set_escort_stance, request_tactical_add_to_escort,
   request_tactical_remove_from_escort, context_menu_requested, escort_queue_changed,
   escort_stance_changed, request_formation_destination, navigation_order_completed,
   ship_damaged, debug_toggled.
2. Added new spec sections: Escort & Formation Signals, Damage Signals, Debug Signals.
3. Fixed queue_mode: String on request_tactical_move, request_tactical_attack,
   request_tactical_mine to match code.
4. Updated all emitter/listener columns to reflect actual .connect() and .emit() calls.
5. Marked reserved-but-unused signals: projectile_spawned, power_depleted, all 4
   station signals (dock_requested, dock_complete, undock_requested, loadout_changed).
6. Added TACTICAL_ATTACK to ai_state_changed documented values.
7. Corrected emitter for request_spawn_dumb/hitscan/guided from HardpointComponent
   to WeaponComponent (WeaponComponent emits, not HardpointComponent).
8. Added audit log section at bottom of spec.

### Deviations
- None. Spec-only update to match existing code.

Spec updated: yes — docs/spec/feature_spec-game_event_bus_signals.md fully rewritten

## 2026-04-25 — Phase 17 Session 2: Local Effect Players

Agent:   Claude Sonnet 4.6 (Claude Code)
System:  Combat VFX
Spec:    docs/spec/feature_spec-combat_vfx.md §3, §4
Problem: Session 2 scope — create local effect players attached at assembly time.

Decision:
- Created MuzzleFlashPlayer.gd: local GPUParticles3D per weapon; pool_size==0 disables.
  Discovers Muzzle marker in parent for correct world-space positioning at play().
- Created BeamRenderer.gd: local BoxMesh on BeamRenderer node; look_at(to) + scale.z=length
  stretches beam along direction. Placeholder uses StandardMaterial3D emission.
  ShaderMaterial/u_time_offset wired but guarded for art-pass shader upgrade.
- Created ShieldEffectPlayer.gd: reads ShaderMaterial from parent MeshInstance3D;
  play_hit() sets u_hit_origin and u_hit_time (engine uptime matches TIME in shader).
- Created assets/shaders/shield_ripple.gdshader: expanding ring ripple via TIME - u_hit_time;
  local-space vertex position passed through varying; blend_add + depth_draw_never.
- Modified ShipFactory._attach_weapon(): appends MuzzleFlashPlayer to every weapon model;
  appends BeamRenderer to energy_beam archetype weapons only.
- Added ShipFactory._create_shield_mesh(): creates ShieldMesh (SphereMesh) + ShieldEffectPlayer
  under ShipVisual for ships with shield_max > 0. Radius heuristic: pow(mass/1000, 0.33)*4.
  Skips if shader file missing (push_warning). Sets ship.shield_mesh reference.
- Modified Ship.gd: added var shield_mesh: MeshInstance3D = null for VFXManager lookup.

### Deviations
- None. All implementation follows phase_plan-combat_vfx.md Session 2 spec.

Spec updated: no — spec unchanged; build status updated in agent_brief.md

---

## 2026-04-29 — Per-part `-colonly` collision from parts GLB

Agent:   Cursor agent (Composer)
System:  ShipFactory / ship collision
Spec:    docs/spec/feature_spec-ship_system.md §5 Parts GLB Structure (collision not previously specified)
Problem:  Single placeholder `BoxShape3D` on `Ship.tscn` did not match variant part silhouettes;
          author wanted collision authored in Blender alongside meshes (`appendage_*-colonly`).
Decision:  At spawn, for each variant part node `name`, look up `name-colonly` in the loaded
           parts scene; duplicate its `CollisionShape3D` (or extract from imported StaticBody3D
           wrapper) and parent under the ship `RigidBody3D`; name `CollisionShape3D_<category>`;
           `set_meta("part_category", category)` for future component damage. If any `-colonly`
           is present, `queue_free()` the scene’s default `CollisionShape3D`. Projectile hits
           still resolve `apply_damage` on the body — no per-part damage in this change.
           Committed: `ShipFactory.gd`, `content/ships/axum-fighter-1/parts.glb`,
           `assets/blender/axum-light-craft.glb`, graphify-out refresh.
Spec updated:  pending — document `-colonly` naming and factory behavior in ship system spec

---

## 2026-04-29 — UI Session 2: Pilot HUD

Agent:   Cursor agent (Sonnet)
System:  UI — PilotHUD, Radar
Spec:    docs/spec/feature_spec-ui_design.md §Pilot HUD Layout, §Indicator Types

### What was built

- `ui/radar/Radar.gd/.tscn` — Custom Control using `_draw()` for all rendering.
  Sweep angle advances in `_process()`, triggers `queue_redraw()` each frame.
  Wedge drawn as filled polygon (WEDGE_STEPS=24 segments). Enemy dots from
  `get_tree().get_nodes_in_group("ships")` — read-only scene tree query; acceptable
  per architecture rules (not a cross-system call). Radar orientation: X→right, -Z→up
  (world north-up). Enemy cull: distance-squared check before coordinate conversion.

- `ui/PilotHUD.gd/.tscn` — Five panels + hit flash overlay.
  All panels built programmatically in `_ready()` via helper methods.
  Anchors: Mode Tag top-left, Target Lock top-center, Vessel Status bottom-left,
  Weapon Systems bottom-center, Radar container bottom-right.
  Subscriptions: `player_ship_changed`, `game_mode_changed`, `ship_damaged`.
  Also checks `PlayerState.active_ship` at `_ready()` for late-add robustness.
  PerformanceMonitor wraps `_process()` body under `UI.pilot_hud_update`.

### Decisions made

1. **Hardpoint discovery** — PilotHUD walks the ship's ShipVisual subtree at bind time,
   collects HardpointComponent nodes sorted by `hardpoint_id` for stable slot assignment.
   This is the ship's own internal structure; not a cross-system violation.

2. **Heat polling** — `HardpointComponent.heat_current / heat_capacity` polled each
   frame. No new signal added; the ship's own components are accessible to its own
   HUD display system.

3. **Ammo** — Energy weapon archetypes show "∞" (U+221E). Ballistic/missile show "--".
   Full ammo tracking deferred to a future session when inventory system is specced.

4. **Active weapon slot** — A slot is visually "active" when any of its fire groups
   has `input_fire[group] == true` (i.e., the player is holding that fire button).
   This is the correct MVP interpretation: no separate "selected weapon" concept exists.

5. **Target Lock panel** — Built with all inner nodes (name label, HULL/DIST/THREAT
   readouts) but `visible = false`. No `target_locked` signal exists in GameEventBus.
   Structure is ready for wiring when the player targeting system is specced.

6. **Hit flash decay** — `FLASH_DECAY_PS = 3.3` (alpha units/second), derived from
   spec's `0.055/frame × 60fps`. Frame-rate-independent via `delta` multiplication.

7. **Old `ui/pilot/PilotHUD.gd`** — Superseded by `ui/PilotHUD.gd`. Old file left in
   place to avoid breaking `test/PilotHudTest.gd`. That test needs updating to use the
   event bus pattern (`player_ship_changed`) rather than `set_player_ship()`.

### Deviations
- None from spec intent.

Spec updated: no — spec unchanged; build status updated in agent_brief.md

---

## 2026-04-29 — UI Session 1: Foundation Layer

Agent:   Cursor agent (Sonnet)
System:  UI — tokens, theme, reusable components, mode switch
Spec:    docs/spec/feature_spec-ui_design.md

### What was built

- `ui/UITokens.gd` — Node autoload registered in project.godot as "UITokens".
  Exports all design token constants (GREY_*, ACCENT_*, TAC_ACCENT_*, HOSTILE_*,
  STATUS_*, SURFACE, SURFACE_RAISED, SIZE_*, CLIP_SIZE, PAD_*). Provides
  `get_font_label()`, `get_font_data()`, `apply_font_label()`, `apply_font_data()`
  helpers with graceful fallback when font files are not yet imported.

- `ui/UITheme.tres` — Godot 4 Theme resource. Styles: Panel, PanelContainer, Label,
  Button (normal / hover / pressed / focus / disabled). All values derived from tokens.
  No font references (applied programmatically per-component until fonts are imported).

- `ui/components/StatBar.gd/.tscn` — MarginContainer with ProgressBar.
  Exposes: `set_header()`, `set_fill_color()`, `set_ratio()`, `set_value_text()`,
  `mark_critical()`. ProgressBar styled via StyleBoxFlat overrides from UITokens.

- `ui/components/SegBar.gd/.tscn` — Control with 10-segment HBoxContainer.
  Exposes: `set_ratio()`, `set_active_color()`. Segments are ColorRect nodes.

- `ui/components/HeatBar.gd/.tscn` — Control with ProgressBar. Three-state
  machine: COOL / WARM / CRITICAL. Critical state runs sin-wave pulse in _process().
  Exposes: `set_heat()`, `set_cool_color()`.

- `ui/components/WeaponSlot.gd/.tscn` — PanelContainer. Top-bar accent line (2px,
  hidden by default), slot-num / weapon-name / ammo-count header row, embedded HeatBar.
  Inactive → surface/grey-20. Active → surface-raised/accent-dim + accent weapon name.
  Exposes: `set_weapon_name()`, `set_slot_index()`, `set_active()`, `set_heat()`,
  `set_ammo_text()`, `set_empty()`.

- `ui/components/RosterRow.gd/.tscn` — PanelContainer with bottom-border divider.
  Icon ColorRect + name/class/HP-bar/status column. HP bar (3px, no track border)
  uses STATUS_HULL / STATUS_POWER / HOSTILE by hull ratio. Selected: name → TAC_ACCENT.
  Exposes: `set_ship_data()`, `update_hull()`, `set_selected()`, `get_ship_id()`.

- `ui/ModeSwitch.gd/.tscn` — Control (full-rect, MOUSE_FILTER_IGNORE). Listens for
  "toggle_mode" input action. Emits `GameEventBus.game_mode_changed(old, new)`.
  Never holds references to PilotHUD or TacticalHUD — event-only coupling.
  Exposes: `set_mode()`, `get_current_mode()`.

- `project.godot` — Added `UITokens="*res://ui/UITokens.gd"` to [autoload] section.

### Decisions made

1. **Components build UI in _ready() via GDScript** (not editor-authored node trees in
   tscn). This matches the existing PilotHUD.gd pattern and avoids fragile hand-written
   sub-resource tscn syntax.

2. **UITheme.tres has no font references** until Orbitron and Share Tech Mono are
   imported. Font application is handled by `UITokens.apply_font_label/data()` in each
   component's _ready(), with graceful no-op if files are absent. Font files belong at:
   - `assets/fonts/Orbitron-Regular.ttf`
   - `assets/fonts/ShareTechMono-Regular.ttf`

3. **RosterRow HP bar uses _process() to sync fill width** after layout changes.
   This is a known pattern for ratio-based fills without a custom draw call.

4. **Corner-clip polygons deferred** — StyleBoxFlat with corner_radius=0 gives the
   hard angular aesthetic. True 14px diagonal polygon clips require custom _draw() or
   baked textures; deferred to post-MVP polish.

### Deviations
- None from spec intent. Corner-clip impl deferred by design (spec anticipates this).

Spec updated: no — spec unchanged; build status updated in agent_brief.md

---

## 2026-05-02 — Star System Phase 5: LOD Crossfade + Performance Validation

Agent:   Claude Sonnet (Cursor)
System:  StarRegistry / StarMesh / star shaders
Spec:    docs/spec/feature_spec-star_system.md § "LOD Crossfade", § "Performance Instrumentation"
Problem: LOD 0→1 and LOD 1→2 transitions produced a visible brightness/geometry pop.
         `lod_update` hot path called `distance_to()` (sqrt) for all 3000 stars per frame.
         `screen_pass_count` could exceed 200 with no culling, wasting shader iterations.

Decision:

### `StarRecord` additions
- `blend_alpha: float = 1.0` — progress of settling into current `lod_state`
  (0.0 = just entered, 1.0 = fully settled).
- `lod_prev_state: int = 0` — LOD before the most recent transition; drives which
  representation is fading out.

### Crossfade state machine (StarRegistry._update_lod)
- On LOD change: set `blend_alpha = 0.0`, `lod_prev_state = old state`.
- Each frame: advance `blend_alpha += 1.0 / lod_crossfade_frames`; mark dirty.
- LOD 2 mesh spawns invisible (`StarMesh.configure()` calls `set_blend_alpha(0.0)`).
- LOD 2 despawn is **delayed**: mesh fades out over `lod_crossfade_frames` frames
  before `queue_free()` — eliminates the hard pop when leaving close range.
- Stars transitioning LOD 1→0 remain in `_screen_pass_stars` until fade-out completes.

### Crossfade weight routing
- `_compute_screen_pass_weight()` encodes blend direction per transition pair and
  packs the result into `_u_color[i].w` (formerly `star.color.a`, always 1.0).
- LOD 0 point alpha uses `INSTANCE_CUSTOM.a`; `_update_multimesh()` writes
  `blend_alpha` (fade in) or `1 - blend_alpha` (fade out) into it each dirty frame.

### mix() in all four shaders
- `star_point.gdshader`: `ALPHA = mix(0.0, glow, INSTANCE_CUSTOM.a)`
- `star_screen_pass.gdshader`: `mix(0.0, glow * intensity, star_color[i].a)`
- `star_surface.gdshader`: `ALPHA = mix(0.0, layer_alpha, blend_alpha)`
- `star_corona.gdshader`: `ALPHA = mix(0.0, a, blend_alpha)`

### Performance optimisation
- Replaced `distance_to()` with `distance_squared_to()` + pre-computed squared
  thresholds (`_lod1_distance_sq`, `_lod2_spawn_distance_sq`) — eliminates
  3000 sqrt() calls per frame, the primary budget driver.

### Frustum-cull stub
- `_frustum_cull_screen_pass_stars()` runs only when `screen_pass_stars.size() > 200`.
- Simple half-space cull: remove stars where `(pos - cam).dot(cam_forward) < 0`.
- Full six-plane frustum cull deferred to Phase 6.

### All four overlay metrics confirmed
`StarRegistry.lod_update`, `StarRegistry.generate`,
`StarRegistry.active_meshes`, `StarRegistry.screen_pass_count`
all wired with `PerformanceMonitor.begin/end/set_count`.

Spec updated: yes — `lod_update` and crossfade sections already describe Phase 5 intent;
build status updated in agent_brief.md and development_guide.md.

---

## 2026-05-05 — StarField S2: Galactic Map UI Layer

**Session:** StarField Session 2 (development_guide.md step 24)
**Spec:** `feature_spec-star_field_2.md` §Galactic Map, `feature_spec-star_field-session_breakout.md` §Session 2

### Files created / modified

- `ui/galactic_map/GalacticMap.gd` — new
- `ui/galactic_map/GalacticMap.tscn` — new
- `core/GameEventBus.gd` — added `galactic_map_toggled(open: bool)` and `warp_destination_selected(system_id: StringName)`
- `test/StarFieldTest.gd` — M key, `_setup_galactic_map()`, `_on_warp_destination_selected()`
- `.cursor/rules/starfield_s2.mdc` — new

### Key decisions

**GalacticMap extends Control, not CanvasLayer.**
CanvasLayer cannot call `_draw()` directly. Following the established PilotHUD pattern:
GalacticMap.tscn root is a Control; the test scene wraps it in a programmatically created
CanvasLayer (layer 10). No spec deviation — spec says "as a CanvasLayer" meaning it lives
in one, not that it extends one.

**Projection:** top-down XZ with `_ISO_Y = 0.15` Y-offset for slight isometric feel
as specified. Zoom-to-cursor uses the invariant that the galaxy point under the cursor
must remain fixed through the scale change.

**Continuous zoom with three density thresholds:**
- `map_zoom < 0.15`: full-out (monochrome backdrop, no paths)
- `0.15 < map_zoom < 0.55`: mid (nav paths fade in, reachable systems glow)
- `map_zoom > 0.55`: close (star colors, system ID labels, jump distance)

**No nebula color in map (S2 scope).** S4 wires `GalacticMap.map_zoom` into the sky
shader to drive nebula opacity. The property is already exposed and updated on every
zoom gesture.

**Warp selection in test scene:** `warp_destination_selected` closes the map and calls
`_warp_to_position()`, updating `StarField.current_system` so the next map open shows
correct reachability from the new position.

---

## 2026-05-05 — StarField S4: Galactic Map Nebula + Polish

**Session:** StarField Session 4 (development_guide.md step 26)
**Spec:** `feature_spec-star_field_2.md` §Zoom-Dependent Opacity, `feature_spec-star_field-session_breakout.md` §Session 4

### Files modified

- `ui/galactic_map/GalacticMap.gd` — `_push_map_zoom_to_shader()`, called from `_recalc_map_zoom()` and map close
- `test/StarFieldTest.gd` — overlay now reads `StarField.rebuild_skybox` and `StarField.destination_count` from PerformanceMonitor; removed manual `_last_rebuild_ms` timing

### Key decisions

**map_zoom piped via GalacticMap direct call to StarField.sky_material.**
GalacticMap already holds a reference to `_starfield` (the autoload) for catalog access.
`_push_map_zoom_to_shader(zoom)` calls `_starfield.sky_material.set_shader_parameter("map_zoom", zoom)`
on every zoom gesture and resets to 0.0 on map close. No new signal needed.

**All four PerformanceMonitor metrics now in overlay:**
`StarField.generate`, `StarField.rebuild_skybox`, `StarField.backdrop_count`,
`StarField.destination_count`. The manual `_last_rebuild_ms` timing was removed —
PerformanceMonitor.get_avg_ms("StarField.rebuild_skybox") is authoritative.

### Success criteria status

All items from `feature_spec-star_field_2.md` satisfied by S1–S4 combined:
- Deterministic catalog generation ✓
- Sky renders without depth artifacts ✓
- Sky shifts on warp ✓
- Spiral arms, core density, Y-thickness visible ✓
- Nebula produces organic cloud shapes with dark voids ✓
- map_zoom suppresses nebula at full zoom, rich when zoomed in ✓
- Galactic map: monochrome at full, nebula at mid, labels at close ✓
- Reachable systems glow; selection emits warp_destination_selected ✓
- StarField.generate and StarField.rebuild_skybox in overlay ✓

---

## 2026-05-05 — SolarSystem Session A: Generator + Flyable Test Scene

**Session:** SolarSystem Session A (development_guide.md step 27)
**Spec:** `feature_spec-solar_system.md`, `feature_spec-solar_system-session_breakout.md` §Session A

### Prerequisites added

`GameEventBus.gd` — Solar System signals (system_loaded, system_unloaded, origin_shifted,
exclusion_zone_entered, exclusion_zone_exited) and Warp signals (warp_state_changed,
warp_interrupted) added as required before Session A.

### Files created

- `gameplay/world/SolarSystemGenerator.gd` — pure generation logic, returns Dictionary manifest
- `gameplay/world/SolarSystem.gd` — scene manager, instantiates nodes from manifest
- `gameplay/world/Star.gd` — star sphere mesh at Y=-depth, OmniLight3D, exclusion ring disc
- `gameplay/world/Planet.gd` — sphere mesh, orbital drift in _process, moon_mode support
- `gameplay/world/Station.gd` — placement stub (docking deferred to Station spec)
- `data/solar_system_archetypes.json` — all archetypes, generation ranges, visual block
- `test/SolarSystemTest.gd` + `test/SolarSystemTest.tscn` — flyable test scene

### Key decisions

**SolarSystem builds its node tree programmatically (no .tscn).** SolarSystem.gd creates
StarGroup and PlanetGroup in _ready(); load_system() calls the generator and instantiates
nodes. Avoids needing a complex scene file that would need constant sync with code.

**planet_center_depth_min bumped from spec's 400 → 600.** Original spec values allowed
visual_radius (up to 1800) to exceed planet_depth (min 400), causing sphere to intersect
Y=0. Also added generator constraint: visual_radius = min(visual_radius, planet_depth * 0.90).
Spec notes these are placeholder values requiring tuning.

**Moon orbit center Y = 0, not parent's Y.** Moon's _process formula: global_pos.y =
center.y - moon.planet_depth. Setting center.y = 0 places moon at Y = -moon.planet_depth
(correctly below play plane). Using parent's global_pos.y (which is at -parent_depth) would
double-dip the depth, placing moons too far underground.

**ExclusionRingMesh uses flat CylinderMesh disc.** A solid flat disc at Y=0 with radius =
exclusion_radius clearly shows the danger zone from the top-down camera. Proper ring
geometry (TorusMesh, ImmediateMesh) deferred as Session A is visual-only; damage and
proper ring geometry come in Session B.

**PerformanceMonitor wrapped in SolarSystem, not SolarSystemGenerator.** Generator is a
pure RefCounted with no Node access; PerformanceMonitor begin/end live in SolarSystem.gd
which wraps the generate() call.

---

## 2026-05-06 — SolarSystem Session C: OriginShifter + ChunkStreamer Belt Integration

**Session:** 29
**Spec updated:** yes (`feature_spec-solar_system.md` — session C delivered as specced)

**OriginShifter.gd created at `gameplay/world/OriginShifter.gd`.** Extends Node3D,
parented to SolarSystem in `_ready()`. Subscribes to `chunk_loaded` (trigger) and
`player_ship_changed` (player ref). On chunk_loaded: checks player XZ distance against
`shift_threshold` (loaded from `world_config.json` `solar_system.origin_shift_threshold`,
default 1000). When triggered: shifts all `physics_bodies` group members + SolarSystemRoot
by `-player_pos`, calls `SolarSystem.update_world_origin(-offset)`, emits `origin_shifted`.
PerformanceMonitor `SolarSystem.origin_shift` wired.

**Ship.gd and Asteroid.gd both add_to_group("physics_bodies") in _ready().** Additive — no
behavior changes. Ships and asteroids shift together on origin shift.

**Planet._process replaced with Planet.update_orbit(delta, system_origin).** Centralized
orbit updates in SolarSystem._process (flat `_orbiters` array, includes moons). Enables
single perf timer `SolarSystem.orbit_update` wrapping all orbital math. `system_origin`
parameter (= `SolarSystem._world_origin`) corrects non-moon orbit centers after origin
shifts. Moon orbit center still derived from parent PlanetBody.global_position — correct
because parent's global_position already reflects SolarSystemRoot's shifted position.

**SolarSystem.gd gains:** `_orbiters: Array[Node3D]` (flat planet+moon list populated in
`_build_planets()`); `_event_bus` cache; `add_to_group("solar_systems")` in `_ready()`;
`_process` wrapping all orbit updates with perf timing; `system_loaded` emitted at end of
`load_system()`; `system_unloaded` emitted in `_exit_tree()`.

**ChunkStreamer.gd gains:** `_solar_system: SolarSystem` ref (populated on `system_loaded`);
`_system_streaming_gate` flag (false when solar_systems group is non-empty but system_loaded
hasn't fired, ensuring first chunk pass uses correct belt regions); `origin_shifted`
subscription resets `_last_center_chunk`; `_populate_asteroids` accepts `chunk_origin` and
calls `get_belt_context_at()`, scales `max_fields_per_chunk` by `density_multiplier`.

**GameBootstrap.gd gains 5 SolarSystem perf monitors:** `solar_planet_count`,
`solar_belt_count`, `solar_station_count`, `solar_orbit_update_ms`, `solar_origin_shift_ms`.

**`world_config.json` `solar_system.origin_shift_threshold` pre-existing at 1000.0.**
This is below chunk_size (2000) and will trigger very frequently. Flagged for tuning in
Session D — correct value is likely 4000–8000 (2–4× chunk_size).

---

## 2026-05-06 — SolarSystem Session D: Tuning Pass + SolarPlayTest Scene

**Session:** 30
**Spec updated:** yes (build status; hand-authored override system created)

**`interrupt_damage_threshold` key renamed to `interrupt_damage`** in
`solar_system_archetypes.json`. WarpDrive._load_archetype_defaults() reads
`"interrupt_damage"` — the old key caused the JSON value to be silently ignored
and the default (20.0) used instead. Key now matches.

**`origin_shift_threshold` tuned from 1000 → 10000** in
`world_config.json` solar_system block. 1000 was below chunk_size (2000) and
would trigger an origin shift every time a chunk loaded. 10000 = 5× chunk_size,
which is a reasonable float-precision threshold for this scale.

**`max_warp_speed` kept at 2500 u/s.** Typical 5-planet system diameter ≈ 84000
units → ~34s crossing time. Within 30-90s target. Small systems (1-2 planets)
will be faster; user should tune down if it feels too quick after play testing.

**Hand-authored override system created:** `content/systems/test_authored/system.json`.
Neutron star + 2 planets (molten + ice with moon) + 1 belt. Load via
`start_system_id = "test_authored"` in SolarPlayTest inspector.

**New test scene created: `test/SolarPlayTest.tscn` + `test/SolarPlayTest.gd`.**
Combines full pilot/tactical mode loop (all of PilotLoopTest) with SolarSystem +
ChunkStreamer belt integration. Exports: galaxy_seed, start_system_id, player ship
class/variant, spawn_fleet toggle. F3 = performance overlay. ChunkStreamer gates
automatically on system_loaded (session 29 logic).

---

## 2026-05-07 — NavigationController dissolved into AIController

**Session:** AI flight refactor
**Spec:** [`docs/spec/feature_spec-ai_flight_refactor.md`](spec/feature_spec-ai_flight_refactor.md)
**Spec updated:** yes

**Problem:** NavigationController was a thin wrapper around projection-based
flight that duplicated state with AIController. The split between "decide
where to go" and "decide how to get there" added no value at this scale and
required two-way coupling (AIController called nav.update; nav called back via
has_tactical_order). Worse, signal listeners on NavigationController meant
TacticalInputHandler emits → nav listens → updates ship; if AIController had
its own opinion on where to fly, it had to pre-check nav state. A bug surfaced
when player ships in tactical autopilot mode strafed instead of turn-and-burning
because NavigationController never wrote `input_aim_target`.

**Decision:** Deleted `NavigationController.gd`. AIController now owns the
full flight loop on every ship (player + AI):

- New `FlightMode` enum: NONE / TACTICAL_ORDER / FORMATION / EMERGENCY_STOP.
  Priority stack: EMERGENCY_STOP > TACTICAL_ORDER > FORMATION > NONE.
  EMERGENCY_STOP wins absolutely; TACTICAL_ORDER preempts FORMATION; only NONE
  runs the AI combat state machine.
- AIController subscribes directly to `request_tactical_move`,
  `request_tactical_stop`, and `request_formation_destination`. Emits
  `navigation_order_completed` on tactical-order arrival (EscortQueue contract
  preserved).
- Player ships now get an AIController via ShipFactory in autopilot-only mode
  (skips DetectionVolume, attack-signal subscription, wander target init).
- WarpDrive's interrupt path replaces `_nav._drive_mode = EMERGENCY_STOP` with
  `ai.request_emergency_stop()`. Plotted-warp arrival check uses warp's own
  `arrival_distance` config field (loaded from `solar_system_archetypes.json`
  warp block); previously read `Ship.arrival_distance` which has been removed.
- `arrival_distance` and `brake_safety_margin` moved from `ship.json` `base_stats`
  into per-profile fields in `ai_profiles.json`. `Ship.gd` no longer has these
  fields — flight tuning is the AI/autopilot's concern, not the hull's.
- Added `formation_thrust_fraction` and `autopilot_thrust_fraction` to AI profiles.
- Removed `Navigation.update` PerformanceMonitor metric. Flight cost now lives
  under existing `AIController.state_updates` wrapper.
- `InputManager._input` clears autopilot via `ai.cancel_flight_override()` on
  pilot mode entry — pilot input always wins over autopilot.

**Files touched:**
- Deleted: `gameplay/ai/NavigationController.gd` (+ .uid)
- Modified: `gameplay/ai/AIController.gd` (full rewrite — flight loop + signal
  listeners + emergency stop)
- Modified: `gameplay/world/WarpDrive.gd` (replace `_nav` with `_ai`,
  `request_emergency_stop`, `is_idle` poll, own arrival_distance)
- Modified: `gameplay/entities/ShipFactory.gd` (player gets AIController;
  `_attach_ai_components` takes `is_player` flag, gates DetectionVolume)
- Modified: `gameplay/entities/Ship.gd` (drop `arrival_distance`, `brake_safety_margin`)
- Modified: `gameplay/fleet_command/InputManager.gd` (cancel autopilot on pilot
  mode entry)
- Modified: `data/ai_profiles.json` (new flight fields per profile)
- Modified: `content/ships/{axum-fighter-1,corvette_patrol}/ship.json` (drop nav fields)
- Modified: `core/GameBootstrap.gd` (drop `nav_update_ms` monitor)
- Modified: `core/services/PerformanceMonitor.gd` (doc-comment fix)
- Modified: `ui/debug/PerformanceOverlay.gd` (drop `Navigation.update` row)
- Modified: `test/ShipPhysicsTest.gd` (rebuilt around AIController autopilot)
- Modified: `test/PerformanceMonitorTest.gd` (drop nav simulation)
- Modified: `docs/SYSTEMS.md`, `docs/agent_brief.md` (build status)

---

## 2026-05-10 — Main Scene Integration: GameOrchestrator + Warp Transitions

**Session:** Main scene build
**Spec:** `docs/agent_brief.md` §Main Scene Integration
**Spec updated:** yes

**Problem:** The project had multiple test scenes (`PilotLoopTest.tscn`,
`SolarSystemTest.tscn`, `StarFieldTest.tscn`) but no unified main scene that
connects pilot loop, solar systems, galactic map, and warp transitions into a
single playable experience.

**Decision:** Built `Main.tscn` as the unified entry point with a new
`GameOrchestrator.gd` system coordinator.

### Key discoveries (deviations from brief assumptions)

1. **NavigationController.gd does not exist.** It was dissolved into AIController
   in the 2026-05-07 refactor. The brief assumed a separate NavigationController
   with a public `set_destination()` API. Cinematic ship driving is done by
   writing directly to the unified input interface (`input_aim_target`,
   `input_forward`) while `cinematic_active_changed` disables InputManager.

2. **GameEventBus is NOT at `/root/GameEventBus`.** It is created as a child of
   `GameBootstrap` and registered with `ServiceLocator`. Code doing
   `get_node_or_null("/root/GameEventBus")` (e.g. `GalacticMap.gd`) fails.
   Fixed GalacticMap.gd to use `ServiceLocator.GetService("GameEventBus")`.

3. **StarField has no `lookup_by_system_id()` method.** To find a destination
   record, iterate `_starfield.get_destinations()`.

4. **SolarSystem.load_system() must be deferred.** `_ready()` creates
   `_star_group` and `_planet_group`; calling `load_system()` immediately after
   `add_child()` races `_ready()`. Using `call_deferred("load_system", ...)`
   fixes null-reference crashes.

5. **Player ship spawn must be deferred one frame.** `GameCamera._ready()` looks
   for the player ship in the `"player"` group. Since `ShipFactory` adds the ship
   via `call_deferred`, spawning inside `GameOrchestrator._ready()` causes a race.
   Deferring `_load_starting_system()` via `call_deferred` ensures GameCamera is
   fully ready before the player exists.

6. **galaxy_sky.gdshader has a pre-existing type bug.** Line 164 used
   `COLOR = vec4(rgb, 1.0);` but sky shaders expose `COLOR` as `vec3`.
   Fixed to `COLOR = rgb;`.

7. **Actual ship class names are `axum-fighter-1` and `corvette_patrol`.**
   The brief's placeholder `fighter_light` does not exist in `content/ships/`.

### Files created

- `content/systems/sol_start/system.json` — hand-authored starting system
  (yellow dwarf + 4 planets + 2 asteroid belts + 3 pirate spawn zones)
- `gameplay/world/GameOrchestrator.gd` — system coordinator; loads systems,
  spawns player/enemies, executes warp transitions (exit thrust → fade → swap →
  fade in → fly-in)
- `Main.tscn` — connected main scene (World, GameCamera, UILayer, TransitionLayer)

### Files modified

- `data/world_config.json` — added `"orchestrator"` block with all tunables
  (starting_system_id, player_ship_class/variant/faction, transition timings)
- `core/GameEventBus.gd` — added `cinematic_active_changed`,
  `system_transition_started`, `system_transition_complete`
- `docs/spec/feature_spec-game_event_bus_signals.md` — documented new signals
- `gameplay/fleet_command/InputManager.gd` — listens to `cinematic_active_changed`
- `core/starfield/galaxy_sky.gdshader` — fixed `COLOR` type (vec3, not vec4)
- `ui/galactic_map/GalacticMap.gd` — fixed ServiceLocator lookup path
- `project.godot` — `run/main_scene` now points to `res://Main.tscn`

### Success criteria verified

- Player spawns in `sol_start` at (0, 0, 5000) ✓
- Enemies spawn from hand-authored spawn zones ✓
- Galactic map opens/closes with M key ✓
- Clicking a reachable system triggers warp transition ✓
- Exit thrust (2s), fade to black (0.6s), system swap, fade in, fly-in (2.5s) ✓
- Skybox visibly different after warp ✓
- No direct cross-system calls — all coordination via GameEventBus ✓
- All timings/distances from `world_config.json` orchestrator block ✓

---

## 2026-05-12 — Galaxy Map: 2D canvas replaced with camera-attached 3D MultiMesh

Agent:    Kimi K2.6
System:   Galaxy Map
Spec:     docs/spec/feature_spec-galaxy_map.md
Decision: GalacticMap.gd (2D canvas SubViewport) superseded by GalaxyContainer.gd
          (MultiMeshInstance3D attached to GameCamera). Old files retained for
          reference, marked superseded. New architecture enables seamless scale
          transition from pilot view to full galaxy without scene change.
          GalaxyContainer manages three LOD tiers: procedural field shader sphere
          (far), MultiMesh billboard field (mid), individual GalaxyStar mesh nodes
          (close) with crossfade at boundaries. GameCamera extended with free-flight
          galaxy map mode (WASD+RF, right-mouse rotate, click/double-click selection).
          InputManager routes M key to toggle_galaxy_map action and suppresses ship
          input during galaxy map mode. PerformanceMonitor metrics registered for
          mesh star count, billboard instances, and population update time.
Spec updated: yes

---

## 2026-05-14 — Spec corrections from codebase audit
Agent:    Claude Sonnet (Claude Code)
System:   GameEventBus / Galaxy Map / Dead Code
Spec:     feature_spec-game_event_bus_signals.md, feature_spec-galaxy_map.md
Problem:  Audit found five discrepancies between specs and implementation.
Decision: Code was authoritative in all cases. Specs updated to match:
          - projectile_hit: damage-application spec replaced with VFX-notification spec
          - ship_damaged: amount parameter added to spec
          - ship_spawned, missile_detonated: added to signal spec
          - lod_billboard_distance: removed from shader and config (concept eliminated)
          - core/stars/: deleted (superseded, no active references)
Spec updated: yes

---

## 2026-05-20 — Architecture overhaul: native Godot, `.tres` data, no forced ECS

Agent:   Kimi K2.6 (OpenCode)
System:  All systems (architecture-wide)
Spec:    docs/spec/core_spec.md §4, docs/agent_brief.md
Problem: Forcing an ECS architecture on Godot introduced unnecessary friction. Custom ECS frameworks require fighting the engine (entity managers, system registries, component storage) that Godot already provides through its scene tree, signals, and built-in lifecycle. The project needs faster development velocity and fewer abstractions.
Decision: Abandoned forced ECS in favor of native Godot patterns:
          - `.tres` Resource files are now the default data format for all tunable content
          - JSON requires a stated justification (external tooling, batch pipelines)
          - All new content uses `@export` properties with type hints, ranges, and editor groups
          - Composition over inheritance via scene nesting (existing pattern, now explicit)
          - Cross-system communication continues via `GameEventBus` (autoload signal bus)
          - Existing managers (ProjectileManager, VFXManager, etc.) remain as-is
          - `docs/agent_brief.md` updated with Hard Constraints, Spec-Before-Code Protocol, and Clean Code Protocol
          - `AGENTS.md` simplified to redirect to agent brief; `CLAUDE.md` deleted
Spec updated: yes — docs/agent_brief.md fully rewritten; core_spec.md already authoritative

---

## 2026-05-23 — Spec reconciliation: Phase 2 conflict resolution

Agent:   Kimi K2.6 (OpenCode)
System:  GameEventBus, Fleet Command, AI, Ship System
Spec:    docs/spec/system-game_event_bus/system-game_event_bus.md,
         docs/spec/system-tactical_mode/system-fleet_command.md,
         docs/spec/system-ai/system-ai_behavior.md,
         docs/spec/system-ai/system-ai_pilot.md,
         docs/spec/system-ship/system-ship.md
Problem: Comprehensive spec audit and code review revealed multiple conflicts between
         system specs, the GameEventBus signal catalog, and actual implementation.
         Stance enum values, warp state names, signal names, and metric names were
         inconsistent across specs and code.
Decision: Reconciled all specs to match authoritative code:

  1. GameEventBus spec stance values:
     - Fixed from `0=AGGRESSIVE, 1=DEFENSIVE, 2=EVASIVE` to `0=HOLD_FIRE, 1=DEFENSIVE, 2=AGGRESSIVE`
     - Matches actual `StanceController.gd` and `EscortQueue.gd` enum definitions

  2. GameEventBus spec warp state values:
     - Fixed from `IDLE, SPOOLING, ACTIVE, DECELERATING` to `IDLE, CHARGING, READY, ACTIVE, DECELERATING`
     - Matches actual `WarpDrive.gd` state machine

  3. Signal name alignment:
     - Fleet Command spec: `tactical_order_completed` → `navigation_order_completed`
     - Matches actual `GameEventBus.gd` signal and AIController emission
     - AI Pilot spec already used `navigation_order_completed` (no change needed)

  4. Missing signals added to GameEventBus spec and code:
     - `hardpoint_destroyed(ship: Node, hardpoint_id: String)` — referenced by weapons spec
     - `beam_fired(origin: Vector3, end: Vector3, weapon_id: String)` — referenced by weapons/VFX specs
     - `projectile_impact(position: Vector3, weapon_id: String, owner_id: int, target: Node)` — referenced by weapons spec
     - `shield_hit` and `warp_destination_plotted` already existed in code; added to spec tables

  5. Metric name alignment:
     - AI specs: `AIBehavior.state_updates` / `AIBehavior.active_count` → `AIController.state_updates` / `AIController.active_count`
     - Matches actual PerformanceMonitor instrumentation in `AIController.gd`

  6. ShipClassResource additions:
     - Added `default_stance` (int) — required by Fleet Command spec
     - Added `explosion_effect` (String) — required by VFX spec
     - Added `shield_hit_effect` (String) — required by VFX spec

  7. Link fixes across all specs (Phase 1):
     - Updated `core_spec.md` project structure and system spec table to match actual `docs/spec/system-*/` folder layout
     - Updated `SYSTEMS.md` all spec links from old flat `feature_spec-*.md` names to current paths
     - Fixed `ServiceLocator.gd` → `ServiceLocator.cs` references
     - Removed references to non-existent files: `VFXUtils.gd`, `ui/TacticalHUD.*`, `ui/TacticalOverlay.*`, `features/galaxy_map/`
     - Updated galaxy map file paths to actual `ui/galactic_map/` locations
Spec updated: yes — all affected specs updated; GameEventBus.gd code updated with new signal definitions

---

## 2026-05-23 — Tier 3 spec breakdown plan + GameEventBus cleanup

Agent:   Kimi K2.6 (OpenCode)
System:  Spec architecture
Spec:    docs/spec/TIER3_BREAKDOWN_PLAN.md, docs/spec/system-game_event_bus/system-game_event_bus.md
Problem: Comprehensive code review revealed that many tier 2 specs contain
         implementation-level detail (exact Resource field tables, step-by-step
         algorithms, verbatim code blocks) that should live in tier 3 feature specs.
Decision: Created `docs/spec/TIER3_BREAKDOWN_PLAN.md` — a prioritized plan for
          extracting implementation detail from 10 overly-technical tier 2 specs
          into focused tier 3 phase/feature specs.

          Priority 1 (execute next): damage resolution, heat/power framerate fix, signal catalog
          Priority 2: stance system, formation controller, ship spawn pipeline
          Priority 3: galaxy map, solar system, VFX, chunk streamer refinements

          Extracted GDScript signal definitions block from GameEventBus tier 2 spec
          into `docs/spec/system-game_event_bus/SIGNAL_CATALOG.md`. The tier 2 spec
          now references the catalog instead of embedding code.
Spec updated: yes — new files created; GameEventBus tier 2 spec cleaned

---

## 2026-05-24 — Code cleanup: all critical/high issues resolved

Agent:   Kimi K2.6 (OpenCode) with sub-agents
System:  All systems (Weapons, Physics, VFX, Fleet Command, AI, UI, World)
Spec:    docs/spec/CODE_CLEANUP_SPEC.md
Problem: Comprehensive code review identified 9 critical/high issues and multiple
         Godot anti-patterns. This session executed the cleanup spec via parallel
         agents, verified by running the game.

Decision:

**Issue 1 — Damage pipeline (CRITICAL):**
Created `gameplay/weapons/DamageResolver.gd` (autoload) that subscribes to
`GameEventBus.projectile_impact`. It implements the full resolution pipeline:
damage type multipliers (energy 1.5x shields / 0.8x hull, ballistic 0.6x shields / 1.2x hull,
missiles 1.1x hull), shield absorption with clamp, hull/hardpoint split via
`component_ratio`, and emits `shield_hit`, `shield_depleted`, `ship_damaged`,
`hardpoint_destroyed`, `ship_destroyed`.

Modified `ProjectileManager.cs`: removed `target.HasMethod("apply_damage")` / `target.Call(...)`
string dispatch; now emits `_eventBus.EmitSignal("projectile_impact", ...)` for
DamageResolver to handle.

Modified `GuidedProjectilePool.gd`: removed both `target.call("apply_damage", ...)` and
area-damage `collider.call("apply_damage", ...)`; replaced with
`_event_bus.projectile_impact.emit(...)`.

Simplified `Ship.gd apply_damage()` to a plain "subtract hull HP" hook.
Simplified `Asteroid.gd` and `SpaceBody.gd` signatures to match.
Added `HardpointComponent.get_hp_current()`.

**Issue 2 — Framerate-dependent weapons (CRITICAL):**
Moved all gameplay-affecting timing from `_process` to `_physics_process` in
`WeaponComponent.gd` and `HardpointComponent.gd`:
- Fire cooldown, heat accumulation, cooling decay, power drain, beam hitscan ticks
- Kept purely visual updates (beam renderer, muzzle flash) in `_process`

**Issue 3 — Vector2 in world-space (HIGH):**
Replaced all world-space `Vector2` math with `Vector3` (Y=0) in:
- `WarpDrive.gd` (exclusion zone distance check)
- `Star.gd` (exclusion zone ship tracking)
- `SolarSystem.gd` (belt context distance)
- `OriginShifter.gd` (player position check)
- `TacticalInputHandler.gd` (warp plot distance)
- `PilotHUD.gd` (speed display)

Preserved all UI/screen `Vector2` usages as they are correct.

**Issue 4 — Physics state writes (CRITICAL):**
Removed direct `linear_velocity =` / `angular_velocity =` writes from
`GameOrchestrator.gd`. The warp transition now preserves momentum via
`apply_central_impulse(-momentum)` and `apply_torque_impulse(-angular_momentum)`
instead of zeroing and restoring velocity.

Verified `OriginShifter.gd` only modifies `global_position` (Jolt preserves
velocity across position changes); no velocity writes present.

**Issue 5 — VFX spawns above Y=0 (HIGH):**
Changed `VFXManager.gd` spawn from `position.y = 0.5` to `position.y = 0.0`.
Searched all `gameplay/vfx/*.gd` — no other Y-offset spawns found.

**Issue 6 — Cross-system node traversal (HIGH):**
- `VFXManager.gd`: removed `ship.find_child("ShieldEffectPlayer")`. Now a no-op;
  `ShieldEffectPlayer.gd` subscribes directly to `GameEventBus.shield_hit` and
  filters by `ship == get_parent().get_parent()`.
- `InputManager.gd`: removed direct `AIController` access. Now relies on
  `game_mode_changed` signal; `AIController.gd` listens and calls
  `cancel_flight_override()` when mode changes to "pilot".
- `TacticalInputHandler.gd`: removed `player_ship.get_node_or_null("WarpDrive")`;
  now emits `warp_destination_plotted` directly. `WarpDrive.gd` enhanced with
  distance validation (`min_distance`) and player-ship guard.
- `PilotHUD.gd`: removed `get_node_or_null("WarpDrive")`; now uses typed
  `ship.warp_state` and `ship.warp_charge` properties.
- `AIController.gd`: removed `get_parent().get_node_or_null("WarpDrive")`; now
  uses typed `ship.is_warp_active()` and `ship.queue_warp_move()`.

**Issue 9 — String dispatch (MEDIUM):**
All `call("apply_damage")` / `Call("apply_damage")` string dispatch removed from
gameplay code. Replaced with typed signal emission (`projectile_impact`) and
DamageResolver pipeline.

**Verification:**
- Grep confirms zero `call("apply_damage")` in gameplay/
- Grep confirms zero direct velocity assignments in gameplay/
- Grep confirms zero `Vector2(x, z)` world-space patterns in gameplay/
- Cross-system `find_child` / `get_node_or_null("WarpDrive")` eliminated outside
  intra-system usage (ShipFactory, MuzzleFlashPlayer, Ship._ready self-discovery)
- Game runs headless for 15s with no errors: all services initialized, player ship
  spawned, 8 pirate ships spawned, ProjectileManager and VFXManager ready.

**Not yet addressed (medium priority, deferred):**
- Issue 7: PilotHUD still polls ship state every frame in `_process`
- Issue 8: Hardcoded tunable values (magic numbers) still present in some scripts
- Section 3 anti-patterns: some `preload()` at file scope could move to top-level
  constants; minor `get_node()` chains remain in complex UI builders
Spec updated: yes — CODE_CLEANUP_SPEC.md created as temporary build guide; all
code changes are the permanent record.

---

## 2026-05-25 — Architecture Overhaul Phase 1: Signal & Type Cleanup

Agent:   Claude Sonnet (Kimi k2.6 / Opencode)
System:  All GDScript systems
Spec:    docs/architecture-overhaul-prompt.md §Phase 1
Problem: Godot 3-style emit_signal("string") and string-based connect() remain
         throughout codebase. Duck-typing guards used where type is known.
Decision: Replaced all ~30 emit_signal("name") with typed .emit() calls.
         Replaced ~30 string-based .connect() with typed .connect().
         Fixed duck-typing in AIController.gd and VFXManager.gd where Ship
         type is known. Replaced absolute path get_node_or_null("/root/StarField")
         with direct autoload access.
Spec updated: no — pure Godot 4 idiom correction, no behavioral changes.

---

## 2026-05-25 — Architecture Overhaul Phase 2: ServiceLocator → Godot Autoloads

Agent:   Claude Sonnet (Kimi k2.6 / Opencode)
System:  Bootstrap, all service consumers, ProjectileManager (C#)
Spec:    docs/architecture-overhaul-prompt.md §Phase 2
Problem: ServiceLocator.cs adds a C# bridge hop for every service lookup and
         loses type information. Godot autoloads do the same thing natively.
Decision: Registered all GDScript services as autoloads in project.godot:
         PerformanceMonitor, GameEventBus, ContentRegistry, PlayerState,
         VFXManager, StanceController, ProjectileManager. Removed ServiceLocator.cs.
         Replaced ~100 GetService call sites across 40+ files with direct
         autoload references. Updated ProjectileManager.cs to use GetNode.
         Removed class_name from autoload scripts (Godot limitation: class_name
         conflicts with autoload singleton name).
Spec updated: yes — docs/agent_brief.md Tech Stack table updated; project.godot
         autoload list is the canonical registry.

---

## 2026-05-25 — Architecture Overhaul Phase 3: Fix Scene Instantiation

Agent:   Claude Sonnet (Kimi k2.6 / Opencode)
System:  SolarSystem, ShipFactory
Spec:    docs/architecture-overhaul-prompt.md §Phase 3
Problem: SolarSystem.gd used Node3D.new() + set_script() for Star, Planet, Station.
         ShipFactory used .new() for AIController, WarpDrive, and procedural
         shield mesh creation.
Decision: Created Star.tscn, Planet.tscn, Station.tscn, WarpDrive.tscn,
         AIController.tscn, ShieldMesh.gd + ShieldMesh.tscn. Replaced all
         set_script and .new() anti-patterns with preload + instantiate.
         ShipFactory now parents spawned ships to the World node (group "world")
         instead of get_root().
Spec updated: yes — docs/spec/core_spec.md §8 Project Structure should be updated
         (pending agent follow-up).

---

## 2026-05-25 — Architecture Overhaul Phase 4: UI as Scenes

Agent:   Claude Sonnet (Kimi k2.6 / Opencode)
System:  GameOrchestrator, Fleet Command UI
Spec:    docs/architecture-overhaul-prompt.md §Phase 4
Problem: GameOrchestrator._setup_fleet_command() constructed an entire UI layer
         in GDScript with hardcoded pixel anchors and offsets.
Decision: Created FleetCommandLayer.tscn + FleetCommandLayer.gd. Moved all
         fleet subsystem nodes (InputManager, SelectionState, TacticalInputHandler,
         EscortQueue, FormationController, ShipFactory, TacticalUI with ContextMenu
         and EscortPanel) into the scene. Set EscortPanel anchors in scene file.
         Simplified GameOrchestrator._setup_fleet_command() to ~6 lines.
Spec updated: yes — docs/spec/core_spec.md §8 Project Structure should be updated
         (pending agent follow-up).

---

## 2026-05-25 — Architecture Overhaul Phase 5: _process → _physics_process

Agent:   Claude Sonnet (Kimi k2.6 / Opencode)
System:  WeaponComponent, HardpointComponent
Spec:    docs/architecture-overhaul-prompt.md §Phase 5
Problem: WeaponComponent and HardpointComponent ran on _process (display framerate),
         causing timing desync with Ship._physics_process.
Decision: Merged WeaponComponent._process() beam visual updates into
         _physics_process(). HardpointComponent already used _physics_process.
         Default Godot physics tick (60Hz) matches display rate, so beam visuals
         remain smooth.
Spec updated: no — implementation detail with no external behavior change.

---

## 2026-05-25 — Architecture Overhaul Phase 6: JSON → Godot Resources (PENDING)

Agent:   Claude Sonnet (Kimi k2.6 / Opencode)
System:  ContentRegistry, all data consumers
Spec:    docs/architecture-overhaul-prompt.md §Phase 6, docs/spec/core_spec.md §5 §7 §11
Problem:  Spec mandates JSON for all tunable data. JSON requires per-system
          parsing boilerplate, loses type safety, and is invisible to the editor.
          .tres files satisfy all stated requirements (no recompile, text format,
          version-controlled) while adding type safety and editor integration.
Options:
  A. Full migration to .tres — delete all JSON, create Resource classes for
     all data types. ContentRegistry scans for .tres instead of .json.
     Loses external moddability (mods need Godot editor).
  B. Hybrid — internal/config data (.tres): world_config, ai_profiles, factions,
     archetypes, damage_types. Content data (JSON): ships, weapons, modules, effects.
     ContentRegistry parses JSON into typed Resources at startup. Mods still work.
  C. No change — JSON stays everywhere.
Recommendation: B because it eliminates boilerplate for config while preserving
                the modding story for player-facing content, which is the actual
                motivation for JSON.
Status: Awaiting user confirmation before implementing.
Spec updated: pending — will update once option is confirmed.

---

## 2026-05-25 — Architecture Overhaul Phase 6: Complete Resource Migration (.tres)

Agent:   OpenCode (Kimi)
System:  ContentRegistry + all data/content consumers
Spec:    docs/architecture-overhaul-prompt.md § "Phase 6 — Migrate ContentRegistry to typed .tres Resources"
Problem: Option A (full .tres migration) was confirmed. All JSON content and config
         files needed conversion to typed Godot Resources, with all callers updated.
Decision: Migrated all data to .tres:
         - Created 11 Resource class files in core/resources/ (ShipDefinition,
           WeaponDefinition, ModuleDefinition, EffectDefinition, AIProfile,
           FactionData, DamageTypeData, WorldConfig, FormationData, SystemData,
           SolarSystemArchetype)
         - Converted all content/ and data/ JSON files to .tres via Python script
         - Updated ContentRegistry.gd to scan .tres and return typed Resources
         - Replaced all Dictionary parameter types with typed Resources in
           ShipFactory, WeaponComponent, AIController, VFX classes, FormationController,
           and all test files
         - Migrated all direct JSON loaders (GameCamera, ChunkStreamer,
           GameOrchestrator, OriginShifter, WarpDrive, StarField, GalaxyContainer,
           GalaxyStar, SolarSystemGenerator, FormationController, test files) to
           ResourceLoader.load("res://.../*.tres")
         - Fixed FleetCommandLayer.tscn node types (PopupMenu, PanelContainer)
         - Deleted all 35 JSON source files from content/ and data/
         - Added missing properties (warp, generation, belt, color) to Resource
           classes where conversion script had dropped them
         Verified: WeaponTest.tscn and Main.tscn both run headless with zero errors.
         All 11 new Resource classes registered as global classes.
Spec updated: yes — architecture-overhaul-prompt.md Phase 6 marked complete.


---

## 2026-05-30 — Galaxy map opens into focused orbit on the current system

Agent:   Claude Opus (Claude Code)
System:  Galaxy Map (GameCamera / GalaxyContainer)
Spec:    docs/spec/system-galaxy_map/system-galaxy_map.md §4, §10
Problem: Opening the galaxy map from pilot mode dropped the player into a free-flight
         "cluster zoom-out" view. The focused-orbit mode (spec §10) already existed for
         star selection but was never the entry state, and the recent "galaxy stays put"
         transition left GalaxyContainer at the camera's pilot position — so focused
         orbit (which assumes container-local == world space) would have orbited empty
         space.
Decision: Map entry now enters focused orbit on StarField.current_system immediately.
         - _start_enter_galaxy_map() tweens GalaxyContainer to the world origin and
           tweens the camera to focus_default_distance from the current system's star
           (focus_pos = current_system.galaxy_position / galaxy_scale), oriented to look
           at it. Falls back to free flight only if current_system is null.
         - _finish_enter_galaxy_map() pins the container to origin and calls
           _focus_on_star(current_system) so the per-frame focused update takes over.
         - Added shared _orbit_offset(yaw, pitch, distance) helper used by both the
           entry transition and _process_focused so camera placement is identical at
           handoff (no pop). Factored the default focus pitch into the
           FOCUS_DEFAULT_PITCH_DEG constant.
         - GalaxyContainer._sync_mesh_nodes now applies the selection highlight when a
           mesh node spawns for the already-selected star (the focused current system).
         Esc still drops to free flight; exit transition unchanged (camera tweens back
         to pilot, solar system re-shows, container follows camera). Star selection by
         raycast against GalaxyStar collision was already functional and is retained.
         Changes confined to GameCamera.gd and GalaxyContainer.gd. Verified: Main.tscn
         boots headless with no GDScript parse/script errors.
Spec updated: yes — §4 gained a "Map entry state" note; §10 documents the entry
         focus, the look-at-every-frame invariant, and the shared offset computation.

### 2026-05-30 — Scene camera via SubViewport; star reworked to corona + wall of fire

**Context.** The solar-system spec §4 described the planet/backdrop render pass as two
cameras on one rig in one viewport, with the gameplay camera in a "depth-clear-only"
mode that resets depth but preserves the scene camera's color. Godot 4 has no such
`Camera3D` mode, and a `Viewport` renders only one current camera — so the mechanism as
written is not buildable. Separately, the spec §3 star used a `QuadMesh` + analytic SDF
sphere shader (`solar_star_sdf.gdshader`) that never rendered reliably for the user.

**[DEVIATION] Compositing.** Spec: `system-solar_system.md` §4. The depth-clear-only
single-viewport pass cannot be implemented in Godot. Resolved (user chose SubViewport):
the backdrop renders into a dedicated `SubViewport` (the *celestial viewport*) that
shares the main `World3D`; its *scene camera* mirrors the gameplay camera's transform/FOV
each frame; the SubViewport texture is composited behind the gameplay render with the
main viewport background transparent. Cull masks: gameplay camera Layer 1, scene camera
Layer 2. Ownership of the pass moved to the Camera system spec.

**Decision — star representation.** The SDF/sphere star body is abandoned. The in-system
star is now (1) an `OmniLight3D` + a camera-facing **additive corona-haze billboard**
(baked radial-gradient texture, no analytic shader) far below the plane on Layer 2, as a
landmark; and (2) a **wall of fire** at the exclusion radius on Layer 1 as the danger
boundary. The fire wall replaces the flat red ring disc. It is visual-only/non-colliding;
exclusion damage and entry/exit signals stay on the existing flat-distance check in
`Star._physics_process`, whose per-ship distance also drives the wall's proximity-based
ignite intensity. New shader: `gameplay/world/star_fire_wall.gdshader`. Fire colors,
scroll speed, wall height, and ignite distance are `StarTypeResource` tunables.

**Files (planned).** `gameplay/camera/GameCamera.gd`, `Main.tscn`, `gameplay/world/Star.gd`,
`gameplay/world/Planet.gd`, `gameplay/world/star_fire_wall.gdshader`.

**Spec updated:** yes — `system-solar_system.md` §3, §4, §5, §6.3, §10, §12 and
`system-camera.md` (new Scene / Backdrop Camera section, §10). Code implementation in
progress this session.

---

---

## 2026-05-30 — Galaxy map enter transition: fix 180° camera swing + moving-target misalignment

Agent:   Claude Opus (Claude Code)
System:  Galaxy Map (GameCamera / GalaxyContainer)
Spec:    docs/spec/system-galaxy_map/system-galaxy_map.md §4, §10
Problem: Zooming out into the galaxy map swung the camera wildly ~180° and the
         current system looked misaligned. Two causes, same root: (1) the enter
         transition tweened rotation_degrees (Euler) from the pilot orientation
         (yaw 0) to the focused-orbit orientation, whose yaw is ~180° because the
         orbit offset is built from Vector3.FORWARD (−Z) — linear Euler interp
         across that gap is the swing; (2) it simultaneously tweened
         GalaxyContainer to the world origin, so the star's world position moved
         during the flight while the camera aimed at its final position.
Decision: "Galaxy stays put" model. The container freezes where it detaches (no
         longer pinned to origin); focus/orbit resolve true world positions.
         - GalaxyContainer.get_star_world_position() now returns to_global(scaled)
           instead of the raw local scaled position.
         - _update_star_populations() queries with to_local(camera) so free flight
           works with the container parked off-origin.
         - _start_enter_galaxy_map() no longer tweens the container; it freezes it,
           computes the star's fixed world position, and drives the camera with a
           single tween_method that lerps position and slerps the rotation
           quaternion (shortest arc) toward a fixed look-at target. No Euler wrap.
         - _finish_enter_galaxy_map() no longer snaps the container to origin.
         - Exit now drifts the container to the camera's final pilot position in
           parallel with the camera tween; _follow_camera is re-enabled in
           _finish_exit_galaxy_map (container already aligned → no snap). The
           immediate _follow_camera=true was removed from GalaxyContainer's exit
           handler so _process can't snap mid-transition. _unfocus() skips its
           camera reposition while _is_transitioning.
         Changes confined to GameCamera.gd and GalaxyContainer.gd. Verified:
         Main.tscn boots headless with no GDScript parse/script errors.
Spec updated: yes — §4 entry-state note rewritten (galaxy stays put, quaternion
         slerp rationale, exit drift); §10 unchanged in intent.

---

## 2026-05-31 — Star visual-effect enhancement: corona, fire wall, embers

Agent:   Claude Opus (Claude Code)
System:  Solar System — Star visual (Star.gd, star_corona.gdshader, star_fire_wall.gdshader)
Spec:    docs/spec/system-solar_system/system-solar_system.md §2, §3, §5, §6.3, §10, §12
Problem: The star rework (corona haze + proximity wall of fire, SDF removed) was
         implemented but visually plain and unverified. The corona was a single
         flat radial falloff; the fire wall was straight scrolling noise; and the
         ember GPUParticles3D that §4's Layer-1 table already reserves had never
         been built.
Decision: Enhanced the three star visual effects, staying within the existing
         data-driven, "robust by construction" approach (no analytic geometry):
         - star_corona.gdshader: layered tight bright core + broad soft halo,
           with the halo rim modulated by an animated seamless-noise field
           (polar-sampled swirling flares) and a gentle brightness pulse. New
           uniforms: corona_noise, core/halo falloff + strength, flare_amount,
           swirl_speed, pulse_speed/depth.
         - star_fire_wall.gdshader: domain-warped dual-octave flame field, a
           white-hot base core (new color_core uniform), and a subtle noise
           flicker. Unchanged proximity `intensity` contract.
         - Star.gd: added a FireEmbers GPUParticles3D — ring emission at the
           exclusion radius (Y=0, Layer 1), local_coords so it rides origin
           shifts, rising + fading via a hot→cool color_ramp, soft procedurally
           generated additive spark sprite. Emission is gated by the same
           per-ship proximity value that drives the wall: emitting toggles above
           a small threshold and amount_ratio thins the ring with distance.
           Refactored _make_fire_noise into shared _make_fbm_noise(frequency)
           (now fBm, 4 octaves) and added _make_spark_texture().
         New data-driven tunables (read from the star manifest dict with
         defaults, consistent with the existing fire-wall tunables; documented on
         StarTypeResource): ember_count, ember_lifetime, ember_rise, ember_size.
         Also corrected the stale §2 scene tree (it still showed the removed SDF
         billboard, ExclusionRingMesh disc, and ExclusionArea — the exclusion
         zone is a flat-distance check, not an Area3D). All star visual effects
         remain visual-only and non-colliding.
         Verification note: headless `--check-only` could not complete (it hangs
         while an editor instance holds the import lock); relied on the IDE's
         live GDScript diagnostics, which were clean after all edits. Still needs
         in-editor visual verification, same as the prior star-rework entry.
Spec updated: yes — §2 (Star scene tree), §3 (corona description), §5 (ember
         tunables on StarTypeResource), §6.3 (embers + warped wall), §10 (Star.gd
         description), §12 (ember success criteria).

---

## 2026-06-01 — Effects System migration: atoms + compositor replace Combat VFX

Agent:   Claude Opus (Claude Code)
System:  Effects (EffectsService, atom/composite Resources) — supersedes Combat VFX
Spec:    docs/spec/system-vfx/system-effects.md (full)
Problem: The new system-effects.md spec supersedes the rigid type-keyed Combat VFX
         subsystem (EffectDefinition + VFXManager branching on `type` + ad-hoc
         explosion `layers` sequencer + GPUParticles3D-only EffectPool). User
         directed a full migration this session with placeholder materials.
Decision: Implemented the full atom + compositor architecture.
         - New Resource layer core/resources/effects/: AtomResource (base;
           make_node() + `sustained`), ParticleAtomResource, MeshAtomResource,
           LightAtomResource, DecalAtomResource (reserved — make_node()→null),
           CompositeLayerResource, EffectResource.
         - New runtime gameplay/effects/: EffectsService (autoload; compositor +
           pools + bus subscriber), generalized EffectPool (ring buffer over atom
           nodes), ParticleAtomNode/MeshAtomNode/LightAtomNode sharing a duck-typed
           play(xform,scale,params)/stop()/is_alive()/is_sustained() interface so
           the compositor never branches on atom type, EffectsUtils (Y→Z mesh
           correction), rewritten MuzzleFlashPlayer (thin adapter → EffectsService),
           BeamRenderer (per-frame local; reads beam color from the composite's
           MeshAtom), ShieldEffectPlayer (drives shield_ripple shader), new
           EnginePlumePlayer (sustained).
         - Compositor: one-shot fire-and-forget; sustained returns a handle;
           per-layer delay/scale/offset with Y=0 enforced; pooled atoms by atom_id,
           inline/unpooled atoms via transient nodes reclaimed periodically.
         - Content regenerated by tools/generate_effects_content.gd (headless
           ResourceSaver): 12 atoms + 17 composites, placeholder materials. Folder
           layout content/effects/{atoms/<id>/atom.tres, composites/<id>/effect.tres}.
         - Wiring: project.godot autoload VFXManager→EffectsService; GameBootstrap
           metrics → EffectsService.{pool_build,pool_reclaim,composite_spawn,
           active_atoms,active_sustained}; ContentRegistry scans atoms/+composites/
           with get_atom()/get_composite(); GameEventBus gains effect_requested;
           ShieldMesh.tscn script path → gameplay/effects/. ShipFactory/WeaponComponent
           unchanged (players keep class_name + call contract).
         - Retired: VFXManager.gd, EffectPool.gd(old), the three old players,
           EffectDefinition.gd, all legacy content/effects/*/effect.tres, gameplay/vfx/.
         Deviations/adaptations (documented in spec): (1) effect references are
         string ids resolved via ContentRegistry, not embedded EffectResource
         sub-resources — matches the existing effects/assets Dictionary convention;
         (2) appearance is placeholder StandardMaterial3D/.gdshader pending a
         VisualShader art pass (§12); (3) DecalAtom reserved, not built. Follow-ups
         shipped-but-inert (parity-preserving, flagged): engine plume (no EngineEmpty
         markers / ThrusterComponent caller), projectile trails (disabled atoms; need
         ProjectileManager attachment), warp field (no ship opts in). CameraEffects
         screen-space companion out of scope (camera spec notes the contract).
         Also fixed a latent bug in star_corona.gdshader (redefined the built-in
         shader constant TAU → SHADER ERROR) surfaced by the boot test.
         Verified: headless --import rebuilt the global class cache (old gameplay/vfx
         paths were stale after the file moves); content generator run + Main.tscn
         headless boot are clean — ContentRegistry loads 12 atoms + 17 composites,
         EffectsService builds 5 pools, no script/parse/shader errors; dead-reference
         grep for VFXManager/EffectDefinition/gameplay/vfx is empty. Still needs an
         in-editor visual pass (WeaponTest/CombatTest/PilotLoopTest).
Spec updated: yes — system-effects.md (§4 string-id note + filenames/placeholder
         note, §10 migration-status & follow-ups), system-combat_vfx.md (superseded
         header), system-camera.md (CameraEffects contract note), SIGNAL_CATALOG.md
         + system-game_event_bus.md (effect_requested + listener updates to
         EffectsService/ShieldEffectPlayer), SYSTEMS.md (step 17 row), agent_brief.md.

## 2026-06-01 — Fix: DamageResolver never in tree (no weapon damage resolved)

Agent:   Claude Opus (Claude Code)
System:  Weapons / Damage Resolution
Spec:    docs/spec/system-weapons/phase-damage_resolution.md
Problem: User reported asteroids not taking damage. Audit of every GameEventBus
         signal (emitter ↔ subscriber map) found the root cause: `DamageResolver`
         is the ONLY subscriber to `projectile_impact`, but it was never
         instantiated — not an autoload, not in any .tscn, never `.new()`'d. So
         the projectile/hitscan/guided pipeline emitted `projectile_impact` into
         the void and `apply_damage()` was never called for ANY target (ships,
         asteroids, hardpoints, shields). Asteroids surfaced it because their only
         damage path is this pipeline (ships also receive star-proximity damage via
         Star.gd, masking the bug). Asteroid.apply_damage() and the C# raycast hit
         detection were both already correct — purely a wiring gap.
Fix:     Registered DamageResolver as an autoload in project.godot, after
         ContentRegistry (dependency) and ProjectileManager (producer). The spec
         already sanctioned "autoload or child node under a World manager"; chose
         autoload since it is global, stateless, and depends only on autoloads.
Audit notes (not bugs, left as-is):
         - `weapon_fired` has no bus subscriber by design — VFX spec routes muzzle
           flashes via direct local calls, not the bus.
         - Announcement-only signals with no current consumer (ai_state_changed,
           ai_target_acquired/lost, hull_critical, hardpoint_state_changed/destroyed,
           warp_interrupted, galactic_map_toggled, tactical_selection_changed,
           exclusion_zone_entered/exited, chunk_unloaded, shield_depleted,
           power_depleted) — fire-and-forget / future-HUD hooks, not invented here.
         - `explosion_triggered` (asteroid death + guided blast) has no subscriber,
           so destroyed asteroids show no blast VFX. Deferred: the content/effects/*
           set is deleted on this branch (VFX mid-rewrite), so wiring an explosion
           effect id has nothing to resolve yet. Flagged for the effects pass.
Verified: pending in-editor run (CombatTest / PilotLoopTest) — see below.
Spec updated: yes — phase-damage_resolution.md (autoload decision + sole-subscriber
         warning); CLAUDE.md autoload list (added DamageResolver, corrected stale
         VFXManager → EffectsService).

## 2026-06-01 — Fix: asteroid destruction had no explosion VFX

Agent:   Claude Opus (Claude Code)
System:  World (Asteroid) / Effects
Spec:    docs/spec/system-game_event_bus/system-game_event_bus.md (explosion_triggered note)
Problem: `Asteroid._destroy()` emitted only `explosion_triggered`, which has no VFX
         consumer, so destroyed asteroids produced no blast visual. (The prior log
         entry deferred this assuming effects were deleted — incorrect: the new
         atom/composite system has explosion_small/medium/large composites under
         content/effects/composites/.)
Decision: Did NOT make EffectsService consume `explosion_triggered` directly —
         GuidedProjectilePool emits both `explosion_triggered` and `missile_detonated`,
         so a VFX consumer on the broadcast would double-spawn for missiles. Instead,
         asteroid now emits a dedicated VFX request `effect_requested("explosion_<tier>",
         pos, {})` (consumed by EffectsService), mirroring how missiles use
         `missile_detonated`. `explosion_triggered` stays a pure broadcast for future
         audio / physics-impulse consumers. size_tier (small/medium/large) maps 1:1 to
         the explosion composites; unknown tiers fall back to explosion_medium.
Verified: headless --import clean; Main.tscn boot loads 17 composites, EffectsService
         builds pools, no errors. Live blast spawn still needs a desktop combat run
         (destroy an asteroid) — can't fire weapons headless.
Spec updated: yes — system-game_event_bus.md (explosion_triggered: VFX decoupled note +
         emitter/consumer table). effect_requested contract already covered "Any system".

## 2026-06-01 — Fix: DamageResolver used stale Dictionary weapon API

Agent:   Claude Opus (Claude Code)
System:  Weapons / Damage Resolution
Spec:    docs/spec/system-weapons/phase-damage_resolution.md
Problem: After wiring DamageResolver into the tree, projectile_impact fired but the
         handler used the pre-overhaul API: `var weapon_data: Dictionary =
         ContentRegistry.get_weapon(weapon_id)`. The JSON→Resource migration changed
         get_weapon() to return a typed WeaponDefinition resource (or null), so the
         assignment to a Dictionary-typed var was a type mismatch. Latent because
         DamageResolver was never in the tree to execute.
Fix:     Typed `weapon_data` as WeaponDefinition, added a null guard, and read
         `stats`/`archetype` as resource properties (stats remains a Dictionary).
Note:    ProjectileManager.cs still calls get_weapon().AsGodotDictionary() (now empty),
         but its proj.Damage is vestigial — DamageResolver recomputes all damage from
         weapon_id, so C# damage of 0 is harmless. Dead C# weapon-cache code flagged
         for a later cleanup, out of scope here.
Unrelated: A `rendering_light_culler.cpp @ prepare_camera()` ("!res") engine error was
         observed stamped with the DamageResolver stack frame. That is a rendering-side
         error (likely the new SubViewport scene camera), misattributed to whatever
         GDScript frame was active; it is not produced by the damage code.
Verified: headless --import + Main.tscn boot clean. Live damage numbers still need a
         desktop combat run.
Spec updated: yes — phase-damage_resolution.md algorithm step 1 (typed WeaponDefinition,
         null guard, stats Dictionary access).

## 2026-06-06 — Pilot ↔ Galaxy Map transition: implement modify-and-extend model

Agent:   Claude Opus (Claude Code)
System:  Camera / Galaxy Map (GameCamera, GalaxyContainer, StarBody, GalaxyMapCameraConfig)
Spec:    docs/spec/feature_spec-pilot_galaxy_transition.md (committed 31e4474; refined this session)
Scope:   Implemented the full feature spec. Three pieces:
         1. Pilot-mode container is world-pinned (Option B) so the current system's
            galaxy star sits over the sun at the offset point (0, pilot_offset_distance, 0),
            oriented by a deterministic per-system visual tilt (seeded by current_system.id).
         2. Map mode: camera fixed straight-down; player drags (LMB), yaws (RMB about the
            screen-centre axis), and scroll-zooms the GalaxyContainer, with exp-decay
            momentum on translation + rotation. Replaces the dormant focus-orbit/free-flight.
         3. Transition extends the existing ascent: container rides the camera up by
            per-step delta (no snap/pop), sun↔galaxy-star crossfade in the first/last
            crossfade_duration, handoff at the top via activate_map_rendering().
Design:  - GalaxyContainer state machine PILOT_LOCK / TRANSITION / MAP_FREE replaces the
           bare _follow_camera bool; GameCamera drives the transform only in TRANSITION.
         - StarBody.set_fade_alpha() owns the corona/light/fire-wall fade — no other
           system pokes its shaders. GameCamera fades via the "stars" group (no SolarSystem
           coupling). Per-system tilt derived from id only (no cross-system reference).
         - Crossfade folded into the single ascent/descent tween (no extra timers).
         - CurrentSystemMarker.tscn: emissive ring on layer 1, alpha-driven (0 in pilot).
         - Reused galactic_map_toggled(open) for the UI; no new signals, no reparenting,
           no new autoloads. galaxy_entry_height / galaxy_transition_duration reused.
Deviations from the committed spec (resolved + spec updated this session, Living Spec):
         A. Exit (§12 step 5): "ride container by camera delta" → interpolate container
            from its current MAP_FREE pose to get_pilot_lock_transform() over the descent.
            Reason: after navigation the field can be anywhere; a delta-ride lands off-pose
            and pops when PILOT_LOCK resumes. interpolate_with() guarantees no-pop reassembly
            (the spec's own success criterion). Camera tween unchanged; container rides down.
         B. Ascent orientation (§10): "held, snap straight-down at top" → slerp to
            straight-down across the ascent. Reason: a ~45° view-rotation snap at altitude
            violates §1 "continuous, no hard cuts." Position still rises straight up.
         C. §15 config target is data/galaxy_camera_config.tres (the resource
            world_config.tres references as galaxy_camera), not world_config.tres itself.
Config:  New GalaxyMapCameraConfig fields (defaults in galaxy_camera_config.tres):
         pilot_offset_distance 50, system_tilt_max_degrees 20, crossfade_duration 0.6,
         container_drag_speed 1.0, container_rotation_speed 0.005, container_zoom_speed 0.1,
         container_zoom_min 50, container_zoom_max 10000, container_drag_damping 4.0.
         Old free-flight/focus fields on GalaxyMapCameraConfig left in place (§13) — no
         longer read by GameCamera, retained to avoid churn / breaking the .tres.
Deferred: Selection/warp (§13). _try_select_or_focus / _try_warp_select kept but inert
         (not wired into the new navigation); a follow-up spec must define warp-target
         picking under the fixed-camera / movable-container model.
Verified: Live editor (PID 7236) reparsed all changed scripts — find_symbols clean on
         GameCamera + GalaxyContainer; no editor LSP errors for any modified file (the two
         editor errors are pre-existing test/ files: StarSystemTest.gd, ShipPhysicsTest.gd,
         both unrelated). Could NOT run --check-only (hangs on the open editor lock — see
         memory note). All visual behaviour (parallax feel, tilt, crossfade seam, marker
         orientation, drag/zoom signs, no-pop on 10× open/close) NEEDS a desktop run.
Spec updated: yes — feature_spec-pilot_galaxy_transition.md §3 table, §10 ascent, §12 step 5,
         §15 file table.

### 2026-06-06 (addendum) — Galaxy field must render on the backdrop layer (layer 2)

Symptom: after the transition rework, pilot mode showed a black background (no star
billboards); planets + ship rendered fine.
Root cause: the gameplay camera has far = 4000 (Main.tscn, near = 0.5, no far set).
The old code centred the billboard field on the camera every frame, so layer 1 +
far 4000 worked. The new world-pinned pilot field (§6) sits over the sun at world
origin; the player spawns at (0, 0, 5000), so the field is ~5145 units away — beyond
the 4000 far plane → clipped to black. Confirmed via game_eval: cam_far 4000,
dist_cam_to_current_star 5145, scene_cam_far 2e6, 80000 billboards on layer 1.
Fix: render the galaxy field on layer 2 (the backdrop layer the scene camera draws
with far 2e6). Changed GalaxyBillboardField, CurrentSystemMarker.tscn, and
GalaxyStar mesh to layers = 1<<1. Selection still uses the Area3D physics
collision_layer (1). This is also semantically correct (distant star field = backdrop)
and aligns the sun↔star crossfade (the sun corona is already layer 2). Verified live
(set bf.layers=2 via game_eval) and persisted to source. Spec updated: §8, new §15a.

### 2026-06-06 (addendum 2) — World-pin abandoned; pilot = follow-camera + tilt

Symptom: even after moving billboards to layer 2, pilot mode stayed black.
Investigation (game_eval, ship spawned at (0,0,5000)):
- Billboard shader pins depth to the far plane, so the far plane was NEVER clipping
  them (the layer-2 change was based on a wrong assumption).
- World-pinned field = a compact clump over the sun at the origin; from 5000 units away
  it projects OFF-SCREEN: 0 of 1600 sampled billboards inside the 1920x1080 viewport.
- Forcing the field to follow the camera live: nearest star 4407 -> 40 units, stars
  on-screen. Confirmed the field must follow the camera (it's an infinite skybox).
Decision (user-confirmed via question): abandon world-pinned Option B. Pilot mode =
follow-camera skybox + per-system tilt: global_transform = Transform3D(tilt, cam_pos).
Consequences / changes:
- GalaxyContainer._pilot_lock_transform() -> Transform3D(tilt, camera.global_position);
  added pin_to_camera(); removed ride_camera_delta() and _hide_current_star_billboard().
- Crossfade simplified: set_current_star_crossfade() now fades ONLY the marker (the
  current star is no longer coincident with the sun); the sun still fades via
  set_fade_alpha. Current-star billboard stays visible (part of the backdrop).
- Enter ascent: pin_to_camera() each step (not delta-ride). Exit descent: interpolate
  c_from -> get_pilot_lock_transform() read live each frame (re-converges on the
  follow pose, no pop after MAP_FREE navigation).
- Layers: billboards back to layer 1 (additive + depth-pinned -> bright, never clipped;
  the backdrop subviewport would dim them). Marker + close-detail GalaxyStar meshes stay
  layer 2 (non-depth-pinned geometry, must be seen by the far=2e6 scene camera in map
  mode at Y=500000). pilot_offset_distance config is now vestigial.
- Tilt bug: the starting system fires system_loaded, not system_transition_complete, so
  the initial tilt was never recomputed (stayed identity). Connected system_loaded to
  the same handler. Verified non-identity tilt at runtime.
Verified (game_eval, live): state PILOT_LOCK, container follows camera, ~650 billboards
  on-screen, min_dist ~40, tilt non-identity, marker present, billboards on layer 1.
  Visual polish (tilt magnitude, crossfade feel, map-mode look) still needs eyeballing.
Spec updated: yes — feature_spec-pilot_galaxy_transition.md §3, §4, §6, §7, §9, §10, §12, §15a.

### 2026-06-06 (addendum 3) — Anchor field on current system (camera-XZ) + transition tuning in config

User feedback: with pure follow-camera, the map opened on the GALAXY CENTER, not the
current system (current system sits ~170 local units off-origin; sol_start at local
(150,4,80)), and the current system's star didn't read at center.
Decision: anchor the field on the current system's star, fixed to the CAMERA's XZ, a tiny
distance (pilot_offset_distance) above the play plane along the tilted up-axis:
  cam_xz = (cam.x, 0, cam.z)
  container = Transform3D(tilt, cam_xz + tilt*(Vector3(0,pilot_offset,0) - current_star_local))
Effects (verified via game_eval):
- Pilot: current galaxy star at the camera's XZ, Y≈50 (just above the play plane), billboard
  hidden (sun stands in), field still a visible backdrop (~5850 billboards on-screen).
- Map: straight-up ascent leaves the camera directly above the current system → map opens
  CENTRED on it (current star 0.25 px from screen centre), billboard + marker shown.
- Crossfade restored to coincident sun↔galaxy-star: set_current_star_crossfade now fades the
  current billboard AND the marker; the sun fades via set_fade_alpha. Coincident when near the
  sun (camera-XZ anchor → approximate when far; world-XZ would be exact but reintroduces the
  off-screen world-pin failure — rejected).
- pilot_offset_distance is no longer vestigial; it's the play-plane offset.
Transition tuning consolidated into GalaxyMapCameraConfig (galaxy_camera_config.tres) per user
request ("create fields so I can tune the transition speed and that fade"):
- transition_duration (2.5, ascent/descent speed) — repurposed the dead 0.8 field; removed the
  dead transition_bodies_fade_fraction. GameCamera now reads _transition_duration from config;
  removed the GameCamera.galaxy_transition_duration @export (single source of truth).
- crossfade_duration (0.6) stays in config.
Open refinement (NOT built, flagged to user): the field stays at the play plane through the
ascent for crossfade coincidence, so at handoff it parks ~galaxy_entry_height below the camera.
Depth-pinned billboards still render full-size, but the marker ring / close-detail meshes read
tiny until the player zooms in. Candidate follow-up: raise the field to a tunable map
view-distance below the camera after the crossfade window.
Spec updated: yes — feature_spec-pilot_galaxy_transition.md §4, §6, §10.

### 2026-06-06 (addendum 4) — Bind the skybox to the camera on all axes (incl. Y)

User feedback: stars drifted when zooming in system mode — binding only the camera XZ left
the field at a fixed Y, so changing camera height (zoom) parallaxed the backdrop.
Fix: full camera-bound skybox. _pilot_lock_transform now follows the FULL camera position:
  anchor = tilt * (current_star_local + Vector3(0, pilot_offset_distance, 0))
  container = Transform3D(tilt, camera.global_position - anchor)
The current star is anchored pilot_offset_distance directly BELOW the camera (along the
tilted up-axis) instead of at a fixed play-plane Y.
Bonus: this also resolves the addendum-3 "marker tiny at handoff" refinement — the field now
rides up with the camera, so the current star/marker stay a constant close distance below the
map camera instead of parking ~galaxy_entry_height below it.
Tradeoff: the crossfade is now screen-coincident (star below camera projects to centre, same
as the sun when the camera is above it), not 3D-coincident. Cosmetic fade, reads fine.
Verified (game_eval): billboard screen position identical at camera Y=200 vs Y=480 (0 px
drift); current star stays 49.95 below the camera at both heights; map still opens centred
(0.25 px) with marker close.
Spec updated: yes — feature_spec-pilot_galaxy_transition.md §6, §10.

## 2026-11-24 — Revision plan: instanced locations + integrated server
Agent:    Claude Opus 5.5 (Claude Code)
System:   World (SolarSystem, ChunkStreamer, OriginShifter, WarpDrive, GameOrchestrator), GameEventBus, all autoloads, input, netcode (new)
Spec:     core_spec.md §2, §5, §7; system-chunk_streamer; system-solar_system; new system-locations, system-netcode
Problem:  User wants a large revision: systems split into warp-to locations with no chunk streaming, plus a path to multiplayer.
Decision: Plan written in docs/plan/revision_plan.md. Locked: (D1) systems are sets of instanced locations; only occupied
          locations simulate. (D2) ChunkStreamer, OriginShifter and the Vector2i chunk-grid rule are removed. (D3) integrated
          server from day one via OfflineMultiplayerPeer. (D4) hosted sessions first; dedicated server later from the same code.
          (D5) authority Option A: the host simulates every occupied location, each in its own physics space (SubViewport
          own_world_3d — prototype-verify). (D6) server authority; own-ship prediction later. (D7) projectiles replicate as
          fire events. (D8) budget 1000 physics entities / 250 active ships per location, to be measured in P7.
          GameEventBus is split into a global bus and a per-instance LocationEventBus (amends core_spec §5).
          Out of scope: persistent universe, distributed authority, host migration, SpacetimeDB.
Spec updated: pending — P1 writes the spec changes before any code (spec-before-code).

## 2026-11-24 — DamageResolver reads damage type data; single ship_destroyed per death
Agent:    Claude Opus 5.5 (Claude Code)
System:   Weapons (DamageResolver)
Spec:     system-weapons_and_projectiles.md §10, §11
Problem:  DamageResolver hardcoded vs_shields / vs_hull values that differed from data/damage_types/*.tres and the §11 table
          (ballistic 0.6/1.2 in code vs 0.4/1.5 in spec). Multiple impacts in one frame on a dying ship emitted ship_destroyed
          more than once.
Decision: Read multipliers through ContentRegistry.get_damage_type() (missile_* → missile). Skip targets queued for deletion.
          Behavior now matches the spec; combat balance shifts accordingly. Shield bleed-through formula left as spec'd and
          raised as decision N-01 in docs/plan/audit_findings.md.
Spec updated: no — code now conforms to the existing spec.

## 2026-11-24 — Metric fixes: AIController.active_count produced, StarField.system_count
Agent:    Claude Opus 5.5 (Claude Code)
System:   PerformanceMonitor consumers (GameBootstrap, PerformanceOverlay), AIController
Spec:     core_spec.md §7
Problem:  AIController.active_count was canonical but never written. GameBootstrap and PerformanceOverlay read
          StarField.star_count, but StarField writes StarField.system_count.
Decision: AIController keeps a static count of non-player controllers and writes the metric. Consumers read
          StarField.system_count. Added StarField.system_count to the §7 canonical table.
Spec updated: yes — core_spec.md §7.

## 2026-11-24 — Audit decisions N-01 to N-17 approved
Agent:    Claude Opus 5.5 (Claude Code)
System:   Weapons (damage), World (locations, warp), GameEventBus, PerformanceMonitor, ContentRegistry, input, fleet command
Spec:     docs/plan/audit_findings.md "Needs Decision"; docs/plan/revision_plan.md
Problem:  The plan audit listed 17 items that needed a user decision, plus the F-01 damage-multiplier balance change.
Decision: The user approved every recommendation. F-01: keep data-driven damage multipliers (balance follows the spec).
          N-01 B: no shield bleed-through. N-02 A: 15–20 km location radius, soft push-back. N-03 B: warp time scales
          with system-map distance (5–30 s, capped). N-04 A: empty locations sleep N minutes (world_config), then free.
          N-05 A: static planets. N-06 A: delete the 10 dead signals, keep the docking group. N-07 A: two projectile
          count metrics (P4). N-08 A: emit player_ship_changed after add_child (P2). N-09 A: test an export, then use
          ResourceLoader.exists() and strip .remap. N-10 C for remote ships / A for the HUD. N-11: move literals to
          GameplayBalance / ship stats (P2). N-12: no fix (P3 replaces the code). N-13: one client mode owner (P2).
          N-14: per-player fleet data in PlayerRecord (P5). N-15 B: batched AI manager, instrumented once. N-16: route
          orders by net_id with an ownership check (P5). N-17: delete All Space.csproj.old.1; user decides on .blend files.
Spec updated: pending — P1 writes the spec text for N-01 to N-06; later items are written in the spec step of their phase.

## 2026-11-24 — Revision P0: housekeeping and upgrade
Agent:    Claude Opus 5.5 (Claude Code)
System:   Build (All Space.csproj), editor addons, test scenes
Spec:     docs/plan/revision_plan.md §7, §8 P0
Problem:  P0 of the revision plan: retarget .NET, update addons, remove stray files, re-check Godot 4.8.
Decision: TargetFramework net8.0 → net10.0 (.NET 8 support ended; SDK 10.0.301 and runtime 10.0.9 installed). The Android
          line stays net9.0 (Godot template). `dotnet build` and Godot `--build-solutions` pass with 0 errors.
          addons/godot_dotnet_mcp 1.1.2 → 1.3.0 (local tree was unmodified upstream 1.1.2; replaced whole; minor release,
          same Godot 4.6+ target). addons/godot_ai stays 2.6.1: latest is 4.4.2, a breaking line that needs an in-editor
          Update click (2.6.1 → last v3 → v4), restarts Godot and rewrites MCP client configs. Left for the user.
          Godot 4.8 is still 4.8-beta4 (2026-11-18); stay on 4.7.2 stable.
          Deleted the ignored `All Space.csproj.old.1` (N-17). The tracked `All Space.csproj.old` was not in N-17; kept.
          Fixed two stale test scenes: ShipPhysicsTest assigned a Dictionary to AIController.profile (AIProfile) — parse
          error; ShipFactoryTest spawned unknown variant 'corvette_patrol_heavy' → 'axum_fighter_patrol'.
          N-09 export check not run: no export templates are installed and the project has no export_presets.cfg.
Known:    Every headless run aborts at exit (`recursive_mutex lock failed`, exit 134). Same with net8.0, so it is not caused
          by the retarget. PilotLoopTest and CombatTest log "!is_inside_tree" from GameCamera/ChunkStreamer at the first
          frame (N-08; fixed in P2 / deleted in P3).
Spec updated: no — build and tooling only.

## 2026-11-24 — Revision P1: specs for locations, warp, netcode, isolation, command input
Agent:    Claude Opus 5.5 (Claude Code)
System:   GameEventBus, World (locations, warp), netcode (new), input, weapons (damage), PerformanceMonitor
Spec:     core_spec.md §1, §2, §3 (rules 2, 12–14), §5.1, §6, §7, §8, §9; system-game_event_bus.md (Bus Scope);
          SIGNAL_CATALOG.md; phase-damage_resolution.md; new system-locations/system-locations.md,
          system-locations/system-warp_transition.md, system-netcode/system-netcode.md,
          system-netcode/system-instance_isolation.md, system-netcode/system-command_input.md;
          superseded notes in system-chunk_streamer.md and system-solar_system.md; SYSTEMS.md; system-performance_monitor.md
Problem:  P1 of the revision plan: write the specs before any P2+ code (spec-before-code).
Decision: Bus scoping: per-instance LocationEventBus + global GameEventBus; client InstanceRelay mirrors shown-instance
          signals onto GameEventBus with the same names (client systems keep their connections); client requests that
          name ships go through a server RequestRouter with an ownership check. Every signal has a scope and a fate.
          N-06: delete beam_fired, projectile_spawned, power_depleted, star_exclusion_entered, system_transition_started
          in P4; keep the docking/station group. Chunk, origin-shift, system-load, exclusion-zone and plotted-warp signals
          are deleted in P3. New signals: system_map_toggled, request_warp, warp_request_rejected, warp_transition_started,
          shown_location_changed, location_boundary_warning, session_started/ended, peer_joined/left.
          Vector2i chunk-grid exception removed (core_spec §2). New rules 12–14: server authority, no gameplay Input
          reads, instance isolation. New metrics LocationManager.* and Net.*; N-07 split projectile counts.
          N-01 written into phase-damage_resolution.md (no bleed-through). N-02..N-05 written into the locations and
          warp specs (17.5 km default radius in 15–20 km clamp with soft push band; travel 5–30 s by map distance;
          sleep 300 s then free; static planets). WarpDrive states become IDLE / CHARGING / IN_TRANSIT.
Open:     Q1 — do escort-queue ships warp with their owner (system-warp_transition.md §5)? Proposed yes; needs the user.
          CLAUDE.md still states the old Vector2i rule and "GameEventBus signals only"; agents may not edit CLAUDE.md.
          The user must update those two lines.
Spec updated: yes — specs only. Code task pending: DamageResolver.gd still uses the bleed-through formula (N-01);
          change it in the next code phase that touches damage (P2 or earlier on request).

## 2026-11-24 — Q1: escort ships warp with their owner
Agent:    Claude Opus 5.5 (Claude Code)
System:   Warp transition, Fleet Command (EscortQueue)
Spec:     system-locations/system-warp_transition.md §5
Problem:  Open question Q1: what happens to fleet ships when the owner warps to another location.
Decision: Ships in the owner's escort queue within escort_warp_radius at charge completion warp
          with the owner, same travel time, and arrive in formation around the owner's entry point.
          All other fleet ships stay in the old location.
Spec updated: yes

## 2026-11-24 — N-02 revised: 100 km locations, camera hold, ship lost at 110 km
Agent:    Claude Opus 5.5 (Claude Code)
System:   Locations (LocationBoundary), GameCamera, HUD
Spec:     system-locations/system-locations.md §6; system-camera/system-camera.md (Location Boundary Hold)
Problem:  User rejected the soft push-back wall; wants free drift with real consequences.
Decision: Location radius 100 km (default_radius, max_radius). No push-back force. Between radius
          and radius + lost_margin (10 km) the camera holds on the radius circle and the HUD shows
          an edge arrow; the lost camera is the player's severe warning. Past 110 km the ship is
          destroyed through the normal death path with cause "lost" (AI and fleet ships too).
          Float32 precision at 110 km ≈ 1 cm; OriginShifter still removed. P1 specs approved by user.
Spec updated: yes

## 2026-11-24 — P2: command path, mode owner, net_id + EntityRegistry, N-01, N-08, light-culler spam
Agent:    Claude Opus 5.5 (Claude Code, P2 build agent)
System:   Command input, Instance isolation (EntityRegistry), Fleet Command, GameCamera, DamageResolver
Spec:     system-netcode/system-command_input.md §2–§4, §8; system-netcode/system-instance_isolation.md §4.2, §9;
          system-netcode/system-netcode.md §6; system-game_event_bus/system-game_event_bus.md;
          system-tactical_mode/system-fleet_command.md §4; system-ui/system-ui_design.md; system-camera/system-camera.md
Decisions:
  1. DEVIATION (rename only): EntityRegistry.get_node(net_id) is get_entity(net_id). GDScript refuses
     to override Node.get_node() ("function signature doesn't match the parent" + native-override
     warning as error). Options were A: rename the method (chosen, no behavior change) or
     B: make EntityRegistry a non-Node (breaks the spec node tree). Applied without waiting for
     user confirmation because it is a pure rename; flagged for the user.
  2. Registry lookup: static EntityRegistry.of(node) walks up to the ancestor with meta
     "entity_registry"; before P4 it falls back to the current scene (autoloads get the same one).
     Extra kinds star and solar_system until P3.
  3. ShipCommand gains warp_held (P2–P3 only) because WarpDrive read the warp key in _input on a
     server-side node. WarpDrive.set_warp_key() turns edges into the old press/release handling.
     Neutral command keeps the aim point (ship holds heading). Plotted warp now rewrites its
     inputs every tick (the applier writes commands first each tick).
  4. CommandSender holds both halves in P2 (client send + server store/apply, metric
     Net.apply_commands). Order per tick: InputManager −20 builds, CommandSender −10 applies,
     ships/AI 0 override. Command apply pauses while cinematic_active (P2 warp cinematic, deleted P3).
  5. Mode owner (N-13): PlayerState (becomes the local player view in P5). It handles Tab and the
     galaxy-map key, offers request_mode(), and is the only emitter of game_mode_changed.
     GameCamera._close_galaxy_map() now asks the owner, so Escape runs the full exit sequence.
     ModeSwitch only listens (removed its own Tab toggle, which double-emitted in Main.tscn).
  6. NetConfig created early with command_timeout_ticks only (data/net_config.tres, world_config.net).
  7. N-08: ShipFactory emits player_ship_changed (PlayerState.set_active_ship) deferred after the
     deferred add_child. GameCamera no longer reads the "player" group. Ships stay under /root
     (the "world" group never existed).
  8. N-01 code: DamageResolver uses remaining = raw - absorbed / vs_shields (no bleed-through).
  9. Light-culler spam root cause: GameCamera's backdrop SceneCamera copied near 0.05 with far 2e6.
     (far+near)/(far-near) rounds to exactly 1 in float32, the far frustum plane gets a zero
     normal, and RenderingLightCuller::create_frustum_points fails every frame. Fix: own
     backdrop_near export (10). Not a project setting.
Not done in P2: N-11 hardcoded thresholds (not in the P2 task list given to this agent).
Found, not fixed (pre-existing on HEAD, also in ShipFactoryTest without P2 code): intermittent
          per-frame "Parameter uniform_set is null (rendering_device.cpp draw_list_bind_uniform_set)".
          Cause not identified.
Spec updated: yes

## 2026-11-24 — N-11: gameplay thresholds into GameplayBalance
Agent:    Claude Opus 5.5 (Claude Code, P3 build agent)
System:   Ship, GuidedProjectilePool
Spec:     system-game_event_bus/system-game_event_bus.md (hull_critical threshold);
          system-weapons/system-weapons_and_projectiles.md §9 (no-target fallback)
Decision: New GameplayBalance fields hull_critical_fraction (0.25) and missile_fallback_lead_distance (1000),
          read through the existing preload pattern (const _BALANCE = default_balance.tres). hull_critical now
          emits once per downward crossing (the bus spec already said so; the code emitted on every hit below).
          GameOrchestrator literals (2800, 500, 5000, 4500, 15000, 2500) are not moved: the spawn and warp
          cinematic code that holds them is deleted in P3; their replacements are LocationsConfig / WarpConfig fields.
Spec updated: yes


## 2026-11-24 — P3: locations (single player), warp transition, boundary, chunk code removed
Agent:    Claude Opus 5.5 (Claude Code, P3 build agent)
System:   Locations, Warp transition, GameCamera, HUD, ContentRegistry, command input, PerformanceMonitor
Spec:     system-locations/system-locations.md §3.1 (new), §4.2–§4.5, §6, §7, §8, §9, §10;
          system-locations/system-warp_transition.md §3, §5, §6, §7, §9; system-netcode/system-instance_isolation.md §4.2;
          system-netcode/system-command_input.md §2, §8; system-game_event_bus/system-game_event_bus.md;
          system-galaxy_map/system-galaxy_map.md (jump confirm); system-performance_monitor.md; SYSTEMS.md; core_spec.md;
          system-chunk_streamer.md archived to docs/spec/.archive/
Decisions (technical, made by the agent):
  1. Shared-world instances before P4: LocationInstance = Node3D child of LocationManager, origin (0,0,0); only the
     shown instance is ACTIVE; SLEEPING = process_mode DISABLED + hidden, bodies leave the physics space through
     CollisionObject3D.disable_mode REMOVE. Each instance root holds the entity_registry meta + EntityRegistry child.
  2. The scene root's entity_registry meta points at the shown instance's registry, so nodes outside instances
     (autoloads, fleet layer, camera, HUD) resolve the shown instance with no code change in EntityRegistry.of().
     CommandSender no longer caches its registry (it changes on warp).
  3. No InstanceRelay yet: LocationManager emits shown_location_changed directly (relay comes with P4/P5).
  4. LocationDirectory: static, read-only definition cache (generator + content/locations overrides) shared by server
     and client; LocationDirectory.config() is the one LocationsConfig handle (lets test scenes override it).
  5. Transfer rebuilds ships through ShipFactory.spawn_ship(..., parent, net_id) from a Dictionary
     ShipTransferRecord (spec path; needed for P6). Escort membership/stance carry over because they are keyed by
     net_id. Groups enemies/player_fleet are copied. Heat is restored after the ship's ready signal
     (HardpointComponent._ready resets it).
  6. Target instance is created asleep at departure (travel time hides activation) and woken on arrival, so two
     instances never simulate at once in the shared world.
  7. request_warp(&"") cancels a charge (reason "input"); no new signal. ShipCommand.warp_held removed; the
     warp_initiate action is renamed toggle_system_map (same key, Y). Plotted warp (right-click at system zoom),
     WarpPlotMenu, Ship.queue_warp_move and the AIController warp-queue branch are deleted.
  8. WarpDrive reduced to IDLE/CHARGING/IN_TRANSIT; stats from WarpConfig with per-ship warp-stat override.
     EffectsService shows the warp_field effect while CHARGING (was ACTIVE).
  9. Combat lock is tracked in LocationManager from ship_damaged (victim and attacker).
 10. Backdrop dictionary = {center, stars, planets} (manifest dicts); PlanetBody is static (orbit update removed,
     spin kept); StarBody keeps its fire-wall visual but no damage and no exclusion signals. Registry kind
     solar_system replaced by backdrop (GameCamera hides it during the galaxy-map ascent).
 11. Loss past radius + lost_margin: meta death_cause = "lost", apply_damage(hull + shield), emit ship_destroyed
     (same signal DamageResolver emits). Projectile despawn past the lost radius is deferred to P4 (per-instance
     ProjectileManager); projectiles already expire within seconds.
 12. Debris fragments are Node3D (not RigidBody3D): not counted, no replacement rule. WorldConfig keeps debris,
     asteroid_hp, asteroid_scale; chunk_size, load_radius, asteroid_fields, ai_spawn_points, the solar_system dict
     and the orchestrator cinematic keys are removed; SolarSystemArchetype.warp / .exclusion_zone removed.
 13. No site locations generated in P3 (site_count_range not implemented; no site content yet). One hand-authored
     location (content/locations/sol_survey_beacon, kind site) proves the authored-content path.
 14. Generator now receives the full archetype config (archetypes/generation/visual/belt). Before, GameOrchestrator
     passed only the archetypes dict, so procedural systems ignored generation/visual/belt tunables (bug fix).
 15. LocationSpawner (static) runs spawn tables; PilotLoopTest uses it for its asteroid field instead of ChunkStreamer.
     Deleted test scenes SolarPlayTest, WarpDriveTest, SolarSystemTest (they tested removed systems).
     New test/LocationWarpTest.tscn drives the P3 exit run with a test-only small radius and short travel caps.
 16. GameCamera snaps to the next followed ship after shown_location_changed (no spring across the instance swap).
 17. Main.tscn: World/ChunkStreamer and TransitionLayer/FadeRect removed; LocationManager, WarpEffect (CanvasLayer,
     code-built tunnel shader), UILayer/SystemMap and UILayer/BoundaryIndicator added. GameOrchestrator now only
     loads the player identity and wires the fleet-command layer.
Design defaults taken from the spec (user review):
  - Entry points on a ring at radius × 0.5 = 50 km from the centre; content sits near the centre, so arrivals are
    far from it. Suggest a smaller entry_ring_fraction (e.g. 0.03–0.05) or an absolute distance.
  - New game starts at the starting system's arrival location (at an entry point).
  - System map on Y; galaxy-map jump confirmed by a second click on the selected reachable star.
  - Default spawn tables: belts get 40 × density asteroids, planet orbits 8, stations a station visual; authored
    spawn_zones attach to the nearest location within 3 km of its centre.
Spec updated: yes

## 2026-11-24 — Fix: "uniform_set is null" spam from pooled particle atoms (N-18)
Agent:    Claude Opus 5.5 (Claude Code, P3 build agent)
System:   Effects (ParticleAtomNode)
Problem:  ~45 rendering errors/s once combat starts (draw_list_bind_uniform_set, uniform_set null).
Decision: Root cause is ParticleAtomNode replacing its process_material with a duplicate on every play().
          Each pooled node now owns one material copy (made in configure) and edits it in place per spawn;
          the colour-ramp GradientTexture1D and end-size CurveTexture are reused instead of recreated.
          Bisect and verification in audit_findings.md N-18. Also: PlayerState clears active_ship when the
          ship leaves the tree (a destroyed or lost ship no longer leaves a freed reference behind).
Spec updated: no (internal pooling detail; atom behaviour unchanged)

## 2026-11-24 — Entry ring moved near content (0.5 → 0.05)
Agent:    Claude Opus 5.5 (Claude Code)
System:   Locations (generated entry points)
Spec:     system-locations/system-locations.md §4.2, §5.2
Problem:  entry_ring_fraction 0.5 was set for the old 17.5 km radius; at 100 km it put arrivals 50 km from all content.
Decision: entry_ring_fraction = 0.05 (5 km from the location centre). Tunable in data/locations_config.tres.
Spec updated: yes

## 2026-11-24 — N-19: ShipFactory fire arc wins over the balance default
Agent:    Claude Opus 5.5 (Claude Code, P4 build agent)
System:   Weapons (HardpointComponent)
Problem:  HardpointComponent._ready() reset fire_arc_degrees to GameplayBalance.default_fire_arc_degrees (5°)
          after ShipFactory set the per-type arc, so every hardpoint had a 5° arc.
Decision: _ready() applies the default only when fire_arc_degrees is not set (<= 0). Per-type arcs
          (fixed 5, gimbal 25, partial_turret 120, full_turret 360) now apply as the weapons spec describes.
Spec updated: no — code now matches the existing spec.

## 2026-11-24 — P4: instance isolation (own World3D per instance, LocationEventBus, InstanceRelay, per-instance combat)
Agent:    Claude Opus 5.5 (Claude Code, P4 build agent)
System:   Locations, GameEventBus / LocationEventBus, Weapons (ProjectileManager, GuidedProjectilePool, DamageResolver),
          GameCamera, EffectsService, PerformanceMonitor
Spec:     system-netcode/system-instance_isolation.md §2, §2.1, §2.2, §3, §5, §7, §8, §9; system-locations/system-locations.md
          §3.1, §5.4; core_spec.md §5.1, §7; system-game_event_bus/system-game_event_bus.md; SIGNAL_CATALOG.md;
          system-performance_monitor.md; SYSTEMS.md
PROTOTYPE-VERIFY: PASS (test/InstancePrototypeCheck.gd, headless, Jolt). SubViewport + own World3D gives its own
          physics space, steps with rendering disabled, no cross-space area/ray hits, space_set_active(false) stops
          stepping, root.world_3d swap works. 4 active spaces x 400 bodies: 2.12 ms/frame; 1 active + 3 sleeping:
          0.51 ms. Fallback (space_create per body) not needed.
Decisions (technical, made by the agent):
  1. Tree: LocationManager → SubViewport (world_3d = World3D.new(), UPDATE_DISABLED, size 2×2) → LocationInstance
     (Node3D, instance root). The P1 tree had LocationInstance wrap the SubViewport; one level less, same nodes.
     world_3d = World3D.new() instead of own_world_3d so the world is reachable for the root swap.
  2. Shown instance rendering: get_tree().root.world_3d = shown instance world (camera, effects, sky move with it).
     LocationManager keeps the boot World3D referenced: freeing the world the root just left made RenderingServer
     touch a freed scenario ("scenario is null", then a crash).
  3. GameCamera's celestial SubViewport no longer sets world_3d; it inherits the root world and follows the swap.
  4. SLEEPING = SubViewport process_mode DISABLED + PhysicsServer3D.space_set_active(false). ACTIVE is independent
     of shown (the test keeps B active without a player, standing in for a second player).
  5. LocationEventBus (Block B) per instance, found by LocationEventBus.of(node) via meta location_event_bus.
     Fallback: current scene becomes the "default instance" (services installed on first use, relay shown), so
     PilotLoopTest/CombatTest need no setup. LocationInstance.install_services() builds bus, ProjectileManager,
     GuidedProjectilePool, DamageResolver (deferred add_child).
  6. RequestRouter (P4 form): each bus re-emits G→I requests that name its own ships (move/attack/mine/dock/stop,
     request_formation_destination). Ownership check and the single router come in P5.
  7. InstanceRelay: static class; mirrors I+M signals with variadic lambdas; disconnects the old bus first; re-emits
     ship_spawned for ships already in the newly shown instance.
  8. Mirror additions for P4: ship_hull/shield/power_changed (PilotHUD) and navigation_order_completed (EscortQueue);
     request_formation_destination is G→I (FormationController emits it outside instances).
  9. Fleet-command layer (EscortQueue, FormationController, SelectionState, StanceController) stays outside instances
     on GameEventBus until P5; it sees only the shown instance (single player: the player's fleet is there).
 10. ProjectileManager / DamageResolver autoloads removed; DamageResolver gets class_name. GuidedProjectilePool was
     never instantiated before P4 (missiles never spawned); now one per instance.
 11. N-07: ProjectileManager.dumb_active_count / guided_active_count via new PerformanceMonitor.add_count (each pool
     adds its delta, removes its share on exit). Timing metrics stay per call (per-instance average, not frame sum).
 12. Projectiles past radius + lost_margin despawn (ProjectileManager.LostRadius, GuidedProjectilePool.lost_radius;
     0 = off for the default instance). Deferred from P3.
 13. N-06 deletions done: beam_fired, projectile_spawned, power_depleted, star_exclusion_entered,
     system_transition_started. GameEventBus.gd = Block A, LocationEventBus.gd = Block B.
 14. EffectsService stops warp-field effects on shown_location_changed (plumes belong to ships; one-shots expire).
 15. Star._update_dir_light reads the camera from the root viewport (the instance SubViewport has none).
 16. WeaponTest.tscn: removed its hand-placed ProjectileManager (the default instance installs one).
 17. Editor note: removing the autoloads through the editor rewrote project.godot with a stale input map
     (warp_initiate); project.godot was restored from HEAD minus the two autoload lines. The open editor still
     holds the stale map in memory: restart the editor before saving project settings from it.
Exit evidence (live editor, godot.log 0 ERROR/WARNING in every run): test/InstanceIsolationTest.tscn — battle in
          sol_start/planet_1 at the player's coordinates in sol_start/arrival; B bus 288 shots, 4 impacts, 4 shield
          hits; A bus 0; mirrored events naming a non-A ship 0; player hull+shield 305 → 305; B asleep: 0 B events,
          frame median 11.55 ms vs 11.82 ms with B freed (B active 14.46 ms). Main.tscn (pilot/tactical toggle),
          PilotLoopTest (firing), CombatTest, LocationWarpTest (3 warps, jump, lost at 7.5 km) all clean.
Spec updated: yes

## 2026-11-24 — User design decisions after P3/P4 review
Agent:    Claude Opus 5.5 (Claude Code)
System:   Input/UI (maps), Fleet Command, Locations content
Spec:     system-galaxy_map, system-command_input, system-fleet_command, system-locations
Problem:  Design defaults from P3 needed user review; N-20 open.
Decision: (1) Tab stays the pilot/tactical toggle. Y opens the system map. The map screen must have
          on-screen UI to switch between system view and galaxy view (in addition to keys).
          (2) N-20: the player's direct control in Pilot mode always cancels the player ship's own
          pending tactical orders.
          (3) Survey Beacon authored location stays, provided authored locations do not change the
          seeded RNG output of generated systems (same seed → same ids and contents).
Spec updated: pending (P5 agent applies)

## 2026-11-24 — User design decisions after P3/P4 review: applied
Agent:    Claude Opus 5.5 (Claude Code, P5 build agent)
System:   Input/UI (maps), Fleet Command / command path, Locations content
Spec:     system-galaxy_map.md §4.1 (new); system-locations.md §5.2, §8; system-command_input.md §2, §3 step 6;
          system-fleet_command.md §5.9
Decision: Applies the three user decisions of the entry "User design decisions after P3/P4 review" (that entry's
          "Spec updated: pending" is now done).
          (1) SystemMap owns a SYSTEM / GALAXY view switch (top centre, UITokens styles), visible while the system
              map is open or the galaxy map is shown. GALAXY / M closes the system map and opens the galaxy map;
              SYSTEM / Y from the galaxy map returns to Pilot and opens the system map. Tab unchanged.
          (2) N-20: ShipCommand carries a `pilot` flag (flags byte of the 16-byte wire form). Applying a Pilot-mode
              command to a ship whose AI has a tactical move order emits request_tactical_stop for it once. Every
              Pilot-mode command counts as direct control. AIController no longer listens to the client
              game_mode_changed (it was a server system hearing client mode).
          (3) Authored locations already merged after generation with no RNG draws. test/LocationSeedCheck.tscn
              (headless) builds 6 systems with authored locations hidden and shown: generated ids, order and every
              property equal, generator repeat equal → PASS. No generator change needed; Survey Beacon stays.
Spec updated: yes

## 2026-11-24 — P5: integrated server (Session, transport + lag, RequestRouter, snapshots, server fleet layer)
Agent:    Claude Opus 5.5 (Claude Code, P5 build agent)
System:   Netcode (Session, PlayerRecord, RequestRouter, SnapshotServer/Client, InstanceRelay, CommandSender),
          Fleet Command, LocationManager, PlayerState, AIController, PilotHUD, EffectsService
Spec:     system-netcode.md §3.1, §3.2 (new), §4, §5.1, §5.1.1, §5.1.2 (new), §6, §8, §10, §12;
          system-command_input.md §3, §7, §8; system-instance_isolation.md §3; core_spec.md §5.1;
          system-game_event_bus.md; SIGNAL_CATALOG.md; system-fleet_command.md §2
Decisions (technical, made by the agent):
  1. Session is an autoload (replaces the StanceController autoload line in project.godot, edited as text) so every
     scene, including single-scene tests, runs through the server path with no setup. multiplayer_peer =
     OfflineMultiplayerPeer, peer 1. Peer-1 PlayerRecord built from world_config.orchestrator (GameOrchestrator no
     longer calls new_game).
  2. Transport = Session.to_server / to_peer with Callables. Zero sim settings → direct call (same frame timing as
     P4). Otherwise a due-time queue pumped at the start of Session._physics_process (−10); reliable messages never
     overtake earlier reliable ones; unreliable dropped by sim_loss_pct. No @rpc yet: P6 swaps the delivery for
     rpc_id. Net.bytes_* counted from the server's view (out = server→client).
  3. PlayerState keeps its autoload name as the local player view (mode owner + controlled ship resolved from the
     net_id the server sends); identity/loadout moved to PlayerRecord. Renaming would touch every client file.
  4. P5 ownership rule: at ship_spawned (any instance) the is_player ship becomes the local peer's controlled ship;
     it and player_fleet ships are owned by the local peer. P6 spawn requests carry the owner.
  5. Commands name no ship: the server applies them to the sender's controlled ship. 16-byte wire form
     (tick u32, thrust/strafe s8, aim X/Z f32, fire u8, flags u8).
  6. RequestRouter: client half forwards G→I requests (orders, stance, escort, warp); server half checks ownership
     of every named ship (targets not checked), notes orders on records, emits per bus with the ids each registry
     holds. Server-originated orders (escort add→stop, defensive fan-out, N-20) use emit_server (no check).
     Warp → new server signal warp_requested(peer, ship, id); LocationManager no longer reads PlayerState.
  7. Fleet layer: EscortQueue / StanceController / FormationController are children of PlayerRecord. AI stance is
     pushed as new instance signal ship_stance_changed; AIController keeps _stance (default DEFENSIVE).
     FormationController runs while the owner's latest command is a Pilot command. ContextMenu caches the queue
     from escort_queue_changed (was a direct EscortQueue reference). escort_* are per-player events to the owner.
  8. New server-only signal instance_bus_ready(bus) on GameEventBus, emitted by every LocationEventBus._ready; the
     P4 per-bus request routing moved out of LocationEventBus into RequestRouter.
  9. Event stream: SnapshotServer forwards InstanceRelay.MIRRORED signals of the peer's instance; Node args →
     net_id; InstanceRelay.receive resolves in the shown registry; unresolved subject → dropped, except
     ship_destroyed (null ship; InstanceRelay.event_net_ids carries the id; EffectsService explosion cache keyed by
     net_id). On peer instance change the server sends ship_spawned for ships already there.
 10. ship_*_changed and navigation_order_completed no longer mirrored; GameEventBus declarations removed; PilotHUD
     polls the local ship (N-10). request_formation_destination removed from GameEventBus (instance only).
 11. Snapshot: header u32 server ms + u16 count, fixed 23-byte entries (power byte 0 except the receiver's
     controlled ship); ships + asteroids; sleeping bodies sent once; far divisor beyond 25 km.
 12. Single-player presentation (risk R8): the host draws the shared instance world (no replicas); SnapshotClient
     decodes and offers sample(net_id) (render time = server time − interp_delay, clock offset = max recent
     server−local); it feeds metrics and the lag test. Replicas driven by it come with the first remote client (P6).
     LocationManager._show (client root-world swap) stays in-process until P6.
 13. N-20 server rule uses AIController.has_tactical_order() on the controlled ship (moved from CommandSender to
     Session with the rest of the server half).
Exit evidence (live editor, godot.log 0 ERROR / WARNING in every run; project.godot never rewritten by the editor):
          test/NetLagTest.tscn at 150 ms ±10 ms, 1 % loss: OfflineMultiplayerPeer peer 1 is_server; key → ship
          input 197 ms; silent client 0.6 s → input_forward 0.00; remote ships 10 s / 600 frames: 0 pops, max
          step/expected 2.86, mean render delay 247 ms (interp 100 + latency 150); Net rtt 334 ms, snapshot 765 B,
          out 17.4 kB/s, in 1.0 kB/s, snapshot_build 0.60 ms, apply 0.10 ms; move order for an enemy ship rejected
          by RequestRouter; escort add + hold-fire stance reach the client panel and the AI (stance 0); N-20 order
          active in Tactical, cancelled after Pilot ("[Session] N-20 ..."). Regression: InstanceIsolationTest
          (B 288 shots, 0 mirrored foreign events, player 305→305, sleeping cost ≈ 0 ms), LocationWarpTest (3 warps
          + jump with escort, lost at 7.5 km), CombatTest (firing, HUD bars), PilotLoopTest, Main.tscn (warp to
          planet_1 via the system map). Tactical drag-select attempted in PilotLoopTest: no visible selection
          feedback at that zoom and SelectionState is not readable through MCP → not verified.
Spec updated: yes

## 2026-11-25 — P6: hosted sessions (ENet host/join, replicas, fire events, Option A simulation)
Agent:    Claude Opus 5.5 (Claude Code, P6 build agent)
System:   Netcode (Session, SnapshotServer/Client, InstanceRelay, RequestRouter, PlayerRecord), LocationManager,
          LocationInstance, ShipFactory, Ship, WeaponComponent, EntityRegistry, PlayerState, UI (NetPanel)
Spec:     system-netcode.md §3.1.1 (new), §3.2, §5.3 (new), §10, §12; system-locations.md §5.4;
          system-warp_transition.md §4; core_spec.md §5.1
Decisions (technical, made by the agent):
  1. Session.mode OFFLINE / HOST / CLIENT. host() swaps the running single-player peer for an ENet server (peer 1 and
     its record stay). join() drops local records, sets an ENet client and reloads the current scene in client mode.
     leave(reason) → offline, fresh peer-1 record, scene reload; reason kept in Session.last_message.
  2. Command line after "--": --host, --join <ip>, --port, --sim-latency/-jitter/-loss (per-process NetConfig copy).
  3. Transport: local peer = direct call / lag queue (unchanged); remote peer = Session._net_r / _net_u RPCs carrying
     node path + method + args. Trust rule: server runs only server_* methods (real sender id first, connected peers
     only); clients run only client_* methods from peer 1. Signal re-emits → Session.client_emit; event stream →
     Session.client_event; SnapshotClient.receive renamed client_snapshot.
  4. A client applies its own lag settings to received messages too (one client process tests lag on the real link)
     and holds every downstream message except snapshots and pongs for interp_delay_ms so events, spawns and fire
     events line up with interpolated replicas. Pongs are not clamped behind held events (rtt stays honest).
  5. Net.bytes_* on ENet = real wire bytes of this process (ENetConnection HOST_TOTAL_SENT/RECEIVED_DATA).
  6. Ownership: new Ship.owner_peer; owner 0 + is_player/player_fleet → server's own peer (single player, tests).
     Transfer records carry owner_peer.
  7. Join: PlayerRecord per peer from world_config.orchestrator; ship spawned at the host's current location, entry
     point nearest the host ship. max_peers counts the host. Leave: neutral command, ships kept
     disconnect_grace_sec under their autopilot AI, then freed and the record removed.
  8. Option A: LocationManager wakes an instance when a peer's record enters it and sleeps it when the last peer
     leaves (transition-based, so instances set by hand in tests keep their state). _show no longer changes state.
  9. View switch: SnapshotServer.on_peer_moved sends LocationManager.client_enter(id) (the host shows its server
     instance; a client builds a replica instance). _start/_arrive no longer call _show.
 10. Replica instance: LocationInstance.create(..., replica = true): no DamageResolver, no boundary, stations only
     from the spawn tables. Ships/asteroids come from client_spawn (sent on enter and at each ship_spawned) and leave
     by client_despawn (tree_exiting of any sent entity). Asteroids created after a peer entered are not replicated
     (none exist in this revision).
 11. Replicas: ShipFactory replica flag (frozen kinematic, no AI / detection, ship physics off); asteroids built
     with the server net_id, frozen. SnapshotClient drives transform + hull/shield (+ power for own ship) per frame.
     Own ship is interpolated like others (spec §7).
 12. Fire events: request_spawn_dumb / request_spawn_guided / hitscan_resolved forwarded unreliable to remote peers
     and re-emitted on the replica bus (client pools fly visuals; replica WeaponComponent draws server beams). This
     replaces the planned "net_id, hardpoint, tick, seed" form (spec §5.3 updated).
 13. Client local-only entities (backdrop, stars) take ids from EntityRegistry.CLIENT_LOCAL_ID_BASE (2^30): the first
     live run showed a client backdrop taking net_id 3 and hiding the host ship replica.
 14. InstanceRelay defers an event whose node is a replica not yet in the tree; PlayerState keeps the wanted
     controlled id until its replica arrives.
 15. Warp validation "out_of_range" uses the ship's own system, not the host's shown StarField system.
Design defaults (player-facing, spec default / simplest; for user review):
  a. A joining player appears in the host's current location (near the host). b. Host leaves → clients start a new
     single-player game with "Host left the session" in the session panel (no main menu exists). c. Leave (either
     side) also starts a new single-player game. d. Session panel top-right, F2 toggles; direct IP only.
  e. Remote players have no escort fleet in this revision.
Exit evidence (host = test/HostedSessionTest.tscn in the editor via godot-ai; client = second process, windowed,
          `-- --join 127.0.0.1 --bot`; project.godot never rewritten):
  Run 1 (no lag): client joined, own replica 7 + host ship 3 + 3 pirates; both bots fired (client fire events
          forwarded 436, projectile_hit 21). Host warped to planet_1: host log "arrival[ACTIVE] … 7P<peer> ||
          planet_1[ACTIVE] … 3P1" (both instances simulated, active=2), host view shows planet_1, client view shows
          arrival. Client warped to planet_1: client list 18,19,20,3P1,21,22,23,7 matches the host list.
  Run 2 (client 150 ms ±10, 1 % loss on ENet): rtt 325 ms (≈ 315–330 after the pong fix); at t=104.0 host and
          client list the same ids in planet_1 with positions within ~15 m (render delay); client destroyed pirate
          22 (host "peer … destroyed ship 22", client saw ship_destroyed); arrival slept after the client left;
          client quit → host "peer left", ship 7 freed after the 10 s test grace. Host-leaves (headless): client
          "Session ended: Host left the session" → new single-player game.
  Bandwidth (1 remote client, 4–8 ships + 8 asteroids): snapshot 98–328 B; host wire out 4–16 kB/s (fire events
          dominate during combat), client wire in 5–19 kB/s, client wire out ≈ 6.2 kB/s (60 Hz commands).
  Regression (headless, 0 ERROR / WARNING): PilotLoopTest, CombatTest, LocationWarpTest (3 warps + jump with
          escort, old instances sleep/free), InstanceIsolationTest (B 288 shots, 0 foreign events, player 305→305,
          sleeping cost ≈ 0), NetLagTest (command 199 ms, 0 pops, rtt 318, router rejects, N-20). Main.tscn live in
          the editor: single player + session panel, no errors.
Finding (not fixed, content): axum-fighter-1 has only the Ship.tscn placeholder collider (2 × 1 × 4 m; no -colonly
          mesh found), so fixed guns rarely hit moving ships. The test gives its pirates a hull-sized box and no
          shields so the run shows damage and kills.
Spec updated: yes

## 2026-11-25 — P7: budget validation (D8) and dedicated server
Agent:    Claude Opus 5.5 (Claude Code, P7 build agent)
System:   Netcode (Session, SnapshotServer/Client), LocationManager, AIController, ShipFactory, Ship,
          ProjectileManager, WeaponComponent, ContentRegistry, FormationController, PerformanceMonitor, export
Spec:     system-netcode.md §3.1.2 (new), §5.1, §5.3, §10, §12, §13 (new); system-locations.md §7;
          system-ai_behavior.md §9; system-weapons_and_projectiles.md §13; system-performance_monitor.md
          (get_total_ms); core_spec.md §7 (Weapons.update); SYSTEMS.md; audit_findings N-09 / N-15 / N-16
Measured (test/StressTest.tscn, 250 AI ships + 750 asteroids = 1000 physics entities, one location,
          Apple M4 Pro; server = exported release build, headless; means of 5 s windows, t = 20–70 s):
  | Run                         | Server ms/physics frame | AI  | Thrust | Weapons | Proj. coll. | Snapshot | Out (steady) |
  | 0 clients, before fix 1     | 14.4 (step 11.1), max 17.7 | 0.8 | 0.5 | 0.4 | —   | —   | —           |
  | 0 clients (editor binary)   | 5.1 (step 0.6)          | 1.1 | 0.6    | 0.5     | 0.5         | —        | —            |
  | 1 client (release)          | 4.2, max 4.5            | 0.6 | 0.4    | 0.3     | 0.5         | 0.4      | 183 kB/s     |
  | 3 clients (release)         | 5.5, max 5.8            | 0.6 | 0.4    | 0.5     | 0.6         | 1.0      | 543 kB/s = 181/client |
  Client (editor binary, 1000 replicas, windowed, vsync off): 115–118 fps; snapshot_apply 1.9–2.1 ms per
  physics frame (5.0 before fix 5); wire in 200–220 kB/s, out 7.5 kB/s. Snapshot 5.8 kB per peer per tick.
  Opening volley (250 ships fire together): 3000–4000 projectiles, collision sweeps 13–16 ms for a few
  seconds (≈ 4 µs per projectile), server briefly at 45 Hz.
D8 verdict: CONFIRMED — 1000 physics entities / 250 active ships stay; server uses 25–35 % of the 60 Hz
  tick; 4 clients ≈ 5.8 Mbps upload (R2 limit 10 Mbps), peaks ≈ 2.4 Mbps per client.
Decisions (technical, made by the agent):
  1. Fix (top cost): AI DetectionVolume mask = new physics layer 9 "player_ships" (player ships are on
     1 + 9); escort fleet AI widens to layer 1 one frame later. Mask 1 made every 800 m volume overlap
     every body: Jolt step 0.6 → 11–14 ms as the battle closed in.
  2. ProjectileManager dumb pool 1024 → 4096 (the opening volley overflowed); exhaustion warns once per
     instance instead of per projectile (17 000 warnings in the first run).
  3. PerformanceMonitor.get_total_ms (cumulative ms) for per-frame sums of per-ship metrics; new metric
     Weapons.update (WeaponComponent). N-15 batching/staggering deferred: AI is 0.6–1.1 ms at 250 ships.
  4. Snapshots go out in MTU-sized parts (52 entries, same header time); the client accepts equal times.
     One 5.8 kB unreliable packet was fragmented into 5 (ENet warning; one lost fragment lost all).
  5. SnapshotClient holds a replica once render time passed its newest sample (sleeping asteroids cost
     nothing): client apply 5.0 → 1.9 ms per physics frame.
  6. Ship._ready turns physics processing off for replicas (READY had turned it back on after ShipFactory
     turned it off; replicas ran thrust and regen every frame).
  7. Dedicated server: `-- --server` → Session.dedicated, HOST mode, no peer-1 record; ENet allows
     max_peers clients; LocationManager activates the arrival location and spawns no ship. Client-side nodes
     idle (SnapshotClient kept: its path is the RPC target). `-- --scene <res://…tscn>` runs another scene
     (exported release templates refuse Godot's scene argument; server and clients must run the same scene).
  8. N-09 done: ResourceLoader.list_directory / ResourceLoader.exists in ContentRegistry, and the same fault
     fixed in ShipFactory (parts.glb, weapon models — exported ships had no parts and no weapons) and
     FormationController (formation.tres).
  9. Export: export_presets.cfg "macOS Dedicated Server" (dedicated_server, strip visuals, universal: the
     official templates are universal only), code signing off (built-in ad-hoc signing with hardened runtime
     → macOS SIGKILL at start), exclude build/* and assets/blender/*, output build/server/AllSpaceServer.app
     (build/ git-ignored). project.godot: import_etc2_astc = true (required for arm64/universal macOS; two
     .png.import files reimported), run/flush_stdout_on_print = true (release builds buffered the log).
 10. Export templates: official 4.7.2-stable mono .tpz from godotengine/godot-builds; only version.txt,
     macos.zip and icudt_godot.dat installed to export_templates/4.7.2.stable.mono (version 4.7.2.stable.mono).
Design defaults (player-facing; spec default / simplest, for user review):
  a. Dedicated server players all appear at the starting system's arrival location, entry point 0.
  b. Dedicated server size = max_peers (4) players; the server is not a player.
  c. D8 kept at 1000 / 250. A listen host on a home uplink near 250 ships needs ≈ 1.5 Mbps per remote
     player; no extra interest management added.
Exit evidence (exported release server `All Space --headless -- --server --scene res://test/HostedSessionTest.tscn`;
          4 client bots, editor binary, `-- --join 127.0.0.1 --bot`, 1 windowed + 3 headless):
  Server log 0 ERROR / WARNING; clients 0. 4 peers joined (5.6–11.4 s), each got own ship (4, 8, 12, 16)
  and 3 pirates in arrival; all 4 bots fired (≈ 1500–1670 fire events each, projectile_hit 212–241 seen per
  client) and hit AI (server impacts per peer 33–56 by the end), 4 pirates destroyed (peers 1428537236 ×2,
  1290678122 ×2); all 4 warped arrival → planet_1 (12.7 s), every client "Client shows sol_start/planet_1",
  arrival slept when empty; peers quit at 120 s → "left; ships kept 10 s" → "ships despawned"; planet_1 slept.
  Server out 33–81 kB/s for 4 clients (≈ 30 ships), in ≈ 25 kB/s. Screenshot (windowed client): Pilot HUD,
  session panel "Connected | rtt 9 ms", radar contacts.
  Regression (headless, 0 ERROR / WARNING): PilotLoopTest, CombatTest, LocationWarpTest (3 warps + jump, lost
  at 7.5 km), InstanceIsolationTest (player 305→305, DONE), NetLagTest (command 198 ms, 0 pops, rtt 326,
  router rejects, N-20, DONE), Main.tscn (new game), HostedSessionTest listen host + client bot (join, fire
  events, both warp, client shows planet_1, leave). In headless listen runs the bots rarely hit the AI:
  0 AI hits in two P7 runs, 3 in the same run on HEAD (git worktree) — bot aim with 3 pirates, not a
  regression; the 4-bot dedicated run above hit and killed AI.
Spec updated: yes

## 2026-11-26 — Playtest fixes: starting escorts, belt pirates, ship pips, UI scale

User playtest: no escorts or enemies found, ships invisible when zoomed out, UI too small.
- New game spawns `world_config.orchestrator.player_starting_escorts` (3 axum fighters, offsets in
  ship space behind the player) and adds them to the escort queue (LocationManager._spawn_starting_escorts).
- Belt default spawn table: 3 pirates, `entry_inset` 1500 m, `chance` 0.6 (system-locations.md §4.4).
- `ui/pilot/ShipPips.gd`: dot per ship in the shown location, fades in from camera height 350 to 900 m.
  Colours: own ship GREY_100, fleet TAC_ACCENT, enemies HOSTILE, others GREY_80.
- `UITokens.UI_SCALE` 2.0 sets the root `content_scale_factor` at startup (no project.godot change).
  GameCamera sizes its celestial SubViewport from the pixel size, so the backdrop keeps full resolution.
- EscortPanel moved below the session (F2) panel; they overlapped at the top right.
Spec updated: yes (system-locations.md §4.4)

## 2026-11-26 — Q0 (pre-merge polish): neutral faction, start at Station 1, technical cleanup

Plan: `docs/plan/pre_merge_polish.md` §5, §9 (remote replicas are Q7).
- Faction `independent`: the unused `player_default` faction (already named "Independent", grey colours)
  is renamed to `independent` (`data/factions/independent.tres`, ship display-name keys follow).
  `world_config.orchestrator.player_faction` = `independent`, so the player and the starting escorts
  (which take the player record's faction) are independent; `PlayerRecord` fallback is `independent` too.
  Hostility never read the faction (AI uses the `enemies` / `player` / `player_fleet` groups), so pirates
  still attack the player and escorts still attack pirates. Visible change: own ships use the grey
  independent colours instead of Axum red.
- Start location: `orchestrator.start_location_id` = `sol_start/station_1`. `LocationManager._resolve_start`
  uses it if `LocationDirectory` has the definition, else (warning) the arrival location of
  `starting_system_id`. Entry point: `entry_points[0]` (deterministic). Remote peers that join with no host
  ship (dedicated server) also appear there. `StressTest` fills the start location so its clients join it.
- Location faction: `LocationDefinition.faction` (StringName, empty = none). Generated station locations
  take the `faction` key of their station entry in system data; `sol_start` Station 1 = `independent`.
  Data only for now. LocationSeedCheck PASS (6 systems).
- Guided missiles: mask 0b1110 missed layer 1, where every ship and asteroid is, so guided missiles
  could never hit. Mask is now all layers (as dumb projectiles; queries skip Areas). Also
  `WeaponComponent` sent no `weapon_id` in the guided weapon data, so `DamageResolver` found no weapon and
  applied no damage; it now sends it. Check: `test/GuidedHitCheck.tscn` (headless): old mask 0 damage,
  new mask 305 damage (target destroyed) → PASS. No content weapon uses `missile_guided` yet.
- `test/StarSystemTest.gd/.tscn` deleted: it tested the deleted StarRegistry LOD system;
  `test/StarFieldTest.tscn` covers the galaxy skybox.
- Dedicated server export: `customized_files` removes `res://addons/` and keeps only the 7 files of the
  `godot_dotnet_mcp` runtime bridge that the `MCPRuntimeBridge` autoload loads (excluding it makes the
  server log "Unrecognized UID ... Failed to instantiate an autoload"). That autoload belongs to the
  disabled `godot_dotnet_mcp` plugin; removing it from project.godot (with the editor closed) would let
  the whole addons folder go. Export OK, server runs with 0 ERROR lines, a client joins at station_1.
- Tactical edge scroll runs only while the mouse is in the window (`NOTIFICATION_WM_MOUSE_ENTER/EXIT`)
  and the window has focus.
Spec updated: yes (system-locations.md §3.1, §4.1; system-ship.md §3 FactionResource;
system-weapons_and_projectiles.md §8 GuidedProjectilePool; system-camera.md §2)

## 2026-11-26 — Q1 (pre-merge polish): location kinds move to data

Plan: `docs/plan/pre_merge_polish.md` §1 ("Location kinds move to data").
- New `LocationKind` resource, one folder per kind: `content/location_kinds/<id>/kind.tres`, found by
  `ContentRegistry` (`location_kinds`, `get_location_kind`). The folder name is the kind id; no `id` field,
  so the two can never disagree.
- Placement strategies are code, choice and parameters are data: `near_star`, `at_planet`, `at_station`,
  `along_belt`, `random`, `none`. `random` (N per system, chance, distance range) is the generic strategy for
  future kinds (derelicts); no shipped kind uses it with a count above 0 (`site` keeps count 0, as P3 decided).
- Identical output: kinds iterate in `order`; `near_star` and `along_belt` keep drawing from the shared
  `/locations` RNG in the old sequence (arrival, then belts); `at_planet` / `at_station` draw nothing.
  `random` placement and every `chance` roll use a per-kind RNG (`/kind/<id>`), so they never shift other
  kinds. `count_min == count_max` draws nothing (arrival took one draw for its angle only).
  Map order is kept by a sort key [strategy group, anchor (planet / belt index), order, sequence]: planet
  orbit before its stations, as before. Result: 334 generated locations in 21 systems are byte-identical to
  the pre-Q1 code (ids, positions, names, factions, spawn tables, entry points, backdrop md5).
- Regression check: `test/LocationKindCheck.tscn` (headless) compares with `test/location_golden.txt`
  (written from the pre-Q1 code; `-- --write-golden` after an intended change) and runs a throwaway `random`
  kind built in code (order -5, 1–4 per system, chance 0.7): 35 locations, all in range, deterministic,
  last on the map, every other location still equal to the golden file.
- Background layers: typed `LocationBackgroundLayer` sub-resource (`source`, `scale`, `parallax`, `params`)
  so Q2 can add layer types without a schema change. Lighting: `override_light_elevation` +
  `light_min_elevation_deg` (35). Both empty / off in the shipped kinds until Q2.
- Removed from `LocationsConfig` and `data/locations_config.tres`: `belt_locations_min/max`,
  `arrival_min_star_clearance`, `planet_location_offset`, `default_spawn_tables` (now in the kinds).
Spec updated: yes (system-locations.md §4.1, §4.2, §4.6, §5.1, §10; core_spec.md §4 folder tree + content rule; CLAUDE.md content pattern)

## 2026-11-26 — Q2 (pre-merge polish): backgrounds and star lighting

Plan: `docs/plan/pre_merge_polish.md` §1. Spec: system-locations.md §4.5 (rewritten), §4.6, §5.3.
- `LocationBackdrop` (child of each `LocationInstance`, so lights and meshes stay in the instance's
  World3D) replaces the P3 backdrop builder and `Star.gd`. Deleted: `Star.gd/.tscn`,
  `star_fire_wall.gdshader` (fire wall, embers, OmniLight, per-frame camera-facing DirectionalLight).
  The star is no longer in the play plane at all, so the fire wall at its exclusion radius is gone
  (it had no gameplay effect since P3). Moons are not drawn any more (only the anchor planet).
- Star light: one DirectionalLight3D per manifest star (binary = 2). Yaw = map direction to the
  star; elevation = `LocationsConfig.light_min_elevation_deg` (35°) because stars lie in the map
  plane; a kind with `override_light_elevation` uses its own value. Energy = `light_energy ×
  light_energy_scale × max(light_floor, min(1, (light_reference_distance / d)²))`, reference
  12 000 map units (procedural first planet orbit), floor 0.25. Colour: star 0 of a catalog system
  uses its catalog star type colour (`GalaxyDataConfig.star_types`, the real type of the system;
  manifest singles are all "yellow_dwarf"); other stars use the new `star_light_colors` table
  (moved out of `Star.gd` code); then 40 % toward white (`light_color_white_mix`) for readability.
  Shadows off. Set once at build; no per-frame light work.
- Sky placement: the camera always looks toward -Z and down, so a true-direction body below the
  plane is off screen at pilot zoom. Sky layers (nebula, star body, planet) therefore sit in a root
  that takes the camera's position and rotation each frame: they never move on screen, at any zoom.
  Each body sits `offset_deg` from the screen centre toward the screen side of its map yaw
  (+X right, -Z up), so it agrees with the light direction. Apparent radius `atan(scale ×
  visual_radius / d)`, clamped. Distances kept inside the backdrop far plane (2e6).
- Star body rule: shown when the location's distance from the system centre is below
  `orbit_fraction` × the smallest planet `orbit_radius`; a system with no planets always shows it.
  Consequence: in sol_start (first planet at 4000, arrival at 8000) no location shows the star;
  procedural systems (first orbit 12 000, arrival 8000) show it at the arrival location.
- Anchor planet: the generator writes `backdrop.planet` (index) for at_planet / at_station
  locations. This changes the backdrop md5 of planet_orbit and station locations only; golden
  `test/location_golden.txt` regenerated (`-- --write-golden`), every other field byte-identical
  (checked by diffing the old and new file with the backdrop column removed). LocationSeedCheck PASS.
- Station kind has no planet layer: plan §1 lists the planet for planet-orbit locations only. Adding
  it is one sub-resource in `content/location_kinds/station/kind.tres`.
- Nebula: one per system, seeded by `galaxy_seed + system_id`, colour from
  `GalaxyDataConfig.nebula_colors`, `chance` 1.0. Asteroid backdrop (belt): rocks in camera-height
  units (root scaled by camera height, so the field looks the same at every zoom), wrapped around the
  camera in the shader; root XZ lag set so rocks move at `parallax` (0.15) × the play plane's screen
  speed. One MultiMesh draw; per frame one transform + one uniform.
- Found bug (since P4): the celestial SubViewport kept the scenario of the boot world, so no Layer 2
  backdrop (planets, corona) rendered in any location. `GameCamera` now sets its `world_3d` to the
  shown world on `shown_location_changed`. Composite shader switched to premultiplied alpha
  (`blend_premul_alpha`): the SubViewport already holds colour × alpha, so translucent layers were
  squared to near-invisible.
- `PlanetBody` simplified (no placement, no moon mode); sun colour is passed in (no StarField
  lookup). `GameCamera._set_sun_alpha` now fades the `backdrop` registry entries' lights.
- PerformanceMonitor metric `LocationBackdrop.build` (core_spec §7, SYSTEMS.md).
- Check: `test/BackdropCheck.tscn` (headless) builds real instances for sol_start + 30 catalog
  systems and checks light count, elevation, yaw, energy, binary colours, override and floor,
  star body / planet / asteroid rules and one nebula per system.
Spec updated: yes (system-locations.md §3, §4.5, §4.6, §5.3, §10; core_spec.md §7; SYSTEMS.md;
system-camera.md layer convention; system-solar_system.md header)

## 2026-11-26 — Q3 (pre-merge polish): instant map switch and drawn system map

Plan: `docs/plan/pre_merge_polish.md` §2. Spec: feature_spec-pilot_galaxy_transition.md (Q3 banner,
§4, §7, §10, §12), system-galaxy_map.md §4, §4.1, system-locations.md §8 + file list.
- Galaxy map open / close is one frame. `GameCamera._enter_galaxy_map` / `_exit_galaxy_map` replace
  the four `_start_/_finish_` tween functions. Removed: `_galaxy_map_entering/_exiting`,
  `_is_transitioning`, `_transition_tween`, the unused `_start_camera_tween`, `_transition_duration`,
  `_crossfade_duration`, and `transition_duration` / `crossfade_duration` from
  `GalaxyMapCameraConfig` + `data/galaxy_camera_config.tres` (nothing else read them).
  `galaxy_entry_height` stays (map camera height).
- `GalaxyContainer` state `TRANSITION` and its helpers (`set_state_transition`, `pin_to_camera`,
  `get_pilot_lock_transform`) deleted. `activate_map_rendering()` now also reloads the map tunables
  (was done on `game_mode_changed`, whose handler order with GameCamera is not fixed), places the
  field at the pilot pose for the new camera pose, and shows the current star + marker.
- `GameCamera._on_game_mode_changed` simplified: leaving galaxy_map exits the map, entering it
  enters; Tactical enter/exit unchanged (zoom ease kept). Entering the map from Tactical clears
  tactical state, because the map always returns to Pilot (PlayerState); before, the camera kept
  `_tactical_mode` true after the map closed into Pilot (old bug, fixed).
- The galaxy-open path no longer emits `cinematic_active_changed(false)`. Nothing set it true for
  the map; emitting false could end WarpEffect's input lock mid-warp. Listeners unchanged:
  `galactic_map_toggled` (no listeners in code), InputManager (mode), StarField/HUD (mode), the
  map input gate (`_galaxy_map_active`).
- System map: new `SystemMapView` (Control, `_draw`): belts as wide rings (arc width = scaled
  `outer - inner`), planet orbit circles, star(s) at `position_offset` (binary shows both), dots at
  `system_position`, current location ringed, hover highlight + bright name, click = `request_warp`
  (not on the current location). Fit: outermost of orbits, belts, stars, locations.
  Overlay API for Q4/Q5: `set_overlay(key, PackedVector3Array map points, color, label)` /
  `clear_overlay(key)`, `map_to_view()`.
- Body data: `LocationDirectory.bodies_of(system_id)` caches stars / planets / belts of the manifest
  in the same load as the locations (backdrop dicts carry no belts). No generation per frame.
- Window: 80 % of the screen (`UITokens.MAP_WINDOW_FRACTION`), on its own CanvasLayer
  (`MAP_CANVAS_LAYER` 6) so it draws above the HUD, NetPanel and TacticalUI (layer 5; the escort
  panel drew over the larger window). List buttons use the data font. New map tokens in UITokens.
- Star colour on the map is one token (`MAP_STAR`), not the star type colour. Kept simple.
Spec updated: yes
- Found bug: reopening the galaxy map without panning left no close-detail stars (no selection
  possible), because the population update skipped on an unchanged camera position while the nodes
  had been cleared on close. `activate_map_rendering` resets `_last_cam_pos`.
- Arrival while the galaxy map is open (warp ends under the map): the new location's backdrop is
  hidden too (`GameCamera._on_shown_location_changed`).

## 2026-11-26 — Q4 (pre-merge polish): in-system flip-and-burn warp

Plan: `docs/plan/pre_merge_polish.md` §3. Spec: system-warp_transition.md (§1, §2, §2.1–§2.3, §3,
§4.1, §6, §7, §9, §10), SIGNAL_CATALOG.md, system-game_event_bus.md, system-netcode.md §4, §5.1.1, §8.
- Transit state: new `WarpTransit` (RefCounted) holds a list of legs `{t0, p0, dir, v0, a, flip, dur}`
  on the system map. One leg formula covers both kinds: burn (v0 0, flip T/2) and brake (v0 > 0,
  flip 0). Deterministic: the server owns it; clients rebuild it from `to_dict()` (with `elapsed`,
  start = receive time − elapsed) and sample on their own clock. Sent only on start and retarget.
- Travel time: `T = max(min_travel_sec, sec_per_au × sqrt(d / map_units_per_au))`, 5 s / 10,000
  units, `min_travel_sec` 2. `max_travel_sec` and `sec_per_map_unit` removed (no cap; nothing else
  read them). Jumps keep `jump_min_sec` / `jump_max_sec` until Q5.
- Retarget: a burn is cut and replaced by a brake at the burn's own acceleration (before the flip
  the fleet brakes to a stop ahead; after the flip it keeps braking and stops at the old
  destination at the old arrival time), then a new burn from the stop point. A retarget during a
  brake keeps the brake. Speed is continuous in every case (checked). The flip itself is visual
  (`flip_sec` turn); the brake starts at once so the kinematics stay simple and exact.
- Retarget path: new `request_warp_retarget(location_id)` [G→I] through RequestRouter →
  `warp_retarget_requested(peer_id, id)` [G server]. It names no ship (the ship is freed), so the
  check is "the sender has a transit" (`not_in_transit` otherwise — also covers a retarget during
  or after the arrival spawn: the transit is removed in the same frame the spawn starts).
- Arrival is polled in `LocationManager._process` (now ≥ end_time), not a timer, so a retarget
  just changes the end time. Arrival entry point is chosen from the last leg's direction.
- While a fleet is in transit the owner's `PlayerRecord.bus` is null. Found bug: without it, going
  back to the location left never re-entered it (Session._place saw the same bus, no client_enter,
  the warp view never ended). `Session._on_bus_ready` now places the local record only at boot
  (`controlled_id == 0`), so a destination instance created during a transit does not grab the host.
  Side effect (wanted): A sleeps as soon as its last player departs.
- A transit's destination instance is skipped by the sleep-timeout free (was freed during the
  flight when it had been asleep for `sleep_timeout_sec`, then rebuilt on arrival).
- Broadcast: `warp_transit_changed` / `warp_transit_ended` go to every peer (any system); the map
  filters by system. Peers joining mid-transit get the active transits. Cost ~250 B per event.
- Streak view: `WarpStreakView` (SubViewportContainer + SubViewport with its own World3D) inside
  `WarpEffect`; stand-ins from a new `ShipFactory.build_visual(class, variant, faction)` (parts +
  colours, no body, no weapons, no registry). `WarpEffect` owns a private ShipFactory node for this
  (no cross-system call). Streaks: one MultiMesh of additive quads (260), per-streak positions
  advanced each frame and wrapped in a box around the fleet (a direction change at rest does not
  pop them); view speed = `streak_speed_scale × sqrt(map speed)` (sqrt so short and long hops both
  read well); length grows with speed. Camera height from formation radius (data).
- `WarpEffect` = controller: in-system streak view (own `warp_transit_changed`) and the jump tunnel
  (`warp_transition_started`, kept as-is until Q5 replaces it with a fold view next to the streak
  view). Layers: `WARP_CANVAS_LAYER` 6 covers HUD and the escort panel (TacticalUI 5);
  `MAP_CANVAS_LAYER` moved 6 → 7 so the system map opens over the warp view. The view hides while
  the galaxy map is open.
- Tactical lock: `PlayerState` refuses "tactical" while `cinematic_active_changed(true)` and leaves
  Tactical when a cinematic starts. Weapons: InputManager neutral (unchanged). Maps open.
- System map: overlays per transit (marker + ETA, remaining path through a pending stop point,
  flip point until passed); colours `MAP_TRANSIT_OWN` (ACCENT) / `MAP_TRANSIT_OTHER` (TAC_ACCENT).
  During the own transit no location is "here", so the location left can be chosen (going back);
  clicks send `request_warp_retarget` and the map stays open.
- Known look: stand-ins render lighter than the real ships (their own neutral light, not the
  location's star light). Acceptable for a streak view.
- Tests: new headless `test/WarpTransitCheck.tscn` (sqrt time, flip at T/2, retarget before/after
  flip, going back, retarget while braking, continuity, dict round trip). LocationWarpTest: sqrt
  check per warp, flip time log, retarget before flip (warp 2), after flip back to the left
  location (warp 3); `test_sec_per_au` export for slow screenshot runs. HostedSessionTest logs
  transits seen on both sides and the client screenshots its system map during the host's transit.
Spec updated: yes
- Found bug (HostedSessionTest, host arrival): `Radar._draw` read `global_position` of ships that
  are registered on spawn but added to the tree a frame later (deferred add) → "!is_inside_tree()"
  errors. Radar now skips ships not in the tree. Spec updated: no (no behaviour change).

## 2026-11-26 — Q5 (pre-merge polish): interstellar fold transition and galaxy route

Plan: `docs/plan/pre_merge_polish.md` §4. Spec: system-warp_transition.md (§1, §2, new §2.4, §3, §6, §7,
§9, §10), system-galaxy_map.md §11, SIGNAL_CATALOG.md, system-game_event_bus.md.
- Timing: the galaxy distance changes only the charge: `lerp(jump_charge_min_sec 4, jump_charge_max_sec 10,
  distance / destination warp_range)` (same scaling as the old travel timer). Departure → arrival is fixed:
  `jump_flash_sec` 0.4 + `jump_dark_sec` 2.5 (server timer; `warp_transition_started.travel_time` carries
  it). `jump_min_sec` / `jump_max_sec` and `_travel_time` removed.
- `WarpDrive.begin_charge(duration, jump)`: the jump charge length is set by `LocationManager`; the in-system
  charge keeps the ship's `charge_time`. `get_charge_ratio` uses the actual charge length. Interrupts
  (damage, cancel, power) are unchanged and apply for the whole longer charge. Power: every shipped hull
  regenerates more than `charge_energy_rate` 15/s, so the longer charge does not trip `"power"`.
- New signal `warp_charge_started(ship, charge_time, jump)` [I+M] from `begin_charge`, added to
  `InstanceRelay.MIRRORED` so remote peers get it in the event stream. Needed because the charge length
  and the jump flag are not in `warp_state_changed`.
- Who sees the charge glow: every peer that shows the instance (host and remote clients), for any
  player's jump, on the lead and on the owner's `player_fleet` ships (same `owner_peer`) within
  `escort_warp_radius` at charge start. The server takes the escort queue at charge completion; the client
  approximation is a visual only. The glow ends when the lead leaves CHARGING: IDLE = fade out
  (`fold_pop_sec`), IN_TRANSIT = halo reparented to the instance and flared (departure pop).
- `FoldCharge` (client, child of `WarpEffect`): per ship a additive halo disc under the hull, an
  OmniLight3D, and a screen-texture distortion disc (spatial shader, `hint_screen_texture`), grown with
  charge progress (light and halo ∝ k²). Ship radius from the mesh AABBs once per charge. The arrival ring
  is a world-space additive ring under the player ship in the new instance (waits until the player ship is
  in the tree), radius 0 → `arrival_ring_radius` 250 m over `arrival_ring_sec` 1.4. Only the jumping owner
  sees the ring; other peers in B see the ships appear (no signal says "arrived by jump"; not worth one).
- The existing `warp_field` shell effect (EffectsService on CHARGING) also plays during a jump charge;
  kept, it reads as part of the glow.
- `WarpEffect`: tunnel shader, `tunnel_color` and its ColorRect deleted. Jump: white (`fold_flash_color`)
  at once, colour tween to black over `jump_flash_sec`, black holds with "JUMP → name  n s", arrival fades
  it out (`arrival_fade_sec`) and starts the ring.
- System map during a jump: jumps send no `warp_transit_changed`, so no transit marker or path is drawn for
  them (checked; no code change needed).
- Galaxy route: `GalaxyContainer` draws an unshaded BoxMesh stretched from the current star to the selected
  star (layer 2, no depth test) while the map is open and the selection is reachable and not the current
  system. Width = `GalaxyMapCameraConfig.route_width` 0.004 × camera distance (constant on screen at any
  zoom). Colour `UITokens.MAP_ROUTE` (ACCENT). Reachable stars were already marked (`set_reachable`).
- Tests: LocationWarpTest jump step now first interrupts a jump charge by a test hit above
  `interrupt_damage` (checks the glow is gone), waits out the combat lock, then jumps and checks the charge
  by distance, the fixed flash + dark, and the escort's formation offset after arrival. Export
  `test_fold_slowdown` (screenshots). HostedSessionTest: the host jumps `host_jump_after` s after the
  client's warp into the same location; the client logs the fold charge and the glow it sees.
Spec updated: yes

## 2026-11-27 — Q6 (pre-merge polish): arrival banner, pip selection rings, drag-select box

Plan: `docs/plan/pre_merge_polish.md` §6, §7. Spec: system-ui_design.md (new Ship Pips and Arrival Banner
sections, Selection Rings note, events table), system-fleet_command.md §5.2, §6, §11,
system-game_event_bus.md, SIGNAL_CATALOG.md.
- New signal `tactical_drag_box_changed(rect: Rect2, ship_ids: Array, additive: bool)` [G], client only,
  from `TacticalInputHandler` on each drag motion and on a Shift press/release; `Rect2()` = drag ended.
  Chosen over a get_node from ShipPips into the fleet-command layer (signal rule). Screen space, like
  `context_menu_requested`.
- Coordinates: `InputEvent.position` and `Camera3D.unproject_position` are both viewport canvas
  coordinates (UI units under the 2x `content_scale_factor`: banner node size 1718×966 in a 3436×1932
  window). Verified live: the box corners land under the injected mouse positions.
- Drag start was never set (`_dragging` stayed false, so motion was ignored). Now `_pressed` on press,
  `_dragging` once past the 8 px threshold. A motion without the left button held drops the drag (a
  release eaten by a GUI control). The box-hit test is shared by the preview and the release
  (`_fleet_ids_in`), so the preview matches the result; it also skips ships behind the camera.
- Preview rule: without Shift, current selected rings outside the box are hidden (they will be dropped);
  with Shift they stay; box ships not yet selected get the fainter preview ring.
- Rings are drawn by `ShipPips` (own local id set from `tactical_selection_changed`) and fade with the pips.
  Tactical zoom floor 500 m keeps pip alpha > 0 in Tactical. No 3D selection rings exist (the ui spec's
  overlay was never built), so the pip ring is the only selection indicator; spec notes it.
- Colours: `PIP_SELECT_RING` = TAC_ACCENT, `PIP_PREVIEW_RING` = TAC_ACCENT_DIM, box fill TAC_ACCENT_FAINT,
  border TAC_ACCENT_DIM. Sizes as ShipPips exports (`ring_radius` 7, `ring_width` 1.5, border 1).
- Banner: `ArrivalBanner` Control under `UILayer` in Main.tscn (added through the editor, scene saved by
  it). On `shown_location_changed` it shows at once unless a cinematic is active; then it waits for
  `cinematic_active_changed(false)`, which WarpEffect emits after its arrival fade, so it never overlaps
  the warp view or its WARP/JUMP label. A cinematic start hides it. Line 2 uses the system id upper case
  (same as the system map title) and the kind id with `_` → space. Timings 0.6 / 3.0 / 1.0 s, top margin
  40 UI px (UITokens).
Spec updated: yes

## 2026-11-27 — Q7 (pre-merge polish): remote replica polish (speed, turret aim, heat, muzzle flashes)

Plan: `docs/plan/pre_merge_polish.md` §9 (last bullet). Spec: system-netcode.md §5.1.3 (new), §5.3 (fire
events, known limits), system-weapons_and_projectiles.md (turret tracking as built).
- Found missing: replica bodies are frozen, so `linear_velocity` read 0 (HUD speed 0 on a client) although
  the snapshot already carried velocity; replica heat never changed; muzzle flashes played only on the
  host; turret aim was not replicated — and weapon models never turned on the host either (the weapons
  spec says gimbals and turrets turn the model; it was never built). Projectile visuals existed, but a
  fire event spawned the shot where the ship is "now" while the replica is drawn `interp_delay_ms` in the
  past, so shots started ~v × 0.1 s ahead of the gun.
- Speed: the snapshot velocity is kept per sample; `Ship.replica_velocity` set from the newest one;
  `Ship.get_display_velocity()` used by PilotHUD speed and GameCamera lead. No new bytes.
- Turret aim: built for all peers. `HardpointComponent.aim_yaw` = signed angle from the hardpoint base
  forward to `get_aim_direction()`; the weapon model turns by it about the hardpoint's local world-up axis
  (rest basis kept). No traverse speed (snaps to the arc-clamped aim) — kept minimal; a traverse rate can
  be added later as a weapon stat. Replicas take it from the network and do not aim or cool by themselves.
- Weapon state = a separate unreliable message per snapshot tick to remote peers only (the snapshot entry
  stride stays 23 bytes, asteroids pay nothing): `u32` time, then per ship `net_id u32 | len u8 | s8 yaw
  per turning hardpoint | u8 heat per weapon (own ship only)`. Unchanged payloads skipped except a 1 s
  refresh; far ships follow the snapshot far rule; parts at 1200 B. Hardpoint order = `Ship.get_hardpoints()`
  (weaponed, sorted by id). s8 = 1.4° per step (gimbal arc 25° → ~18 steps), good enough for a visual.
- Muzzle flashes: `client_fire` now carries server time and the firing hardpoint index (dumb/guided: found
  on the server as the nearest muzzle to the spawn position, exact in the same frame). Pulse/beam flashes
  come from `hitscan_resolved` in the replica WeaponComponent (beam flash stops with the beam timer).
  Chosen over a per-hardpoint fire counter in the weapon-state message so the flash, the projectile and
  the beam share one event and one time.
- Fire events are delayed on the client by clamp(server_ms − render_time, 0, interp_delay_ms), so shots
  start at the drawn gun.
- Bandwidth: weapon state ≤ 5 + turning hardpoints (+ weapons for the own ship) bytes per changed ship per
  tick; in the 2-player test (8 fighters, 2 gimbals each) ≤ ~1.2 kB/s worst case per client; fire events
  +~16 B each (two ints). Snapshot unchanged.
- Found, not fixed (gameplay, outside Q7): a weapon whose trigger stays held after an overheat never cools
  (`HardpointComponent` does not cool during the lockout, and the first shot after it re-overheats at
  100 %), so it stays locked until the trigger is released. Seen in HostedSessionTest (bots hold fire).
- Test: HostedSessionTest logs `[CLI] replica speed / heat / turret_yaw_deg / flashes` and `[HST] peer …
  speed / heat / turret_yaw_deg` for comparison; `MuzzleFlashPlayer.plays` static counter (diagnostics).
Spec updated: yes

## 2026-11-27 — Pre-merge warp fixes: zoom kept after warp, fleet forms up before warp

User reports: "zoom is reset when exiting warp"; "escorts must get into warp formation before the warp".
Spec: system-warp_transition.md §2 step 4, §2.5 (new), §3, §5, §6, §7, §10; system-camera.md Zoom per mode;
system-fleet_command.md Formation State; SIGNAL_CATALOG + system-game_event_bus.md; system-ui_design.md
Warp Panel (new); feature_spec-pilot_galaxy_transition.md (map exit height).
- Zoom cause: the streak view has its own camera and does not touch GameCamera. Two resets: (1) a warp
  cinematic forces Tactical → Pilot (`_exit_tactical` set `default_zoom_height_pilot`) and never returned
  to Tactical; (2) closing the galaxy map (the fold jump path) snapped to `default_zoom_height_pilot`.
  An in-system warp in Pilot did not change the height.
- Fix: GameCamera stores the last target height of Pilot and Tactical when a mode is left and restores it
  when the mode is entered (defaults only the first time). This also applies to Tab: each mode keeps its
  own zoom (was: default height on each Tab). PlayerState returns to Tactical at the end of a cinematic
  that left it (only if the mode is still Pilot). The galaxy map still always returns to Pilot (unchanged).
- Forming up: `WarpFormUp` (server RefCounted, driven by LocationManager `_update_forming`) runs from the
  accepted request until the departure. The escort set is fixed at the request (3 km rule; was: at charge
  end). Heading = `_travel_dir` (map dir in-system, galaxy dir for a jump). Slots = `WarpConfig.form_up_slots`
  (heading frame, +X right, +Z behind; default 8-slot wedge, 60 m steps), tolerance 40 m (> AI
  arrival_distance 25 m, else never "in slot"), align 12°, timeout 8 s.
- Hold: `WarpDrive.hold` keeps a full charge in CHARGING (no drain, still interruptible) until formed up
  or timeout, so the in-system burn starts at max(charge, forming up) and a jump waits only if the charge
  ends first. Chosen over a new drive state: no state-name change for HUD / FoldCharge / EffectsService.
- Escort flight: `request_formation_destination` gets a third arg `facing: Vector3` (ZERO = old behaviour);
  AIController aims along it in FORMATION mode while it flies the existing (strafing) formation path.
  Pushed every `formation_tick_interval`; FormationController pauses while `PlayerRecord.warp_heading` is
  set. Away-on-orders coming escorts and the lead get `request_tactical_stop` at the request.
- Lead: Session replaces the owner's command with a neutral command aimed along `PlayerRecord.warp_heading`
  (no thrust, no fire) while forming up. Same path for every session player (server authority).
- Same offsets everywhere: transfer records take the slot offset (escorts past the slot count keep their
  measured offset), so the streak view stand-ins and the arrival use the warp formation.
- UI: new I+M signal `warp_forming_changed(ship, forming)` (mirrored); PilotHUD warp panel shows
  `UITokens.WARP_FORMING_TEXT` "WARP: FORMING UP". The warp panel was hidden under the session / escort
  panels (top right) — moved to top left under the mode tag.
- Live input note: godot-ai mouse button events did not reach the GUI in this session (hover worked), so
  the live run used LocationWarpTest (Main.tscn + scripted requests), which now also checks forming up,
  the arrival formation and the camera zoom / mode after each warp.
Spec updated: yes

## 2026-11-27 — F3: AI flight per system-ai_pilot.md (AIPilot), no sideways slide

User report: "a controller was overriding actual physics and the ships just slide sideways toward their
target". Cause: `AIController._flight_update` projected the destination direction (and the brake
direction) on forward AND strafe, so ships thrust sideways at the target; it ignored the current
velocity (no lateral cancel, no target-velocity match) and completed an order at 25 m with any speed
(fighter: 85 m/s at "arrival"). `_emergency_stop_update` braked the same way. AIPilot was specified
but never built.
Spec: system-ai_pilot.md §2, §4, §5, §6 (algorithm as built), §7, §9, §10, §11; system-ai_behavior.md
§2, §7, §12; system-fleet_command.md §5.9 + signal table; SIGNAL_CATALOG, system-game_event_bus.md,
system-warp_transition.md (`facing` from FormationController); core_spec file tree; SYSTEMS.md.
- Structure: new node `AIPilot` (`gameplay/ai/AIPilot.gd`, added with new() by ShipFactory on every
  simulated ship) owns the goal stack (EMERGENCY_BRAKE > tactical REACH_POSITION > HOLD_FORMATION >
  behavior goal) and all flight. `AIController` stays as the behavior node (the spec's AIBehavior):
  the name is kept because Session (N-20), LocationManager transfer records, tests and the metric
  names use it. AIController sets REACH_POSITION / MAINTAIN_DISTANCE goals on its sibling each frame;
  tree order (AIController before AIPilot) runs behavior first in the frame.
- One profile resource: the pilot fields stay in `AIProfile` (no separate AIPilotProfile); new fields
  `arrival_speed` 3 m/s, `velocity_response_sec` 0.15 s, `station_keep_distance` 60 m.
- Algorithm (spec §6): desired velocity = target velocity + closing speed min(sqrt(2ad/margin),
  d/(4·tau)) (physics-honest braking curve + critically damped final approach); acceleration =
  (desired − v)/tau + v·linear_damp (drag feed-forward: without it an escort lagged 25 m behind a
  100 m/s slot), limited to the thrust fraction. Nose toward the target, tilted toward the drift to
  cancel; near the target the goal facing. Main thrust always; reverse / strafe only to cancel motion
  relative to the target, except in station keeping and combat orbit. Arrival = within
  arrival_distance AND slower than arrival_speed.
- No flip-and-burn: Ship.gd gives reverse and lateral thrust the same force as main thrust, so a flip
  has no physical gain and would turn every short hop around. Ships face the target and brake with
  reverse thrust (velocity is on the nose axis, so no slide).
- Formation: the slot velocity is estimated from two pushes in a row, stepped forward by half a push
  (a braking leader was followed 0.125 s late: 39 m overshoot → 17 m), and the slot is extrapolated
  between pushes; after 2 push intervals with no push (leader in Tactical) the slot is held still.
  FormationController now sends the leader heading as `facing` (escorts no longer spin toward a slot
  point 20 m away). The goal is the base for F4 (leader + offset).
- Emergency stop: full thrust against the velocity (limited to what stops the ship this frame), nose
  along the velocity line; still a method call (`AIPilot.request_emergency_stop()`), no caller yet.
- Attack orders: an attack order clears the pilot's move and formation goals (bug: an escort in
  FORMATION ignored the Defensive fan-out attack, because the old controller never ran its state
  machine while in FORMATION). A move order ends a tactical attack (was: the attack resumed after
  arrival).
- Player ship attack orders: the player ship gets an attack-only AIController (no detection, no
  wander, active count unchanged) that runs TACTICAL_ATTACK: MAINTAIN_DISTANCE via AIPilot, lead aim,
  primary fire within fire_angle_threshold. Spec was silent on firing: it fires like an escort with
  the queue stance (`StanceController.get_effective_stance` returns the queue stance for the
  controlled ship and pushes it on change). `has_tactical_order()` now also covers an attack, so N-20
  cancels it in Pilot mode.
- Metric: both nodes time their work as `AIController.state_updates` (spec §10 "one metric").
  StressTest (dedicated server, 250 AI ships, 750 asteroids, this machine): per-frame AI 0.90–1.01 ms
  before, 1.17–1.30 ms after (+~0.27 ms ≈ 1 µs per ship, partly the second begin/end pair); frame
  6.0 → 6.4 ms.
- `fleet_default.formation_thrust_fraction` 0.85 → 1.0: at 0.85 an escort's top speed (thrust / drag)
  is below a same-class leader at full thrust, so escorts fell behind for as long as the player held
  thrust (seen live in Main.tscn; same before F3). At 1.0 they match the leader but cannot close a gap
  at top speed (group speed is F4).
- Forming up before a warp takes 4.2–7.1 s in LocationWarpTest (Q8: 3.3–4.5 s), still inside the
  8 s timeout: escorts now turn toward a slot farther than 2 × station_keep_distance (120 m) instead
  of strafing to it, then turn to the heading. Station-keeping zone: nose = facing within 60 m,
  blend to the chase direction up to 120 m, free strafe within 120 m (with a narrower zone a run hit
  the 8 s timeout: escorts in the 40 m slot tolerance were still turned toward the slot).
- Unused now (left in GameplayBalance, as other unused default_ai_* fields): engagement_ratio_close /
  _far, retreat_distance.
- Test: `test/FlightCheck.tscn` (headless). Before (old code): fighter 3 km "arrival" at 85 m/s,
  corvette at 5.7 m/s, formation mean slot error 49 m with 180° heading error, 31 m overshoot,
  emergency stop braking sideways. After: fighter 3 km from rest / with 150 m/s sideways: cruise
  lateral ≤ 0.9 m/s, overshoot 0, order completed at 15.3 s at 2.8 m/s 1.1 m from the point; corvette
  200 m arrives at 2.9 m/s; formation mean slot error 3.2 m, lateral 0.3 m/s, heading error 0.1°,
  17 m past the slot when the leader brakes 100 m/s²; emergency stop 0.62 s / 55 m (as before);
  combat case: enemy engages at a mean 359 m (preferred 350), the player ship under an attack order
  fires.
Spec updated: yes

## 2026-11-27 — F5: warp interrupt by summed damage, clear warp messages, LocationWarpTest ends

- Interrupt rule (user-approved): `WarpDrive` sums `ship_damaged.amount` for its ship while
  `CHARGING` (the charge and the forming-up hold) and interrupts with `"damage"` when the sum
  reaches `interrupt_damage` (20, data). `begin_charge` resets the sum. Was: one hit ≥ 20, which no
  weapon reaches (autocannon 8, pulse laser 15, beam per frame).
- Found while reproducing: `DamageResolver` emitted `ship_damaged` only for hull damage. A hit the
  shield absorbed fully was invisible to the warp interrupt, the combat lock, the Defensive
  stance fan-out and the HUD hit flash. Decision: `ship_damaged` fires for every impact with
  `amount = shield absorbed + hull damage` > 0. All four subscribers want "the ship was hit". An
  autocannon hit on shields counts 3.2 (8 × vs_shields 0.4), so 7 shield hits interrupt.
- Problem 2 (warp never started under fire), cause: the server path is correct. Reproductions in
  a scratch scene (Main.tscn, 2 pirate fighters ordered to attack the player; autocannon impacts
  sent through DamageResolver every 0.5 s on the shield, then on the hull at 12 each) all depart
  when the hold releases (form-up 3.5–5 s, under the 8 s timeout). A request made within `combat_lock_sec` (5 s) of any damage
  taken **or dealt** is rejected `"combat"`. In a fight that rejection repeats on every try. The
  HUD showed it only as a small grey `Rejected: combat` line for 3 s, so it looked like nothing
  happened. Fix: the warp panel header shows `WARP REJECTED: IN COMBAT` /
  `WARP INTERRUPTED: DAMAGE` (UITokens `WARP_REJECTED_TEXT`, `WARP_INTERRUPTED_TEXT`,
  `WARP_REASON_TEXT`, `WARP_ALERT`, `WARP_MSG_SEC`; `WARP_MSG_MS` const removed from PilotHUD).
  Interrupt cleanup was checked and is correct (`warp_forming_changed(false)` emitted, `_pending`
  erased, `hold` cleared on leaving CHARGING).
- Not changed (design, reported): during the forming-up hold the lead gets a neutral command
  (no thrust, no fire) for up to `form_up_timeout_sec`; under fire this is a long time without
  control.
- LocationWarpTest: the fly-out step stops the push when the ship is lost or after
  `fly_out_timeout_sec`, prints `SUMMARY <ok> ok, <fail> FAIL` and `DONE`, and quits after
  `quit_delay_sec` (exit 1 on any FAIL line). The Q5 interrupt uses 8-damage hits (2 keep the
  charge, the 3rd interrupts); a new step interrupts an in-system warp during the forming-up hold
  (charge 100 %, wingman teleported 1.5 km away so it is not in slot), then a request at once is
  rejected `"combat"`. Result: 33 ok, 0 FAIL, DONE, quits by itself. The interrupt no longer
  chains the jump from the `warp_interrupted` handler; one step function runs the sequence.
- New headless `test/WarpInterruptCheck.tscn`: 2 × 8 keep, 3rd interrupts, hits on another ship do
  not count, a new charge resets, the hold interrupts, a shield-only impact emits `ship_damaged`.
Spec updated: yes (system-warp_transition.md §2.5, §3, §6, §10; system-ui_design.md Warp Panel;
system-game_event_bus.md ship_damaged row; SIGNAL_CATALOG.md ship_damaged comment)

## 2026-11-27 — F4: group movement as a unit

User decisions (plan `docs/plan/pre_merge_polish.md` "F4 group movement"): a move order moves its
ships as a unit (leader path + escort formation slots), group speed = slowest ship, leader path around
large obstacles, a follower whose slot is blocked dodges by itself, player-only order in Tactical =
escorts follow, all paths on the server.
Spec: system-fleet_command.md §4 Formation State, §5.1, §5.7, §5.9, §5.10 (new), §6, §7, §8;
system-ai_pilot.md §4.1 (new), §7, §8, §9, §10, §11; system-ai_behavior.md §5, §10;
system-command_input.md §3 step 3; system-ui_design.md pips; SIGNAL_CATALOG; system-game_event_bus.md;
core_spec §7; SYSTEMS.md.
- Structure: server `GroupMove` (static, `gameplay/fleet_command/GroupMove.gd`) runs after the
  RequestRouter ownership check, per instance, and emits the new [I] signal
  `request_group_move(group_id, ship_ids, offsets, speed)` right after `request_tactical_move`.
  AIPilot turns the order into a leader path or a follower slot. Path geometry: `GroupPath`
  (`gameplay/ai/GroupPath.gd`, static). Followers read the leader node through the instance registry
  each frame (no pushes; same instance by construction).
- Every move order through the router is a group (a one-ship order = a leader with no followers: it
  gets the obstacle path, no speed limit). Plain `request_tactical_move` on the bus (tests) stays a
  straight REACH_POSITION.
- Leader rule as the plan; slots: with the player leading, an escort follower keeps its queue slot
  index (the slot FormationController gives it), so a follower never shares a slot with an escort
  that follows by formation; otherwise slots 0.. in queue order then order order. Extra rows past the
  slot count: `group_extra_row_depth`.
- Formation frame = the leader's current path segment (turns only at waypoints; on the last segment it
  is the heading toward the destination). Chosen over the ship nose (turns during braking and
  corrections) and over "leader → destination" (undefined at arrival).
- Group speed: `group_speed_fraction` (0.9) × the lowest cruise speed, cruise = min(max_speed,
  autopilot_thrust_fraction × thrust / mass / linear_damp) (the real terminal speed, not a
  constant). The fraction leaves the slowest follower speed to close gaps. A player-only order also
  counts the escorts that will follow it.
- Obstacles: asteroids (`nav_radius` = collision radius) and stations (registered in the instance
  registry as kind `station`, radius = half the mesh XZ diagonal around the mesh, which sits 800 m off
  the node). Leader: radius ≥ `group_obstacle_min_radius` 5 m, clearance `group_path_clearance` 40 m;
  waypoint = crossing of the tangent lines from both segment ends (side: shorter, not inside another
  circle), split recursively to `group_path_max_depth` 4; built for a 2 % larger circle
  (`GroupPath.TANGENT_SLACK`) — without it the tangent segments read as blocked again and the live
  belt path had near-duplicate waypoints. Re-check of the segment ahead every `group_replan_sec` 0.5 s.
  Intermediate waypoints are flown at the speed limit (no braking), passed within
  `group_waypoint_radius` 40 m.
- Follower avoidance: every `group_avoid_check_sec` 0.25 s, all obstacles, clearance
  `group_avoid_clearance` 25 m, checks the line to the slot `group_avoid_lookahead_sec` 1.5 s ahead
  (without lookahead a ship in its slot saw the obstacle only when it was on it: 4 m from the edge in
  GroupMoveCheck; with it 14 m).
- Ending: leader arrives → followers fix their slot around the stopped leader and complete on arrival;
  leader order ends early (stop, new order, attack, N-20) → followers complete at once (escorts are
  then not away and fall back to formation on the player); leader destroyed → followers go to their
  slot at the destination. `queue_mode` "append" = "replace" as before F4 (no order queue exists).
- Formation in Tactical (user decision + this decision): FormationController ticks in Pilot mode and
  in Tactical while the player ship has a move order. Not when the player ship is idle in Tactical
  (deviates from the plan's recommendation "both modes"): with formation always on, an escort sent to
  a point in Tactical would fly back to the player the moment it arrives. Now it stays until the
  player ship moves again. The plan left this to me.
- Fixes found on the way:
  1. FormationController slot transform mirrored every slot through the player ship (`UP × forward`
     is left, and `forward × z` put "+Z behind" in front): the V-wing flew ahead of the player. Now the
     same basis as WarpFormUp (`FormationController.frame`).
  2. A new move order did not clear the pilot's HOLD_FORMATION goal: after arrival an escort flew
     back to its stale slot point. `_on_tactical_move` clears it (formation returns with the next
     push, as after an attack order).
  3. Fleet ships wandered back to their spawn point after an order (wander anchor fixed at spawn,
     `fleet_default.wander_radius` 50). Now the anchor moves to the arrival point on
     `navigation_order_completed` (player_fleet only) and `fleet_default.wander_radius` = 0 (hold).
  4. **The player ship never moved under a tactical order in a running game** (pre-existing since the
     P2 command path, not seen by headless checks that have no command stream): Session (priority −10)
     copied the neutral Tactical command into the ship inputs, `Ship._physics_process` (parent) applied
     the forces, and only then the child AIPilot wrote its inputs, which the next copy replaced. Seen live
     (leader at input_forward 0.82, speed 0). Session no longer copies a non-pilot command while the
     ship has a tactical order (and is not forming up for a warp).
- Path display: new [I+M owner] `group_path_changed(ship, path)` (remaining points; empty = end),
  mirrored to the leader's owner; ShipPips draws it in Tactical (UITokens GROUP_PATH_*).
- Metric: `AIPilot.path_plan` (plan, re-plan checks, follower avoidance checks).
Spec updated: yes

## 2026-11-28 — R1b: AI and fleet findings of the spec review (stances, orders, selection, metrics)

Source: `docs/plan/spec_review.md` Review B, user decisions 2026-11-28. Results per finding:
spec_review.md "R1b results".
- B-1 stances (user decision): built as `system-ai_behavior.md` §4.1. Hold Fire never engages on
  its own. Defensive engages only an attacker of itself (self-defence; technical choice: a ship
  outside the queue is its own group) and escorts fan out when a queue member **or the player
  ship** is hit. Aggressive engages any contact, also en route and in formation. Idle fleet ships
  follow the same rules. Mechanism: `AIController` keeps a contact list (bodies of the profile's
  `detection_groups` inside DetectionVolume) and an attacker set (from `ship_damaged` on its
  instance bus); in PURSUE / ENGAGE it sets `AIPilot.engaging`, and the pilot flies the behavior
  goal instead of the order / formation slot (priority 1b) but keeps both, so the ship returns
  after. Autonomous engagement is not an order (not "away"). Ships with no owner have no stance
  and act as AGGRESSIVE (hostile AI as before). An explicit attack order still runs at every
  stance; Hold Fire flies and aims without fire (as built since F3; open for the designer).
  Spec updated: yes
- B-2: a repeat `request_tactical_attack` on the current target is ignored (no re-entry, circle
  held). Spec updated: yes
- B-3: PURSUE / ENGAGE end when the target leaves DetectionVolume. `ai_target_acquired` now on
  entering PURSUE, `ai_target_lost` on leaving PURSUE / ENGAGE (both reserved, no listeners).
  Spec updated: yes
- B-4: `EscortQueue.remove` sends `request_tactical_stop`; `AIPilot` stop also clears
  HOLD\_FORMATION; `AIController` stop moves a fleet ship's anchor to its position.
  Spec updated: yes
- B-5: mine orders no longer mark a ship away. Spec updated: yes
- B-9: `TacticalInputHandler` selects / drags / opens the menu only on fleet ships whose
  `owner_peer` is the local peer (0 = the server's own peer on the server). Spec updated: yes
- B-11 (user decision): `InputManager` sends a neutral command while the system map is open.
  Spec updated: yes (command_input §3, fleet §5.1; UI spec line reported to the combat/UI agent)
- B-12: `ShipDefinition.default_stance` (default 1). `StanceController` records it on spawn and
  falls back to it; a ship leaving the queue clears its per-ship value (= class default; was
  fixed DEFENSIVE, same value today). Spec updated: yes
- B-14: `FleetCommand.mode_switch` (PlayerState.request_mode emission), `.selection_size`
  (SelectionState), `.escort_queue_size` (EscortQueue of the local peer), `Physics.active_bodies`
  (GameBootstrap, group `physics_bodies`, 1 Hz). Spec updated: yes (core_spec §7, SYSTEMS.md,
  physics spec §12, fleet §7)
- B-20: `AIProfile.detection_groups` (PackedStringArray; default `player`, fleet `enemies`); the
  unbuilt `flee_*`, `faction`, `personality` lines removed from both `.tres` and the spec.
  `InstanceIsolationTest` fleet ships now use `fleet_default` (with `default` they would target
  the player ship). Spec updated: yes
- B-8: Shift-append removed; every order is sent `"replace"`. B-7 / B-10 / B-15: spec text per the
  user decisions. B-32: drag threshold → `GameplayBalance.tactical_drag_threshold_px` (8).
  Spec updated: yes
- B-19 deviation logged (server direct reads kept: EscortQueue / StanceController →
  `Session.router`, FormationController / GroupMove ship reads, follower reads the leader node,
  Session reads `AIController.has_tactical_order()`): same process, server only; a signal
  round trip would add delay or a request/answer pair for a plain read. Spec updated: yes
  (fleet spec §2 "Direct reads (deviation)")
- Spec-only: B-13, B-16, B-17, B-18, B-21, B-22, B-24, B-25, B-27, B-28, B-29, B-30, B-31.
- Test: new headless `test/StanceCheck.tscn` (numbers in spec_review.md R1b results).
Spec updated: yes

## 2026-11-28 — R1a: weapons, core, world and UI findings of the spec review

Findings from `docs/plan/spec_review.md` (D-1, D-2, D-3, D-4/A-1, A-2, A-5..A-9, D-26, C-13,
C-16, C-19, C-21, C-22, C-24, D-13, D-16, D-25).

- **D-1 heat:** passive cooling runs always, also during the overheat lockout (weapons spec §7
  already said so; `HardpointComponent` stopped cooling while locked, so heat stayed at capacity,
  the first shot after the lockout overheated again and a held trigger never fired again). The
  `phase-heat_power_timing.md` pseudo-code had the same bug and is fixed. Spec updated: yes
- **D-2 shields (user decision):** any hit, shield or hull, resets the shield regen delay.
  `DamageResolver` sets `time_since_last_hit = 0` on a shield hit; `Ship.apply_damage` already
  did it for hull hits. Spec updated: yes
- **D-3 beam:** damage per beam hit = `damage_per_second × physics tick` in `DamageResolver`
  (one hitscan per tick). Before: full `damage_per_second` per tick (about 60× too much). No
  loadout uses the beam yet. The phase-heat accumulator plan is marked as not built. Spec updated: yes
- **D-4 / A-1 hardpoint damage (user 2026-11-28, revised):** deferred to `docs/todo.md`. No code
  change. Specs mark hardpoint damage states, the component split and `hardpoint_destroyed` /
  `hardpoint_state_changed` as "not built yet (todo)": all hits are hull hits now. The re-emit of
  `hardpoint_destroyed` on every hit is left: it is dead code (the lookup never finds a hardpoint)
  and needs more than a one-line guard. A-8's hardpoint thresholds stay for the same reason.
  Spec updated: yes
- **A-2:** `ship_hull_changed`, `ship_shield_changed`, `ship_power_changed` deleted (bus,
  catalog, emits). They fired every frame per ship with no listener; the HUD polls (N-10).
  Spec updated: yes
- **A-5:** starting escorts join the escort queue with `rec.escort.add()` on the server, not by
  emitting the client request `request_tactical_add_to_escort`. Spec updated: no (no spec text)
- **A-6:** `GalaxyContainer` uses the viewport camera (no `/root/Main/GameCamera` path, no
  group); `ShipPips` reads ships from the shown instance's `EntityRegistry` (like Radar), not
  the `ships` group. Spec updated: no (rule already in core_spec)
- **A-7:** `Vector2` world-space math in SnapshotServer and FoldCharge replaced by `Vector3`
  with Y = 0. Spec updated: no
- **A-8:** `GroupPath.TANGENT_SLACK` → `GameplayBalance.group_path_tangent_slack`, asteroid spin
  → `GameplayBalance.asteroid_spin_max`. Spec updated: no
- **A-9 / D-26 metrics:** `HitDetection.component_resolve` wraps
  `DamageResolver._on_projectile_impact`; `Camera.update` wraps `GameCamera._physics_process`.
  Weapons spec §13 now names `dumb_active_count` / `guided_active_count`. `Physics.active_bodies`
  is set by GameBootstrap (R1b). Spec updated: yes
- **C-13:** `StarField` listens to `shown_location_changed` and sets `current_system` itself;
  the temporary record for systems outside the catalog moved to `StarField.record_for()`.
  Emitter of `shown_location_changed` is `LocationManager` in the locations and warp specs.
  Spec updated: yes
- **C-16 / C-21:** stale comments fixed (WarpConfig, FoldCharge, Asteroid). The unread
  generator manifest keys stay (their rng draws fix every generated system and the golden
  file); a comment in `SolarSystemGenerator.generate` lists them. Spec updated: no
- **C-19:** a sleeping body beyond the far distance is now sent once asleep (it was marked as
  sent on a turn it was skipped). Spec updated: no
- **C-22:** `LocationsConfig.entry_ring_fraction` default 0.05 (= data). Spec updated: no
- **C-24:** WarpStreakView lighting and camera values → `WarpConfig` (`camera_fov`,
  `camera_far`, `view_*`); LocationDirectory seed fallback from `world_config.galaxy_data`;
  temporary star record values → `GalaxyDataConfig.fallback_*`. Spec updated: no
- **D-13:** literal colours in PilotHUD, Radar, GalaxyStar → `UITokens`. UI spec now says
  UITokens is an autoload script with constants, not a `.tres`. Spec updated: yes
- **D-16:** `ui/UITheme.tres` deleted (only CombatTest applied it; the game never did).
  Spec updated: yes
- **D-25:** old `ui/pilot/PilotHUD.gd` deleted; `test/PilotHudTest` uses `ui/PilotHUD.tscn`.
  Spec updated: no
- New headless check `test/CombatRulesCheck.tscn` (D-1, D-2, D-3).

## 2026-11-28 — R2 (reduced scope): physics-only audit, spawn heading, Hold Fire attack order, leftovers
Scope cut by the user (close the branch): flown warp departure / arrival, middle drag retune and
PhysicsOnlyCheck are not built; they are in `docs/todo.md` "Physics". Results per item:
`docs/plan/spec_review.md` "R2 results".
- Audit of ship motion writes (gameplay, core, ui): allowed = spawn placement (ShipFactory),
  Y = 0 backstop, client replicas (SnapshotClient, client_spawn yaw), warp streak stand-ins (not
  ships). Gap against the rule: warp arrival spawns the fleet at rest and pre-turned; departure has
  no burn (todo). `SpaceBody.apply_impulse_at` has no caller (left). Rule and exception table:
  `system-physics_and_movement.md` §2.1. Spec updated: yes
- Spawn heading: `ShipFactory.spawn_ship(..., yaw)` (new last argument, default 0) sets the heading
  with the position before the body enters the tree. LocationManager passes it for the new game,
  the starting escorts (player heading; no rotation after spawn), peer join, client replicas and
  warp arrival. No `rotation` write on a ship remains in LocationManager. Spec updated: yes
- Hold Fire + explicit attack order (user decision 2026-11-28): the order overrides Hold Fire, the
  ship attacks and fires (`AIController._attack` skips the hold-fire check in TACTICAL_ATTACK).
  Hold Fire only stops autonomous engagement. StanceCheck case "hold fire attack order".
  Spec updated: yes (system-ai_behavior.md §4.1; one-line pointer in system-fleet_command.md)
- SnapshotServer `!is_inside_tree` errors (FlightCheck): entities registered on spawn but added to
  the tree a frame later (deferred add) are skipped, also the controlled ship for the far rule.
  FlightCheck now 0 errors. Spec updated: no (no behaviour change)
- NetLagTest quits after DONE. The ProjectileManager `!is_inside_tree` errors at its end did not
  appear in the R2 run (0 errors; they came from the battle running on after DONE); the C# was not
  changed. Spec updated: no
- Shield mesh radius heuristic moved to GameplayBalance (`shield_radius_min` 3, `_scale` 4,
  `_mass_ref` 1000, `_exponent` 0.33; same result). Spec updated: no (placeholder visual tunable)
- Spec drift in the owned specs: C-2 (camera-fly sentence deleted), C-5 (sky body `offset_deg`),
  C-6 (entry point wording: the side the fleet came from), C-11 (`disable_mode` not used), C-15
  (`warp_transition_started` jump only, `PlayerRecord.loadout`), C-26 (passed boxes ticked), B-6
  (drag sets top speed and coast time; middle drag is a todo). Spec updated: yes

## 2026-11-28 — R3: spec drift pass (documentation only)
No code, scene or data change. Every spec text was checked against the code (code = truth unless a
user decision says otherwise). Results per finding: `docs/plan/spec_review.md` "R3 results".
- Archived with `git mv` to `docs/spec/.archive/`: `CODE_CLEANUP_SPEC.md` (A-24),
  `TIER3_BREAKDOWN_PLAN.md` (A-25), `system-vfx/system-combat_vfx.md` (D-24). Empty folder
  `docs/spec/system-chunk_streamer/` removed (C-20). Spec updated: yes
- `core_spec.md §7` is the one canonical metric table (A-11): added the `EffectsService.*`,
  `GalaxyMap.*`, `StarField.generate`, `UI.pilot_hud_update` metrics that the code writes; removed
  the ChunkStreamer rows. `system-performance_monitor.md` and `docs/SYSTEMS.md` point to it; the
  perf spec lists the 21 debugger monitors as built (A-10, A-12, A-13). Spec updated: yes
- Major rewrites to as-built text: `system-game_event_bus.md` (scope table without deleted rows,
  reserved signals marked, emitter / listener columns from the code, EntityRegistry instead of
  `instance_from_id`, `ship_damaged.amount`, warp states / reasons; A-3, A-4, A-14..A-20),
  `system-camera.md` (no CameraSettingsResource: `@export`s on GameCamera; tilt curve 45°→90°;
  speed-based cursor blend; visual layer convention moved here from the solar system spec; C-4,
  C-23, C-25), `system-galaxy_map.md` (container navigation, instant open / close, three config
  resources, GalaxyStar as Area3D overlay; C-1, C-10, C-23), `feature_spec-pilot_galaxy_transition.md`
  (ascent / crossfade / Star.gd text removed, selection built; C-3, C-9), `system-solar_system.md`
  (generator + planet visuals only; SolarSystem, OriginShifter, exclusion zone, orbit drift,
  layer section, old signals and metrics removed; C-7, C-25), `phase-damage_resolution.md` and
  `phase-heat_power_timing.md` (implemented, per-instance DamageResolver, as-built algorithm;
  D-5..D-7), `system-weapons_and_projectiles.md` (WeaponDefinition + weapon.tres, 4 weapons,
  DamageTypeData, signals on LocationEventBus, guidance auto_lock only, heat from GameplayBalance;
  D-8..D-10, D-27), `system-effects.md` (signals and payloads, warp field on CHARGING, Q4/Q5 warp
  visuals, 17 atoms / 16 composites, editor not built, no BeamRenderer metric; D-12, D-22, D-23),
  `system-ui_design.md` (real UI tree, UI_SCALE 2, one slot per hardpoint, square panels, tactical
  HUD as built, target lock not built, hit flash on shield hits, system map neutral command;
  D-14, D-15, D-17..D-21, B-11), `system-ship.md` §3/§4/§15 (ShipDefinition, FactionData; B-23),
  `system-netcode.md` (§3 P1 text, start location, fire events, 100 km radius, no loadout request;
  C-8, C-17, C-27), `system-instance_isolation.md` (celestial world set on show, registry kinds;
  C-12, C-14), `CLAUDE.md` directory map + addon autoloads (A-26), `agent_brief.md` (ServiceLocator,
  old star rows, Jolt version; A-22). Spec updated: yes
- Not edited (owned by R2): physics, AI pilot, AI behavior, locations, warp transition specs. Their
  dead refs (B-26: `phase-physics_forces.md`, ChunkStreamer) stay for that owner.

## 2026-11-28 — Flown warp departure and arrival, PhysicsOnlyCheck

- Departure burn (`system-warp_transition.md` §2.5): once formed up (or timed out) and fully
  charged, the lead gets full forward thrust on the travel heading for `departure_burn_sec` 1.5
  (new `PlayerRecord.warp_thrust`, applied by Session with the neutral heading command); escort
  slots are pushed `lead velocity × departure_burn_sec` ahead. Then `WarpDrive.hold` is released
  and the drive departs. The hold now ends after the burn, not at formed up: both warp kinds depart
  at `max(charge, forming up) + burn`; the drive stays CHARGING during the burn (damage still
  interrupts). Spec updated: yes
- Flown arrival (§5): the fleet spawns facing and moving along the travel heading at the exit
  speed (`arrival_speed` 150, capped by the slowest ship's `max_speed` and drag-limited top
  speed, `ShipFactory.top_speed`), not at rest facing the entry `heading_deg` (closes the
  "saved-yaw snap" todo). A `WarpFormUp` on the arriving fleet pushes the slots; the lead gets
  reverse thrust `-clamp(forward speed / (accel × arrival_brake_response_sec 0.3), 0, 1)` until
  below `arrival_stop_speed` 2 or `form_up_timeout_sec`. Initial velocity is spawn state:
  `ShipFactory.spawn_ship(..., yaw, velocity)`, physics spec §2.1 exception row widened.
  Spec updated: yes
- `test/PhysicsOnlyCheck.tscn`: headless source scan of gameplay/, core/, ui/ for motion writes,
  reviewed count per file; fails on a file over its count (mutation-tested). Spec updated: yes
  (physics §2.1)
- LocationWarpTest: fold timing includes the burn; new checks departure burn speed, arrival
  speed and brake; departure offsets recorded as the slot for in-slot escorts only (a form-up
  timeout left an out-of-slot escort's measured offset, a false FAIL). 46 ok / 0 FAIL.
- Not done: middle base drag retune (B-6) and the StressTest after it. Spec updated: n/a

## 2026-11-28 — PhysicsMotionCheck (runtime physics-only guard)

- `test/PhysicsMotionCheck.tscn` wraps a test scene and checks each simulated ship per physics
  frame against one physics step (position = v × dt, yaw = ω × dt, Δv and Δω within the thrust /
  torque / drag budget, 25 % margin). Skips contacts, first samples, replicas, frozen ships,
  sleeping instances (`can_process` false: the space is paused, the velocity stays), and test
  metas `test_driven` / `test_teleport`. Mutation test: planted velocity, position and yaw writes
  in AIPilot each caught on their frame (FlightCheck alone still passed with them).
  Spec updated: yes (physics §2.1)
- Results, all PASS, 0 over: FlightCheck 10 767 ship-frames, GroupMoveCheck 34 432, StanceCheck
  6 328, WarpInterruptCheck 32, CombatRulesCheck 536, LocationWarpTest 29 063, InstanceIsolationTest
  (90 s) 32 410. Worst ratio to bound: accel 0.78, spin 0.79, position 0.15. GuidedHitCheck cannot
  be wrapped (relative node paths). Not covered: remote clients (replicas are skipped by design),
  HostedSessionTest, StressTest.
- LocationWarpTest: the fly-out push ship gets `test_driven`; the F5 wingman teleport gets
  `test_teleport` (both test-only, allowed by §2.1). Spec updated: n/a

## 2026-11-28 — Warp view: no flip, system backdrop (user decision)

- In-system warp streak view: the stand-ins face the travel direction for the whole transit and do
  not flip to brake. A retarget still turns the formation smoothly (`flip_sec` renamed `turn_sec`).
  The map kinematics keep the flip point. Spec updated: yes (warp_transition §2.2, §6)
- The streak view shows the system backdrop: its own `GalaxyContainer` (PILOT_LOCK, bound to the
  view camera) for the galaxy stars, the departure kind's `nebula` layer (new static
  `LocationBackdrop.build_nebula`, same system seed), and `LocationBackdrop.star_lights` at the
  fleet's sampled map position every `light_update_sec` (replaces the fixed `view_sun_*` light).
  Location content (ships, asteroids, star bodies, planets) stays out. Spec updated: yes
- Verified in LocationWarpTest: stars, nebula and lit ships during transit; no turn at T/2.

## 2026-11-29 — Space dust

Every location kind gets a space dust background layer: an `asteroid_field` layer with tiny
self-lit specks (new optional `emission` param on `asteroid_field`, `backdrop_debris.gdshader`
`emission` uniform). Gives a motion cue in empty space. No new layer source or code path: dust
is data. Each speck is one flat triangle (an `emission` layer uses a 1-triangle mesh, yaw-only rotation). Values: count 500, depth 0.1–1.5, size 0.003–0.008, spread 4, parallax 0.5.
Spec updated: yes (system-locations.md §4.5, §4.6)

## 2026-11-29 — Space dust sparkle

Dust triangles tumble on the GPU: `backdrop_debris.gdshader` rotates each MultiMesh instance
about a random axis (`tumble_speed`, per-instance speed 0.5–1.5×) and scales emission by
|facing|^`glint_power`, so a speck flashes when face-on and thins to an edge. The shader now
uses `cull_disabled` (back faces of a tumbling triangle must show; closed rocks are unchanged).
Dust: `tumble_speed` 1.5, `glint_power` 3, emission raised to (0.9, 0.93, 1.0) for the peaks.
Spec updated: yes (system-locations.md §4.5, §4.6)

## 2026-11-29 — Space dust fixed screen size

New `asteroid_field` param `pixel_size` (shader uniform): when > 0 the vertex shader scales each
instance to that many screen pixels at its view depth (`2 · depth / (P[1][1] · viewport_h)` per
pixel), replacing its instance scale. Dust uses 1 px (first 2 px, halved after user review); `size_min` / `size_max` removed from the
dust layers. Rocks keep `pixel_size` 0 (world size).
Spec updated: yes (system-locations.md §4.5, §4.6)

## 2026-11-29 — Ship parts from .blend; per-part collision fixed

`axum-fighter-1` now loads `parts.blend` (copy of `assets/blender/axum-light-craft.blend`)
through Godot's Blender import; `assets.parts` names the file. Collision objects renamed
`<part>-hitbox-convcolonly`. Bug found: Godot strips `-colonly` on import, so the body took the
part mesh's name and was auto-renamed; `ShipFactory` never found it and every ship used the
2×1×4 placeholder box. The factory now looks for `<part>-hitbox`; shapes are convex (dynamic
Jolt body). Checked all four variants: same visual bounds and hardpoint directions as
`parts.glb`; donut port/stbd hardpoints were swapped in the old GLB (the .blend is correct).
Spec updated: yes (system-ship.md §5)

## 2026-11-29 — Ship vertex colour codes, faction surfaces, engine points

User decision: vertex colours are codes, not blend weights. R primary, G secondary, R+G glow,
B engine; other codes reserved (fall back to primary), alpha reserved. New `ShipSurface`
resource (roughness, metallic, clearcoat, clearcoat roughness, rim, rim tint) per faction slot;
faction `glow_color` / `glow_strength` / `engine_color`; engine strength fixed in
`GameplayBalance.engine_glow_strength`. `accent` removed from faction colours (no channel).
`ShipFactory` caches one material per (class, faction) and derives `EngineEmpty_*` markers
from B face islands (cached per mesh). First-pass B paint on the axum-fighter-1 engine nozzles.
Spec updated: yes (system-ship.md §Faction colour scheme, system-weapons §Weapon Colorization,
system-effects §follow-ups)

## 2026-11-29 — Engine streamers

`EngineStreamer` (new, `gameplay/effects/`): a world-space ribbon under each `EngineEmpty_*`
marker, rebuilt per frame from a distance-sampled point history; width and alpha taper to the
tail; colour = faction `engine_color` via vertex colour, one shared additive material. Not
built headless; idle while not visible. Tunables in `GameplayBalance` "Ship Visuals". Metric
`EngineStreamer.update`. `PhysicsOnlyCheck`: `ShipFactory` reviewed count 4 → 5 (marker
placement on its part). Known: `WarpStreakView` was already 1 over its reviewed count.
Spec updated: yes (system-effects.md §6 and §9, core_spec.md §7)

## 2026-11-29 — Explicit ship inertia (gyration_radius)

Per-part hull collision (dfd5a78) made Jolt derive inertia from 10–12 m convex hulls instead
of the 2×1×4 placeholder box. Patrol I_yy 1,250 → 7,190 (~46°/s → ~8°/s); interceptor
833 → 11,800. `Ship.initialize_stats` now sets `inertia = mass × gyration_radius²` (new
`base_stats` key, 1.29 m = old box value) on every axis, so hitbox art no longer sets
handling. Centre of mass stays automatic. User chose this over retuning `max_torque`.
Spec updated: yes (system-physics_and_movement.md §4, §8, open questions; system-ship.md base_stats)

## 2026-11-29 — Braking-curve steering, axum turn retune

Old tuning (pre-dfd5a78) already turned slowly: patrol 180° in 4.1 s, peak 46°/s, and
`angular_drag` 4.5 capped spin speed in ~0.2 s, so turns read as a constant rate. Lowering the
drag exposed bang-bang steering chatter at the target (9°/s). `_compute_steering_torque` now
follows `ω_target = sign(e)·min(√(2·α·|e|), k·|e|)` with torque `I·(ω_target − ω)/Δt` clamped
to `max_torque` (k = `GameplayBalance.steering_settle_gain`, 8/s). Axum fighter:
`angular_drag` 4.5 → 0.5, `gyration_radius` 1.29 → 1.03. Patrol: 180° in 1.45 s, peak 223°/s,
visible spin-up and slow-down, 0°/s jitter when settled. Corvette data unchanged.
Spec updated: yes (system-physics_and_movement.md §Assisted Steering)

## 2026-11-29 — Sky bodies approach in the warp view

User idea: a planet should move into view under the playfield at the end of a warp. Chosen:
no persistent system backdrop and no real distances. Each location keeps its own `planet` /
`star_body` layers; `WarpStreakView` builds the departure and destination sets
(`LocationBackdrop.build_sky_bodies`) and drives them on transit time: the departure set slides
off opposite to travel and shrinks over the first `sky_approach_sec`; the destination set enters
from the travel direction and eases into its location placement at `end_time`, so the arrival
fade hands off to the same body in the same place. Retarget rebuilds the destination set.
Planet shaders write ALPHA (transparent pass, no depth), so sky materials get render priority
+1 (after the far-pinned galaxy stars) and streaks priority 10. `PhysicsOnlyCheck`:
`WarpStreakView` reviewed count 5 → 8 (all visual nodes in the view's own world).
Spec updated: yes (system-warp_transition.md §2.2, §6, §9; system-locations.md §4.5)

## 2026-11-29 — Backdrop composite under ships; gas giant band bake

User report: at the end of a warp to a gas giant the planet "swallowed" the ships, and the
gas giant lagged. (1) The warp view now hides its sky bodies on arrival (`WarpStreakView.arrive`).
(2) Root cause in the location view: `scene_backdrop.gdshader` was `depth_test_disabled` at
`render_priority` 10, so the composite drew over opaque ships wherever a planet covered them.
Now its depth is pinned to the far plane and tested (ships occlude it); priorities: galaxy
billboards / proc field −2, composite −1, gameplay effects 0+. (3) Gas giant cost was 14 octaves
of 3D gradient noise per pixel per frame, not a texture. A volume SDF was considered and
rejected: raymarching adds steps and keeps the noise cost. Bands and storm are baked once per
planet into a 1024 × 512 equirectangular texture (`planet_gas_giant_bake.gdshader` in a
`SubViewport`, `UPDATE_ONCE`); the sphere shader samples it with per-latitude longitude scroll.
The storm no longer drifts relative to the bands. Live: ships stay on top of the gas giant in
the warp view and after arrival; bands render from the bake.
Spec updated: yes (system-camera.md celestial pass, system-solar_system.md planet shaders,
system-warp_transition.md §2.2)

## 2026-11-29 — Planet bake + shading model (spec only)

Reference: Sebastian Lague, Geographical Adventures (`Terrain.shader`): baked colour + normal
maps, normal blended with the sphere normal, soft day/night blend, night colour (grey terrain ×
night ambient + city lights + fresnel rim), `pow(dot(N, up), 3)` relief term. User approved
steps 1 (rocky bake: colour, object-space normal, emissive mask; shared shading include) and 2
(gas giant band normal). Step 3 (scattering atmosphere) deferred. Object-space normals chosen
(sphere spins about Y only: no tangents). `ambient` replaced by `night_ambient`;
`band_texture_width` renamed `bake_texture_width`. Molten flow animation becomes an emissive pulse.
Spec updated: yes (system-solar_system.md §3, §7, §9)

## 2026-11-29 — Planet bake + shading model (implemented)

Implemented §3.1/§3.2 of system-solar_system.md: `planet_surface_bake.gdshader` (colour +
specular, object-space normal + emissive mask), gas giant bake second pass (band normal),
`planet_shading.gdshaderinc` (Lague-style day/night model), sphere shaders read 2 textures.
Live fixes found in testing: (1) `return` is not allowed in a `fragment()` (bake shaders failed,
planets rendered white) — passes moved into functions. (2) Bake viewports need `transparent_bg`
+ `blend_disabled` to keep the A channel masks. (3) `sin` hash lost precision at large noise
coordinates (block grid) — replaced by a sine-free hash, seed range ×100. (4) Relief tuned down
(rocky 0.15, gas giant 0.03), night colours brighter, gas giant bake 2048, sphere 128 × 64.
Live: gas giant smooth bands, soft terminator, visible night side and rim; terrestrial relief at
the limb. Atmosphere (step 3) not changed.
Spec updated: yes (system-solar_system.md §3)

## 2026-11-29 — Soft atmosphere edge; bake viewports under the scene root

User: atmospheres had a hard edge. Cause: the fresnel rim peaked at the shell's outer silhouette.
`planet_atmosphere.gdshader` now ray-marches the air segment (shell minus planet, 8 samples,
exponential density, sunlight + twilight + forward scatter): the path length goes to zero at the
silhouette, so the glow fades out. `atmo_rim_power` replaced by `atmo_scale_height` / `atmo_glow`.
Also: bake viewports moved from the planet to the scene root (a bake nested in a location
instance's UPDATE_DISABLED SubViewport rendered late: gas giant missing for a moment at first
arrival). Live: soft blue / twilight rim on the terrestrial planet in the warp view and location;
gas giant present at first arrival. FPS drop seen earlier was macOS Low Power Mode (user).
Spec updated: yes (system-solar_system.md §3.1, §3.3)

## 2026-11-29 — Sky layers slide with camera tilt (tilt_follow)

User: nebula / planets / star bodies stayed fixed on screen while the zoom tilts the camera
(45°–90°); galaxy stars move correctly. Stars: container follows the camera position with a
world-fixed rotation (`GalaxyContainer._pilot_lock_transform`). Sky layer roots copied the
camera basis. Options: A world-fixed like the stars (planets can leave the screen at close
zoom), B partial follow. User chose B (try first; A if it does not work). New
`LocationBackgroundLayer.tilt_follow` (default 0.5): root rotation =
`SKY_REF.slerp(camera_basis, tilt_follow)`, `SKY_REF` = straight-down camera. Warp view uses the
same rule. Asteroid fields unchanged (already world-rotated).
Spec updated: yes (system-locations.md §4.5 and §4.6 table, system-warp_transition.md §2.2)

## 2026-11-30 — Planet sun direction in the sky frame
The terminator moved across planets during approach and zoom. Cause: `sun_direction` was a fixed
world vector, but the planet sits under a sky root that turns with the camera (`tilt_follow`, and
the 60° warp camera). Fix: `Planet.gd` sets `sun_direction` each frame from the parent sky-root
basis (`parent_basis × SKY_REFᵀ × to_sun`), so light turns with the body. At tilt 0 the result is
the same as before.
Spec updated: yes (system-solar_system.md, Lighting).

## 2026-11-30 — Warp streak view: hard cut, no fade
User decision: no fade in or out of an in-system warp. The view cuts at both ends. The cut is
hidden by camera match: the view camera starts at the shown camera pose (relative to its ground
focus point), blends to the framing pose over `camera_blend_sec`, and blends back before
`end_time`. Streak energy dims at low speed (`streak_dim_speed`). The fold (jump) keeps its
flash and black fade (`arrival_fade_sec`); the streak view uses `streak_arrival_fade_sec` (0).
Spec updated: yes (system-warp_transition.md §2.2, defaults).

## 2026-11-30 — Bodies and sites; sky bodies from geometry
User decision: a planet can have many locations around it (orbit, stations, moons, later
derelicts); a site can also have no body. Planets and moons are bodies. Body-anchored sites
(`at_planet`, `at_station`, new `at_moon`) roll on a per-body RNG
(`hash(galaxy_seed + system_id + "/body/" + i[/j])`), so a new body kind changes only that
body's sites. The backdrop `planet` anchor and the `planet` kind layer are removed: every
location shows the planets and moons it can see, by map geometry (apparent size threshold, max
count, largest nearest), each lit from the star, so the far side of a planet sees a crescent.
New kind `moon_orbit` (at_moon). Generated systems change once (user accepted 2026-11-30).
Skipped: an `around_planet` placement with random angles (add with the first derelict kind);
per-body bake cache (each instance bakes its bodies once).
Spec updated: yes (system-locations.md §4.2, §4.5, §4.6, §5.1; system-warp_transition.md §2.2).

## 2026-11-30 — System sky: one persistent system layer
User decision: the camera sees 3 layers at 3 scales (play, system, galaxy). The system layer is
a small 3D model of the system (proportional, not to scale) that stays across the system's
locations and in-system warps. Replaces the per-location sky bodies, the `nebula` / `star_body`
kind layers and the warp view's two sky sets. Problems fixed: (1) a planet seen from both warp
ends zoomed out and back in (two copies, scripted slide); (2) moons were small and their orbit
plane was lost (screen-ring placement); (3) lit side did not match the star (map light on a
non-geometric placement). New: `SystemSky` (own World3D and SubViewport, camera copies the
shown camera rotation, eye at the location's map position + small play parallax, height
`eye_height`; composited under the celestial texture in the same quad, no render-order change), moons larger (`moon_scale`) with small orbit tilt, warp eye flies the path with
`mid_slow` easing (slower between bodies). Planet surfaces write depth (`depth_draw_always`).
Spec updated: yes (system-locations.md §4.2, §4.5, §4.6, §4.7 new, §10;
system-warp_transition.md §2.2, defaults; system-camera.md render order, layers).

## 2026-11-30 — System sky tuning: anchored eye, power path, obstacle curve
User feedback: planets must be much closer (as if about 200 km above some planet and moon
surfaces), a stronger slow-down between bodies is fine, and warps must curve around obstacles
like the sun. Anchored sites (at_planet / at_station: planet; at_moon: moon) place the eye at a
200 km scale altitude above the body (`km_per_radius_unit`), 45° from its up axis toward the
site. Warp eye progress `P(smoothstep(τ))` with `path_power` 3 replaces `mid_slow`; path points
inside a star or body clearance sphere are pushed out (curve around). Visual only: the fleet's
map path stays straight.
Spec updated: yes (system-locations.md §4.7).

## 2026-11-30 — Body sites at a seeded angle; close-range planet detail
User decisions: (1) body sites (at_planet, at_station, at_moon) no longer sit on the side away
from the star (always the night side in the system sky); each sits at a hash-seeded angle
around its body (no RNG stream draw; site positions change once, golden rewritten). (2) Close
to a planet the baked texture is blurry: the surface shader fades in procedural fbm detail and
bump near the surface only (distance / radius), so the far look is unchanged.
Spec updated: yes (system-locations.md §5.1; system-solar_system.md §3.2a).

## 2026-11-30 — Spawn zone `location` key
The seeded site angle moved sol_start's station_1 nearest to the authored `belt_patrol` zone, so
the start location got 4 pirates. An authored spawn zone may now name its location (`location`,
local id); without it the zone still attaches to the nearest location. sol_start `belt_patrol`
→ `belt_1`.
Spec updated: yes (system-locations.md §4.2).

## 2026-11-30 — System sky: one eye plane, bodies 1000–5000 km below
User feedback: 200 km is too close (1000–5000 km feels good), and all sites must look as if on
one plane so a warp does not zoom planets in and out. The eye now always flies at system-sky
y = 0; each body sits below it by its radius + a seeded per-body altitude (1000–5000 km scale),
stars by `star_depth`. Anchored eye = over the body, offset toward the site angle. The warp
eye stays on the plane, curves around stars on the plane, and flies over bodies. Removed:
`eye_height`, `play_parallax`, `surface_altitude_km`, `anchor_view_deg`, `moon_tilt_max_deg`.
Spec updated: yes (system-locations.md §4.7).

## 2026-12-01 — System backdrop spec: Site Plane, Site Band, owner, Exclusion Zones; model moves
User design (reviewed as a Figma spec, now in system-locations.md §4.7): one Site Plane holds all
sites; the backdrop model slides so the shown site is under a camera at a fixed height (zoom
never moves it). Bodies: Option 1, every body top a fixed `offset` below the plane (Options 2
random and 3 star plane rejected; kept as test switches). Body sites sit in the owner's Site Band
(0.5–1.5 × R) and store their owner (future moving orbits). Free sites stay outside 10 × R of
every body and a star zone; stars have no band. Orbit spacing follows the zones;
`map_units_per_au` scales so warp times stay. No warp slow-down between bodies. The camera stays
at the origin and the model moves (no float limit on system size); `near` from the offset.
Built now: model moves. Rest pending build.
Spec updated: yes (system-locations.md §4.7, §5.1; system-solar_system.md §2;
system-warp_transition.md §2.2).

## 2026-12-01 — System backdrop built (SystemLayout)
Built the rest of system-locations.md §4.7. New `SystemLayout` (pure, shared by generator,
location directory and SystemSky): display radii from ranges, Exclusion Zones, orbit spacing
(zones + `belt_room` + original step), belts into the gaps, moon orbits by radius ratio,
`visual_seed` keeps each planet's look. Body sites sit in the owner's Site Band and store
`owner_body` / `owner_angle` / `owner_distance` on `LocationDefinition`; free sites reroll out of
the zones (authored ones are pushed out). SystemSky: eye = site map position, Option 1 offset,
warp progress = map distance fraction (no slow-down), `near` from the nearest body offset.
Scaled with the layout: `map_units_per_au` 100 000, `light_reference_distance` 120 000, site
kind distance 20 000–300 000; sol_start spawn zones pinned to locations. Generated systems
change once (golden rewritten).
Spec updated: yes (system-locations.md §4.7, §5.1, §5.2; system-warp_transition.md §6;
system-solar_system.md §2).

## 2026-12-02 — Stations spec written
User design session. Stations are modular on a 50 m grid. Modules are any whole number of cells.
All sockets have one size. One matching socket pair joins two modules. Faction modules.
Authored, generated and player built; the player builder is built first and is also the
authoring tool. Stations grow and atrophy with system wealth (AI does it too). Station is
fixed; parts may spin for looks only. No interiors. Modules are damaged, never destroyed
alone. Core destroyed = station destroyed: modules become destroyed or damaged, scatter, and
stay as persistent wreck clusters (one body per cluster, sleeping when stopped, instance cap).
Wrecks can be salvaged or repaired and welded back. Construction: in place, or build nearby,
tow with thrust and weld. New exception to the physics-only rule: the final weld snap of a
station part into its socket pose (physics spec §2.1 row added). Naming: `station_module.tres`
(not `module.tres`, which is ship modules). Open: wreck persistence when an instance is freed
(no world save exists).
Spec updated: yes (system-stations.md new; system-physics_and_movement.md §2.1). SIGNAL_CATALOG
and core_spec §7 metrics: pending (added in the build commit). CLAUDE.md hard-constraint
wording: not edited (user wants CLAUDE.md scope reviewed; see todo).

## 2026-12-02 — Independent station kit (Blender)
First station part set: `content/station_modules/independent/parts.blend` + `parts.glb`, 14 parts
(core hub, cross node, spines 2 and 4, end cap, habitat drum with spin child, dock arm, hangar bay,
capital dock 10 x 5, reactor, industry block, defense mount with one large hardpoint, solar array,
yard gantry). 50 m grid, vertex colours per assets/blender/README.md, multi-part convex hitboxes
(`<part>-hitbox<n>-convcolonly`), socket empties `SOCK_<part>_<face>_<n>` at cell centres (face from
the name). Checked: footprints inside cells, every socket on a cell, a 7-module and a 6-module sample
layout join with no overlaps, Godot loads the glb (15 coloured meshes, sockets at the expected
positions). Spec changes: parts file per set (`model` + `part`), `axis` on spin entries, multi-hitbox
rule, socket naming, edge rule, kit table (system-stations.md §6.1, §6.1.1, §12). Docks and bays
that must show ships are open from above (top-down camera).
Spec updated: yes (system-stations.md). Not done: `.tres` files (the resource classes do not exist yet).

## 2026-12-02 — Stations S1 built
Resource classes (StationSocket, BerthDefinition, StationModuleDefinition, StationDefinition,
StationConfig + data/station_config.tres), pure `StationLayout` (can_place with the 5.1 reason order,
place, remove, links, open_sockets, connected_to_core, rotation, from_definition / to_entries),
ContentRegistry categories `station_modules` / `stations` and `get_station_config()`, 14 Independent
`station_module.tres`. Added `snap_tolerance_speed` to StationConfig (used in spec section 7, missing
from the 6.4 list). `too_far` = per-axis cell distance from the core's min corner. Berth rule 4 is
checked one way (new cells vs existing reserved cells). New `class_name` scripts need one
`Godot --headless --path . --import` before a headless run finds them. Built with delegation:
Sonnet (code), Haiku (.tres), Opus (review).
Opus review fixed: cell.y forced to 0 (`bad_cell`), berth lanes checked both ways, layout faction set by
the first module, `too_far` measured from the core's footprint box on all sides, berth lane width
(`approach_width_cells`; capital 6, hangar 3), `validate()` on module data, `open_sockets` reports
`blocked`. Reason order is now binding (spec 5.1). Quarter turn px -> pz is yaw -90 deg in Godot.
Spec updated: yes (system-stations.md 4.4, 5.1, 6.2, 6.4, 6.5, 10, 15).

## 2026-12-02 — Station core capacity (power postponed)
The core has a `capacity` (int); every other module has a `load_cost` (int). Placed loads must stay
within the capacity (`can_place` reason `over_capacity`, after `too_many_modules`). `max_modules`
stays as a performance limit. Several core sizes planned (hub = 60 now; outpost and citadel need
Blender models). Growth stops when the load is full. Names: Capacity / Load (field `load_cost`,
because `load` is a GDScript function). Station energy (solar distance to the star, brownouts) was
considered and postponed by the user. Kit loads set (end cap 1 ... capital dock 40; first values).
Spec updated: yes (system-stations.md vocabulary, decisions 16-17, 5.1, 6.1, 9, 14, kit loads).
Code: StationModuleDefinition (capacity, load_cost, validate), StationLayout (capacity(),
used_capacity(), over_capacity), 14 .tres, StationLayoutCheck. StationLayoutCheck PASS.

## 2026-12-02 — Stations S2 built (station entity)
`Station` is a StaticBody3D built from the `station` spawn entry on server and client (both with
collision; a replica has its own projectile pool). Module transform = Basis(UP, -r*PI/2) at
module_origin * grid_unit; core centre at the entry `center`. Visuals from the parts file, faction
colours via the new FactionMaterial helper (ShipFactory uses it too). Spin is a visual node, `_process`
only with a spin entry and never headless; spin clock is local (no server clock exists yet). One authored
station `independent_station_a` (7 modules, load 51 of 60); `StationConfig.default_station_id`. New kind
field `entry_ring_m` (station kind 2000 m): the 460 m station sat on the old entry ring and made
LocationWarpTest flaky; golden rewritten (109 station locations, entry points only). Hitboxes of solar
array and end cap fixed in Blender (stuck out of their cells); habitat drum spin axis fixed (0,0,1).
PhysicsOnlyCheck: Station.gd 4 reviewed writes. Opus review of S2 found and we fixed: replica collision,
spin axis, `set_process`, registry guard, faction colours, test gaps.
Old failures found, not caused by S2 (StanceCheck "hold fire" 34.3 m fails the same on a clean
worktree of HEAD plus the user's two uncommitted files; PhysicsOnlyCheck LocationDirectory.gd /
SystemSky.gd from commit 9bb8828).
Open: client station `net_id` is local (S3 must derive a shared id); shared spin clock; live look.
Spec updated: yes (system-stations.md 13.5, system-locations.md 4.4 / kind table, physics 2.1).

## 2026-12-02 — Stations S3 built (builder)
Authoring tool: `StationBuilderModel` (pure; snap to the nearest open socket within `builder_snap_cells`,
auto-turn tries all four rotations, ghost carries `load` for a capacity preview, a changed module /
rotation / tool clears the last ghost, `place_ghost` returns `no_ghost` when empty) and `StationBuilder`
UI (3D top-down view using the real parts, UITokens panels, matte shadow-free light, glow scaled by
`BUILDER_GLOW_SCALE`, view rendered at real pixel size). Save rules: lowercase valid id, the
`default_station_id` is never overwritten, an existing file needs a second Save click, a `user://` file is
not scanned by ContentRegistry. StationConfig: `builder_snap_cells`, `default_core_id`. Built with
delegation (Sonnet model, Sonnet UI, Opus review). Screenshots without the editor: Godot movie mode
(`--write-movie f.png --fixed-fps 10 --quit-after 30`). Not exercised: real mouse and keys in a window,
the editor `res://` save path.
Spec updated: yes (system-stations.md 13.6).

## 2026-12-02 — Stations S6 built (roles and generated stations)
Station roles are data (`content/station_roles/<id>/role.tres`): required functions, optional weights, fill range,
defense total range, max per site. Modules carry `functions`. `StationGenerator` (pure) builds a station per role
with `StationLayout` for every placement (nearest open sockets first, structure modules branch the layout, weighted
pick 1/load and reserved room for the cheapest later requirement so a capital dock cannot starve the rest).
Unmet requirements (survey, market, refuel, repair: no modules yet) are reported and do not stop the fill. A
`station` spawn entry without `station_id` is generated: 1-3 stations per site on a cluster (gap 600 m, radius 2500
m), station key `<location id>#<index>`, seed = galaxy seed + location id + first index; roles and modules are
sorted by id. Station radius and nav circle measure from the core centre. Fallback kit: `StationConfig.fallback_faction`.
Station kind `entry_ring_m` 6000 m (largest site extent seen 3.1 km); golden rewritten (109 station locations).
Garrison role: `defense` removed from its optional list (the range is the total). Opus review of S6 found and we fixed:
gap radius, seed without entry index, defense total, structure fallback waste, core fallback, folder-order dependence.
PhysicsOnlyCheck: reviewed counts added for StationBuilderModel.gd (a quarter-turn int) and ui/StationBuilder.gd
(view nodes). Not done: planet-type weights on roles; spawn zones of station locations are limited to 3000 m
(`spawn_zone_max_offset`) but a cluster can reach 3.1 km.
Spec updated: yes (system-stations.md 6.1.1, 10.1, 10.2, 13.5, 13.7).

## 2026-12-02 — Second station module wave (Blender, one file per faction)
12 new Independent modules added to the SAME parts.blend / parts.glb (rule: one parts file per faction, adding parts
never rewrites existing ones; the wave-2 script refuses existing names): outpost core (cap 24), citadel core (cap 160),
ore processor, refinery, factory, storage depot, market hub, survey array (spin dish), repair bay, fuel depot, landing
pad (one landing berth, corvette, lane 2 wide), slipway (one construction berth, cruiser, lane 4 wide). Windows and lights
use the glow code (R+G); the user mentioned R+B, but the code and spec map glow to R+G and R+B to primary (reserved), so R+G
was used (no new slot). `BerthDefinition.kind` added. Role cores: outpost/mining use the outpost core sometimes; shipyard,
manufacturing and trade hub the citadel sometimes; the garrison uses hub/citadel only (its required modules do not fit the
outpost core's capacity 24). The kit now has every function the roles require (no unmet). Opus did the modelling.
Spec updated: yes (system-stations.md 6.1 one-file rule, 6.1.2, functions).

## 2026-12-02 — Docking spec and D1 (server core)
Spec docs/spec/system-stations/system-docking.md (Tier 3), written by an Opus design pass and reviewed.
Owner decisions: dock at any station (no reputation yet); no combat lock; docking is ALWAYS autopilot
(fly to the runway = lane mouth, then drive in slowly within the speed bands; thrust or strafe input
interrupts); an instance that stores ships of a connected player is never freed; key G (dock, cancel,
undock); a settings menu with key remapping later. Design choices: a docked ship leaves the world as a
ShipTransferRecord with the same net_id; smallest berth that fits, then nearest; one ship per lane;
processions keep order in a column on the leader's lane axis; `dock_complete` (node argument, cannot
reach clients) replaced by owner-only `dock_state_changed`; `request_tactical_dock` takes the station key;
N-20 narrowed for dock goals (only thrust/strafe input cancels). D1 built by Sonnet: DockingService,
ShipTransfer (pure move from LocationManager), router requests, warp refusal while docked, free guard.
Seen once (not reproduced): LocationWarpTest printed `is_visible_in_tree` on null in EngineStreamer.gd:41
(probably an old race when a ship is freed; todo).
Spec updated: yes (system-docking.md, system-stations.md 10.1, core_spec 7, bus specs, physics 2.1,
warp transition 5, netcode 5.1.1).

## 2026-12-03 — Docking D2 built (AI flight and procession)
Sonnet built, reviewed by me (Opus). Lane flight: path to the runway (lane mouth) with normal arrival braking,
then drive in along the axis with an aim point `AIProfile.dock_lane_lead` (100 m) ahead, speed capped by the
bands with early braking. Leave goal point = undock_clear_m + dock_tolerance_m (so the clear test fires).
`lane_hold_timeout_sec` 180 -> 300 (a slow corvette flying around the station timed out). Dock order across
lanes may differ from request order (lane entry order is kept; §7.2 allows it). After undock a ship that leaves on
the far side cannot reach its formation slot (formation has no obstacle avoidance; todo). PhysicsMotionCheck
fails on HEAD over FlightCheck too (320 hits): old guard problem after the explicit-inertia steering commit.
Spec updated: yes (system-docking.md 7.2, 11.1, 16; ai_pilot, ai_behavior, command_input, fleet_command).

## 2026-12-04 — Docking D3 built (key G and approach HUD)
Sonnet built, reviewed by me with movie-mode screenshots. One action `dock` (G): free -> request_dock for the
nearest station in range (else NO STATION IN RANGE); requested / approaching -> cancel; docked -> undock. HUD panel
under the mode tag; lane, tolerance ring and wait point drawn in screen space. Choices: berth number shown = index
+ 1; `undocked` shows no message; the key works only in Pilot mode and is not blocked by the system map or the warp
cinematic (the router refuses what cannot run). Seen in the screenshots: while docked the camera stays at Pilot
zoom right above the pad (spec decision "no camera change"); the station hull looks overexposed in the game light.
Spec updated: yes (system-docking.md 16 D3, system-ui_design.md Dock panel).

## 2026-12-04 — UI design system: Figma file and code update
User: general semantic tokens, not specialist ones. UITokens now mirrors the Figma file "Deep March - UI Design
System" (text, border, fill, surface, accent, status, spacing, six text styles). Feature color tokens (radar, warp,
map, galaxy, pips, dock, builder) and builder role colors are removed; call sites use general tokens. One amber, one
red. Shared styles: UITokens.panel_style / style_button / style_field / style_menu. EscortPanel and ContextMenu are
themed. Station builder panels are square; thumbnails are neutral (accent when selected). The weapon slot top bar is
removed. Core module rows show CAP. Fixed on the way: HULL / POWER headers, power bar color and weapon slot numbers
did not show (setters ran before _ready).
Spec updated: yes (system-ui_design.md, system-stations.md 13.6).

## 2026-12-04 — UI design system rule, atom table and guard test
User approved: a hard constraint in CLAUDE.md, token uses and an atom-to-code table in system-ui_design.md, and
test/UIStyleCheck.tscn (reviewed per-file counts of color literals, own StyleBoxFlat boxes and number font sizes,
like PhysicsOnlyCheck). Atoms with no shared code yet: Divider, Marker, KeyCap, Icon.
Spec updated: yes (system-ui_design.md).

## 2026-12-04 — Three failing headless checks: test fixes
PhysicsOnlyCheck: LocationDirectory (map data) and SystemSky (sky viewport visuals) reviewed and listed; no ship
motion. StanceCheck "hold fire": since f37514e (explicit inertia) the player ship turns fast toward its default aim
(world origin), so the formation slot swung; the test now sets the aim ahead. WarpTransitCheck: map_units_per_au
10000 -> 100000 (9bb8828) made the normal speed change between the 2 ms samples 32; the tolerance now follows the
leg acceleration. No game code changed.
Spec updated: no (tests only).

## 2026-12-04 — System map travel needs a button; rename to Deep March; small cleanup
- System map: location names show on hover only (map dot or list row). A click selects. The WARP button on the list row travels. Spec updated: yes (system-locations.md, system-warp_transition.md, system-game_event_bus.md).
- Game name "All Space" is now "Deep March" (project, .NET assembly and namespace, solution, server export, monitor namespace `DeepMarch/`). The `user://` folder name changes with it. Archive specs, plans and this log keep the old name. Spec updated: yes.
- Deleted: `SpaceBody.apply_impulse_at`, unused `GalaxyMapCameraConfig` fields, missing module ids in ship loadouts, an empty metric pair. Spec updated: yes.
- EngineStreamer null marker: the headless path queued the node free, but `_process` could still run. It now stops processing. Spec updated: no (bug fix).
