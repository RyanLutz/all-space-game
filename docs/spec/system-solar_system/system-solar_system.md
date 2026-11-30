# System Spec — Solar System

*All Space · Tier 2 · Star system generation and planet visuals*

> **Rewritten as built 2026-11-28 (R3, C-7 / C-25).** Play happens in locations
> (`system-locations/system-locations.md`); warps are `system-locations/system-warp_transition.md`.
> `SolarSystem`, `OriginShifter`, `Star.gd`, orbital drift, the star exclusion zone, the belt
> query for the chunk streamer and the speed-mode warp are deleted (P3, Q2). Star placement,
> star light and the nebula are `LocationBackdrop` (`system-locations.md §4.5`). The visual layer
> convention moved to `system-camera.md`.

---

## 1. Overview

This system defines **what a star system contains**: its star or stars, planets (with moons and
station slots) and asteroid belts. `SolarSystemGenerator` builds a deterministic manifest from
the galaxy seed and the system id; a hand-authored `SystemData` resource replaces generation for
story systems. `LocationDirectory` caches the manifest and turns it into the system's
`LocationDefinition`s (`system-locations.md §5.1`). Planets are rendered as backdrop bodies
(`Planet.gd`) by `LocationBackdrop`. Nothing in this system runs per frame.

### Design Goals

- Every system feels distinct — archetype-first generation within randomized parameters
- Fully deterministic from galaxy seed — same seed always produces the same system
- Visual scale is cinematic, not realistic — bodies large enough to read from camera height
- Planets are scenic backdrop — never block movement
- Hand-authored override path for story systems

---

## 2. Generation

`SolarSystemGenerator.generate(system_id, galaxy_seed, cfg)` (pure logic, `RefCounted`):

1. If `content/systems/<system_id>/system.tres` exists, load it (`SystemData`) and skip generation.
2. Otherwise seed an RNG with `hash(galaxy_seed + system_id)`, pick an archetype by weight, and
   generate stars (single or binary), planets (type, orbit radius and angle, visual radius, moons,
   station count) and belts.
3. Add `"locations"`: the `LocationDefinition`s made by the location kinds
   (`content/location_kinds/*/kind.tres`, `system-locations.md`), plus authored `spawn_zones`
   attached to the nearest location.

The manifest is a Dictionary: `system_id`, `seed`, `archetype`, `stars`, `planets`, `belts`,
`locations`. Some keys are not read by any system now (stars `star_center_depth` /
`exclusion_radius` / `light_range`, planets `planet_depth` / `orbit_speed` / `moons`, belts
`density_multiplier` / `asteroid_type_weights`). They stay, because their RNG draws fix the
sequence; removing them changes every generated system (LocationKindCheck golden). Moons are
generated but not rendered.

---

## 3. Planet Visuals

Planets are a `SphereMesh` (backdrop, visual Layer 2) driven by a procedural shader chosen by type. There is no baked texture — the look is generated in the fragment stage from object-space noise, so detail is seamless and resolution-independent.

**Shaders** (`gameplay/world/`):

| File | Used by | Produces |
|---|---|---|
| `planet_noise.gdshaderinc` | all | Shared 3D gradient noise + FBM + ridged helpers (`#include`d) |
| `planet_surface.gdshader` | rocky, terrestrial, ice, barren, molten | Continents/oceans, biomes, polar caps, night-side cities, molten lava |
| `planet_gas_giant_bake.gdshader` | gas giant | Domain-warped latitude bands + a "great spot" storm, baked once per planet into an equirectangular texture (`PlanetVisualProfile.band_texture_width` 1024 × 512, a `SubViewport` with `UPDATE_ONCE`) |
| `planet_gas_giant.gdshader` | gas giant | Samples the baked bands, with differential rotation (longitude scroll per latitude), lighting and limb darkening. One texture read per pixel (2026-11-29: the 14 noise octaves per pixel per frame lagged when the planet filled the screen) |
| `planet_atmosphere.gdshader` | any type with `has_atmosphere` | Fresnel limb-glow shell; warms to a sunset tone at the terminator, forward-scatter crescent toward the star |

