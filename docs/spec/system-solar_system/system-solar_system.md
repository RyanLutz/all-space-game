# System Spec — Solar System

> **PARTLY SUPERSEDED 2026-11-24** by `system-locations/system-locations.md` and
> `system-locations/system-warp_transition.md`. Still authoritative: generation (§6.1 inputs),
> resources (§5), star and planet *visuals* (§3, §4), hand-authored override (§6).
> Superseded: game-world coordinates in the thousands (§3), `OriginShifter` (§2, §6.5),
> orbital drift (§6.2, N-05: planets static), star exclusion zone in play (§6.3: stars are
> backdrop only), belt context query for ChunkStreamer (§6.4), in-system warp as a speed mode
> (§6.6), physics sleep by LOD (§6.7), and the §8 signals other than `warp_state_changed` /
> `warp_interrupted`.
>
> **Q2 2026-11-26:** star and planet placement, star lighting and the nebula are now
> `system-locations.md` §4.5 (`LocationBackdrop`). `Star.gd` (corona + fire wall + embers) is
> deleted: the star is a light and a background body only. §3 *Star Representation*, the fire
> wall rows of §4 and §6.3 are historical. Planet *shaders* (§3) are still current.
*All Space · Tier 2 · System Scale World*

---

## 1. Overview

The Solar System system owns the large-scale persistent structure of a destination star system: the local star or stars, orbiting planets and moons, asteroid belt region definitions, station placement anchors, and in-system warp. It is the authoritative source for what a system contains and where everything is.

The solar system is a **visual backdrop** to gameplay. Ships, projectiles, and asteroids live at `Y = 0` on the play plane. Stars and planets exist below the play plane — the camera's shallow angle reveals them as large bodies beneath the surface. They do not collide with ships. Only the star's exclusion zone punishes ships that fly too close.

**The solar system and the galaxy map are separate coordinate systems.** The solar system scene uses Godot world coordinates measured in thousands of units. Galaxy space is a separate catalog coordinate space used only by StarField and galaxy map display. The two systems have no shared spatial reference.

### Design Goals

- Every system feels distinct — archetype-first generation within randomized parameters
- Fully deterministic from galaxy seed — same seed always produces the same system
- Visual scale is cinematic, not realistic — bodies large enough to read from camera height
- The star is an obstacle — its exclusion zone at `Y = 0` is lethal
- Planets are scenic backdrop — never block movement
- Hand-authored JSON override path for story systems
- Two gameplay modes: Pilot (full physics) and Tactical (physics sleeping beyond icon LOD threshold)

---

## 2. Scene Tree

```
SolarSystem (Node3D)
    ├── SolarSystemRoot (Node3D — repositioned on origin shifts)
    │   ├── StarGroup (Node3D)
    │   │   ├── Star_0 (Node3D)
    │   │   │   ├── StarLight (OmniLight3D)
    │   │   │   ├── CoronaHaze (MeshInstance3D — billboard, star_corona.gdshader, Layer 2)
    │   │   │   ├── FireWall (MeshInstance3D — cylinder, star_fire_wall.gdshader, Layer 1)
    │   │   │   └── FireEmbers (GPUParticles3D — ring sparks at the boundary, Layer 1)
    │   │   └── Star_1 (Node3D — binary systems only)
    │   └── PlanetGroup (Node3D)
    │       ├── Planet_0 (Node3D)
    │       │   ├── MeshInstance3D (SphereMesh)
    │       │   ├── MoonGroup (Node3D)
    │       │   │   └── Moon_0 (Node3D)
    │       │   └── StationGroup (Node3D)
    │       │       └── Station_0 (Node3D)
    │       └── Planet_1 …
    └── OriginShifter (Node3D)
```

`SolarSystemGenerator` is a pure-logic script node, not part of the scene tree. It runs once per system load and returns a manifest dictionary. `SolarSystem` reads that manifest and instantiates nodes.

`WarpDrive` is a child component of each ship scene — not part of the solar system scene tree. It is documented here because its behavior is governed by solar system state (exclusion zone proximity, `GameEventBus` signals).

---

## 3. Coordinate Systems and the Visual Plane

**Game world space** — where ships fly. All gameplay at `Y = 0`. Measured in thousands of units. ChunkStreamer, ships, projectiles, and asteroids all operate here. `orbit_radius` values in generation data are game world units.

**Galaxy space** — catalog coordinates only. Used by StarField for backdrop direction vectors and galaxy map positions. Never directly visible in the solar system scene.

