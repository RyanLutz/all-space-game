# System Spec — Solar System

*Deep March · Tier 2 · Star system generation and planet visuals*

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
   **Orbit spacing (2026-12-01; `SystemLayout.apply`, system-locations.md §4.7).** Orbit radii come from
   the free-site Exclusion Zones: first orbit ≥ star zone + first planet zone; each gap ≥ both
   neighbours' zones + belt room. `WarpConfig.map_units_per_au` scales with the layout so warp
   times stay the same.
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

*Revised 2026-11-29 (bake + shading model, reference: Sebastian Lague, Geographical Adventures,
`Terrain.shader`). Steps 1 and 2 of the planet visual upgrade; the atmosphere (step 3) is not
changed here.*

Planets are a `SphereMesh` (backdrop, visual Layer 2). The look is **baked once per planet**
into equirectangular textures; the sphere shader only reads them and lights the result. The
per-frame cost is two texture reads and a small shading model, at every screen size.

### 3.1 Bake

`Planet.gd` bakes when it builds the visual. Each bake is a `SubViewport` (`disable_3d`,
`UPDATE_ONCE`, `transparent_bg`, shader `blend_disabled` so A keeps the masks) that holds a
`ColorRect` with a `canvas_item` bake shader. The viewport lives under the scene root, not under
the planet: a location instance is a `SubViewport` with `UPDATE_DISABLED`, and a bake nested in
it rendered late (planet missing for a moment at arrival). It is freed with the planet
(`tree_exiting`) and its texture is the source. It is a visual resource only (no game state). Size: `bake_texture_width` × half of
it (profile, default 1024; replaces `band_texture_width`). Texture coordinates: u = longitude
(−π..π), v = latitude (north pole at v = 0); direction on the unit sphere =
`(cos φ cos λ, sin φ, cos φ sin λ)`. The same noise maths as before (`planet_noise.gdshaderinc`)
runs once per texel, so the bake can use more octaves than a per-frame shader could.

Two textures per planet, from one bake shader with a `bake_pass` uniform (two viewports):

| Texture | RGB | A |
|---|---|---|
| Colour (`bake_pass` 0) | Albedo | Specular mask (water, ice sheen) |
| Detail (`bake_pass` 1) | Object-space normal, encoded `n × 0.5 + 0.5` | Emissive mask (city lights; lava on molten worlds) |

**Normals.** The bake gets the normal from the height field: height h at the texel direction
and at two small tangent offsets (`ε` = one texel), gradient → `normalize(dir − relief_strength
× tangential gradient)`. Water is flat (height clamped to `water_level`). Object space is used
because the mesh only spins about Y: the sphere shader turns the normal to world space with
`MODEL_MATRIX`, so no tangents are needed.

| Type | Bake shader | Height field for normals | Emissive mask |
|---|---|---|---|
| Rocky, terrestrial, ice, barren | `planet_surface_bake.gdshader` | Elevation (FBM + ridged), water flat | City lights (land only, `has_cities`) |
| Molten | `planet_surface_bake.gdshader` | Elevation | Lava mask + crack glow |
| Gas giant | `planet_gas_giant_bake.gdshader` | Band value + detail noise (low `relief_strength`) | None (storm stays in albedo) |

Lost in the bake: the molten flow animation (now a slow emissive pulse, `emissive_pulse_speed`)
and the storm drift relative to the bands (already removed 2026-11-29).

### 3.2 Shading model

One shared include, `planet_shading.gdshaderinc`, used by `planet_surface.gdshader` and
`planet_gas_giant.gdshader`. Inputs: albedo, specular mask, detail normal, emissive mask, the
mesh (sphere) normal `S`, `sun_direction` `L`, view `V`.

