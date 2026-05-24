# System Spec — Solar System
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
    │   │   └── Star nodes (mesh, light, exclusion zone)
    │   └── PlanetGroup (Node3D)
    │       └── Planet nodes (mesh, moons, stations)
    └── OriginShifter (Node3D)
```

`SolarSystemGenerator` is a pure-logic script, not part of the scene tree. It runs
once per system load and returns a manifest dictionary. `SolarSystem` reads the manifest
and instantiates nodes. Exact node names, types, and tree structure live in
`phase-solar_generation.md` (tier 3 — not yet written).

`WarpDrive` is a child component of each ship scene — documented here because its
behavior is governed by solar system state.

---

## 3. Coordinate Systems and the Visual Plane

**Game world space** — where ships fly. All gameplay at `Y = 0`. Measured in thousands of units. ChunkStreamer, ships, projectiles, and asteroids all operate here. `orbit_radius` values in generation data are game world units.

**Galaxy space** — catalog coordinates only. Used by StarField for backdrop direction vectors and galaxy map positions. Never directly visible in the solar system scene.

### Visual Plane Rules

| Body | Y position |
|---|---|
| Star | Below play plane — `Y = –star_center_depth` |
| Planet | Below play plane — `Y = –planet_depth` |
| Moon | Below play plane — same rule as planets |
| Exclusion ring disc | `Y = 0` — visible danger indicator |
| Ships, projectiles, asteroids | `Y = 0` always |

`planet_depth` must always be greater than `visual_radius`. The generator enforces this constraint — no planet mesh may intersect `Y = 0`.

The star uses a `QuadMesh` billboard with `solar_star_sdf.gdshader` rather than a `SphereMesh`. The SDF shader computes a perfect analytical sphere from UV coordinates. The billboard always faces the camera, so the star presents a smooth disc with no polygon faceting at any viewing angle. Corona glow, solar flares, plasma surface detail, and limb darkening are all shader-computed. Planets use a standard `SphereMesh`.

---

## 4. Resources

Tunable generation values live in Resource files, not in code. Resources are the data
layer for this system.

| Resource | Purpose | Path pattern |
|---|---|---|
| `SolarSystemGenerationConfig` | Global generation bounds (max planets, moon ranges, orbit radii, speeds) | `data/solar_system/generation_config.tres` |
| `SolarSystemArchetypeResource` | Per-archetype parameters (weight, planet count, binary probability, belt count). Archetypes: barren, inhabited, industrial, frontier, anomaly | `data/solar_system/archetypes/<name>.tres` |
| `StarTypeResource` | Per-star-type visual and gameplay parameters (depth, radius, exclusion, damage, light, shader colors). Types: yellow_dwarf, red_giant, neutron | `data/solar_system/star_types/<name>.tres` |
| `WarpDriveConfig` | All warp drive tunables (charge time, thrust multiplier, damping, max speed, interrupt thresholds, energy rates, deceleration profile) | `data/solar_system/warp_drive_config.tres` |
| `BeltGenerationConfig` | Belt width bounds and density multiplier range | `data/solar_system/belt_generation_config.tres` |

Full field schemas for all Resources live in `phase-solar_generation.md` and
`phase-warp_drive.md` (tier 3 — not yet written).

---

## 5. Hand-Authored Override (JSON)

Any system can be fully hand-authored. `SolarSystemGenerator` checks for a hand-authored file before running procedural logic. If found, it loads that file exactly and skips generation.

**Why JSON here:** The hand-authored override is an external authoring format. Writers and designers create story systems by editing a text file — not by opening Godot. JSON is the appropriate format for content that is authored outside the editor.

**Path:** `content/systems/<system_id>/system.json`

The file specifies stars, planets (with moons and stations), belts, and an optional `spawn_zones` array. Procedurally generated systems do not have `spawn_zones` — ChunkStreamer handles AI placement for those via `ai_spawn_points` group markers. `SolarSystem` does not interpret `spawn_zones`; it passes them through in the manifest for `GameOrchestrator` to consume.

All positional values in the file are game world units. The format is identical to the structure the generator would produce.

---

## 6. Observable Behavior

### 6.1 System Generation

On load, `SolarSystem` calls `SolarSystemGenerator` with the system ID and galaxy seed.
The generator first checks for a hand-authored `system.json`; if present, it loads
that file and skips procedural generation. Otherwise it derives a deterministic seed,
selects an archetype, and generates stars, planets, moons, belts, and station anchors
from the archetype's resource parameters. The result is a manifest dictionary.
`SolarSystem` reads the manifest and instantiates nodes. The same seed always
produces the same manifest and scene.

Full generation algorithm and manifest structure live in `phase-solar_generation.md`
(tier 3 — not yet written).

### 6.2 Orbital Drift

Planets and moons orbit in real time at slow angular speeds. Orbit updates are batched
in a single loop on `SolarSystem`, not in per-body `_process` calls. All orbital motion
is on the XZ plane with zero inclination. Full batch loop and position formulas live
in `phase-solar_generation.md` (tier 3 — not yet written).

### 6.3 Star Exclusion Zone

The exclusion zone is a vertical cylinder at `Y = 0` centered on the star's XZ position. Distance checks ignore `Y` entirely — the star body is below the play plane.

Ships inside the exclusion radius receive heat damage at `damage_per_second` (from `StarTypeResource`). Entry and exit emit `exclusion_zone_entered` and `exclusion_zone_exited` on `GameEventBus`. The `ExclusionRingMesh` flat disc is the visual indicator of the boundary.

Binary systems generate two exclusion zones. The generator ensures a navigable gap exists between them.

### 6.4 Belt Context Query

`SolarSystem` exposes one public interface used by `ChunkStreamer`:

**`get_belt_context_at(world_pos: Vector3) -> Dictionary`**

Returns whether the given world position falls within a belt region, and if so, the density multiplier and asteroid type weights for that belt. `ChunkStreamer` calls this per chunk to determine asteroid density. `SolarSystem` handles the world origin offset internally.

### 6.5 Origin Shifting

`OriginShifter` listens for chunk boundary crossings on `GameEventBus`. When the player has drifted beyond the shift threshold from world origin, it repositions all nodes in the `physics_bodies` group and the `SolarSystemRoot` by the same offset, then emits `origin_shifted`.

`physics_bodies` group includes: player ship, AI ships, asteroids. It does **not** include planets, moons, stars, or stations — those are repositioned by moving `SolarSystemRoot` directly.

`SolarSystem` tracks the cumulative world origin offset to keep belt queries accurate after shifts.

### 6.6 In-System Warp

`WarpDrive` is a ship component implementing warp as an interruptible speed mode, not
a teleport. It owns a state machine: `IDLE → CHARGING → READY → ACTIVE → DECELERATING → IDLE`.

Two modes exist:
- **Plotted mode** — player designates a destination, warp charges, then confirms to
  autopilot at warp speed.
- **Manual mode** — player holds the warp input to charge and enter `ACTIVE`; releasing
  transitions to `DECELERATING`.

Interrupt conditions (both modes): damage above threshold, approaching star exclusion
zone, energy depletion. Weapons are disabled during `ACTIVE`.

All parameters come from `WarpDriveConfig.tres`. Full state machine logic, transition
conditions, speed curves, and energy consumption formulas live in `phase-warp_drive.md`
(tier 3 — not yet written).

### 6.7 Pilot / Tactical Dual Mode

The solar system supports two gameplay modes that affect how bodies are simulated:

**Pilot mode:** Full physics active. All ships, asteroids, and RigidBody3D nodes in the scene are live. Orbital drift updates every frame. Used when the player is actively piloting.

**Tactical mode:** Physics sleeping beyond the icon LOD threshold. Bodies beyond a configurable distance from the camera are put to sleep — their icons are displayed instead of their meshes. Orbital drift continues for the star and planets regardless of mode. Used when the player is in fleet command view.

Mode transitions are signaled via `GameEventBus`. `SolarSystem` does not decide which mode is active — it responds to mode signals emitted by the camera or game orchestration system.

---

## 7. Signals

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

## 8. Performance Instrumentation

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

## 9. Scene and Data Files

| Path | Purpose |
|---|---|
| `gameplay/world/SolarSystem.tscn` | Root scene; instantiates from generator manifest |
| `gameplay/world/SolarSystem.gd` | Scene management, belt query, origin offset tracking |
| `gameplay/world/SolarSystemGenerator.gd` | Pure generation logic; returns manifest dictionary |
| `gameplay/world/Star.gd` | SDF star visual, exclusion zone, OmniLight |
| `gameplay/world/Planet.gd` | Orbital drift, moon mode |
| `gameplay/world/Station.gd` | Placement anchor — docking logic deferred to Station spec |
| `gameplay/world/OriginShifter.gd` | Floating origin management |
| `gameplay/world/WarpDrive.gd` | In-system warp state machine — child of ship scenes |
| `core/starfield/solar_star_sdf.gdshader` | SDF sphere shader for the solar star |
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

## 10. Dependencies

| Dependency | Reason |
|---|---|
| `GameEventBus.gd` | Solar system and warp signals must be registered before implementation |
| `PerformanceMonitor` autoload | Required before `SolarSystem` enters the scene tree |
| `ChunkStreamer` | Calls `get_belt_context_at()` — must be implemented before belt query is exercised |
| Ship `apply_damage()` interface | Exclusion zone calls this — Ship must define this interface first |
| `GameOrchestrator` | Calls system load and unload; consumes `spawn_zones` from the manifest |

---

## 11. Success Criteria

- [ ] Same `system_id` + `galaxy_seed` always produces identical layout
- [ ] Hand-authored `system.json` loads exactly as defined — no procedural modification applied
- [ ] Binary stars generate two exclusion zones with a navigable gap between them
- [ ] Planets visibly drift over a five-minute session
- [ ] No planet mesh intersects `Y = 0` — `visual_radius < planet_depth` enforced by generator
- [ ] Star renders as a smooth glowing disc — no polygon faceting at any camera angle
- [ ] Star corona visible at the disc edge
- [ ] Solar flares animate at the star surface
- [ ] `OmniLight3D` visibly colors nearby ships and asteroids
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