### Visual Plane Rules

| Body | Y position |
|---|---|
| Star corona haze | Below play plane — `Y = –star_center_depth` |
| Star light | Below play plane — emitter near `Y = –star_center_depth` |
| Planet | Below play plane — `Y = –planet_depth` |
| Moon | Below play plane — same rule as planets |
| Star fire wall | `Y = 0` — visible danger indicator at the exclusion radius |
| Ships, projectiles, asteroids | `Y = 0` always |

`planet_depth` must always be greater than `visual_radius`. The generator enforces this constraint — no planet mesh may intersect `Y = 0`.

### Star Representation

The star has **no solid body mesh**. An earlier design used a `QuadMesh` billboard driven by an analytical SDF sphere shader (`solar_star_sdf.gdshader`); that approach is abandoned — it never rendered reliably and is removed from this spec. The star is instead represented by two parts:

1. **A distant landmark** — an `OmniLight3D` that colors the scene, plus a **camera-facing additive corona-haze billboard** sitting far below the play plane at `Y = –star_center_depth`. The billboard composites a **layered radial falloff — a tight bright core plus a broad soft halo** — whose rim is modulated by an animated seamless-noise field (slow swirling corona flares) and a gentle brightness pulse. It is not an analytical SDF sphere, so there is no geometry trick that can fail. It reads as a *living* glowing landmark to navigate by, never as a hard-edged disc. The corona billboard is a backdrop object (visual Layer 2 — see §4).

2. **A wall of fire** — the gameplay-relevant boundary. See §6.3. The danger the player interacts with is the exclusion boundary at `Y = 0`, so that is where the dramatic visual lives, not on the distant body.

### Planet Representation

Planets and moons are a `SphereMesh` (backdrop, visual Layer 2) driven by a procedural shader chosen by type. There is no baked texture — the look is generated in the fragment stage from object-space noise, so detail is seamless and resolution-independent.

**Shaders** (`gameplay/world/`):

| File | Used by | Produces |
|---|---|---|
| `planet_noise.gdshaderinc` | all | Shared 3D gradient noise + FBM + ridged helpers (`#include`d) |
| `planet_surface.gdshader` | rocky, terrestrial, ice, barren, molten | Continents/oceans, biomes, polar caps, night-side cities, molten lava |
| `planet_gas_giant.gdshader` | gas giant | Domain-warped latitude bands with differential rotation + a drifting "great spot" storm |
| `planet_atmosphere.gdshader` | any type with `has_atmosphere` | Fresnel limb-glow shell; warms to a sunset tone at the terminator, forward-scatter crescent toward the star |

**Lighting.** The shaders are `unshaded` and lit manually by a single star through a `sun_direction` uniform (world-space, body → system star, horizontal). `Planet.gd` refreshes it each orbit update. This gives a controllable day/night terminator independent of the scene's actual lights, and lets the night side stay dark enough for city lights to read. The mesh spins slowly (`spin_speed`) so continents scroll through the world-fixed terminator; the spin is applied to the surface mesh only, so child moons and stations do not swing.

**Material/compositing.** Each surface shader writes `ALPHA = 1.0` (and the atmosphere writes a fresnel alpha) so the body composites into the celestial `SubViewport` — the Forward+ opaque pass leaves framebuffer alpha at 0, which `scene_backdrop.gdshader` (`ALPHA = sample.a`) would read as empty. The backdrop composite quad draws at `render_priority = 10` so planets composite over the Layer-1 transparent galaxy field; the atmosphere shell draws at `render_priority = 1` so it adds over its own surface.

**Variety.** Per-type appearance is data: `PlanetVisualProfile` resources collected in a `PlanetVisualLibrary` (`data/planet_visuals.tres`), queried by `type_name`. `Planet.gd` derives a stable seed from the planet's orbit and applies small jitter to colours, noise scale, water level, polar extent, city density, band count, and storm strength, so worlds of the same type differ while a given system regenerates identically. Adding a new planet look is a new profile in the `.tres` — no code change. Colours and feature flags live in data; the noise maths lives in the shaders.

---

## 4. Visual Rendering Layers

This is the project-wide visual layer convention. It is documented here because the scene camera design originates with the planet rendering problem. It must be consistent across all systems.

Godot 4 provides 20 visual layers for 3D objects. All Space uses the following assignment:

| Layer | Name | Objects |
|---|---|---|
| 1 | Gameplay | Ships, projectiles, asteroids, stations, star fire wall, fire-wall embers |
| 2 | Scene Backdrop | Planets, moons, star corona haze |
| 3–19 | Reserved | Future systems |
| 20 | Debug | Dev overlays, editor gizmos |