| Term | Rule |
|---|---|
| Normal | `N = normalize(S × 2 + D × normal_detail_weight)`, D = detail normal in world space |
| Day / night blend | `t = smoothstep(−terminator_width, terminator_width, dot(S, L))` (soft, uses the sphere normal so relief does not break the terminator) |
| Day colour | `albedo × (saturate(dot(N, L) + brightness_add) × brightness_mul) × sun_color`, plus water / ice specular on the specular mask; contrast `mix(0.5, c, contrast)` |
| Relief at overhead sun | Day colour × `mix(f, 1, 0.5)`, `f = pow(dot(N, S), 3)`: relief still shows when the sun is straight above |
| Night colour | `(grey(albedo)^0.67 × f + f × 0.3) × night_ambient`, plus emissive (city / lava colour × mask × intensity), plus a fresnel rim `saturate(1.5 × (1 − dot(V, N))^5) × night_rim_color` |
| Final | `mix(night, day, t)`; gas giants keep limb darkening `pow(dot(S, V), 0.45)` |

Emissive lava also shows on the day side (it glows by itself); city lights show on the night
side only.

**Gas giant rotation.** The sphere shader keeps the per-latitude longitude scroll (differential
rotation). The detail normal is read at the scrolled u, then turned about Y by the same scroll
angle, so the relief stays on its band.

### 3.2a Close-range detail (user decision 2026-11-30)

The system sky puts the eye about 200 km (scale) above a body (system-locations.md §4.7), where
one bake texel is many screen pixels. `planet_surface.gdshader` adds procedural detail that
fades in only near the surface, so the far look does not change:
- `fade = 1 − smoothstep(close_fade_start, close_fade_end, camera distance / body radius)`
  (world units); no detail work when `fade` is 0.
- Lookup warp: the bake lookup direction is offset by a 3-channel fbm × `close_warp` bake texels
  × `fade`, so texel edges (coasts) turn into fractal lines.
- Height `h = fbm(dir × close_detail_scale + close_seed, 6 octaves)` on the unit sphere
  (`planet_noise.gdshaderinc`), `close_seed` = the bake seed.
- Albedo `× (1 + close_detail_strength × h × fade × land)`; bump normal from screen-space
  derivatives of `h` (`close_bump_strength`). `land` = 1 − water specular mask, so seas stay
  smooth.
- Tunables in `PlanetVisualProfile` (*Close detail* group): `close_detail_scale` 260,
  `close_detail_strength` 0.35, `close_bump_strength` 0.6, `close_fade_start` 0.15,
  `close_fade_end` 0.6, `close_warp` 2.0. Gas giants: no close detail yet.

### 3.3 Atmosphere

*2026-11-29: replaces the fresnel rim, which was brightest at the shell's outer silhouette and
so ended in a hard edge.* The shell (`visual_radius × (1 + atmo_height)`) runs a short ray march
per pixel: the view ray is intersected with the shell sphere and the planet sphere; `steps` (8)
samples along the air segment add `density = exp(−h / atmo_scale_height)` (h = height in the
shell, 0..1) × sunlight (`smoothstep(−0.3, 0.3, dot(up, L))`, plus a twilight term
`exp(−12 · dot(up, L)²)` in `atmo_twilight_color`). The path length goes to zero at the outer
silhouette, so the glow fades out with no edge; over the disc only the air in front of the
surface adds (thin haze, thicker at the limb). Forward scatter: × `(1 + 0.5 · max(dot(ray, L),
0)²)`. Result × `atmo_density` × `atmo_glow` / shell thickness; additive. Profile fields:
`atmo_scale_height` (0.25), `atmo_glow` (0.15); `atmo_rim_power` is removed. Cost: 8 samples,
only on shell pixels. Not a full scattering model (no LUTs); step 3 can still replace it.

**Lighting.** The shaders are `unshaded` and lit by one star through the `sun_direction` uniform
(world space, body → system star), set by `Planet.gd` from the orbit angle. The direction is
fixed in the sky frame, not in the world: the sky root turns with the camera (`tilt_follow`,
system-locations.md §4.5), so each frame `Planet.gd` sets
`sun_direction = parent_basis × SKY_REFᵀ × to_sun`. The terminator then stays on the same part of
the body while the camera tilts, zooms or the warp view hands over. This
keeps the terminator under control and independent of the scene lights. The mesh spins slowly
(`spin_speed`); the baked textures spin with it.