**Lighting.** The shaders are `unshaded` and lit manually by a single star through a `sun_direction` uniform (world-space, body → system star, horizontal). `Planet.gd` sets it from the orbit angle (planet → system centre). This gives a controllable day/night terminator independent of the scene's actual lights, and lets the night side stay dark enough for city lights to read. The mesh spins slowly (`spin_speed`) so continents scroll through the world-fixed terminator; the spin is applied to the surface mesh only.

**Material/compositing.** Each surface shader writes `ALPHA = 1.0` (and the atmosphere writes a fresnel alpha) so the body composites into the celestial `SubViewport` — the Forward+ opaque pass leaves framebuffer alpha at 0, which `scene_backdrop.gdshader` (`ALPHA = sample.a`) would read as empty. The backdrop composite quad draws at `render_priority = 10` so planets composite over the Layer-1 transparent galaxy field; the atmosphere shell draws at `render_priority = 1` so it adds over its own surface.

**Variety.** Per-type appearance is data: `PlanetVisualProfile` resources collected in a `PlanetVisualLibrary` (`data/planet_visuals.tres`), queried by `type_name`. `Planet.gd` derives a stable seed from the planet's orbit and applies small jitter to colours, noise scale, water level, polar extent, city density, band count, and storm strength, so worlds of the same type differ while a given system regenerates identically. Adding a new planet look is a new profile in the `.tres` — no code change. Colours and feature flags live in data; the noise maths lives in the shaders.

`Planet.gd` (`PlanetBody`) is built at the local origin; `LocationBackdrop` places and scales it
as a static background body on visual layer 2 (`system-locations.md §4.5`, `system-camera.md`).
It has no collider.

---

## 4. Resources

| Resource | File | Holds |
|---|---|---|
| `SolarSystemArchetype` | `data/solar_system_archetypes.tres` | Dictionaries `archetypes` (weights, planet counts, binary chance, belt counts, planet type and station weights), `generation` (orbit and moon bounds), `visual` (star and moon visual sizes), `belt` (width, density) |
| `SystemData` | `content/systems/<system_id>/system.tres` | Hand-authored system: `system_id`, `display_name`, `archetype`, `galaxy_position`, `stars`, `planets`, `belts`, `spawn_zones` (same structure as the manifest) |
| `PlanetVisualLibrary` / `PlanetVisualProfile` | `data/planet_visuals.tres` | Per planet type appearance (§3) |

Authored systems: `sol_start` (the start system), `test_authored`. The authored override is a
`.tres` resource (no JSON).

---

## 5. Signals

None. The generator is called by `LocationDirectory`; it emits and hears no signals.

---

## 6. Performance Instrumentation

No metric of its own. Generation runs inside `LocationManager.activate` /
`LocationDirectory` (`core_spec.md §7`).

---

## 7. Files

| Path | Purpose |
|---|---|
| `gameplay/world/SolarSystemGenerator.gd` | Pure generation logic; returns the manifest |
| `gameplay/world/Planet.gd`, `Planet.tscn` | Planet backdrop body |
| `gameplay/world/planet_noise.gdshaderinc`, `planet_surface.gdshader`, `planet_gas_giant.gdshader`, `planet_gas_giant_bake.gdshader`, `planet_atmosphere.gdshader` | Planet shaders |
| `gameplay/world/Station.gd`, `Station.tscn` | Station placement (`StationPlacement`); spawned by `LocationSpawner`; docking is not built |
| `core/resources/SolarSystemArchetype.gd`, `SystemData.gd`, `PlanetVisualLibrary.gd`, `PlanetVisualProfile.gd` | Resource scripts |
| `data/solar_system_archetypes.tres`, `data/planet_visuals.tres` | Data |
| `content/systems/<id>/system.tres` | Hand-authored override (optional, per system) |

---

## 8. Dependencies

| Dependency | Reason |
|---|---|
| `StarField` | Galaxy seed and the system catalog |
| `LocationDirectory` | Calls the generator and caches the manifest |
| `LocationBackdrop` | Places stars (lights), planets and belts as background layers |
| Camera system — scene camera | Renders layer 2 (planets) |

---

## 9. Success Criteria

- [ ] Same galaxy seed + system id gives the same manifest (LocationSeedCheck, LocationKindCheck PASS)
- [ ] An authored `system.tres` replaces generation for its system
- [ ] Planet types look distinct; two planets of one type differ; a system regenerates identically
- [ ] Planets render only in the celestial pass (layer 2) and never collide with ships