**Every `MeshInstance3D` and `Area3D` node must have its visual layer set explicitly.** The default in Godot is Layer 1. Backdrop objects must be changed to Layer 2 at instantiation time. Nothing should use the default implicitly.

Visual layers control visibility only — they determine which camera sees which objects. They do not control render order. Render order is controlled separately by camera pass configuration, described below.

### Scene Camera

Planets, moons, and the star corona haze exist at orbital distances that exceed the gameplay camera's far plane. Rather than push the gameplay camera's far plane out — which degrades depth buffer precision for gameplay objects — a dedicated **scene camera** renders the backdrop on a separate pass, and the two passes are composited.

**Compositing mechanism — SubViewport.** Godot has no "depth-clear-only" `Camera3D` mode, and a single `Viewport` only ever renders one current camera. The two passes are therefore separated by viewports:

- The **backdrop pass** renders into a dedicated `SubViewport` (the *celestial viewport*) that **shares the main `World3D`** — so the solar system's `OmniLight3D` and `WorldEnvironment` apply to backdrop bodies, and those bodies keep their real world-space transforms.
- The celestial viewport's camera (the *scene camera*) **mirrors the gameplay camera's global transform, FOV, and projection every frame**, so the two passes stay perfectly aligned. It does not follow a target of its own.
- The celestial viewport's output texture is composited **behind** the gameplay render (a full-rect background fed by the SubViewport, with the main viewport's background made transparent).

Because the backdrop is a separate render composited behind, gameplay objects always draw on top of backdrop objects with no z-fighting, regardless of actual world-space depth.

Camera configuration:

| Camera | Cull mask | Far plane | Role |
|---|---|---|---|
| Scene camera (celestial SubViewport) | **Layer 2 only** | Sized to cover the full range of planetary orbital distances without clipping | Renders the backdrop, composited behind |
| Gameplay camera (main viewport) | **Layer 1 only** | Sized for gameplay-scale objects (ships, projectiles, asteroids) | Renders gameplay on top |

The star fire wall (§6.3) is a gameplay-layer object at `Y = 0` (Layer 1) — it composites *with* ships, not behind them. Only the distant corona haze is a backdrop object (Layer 2).

The galaxy backdrop (StarField / galaxy map) is camera-attached and handled separately; it is not affected by this setup. The solar system's `OmniLight3D` nodes are not layer-restricted — lights illuminate all layers by default, which is the correct behavior.

The scene camera, the celestial SubViewport, and the per-frame mirroring are **owned and configured by the Camera system spec**. Their existence is a dependency of this system.

---

## 5. Resources

Tunable generation values live in Resource files, not in code. Resources are the data layer for this system.

### `SolarSystemGenerationConfig` (one shared resource)

Holds global generation bounds that apply across all archetypes: maximum planet count, moon count ranges, first orbit radius, orbit radius step ranges, and orbit speed ranges. Loaded once at startup.

**Path:** `data/solar_system/generation_config.tres`

### `SolarSystemArchetypeResource` (one per archetype)

Holds the parameters that define a specific archetype: archetype selection weight, planet count range, binary star probability, and belt count range. One resource per archetype — adding a new archetype means adding a new `.tres` file, no code changes.

**Path:** `data/solar_system/archetypes/<archetype_name>.tres`

Archetypes: `barren`, `inhabited`, `industrial`, `frontier`, `anomaly`.

### `StarTypeResource` (one per star type)

Holds the visual and gameplay parameters for a specific star type: center depth, corona haze radius, exclusion radius, damage per second, light energy, light range, the corona color, the fire-wall tunables (fire colors, scroll speed, wall height, ignite distance), and the ember tunables (ember count, lifetime, rise height, sprite size). One resource per star type — adding a new star type means adding a new `.tres` file.

**Path:** `data/solar_system/star_types/<star_type_name>.tres`

Star types: `yellow_dwarf`, `red_giant`, `neutron`.

### `WarpDriveConfig` (one shared resource)

Holds all warp drive parameters: charge time, thrust multiplier, damping override, maximum warp speed, interrupt damage threshold, exclusion approach margin, minimum warp distance, charge energy rate, hold energy rate, and deceleration profile parameters.

**Path:** `data/solar_system/warp_drive_config.tres`

### `BeltGenerationConfig` (one shared resource)

Holds belt generation bounds: minimum and maximum belt width, and density multiplier range.