**Material/compositing.** Each sphere shader writes `ALPHA = 1.0` (the atmosphere writes a
fresnel alpha) so the body composites into the celestial `SubViewport`: the Forward+ opaque pass
leaves framebuffer alpha at 0, which `scene_backdrop.gdshader` (`ALPHA = sample.a`) would read as
empty. Draw order is in `system-camera.md` (celestial pass): galaxy stars −2, composite −1,
gameplay effects 0+; the composite is far-plane depth-tested, so ships stay on top. The
atmosphere shell draws at `render_priority = 1` over its own surface.

**Shaders** (`gameplay/world/`):

| File | Used by | Does |
|---|---|---|
| `planet_noise.gdshaderinc` | bake shaders | 3D gradient noise + FBM + ridged helpers |
| `planet_surface_bake.gdshader` | rocky, terrestrial, ice, barren, molten | Bake: colour + specular, normal + emissive mask (§3.1) |
| `planet_gas_giant_bake.gdshader` | gas giant | Bake: bands + storm, band normal (§3.1) |
| `planet_shading.gdshaderinc` | sphere shaders | Shading model (§3.2) |
| `planet_surface.gdshader` | rocky, terrestrial, ice, barren, molten | Reads the bake, shades |
| `planet_gas_giant.gdshader` | gas giant | Reads the bake with differential rotation, shades, limb darkening |
| `planet_atmosphere.gdshader` | any type with `has_atmosphere` | Ray-marched air shell, soft outer edge (§3.3) |

**New profile fields** (`PlanetVisualProfile`, group *Shading*; tuned live 2026-11-29):
`bake_texture_width` (1024; gas giant 2048, it fills the screen), `relief_strength` (rocky 0.15,
gas giant 0.03: the band field is steep, higher values tilt normals away from the sun),
`normal_detail_weight` 1.25, `terminator_width` 0.25, `brightness_add` 0.0, `brightness_mul`
1.0, `contrast` 1.0, `night_ambient` (0.10, 0.11, 0.16), `night_rim_color` (0.08, 0.12, 0.24),
`lava_intensity` 1.3, `emissive_pulse_speed` (molten 0.5, else 0). `ambient` is removed
(replaced by the night colour).

**Noise precision.** `planet_noise.gdshaderinc` uses a sine-free hash (Hoskins, "Hash without
Sine"); the old `fract(sin(p) × 43758)` hash lost float precision at large coordinates and showed
a block grid with the extra bake octaves. The per-planet seed offset is `randf() × 100` (was
× 1000; same rng draw order). Sphere meshes are 128 × 64 segments so the limb has no facets
when a planet fills the screen.

**Cost and limits.** Bake: 2 × 1024 × 512 texels once per planet build (a location instance, a
warp view set). Memory: about 4 MB per planet. No mipmaps on viewport textures: a planet that is
small on screen can shimmer. If it does, copy the bake to an `ImageTexture` with mipmaps after
the first frame. Equirectangular texels pinch at the poles; the noise is sampled in 3D, so there
is no seam at the longitude wrap.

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
| `gameplay/world/planet_noise.gdshaderinc`, `planet_shading.gdshaderinc`, `planet_surface_bake.gdshader`, `planet_surface.gdshader`, `planet_gas_giant_bake.gdshader`, `planet_gas_giant.gdshader`, `planet_atmosphere.gdshader` | Planet shaders (§3) |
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
- [ ] Planet relief is visible at the terminator (rocky and gas giant); the night side shows dim terrain, city lights and a rim, not flat black
- [ ] No seam at the longitude wrap; poles acceptable
- [ ] A planet that fills the screen costs no more per frame than a small one (bake only; no per-frame noise)
- [ ] Same seed gives the same baked planet