**Path:** `data/solar_system/belt_generation_config.tres`

---

## 6. Hand-Authored Override (JSON)

Any system can be fully hand-authored. `SolarSystemGenerator` checks for a hand-authored file before running procedural logic. If found, it loads that file exactly and skips generation.

**Why JSON here:** The hand-authored override is an external authoring format. Writers and designers create story systems by editing a text file — not by opening Godot. JSON is the appropriate format for content that is authored outside the editor.

**Path:** `content/systems/<system_id>/system.json`

The file specifies stars, planets (with moons and stations), belts, and an optional `spawn_zones` array. Procedurally generated systems do not have `spawn_zones` — ChunkStreamer handles AI placement for those via `ai_spawn_points` group markers. `SolarSystem` does not interpret `spawn_zones`; it passes them through in the manifest for `GameOrchestrator` to consume.

All positional values in the file are game world units. The format is identical to the structure the generator would produce.

---

## 7. Observable Behavior

### 6.1 System Generation

On load, `SolarSystem` calls `SolarSystemGenerator` with the system ID and galaxy seed. The generator:

1. Checks for a hand-authored `system.json`. If present, loads and returns it.
2. Derives a deterministic per-system seed by hashing the galaxy seed with the system ID.
3. Selects an archetype by weighted random draw seeded deterministically.
4. Generates stars, planets, moons, belts, and station anchors from that archetype's resource parameters.
5. Returns a manifest dictionary. No scene manipulation occurs inside the generator.

`SolarSystem` reads the manifest and instantiates nodes. The same seed always produces the same manifest and the same scene.

### 6.2 Orbital Drift

Planets and moons orbit in real time at slow angular speeds visible over a play session. Orbit updates are batched in a single loop on `SolarSystem` — not in per-body `_process` calls. Each body's orbital position is computed from its angle, orbit radius, and parent anchor. Moon orbits are computed relative to their parent planet's current world position.

All orbital motion is on the XZ plane. Orbital inclination is always zero.

### 6.3 Star Exclusion Zone

The exclusion zone is a vertical cylinder at `Y = 0` centered on the star's XZ position. Distance checks ignore `Y` entirely — the star body is below the play plane.

Ships inside the exclusion radius receive heat damage at `damage_per_second` (from `StarTypeResource`). Entry and exit emit `exclusion_zone_entered` and `exclusion_zone_exited` on `GameEventBus`.

**The wall of fire is the boundary indicator.** A vertical ring of animated fire stands at the exclusion radius — a cylinder mesh at `Y = 0` driven by a domain-warped scrolling-noise fire shader (`star_fire_wall.gdshader`) with a white-hot base core and a subtle flicker. It is accented by a ring of rising **ember `GPUParticles3D`** at the boundary (ring emission at the exclusion radius, Layer 1), which lift off the base and fade out as they rise. It replaces the earlier flat red ring disc. The wall and its embers are **visual-only and non-colliding** — they never affect physics; the exclusion damage and entry/exit signals are governed entirely by the flat-distance check described above.

The wall's intensity is driven by **player proximity**: it is faint or invisible at a distance and ignites/intensifies as the nearest ship approaches the boundary. The distance check already computed per ship for damage is reused to feed the shader's intensity uniform — no separate proximity pass. The embers share that same proximity value: emission is silent far away and thickens (via `amount_ratio`) as a ship nears. Fire colors, scroll speed, wall height, ignite distance, and the ember tunables (count, lifetime, rise height, sprite size) are tunables on `StarTypeResource`.

Binary systems generate two exclusion zones, each with its own fire wall. The generator ensures a navigable gap exists between them.

### 6.4 Belt Context Query

`SolarSystem` exposes one public interface used by `ChunkStreamer`:

**`get_belt_context_at(world_pos: Vector3) -> Dictionary`**

Returns whether the given world position falls within a belt region, and if so, the density multiplier and asteroid type weights for that belt. `ChunkStreamer` calls this per chunk to determine asteroid density. `SolarSystem` handles the world origin offset internally.

### 6.5 Origin Shifting

`OriginShifter` listens for chunk boundary crossings on `GameEventBus`. When the player has drifted beyond the shift threshold from world origin, it repositions all nodes in the `physics_bodies` group and the `SolarSystemRoot` by the same offset, then emits `origin_shifted`.

`physics_bodies` group includes: player ship, AI ships, asteroids. It does **not** include planets, moons, stars, or stations — those are repositioned by moving `SolarSystemRoot` directly.

`SolarSystem` tracks the cumulative world origin offset to keep belt queries accurate after shifts.

### 6.6 In-System Warp

`WarpDrive` is a ship component implementing warp as an interruptible speed mode, not a teleport. It owns a state machine:

```
IDLE → CHARGING → READY → ACTIVE → DECELERATING → IDLE
```

`READY` is only entered in Plotted mode, where the player has right-clicked a distant destination and then pressed the engage input. Manual mode transitions directly from `CHARGING` to `ACTIVE` while the input is held.

**Plotted mode:** Player designates a destination → warp charges → player confirms engagement → `NavigationController` autopilots to destination at warp speed.

**Manual mode:** Player holds the warp input → charge builds → ship enters `ACTIVE` with boosted thrust and near-zero damping → player releases input → `DECELERATING` state brakes to a stop.

**Interrupt conditions** (both modes): taking damage above the interrupt threshold, approaching within the exclusion margin of a star exclusion zone, energy depletion. Weapons are disabled during `ACTIVE`.

**Speed behavior during `ACTIVE`:** Thrust force is multiplied by the warp thrust multiplier. Linear damping is overridden to near zero. Velocity approaches `max_warp_speed` with a cubic ease-out falloff — the ship accelerates quickly then softens as it approaches the cap.

All `WarpDrive` parameters come from `WarpDriveConfig.tres`. State transitions emit `warp_state_changed`. Interrupts emit `warp_interrupted` with a reason string.

### 6.7 Pilot / Tactical Dual Mode

The solar system supports two gameplay modes that affect how bodies are simulated:

**Pilot mode:** Full physics active. All ships, asteroids, and RigidBody3D nodes in the scene are live. Orbital drift updates every frame. Used when the player is actively piloting.

**Tactical mode:** Physics sleeping beyond the icon LOD threshold. Bodies beyond a configurable distance from the camera are put to sleep — their icons are displayed instead of their meshes. Orbital drift continues for the star and planets regardless of mode. Used when the player is in fleet command view.

Mode transitions are signaled via `GameEventBus`. `SolarSystem` does not decide which mode is active — it responds to mode signals emitted by the camera or game orchestration system.

---

## 8. Signals

These signals must be registered on `GameEventBus` before any solar system implementation:

| Signal | Arguments | Description |
|---|---|---|
| `system_loaded` | `system_id: String` | Emitted when manifest is instantiated and scene is ready |
| `system_unloaded` | `system_id: String` | Emitted before scene teardown |
| `origin_shifted` | `offset: Vector3` | Emitted after all nodes are repositioned |
| `exclusion_zone_entered` | `ship: Node, star_index: int` | Ship crossed into exclusion radius |
| `exclusion_zone_exited` | `ship: Node, star_index: int` | Ship crossed out of exclusion radius |
| `warp_state_changed` | `ship: Node, old_state: String, new_state: String` | WarpDrive state machine transition |
| `warp_interrupted` | `ship: Node, reason: String` | Warp cancelled mid-flight |
| `warp_destination_plotted` | `destination: Vector3` | Player designated a warp destination |

---

## 9. Performance Instrumentation

| Metric | Trigger |
|---|---|
| `SolarSystem.generate` | Wraps the full generation pipeline on system load |
| `SolarSystem.orbit_update` | Wraps the full batch orbit loop each frame |
| `SolarSystem.origin_shift` | Wraps the full reposition loop on each shift |
| `SolarSystem.planet_count` | Set after generation — total planets in scene |
| `SolarSystem.station_count` | Set after generation — total stations in scene |
| `SolarSystem.belt_count` | Set after generation — total belt regions |

**Expected values:**
- `SolarSystem.orbit_update` — under 0.1ms at maximum system size (20 planets, 10 moons each)
- `SolarSystem.origin_shift` — near-zero in steady state, occasional spikes at shift events

---

## 10. Scene and Data Files

| Path | Purpose |
|---|---|
| `gameplay/world/SolarSystem.tscn` | Root scene; instantiates from generator manifest |
| `gameplay/world/SolarSystem.gd` | Scene management, belt query, origin offset tracking |
| `gameplay/world/SolarSystemGenerator.gd` | Pure generation logic; returns manifest dictionary |
| `gameplay/world/Star.gd` | Star visual (corona haze billboard + OmniLight), fire-wall boundary + rising embers, exclusion zone |
| `gameplay/world/star_fire_wall.gdshader` | Scrolling-noise fire shader for the exclusion-boundary wall |
| `gameplay/world/star_corona.gdshader` | Additive radial-gradient corona-haze billboard shader |
| `gameplay/world/Planet.gd` | Orbital drift, moon mode |
| `gameplay/world/Station.gd` | Placement anchor — docking logic deferred to Station spec |
| `gameplay/world/OriginShifter.gd` | Floating origin management |
| `gameplay/world/WarpDrive.gd` | In-system warp state machine — child of ship scenes |
| `data/solar_system/generation_config.tres` | Global generation bounds |
| `data/solar_system/archetypes/barren.tres` | Archetype resource |
| `data/solar_system/archetypes/inhabited.tres` | Archetype resource |
| `data/solar_system/archetypes/industrial.tres` | Archetype resource |
| `data/solar_system/archetypes/frontier.tres` | Archetype resource |
| `data/solar_system/archetypes/anomaly.tres` | Archetype resource |
| `data/solar_system/star_types/yellow_dwarf.tres` | Star type resource |
| `data/solar_system/star_types/red_giant.tres` | Star type resource |
| `data/solar_system/star_types/neutron.tres` | Star type resource |
| `data/solar_system/warp_drive_config.tres` | Warp drive parameters |
| `data/solar_system/belt_generation_config.tres` | Belt generation bounds |
| `content/systems/<id>/system.json` | Hand-authored override (optional, per system) |

---

## 11. Dependencies

| Dependency | Reason |
|---|---|
| `GameEventBus.gd` | Solar system and warp signals must be registered before implementation |
| `PerformanceMonitor` autoload | Required before `SolarSystem` enters the scene tree |
| `ChunkStreamer` | Calls `get_belt_context_at()` — must be implemented before belt query is exercised |
| Ship `apply_damage()` interface | Exclusion zone calls this — Ship must define this interface first |
| `GameOrchestrator` | Calls system load and unload; consumes `spawn_zones` from the manifest |
| Camera system — scene camera | Scene camera must exist and be configured before planets can render correctly |

---

## 12. Success Criteria

- [ ] Same `system_id` + `galaxy_seed` always produces identical layout
- [ ] Hand-authored `system.json` loads exactly as defined — no procedural modification applied
- [ ] Binary stars generate two exclusion zones with a navigable gap between them
- [ ] Planets visibly drift over a five-minute session
- [ ] No planet mesh intersects `Y = 0` — `visual_radius < planet_depth` enforced by generator
- [ ] Star reads as a soft glowing corona-haze landmark — no hard-edged disc, no polygon faceting at any camera angle
- [ ] Corona haze always faces the camera (billboard)
- [ ] `OmniLight3D` visibly colors nearby ships and asteroids
- [ ] Wall of fire stands at the exclusion radius and animates
- [ ] Fire wall ignites/intensifies as the player approaches and is faint or invisible far away
- [ ] Ember sparks rise from the boundary and fade out; their emission is gated by the same proximity value as the wall
- [ ] Fire wall and embers are visual-only — they never collide with or deflect ships
- [ ] Exclusion zone deals heat damage inside its boundary
- [ ] `exclusion_zone_entered` and `exclusion_zone_exited` emit correctly on boundary crossing
- [ ] `get_belt_context_at()` returns `in_belt: true` and correct density data inside belt radius
- [ ] ChunkStreamer generates denser asteroids inside belt regions
- [ ] Origin shift fires when player exceeds threshold — no visible pop in scene
- [ ] `spawn_zones` in hand-authored systems are returned in manifest and consumed by `GameOrchestrator`
- [ ] Physics sleeping engages beyond icon LOD threshold in Tactical mode
- [ ] Orbital drift continues for star and planets regardless of gameplay mode
- [ ] Warp interrupts correctly on damage, exclusion proximity, and energy depletion
- [ ] All PerformanceMonitor metrics appear in the debug overlay
- [ ] `SolarSystem.orbit_update` under 0.1ms at maximum system size
- [ ] No tunable values in `.gd` files — all in `.tres` resources or hand-authored JSON
- [ ] No `Vector2`, `Node2D`, or 2D physics nodes anywhere in this system
- [ ] Planets, moons, and corona haze are assigned to visual Layer 2 at instantiation — not the Godot default
- [ ] Planets visible at maximum orbital distance without clipping
- [ ] No z-fighting between planets and gameplay objects at any camera position
- [ ] Backdrop (celestial SubViewport) composites behind all gameplay geometry; scene camera transform/FOV mirror the gameplay camera with no parallax mismatch
