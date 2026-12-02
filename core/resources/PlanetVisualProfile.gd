extends Resource
class_name PlanetVisualProfile

## Per-type appearance parameters for a planet. One profile per planet_type,
## collected in a PlanetVisualLibrary (data/planet_visuals.tres). Planet.gd reads
## the matching profile and feeds its values into the surface / gas-giant /
## atmosphere shaders, applying small per-instance jitter from the planet seed so
## no two worlds of the same type look identical.
##
## Colours and feature flags live here (data); the noise maths lives in the
## shaders. See docs/spec/system-solar_system/system-solar_system.md §3.

@export var type_name: String = "terrestrial"

## 0 = procedural surface shader, 1 = gas-giant shader.
@export_enum("Surface:0", "GasGiant:1") var shader_kind: int = 0
## Surface sub-mode (ignored for gas giants): 0 rocky/terrestrial, 1 ice, 2 molten.
@export_enum("Rocky:0", "Ice:1", "Molten:2") var surface_mode: int = 0

# ── Surface palette ─────────────────────────────────────────────────────────
@export_group("Surface Palette")
@export var color_low: Color = Color(0.30, 0.34, 0.18)
@export var color_high: Color = Color(0.52, 0.45, 0.34)
@export var color_accent: Color = Color(0.55, 0.50, 0.28)
@export var color_polar: Color = Color(0.92, 0.95, 1.00)

# ── Water / liquid ───────────────────────────────────────────────────────────
@export_group("Water")
@export var has_water: bool = false
@export_range(0.0, 1.0) var water_level: float = 0.5
@export var color_water_deep: Color = Color(0.02, 0.07, 0.22)
@export var color_water_shallow: Color = Color(0.05, 0.32, 0.52)
@export_range(0.0, 1.0) var water_specular: float = 0.9

# ── Polar caps ───────────────────────────────────────────────────────────────
@export_group("Polar")
@export_range(0.0, 1.0) var polar_extent: float = 0.0

# ── Night cities ─────────────────────────────────────────────────────────────
@export_group("Cities")
@export var has_cities: bool = false
@export var city_color: Color = Color(1.0, 0.85, 0.5)
@export var city_intensity: float = 3.0
@export_range(0.0, 1.0) var city_density: float = 0.5

# ── Molten ───────────────────────────────────────────────────────────────────
@export_group("Molten")
@export var lava_color: Color = Color(1.0, 0.35, 0.05)
@export var rock_color: Color = Color(0.10, 0.07, 0.06)

# ── Surface detail / animation ───────────────────────────────────────────────
@export_group("Detail")
@export var noise_scale: float = 2.6
@export var spin_speed: float = 0.012

# ── Atmosphere shell ─────────────────────────────────────────────────────────
@export_group("Atmosphere")
@export var has_atmosphere: bool = false
@export var atmo_day_color: Color = Color(0.35, 0.6, 1.0)
@export var atmo_twilight_color: Color = Color(1.0, 0.45, 0.2)
@export_range(0.0, 4.0) var atmo_density: float = 1.0
## Shell thickness as a fraction of the planet radius.
@export_range(0.0, 0.3) var atmo_height: float = 0.05
## Density falloff with height, as a fraction of the shell thickness (§3.3).
@export_range(0.05, 1.0) var atmo_scale_height: float = 0.25
## Overall glow brightness (§3.3).
@export var atmo_glow: float = 0.15

# ── Gas giant ────────────────────────────────────────────────────────────────
@export_group("Gas Giant")
@export var band_color_a: Color = Color(0.82, 0.68, 0.48)
@export var band_color_b: Color = Color(0.55, 0.40, 0.27)
@export var band_color_c: Color = Color(0.95, 0.90, 0.80)
@export var band_count: float = 9.0
@export_range(0.0, 1.0) var band_turbulence: float = 0.35
@export var flow_speed: float = 0.012
@export var storm_color: Color = Color(0.90, 0.50, 0.38)
@export_range(0.0, 2.0) var storm_strength: float = 1.0

# ── Bake + shading (system-solar_system.md §3.1, §3.2) ───────────────────────
@export_group("Shading")
## Width (px) of the baked textures (height = width / 2). Baked once per planet.
@export var bake_texture_width: int = 1024
## Normal-map strength from the height field (gas giants: low).
@export var relief_strength: float = 0.15
## Weight of the detail normal against the sphere normal (× 2).
@export var normal_detail_weight: float = 1.25
## Half width of the soft day/night blend, in dot(normal, sun) units.
@export_range(0.01, 1.0) var terminator_width: float = 0.25
@export var brightness_add: float = 0.0
@export var brightness_mul: float = 1.0
@export var contrast: float = 1.0
## Night side: dim grey terrain × this colour.
@export var night_ambient: Color = Color(0.10, 0.11, 0.16)
## Night side: fresnel rim colour.
@export var night_rim_color: Color = Color(0.08, 0.12, 0.24)
## Lava glow strength (molten worlds; cities use city_intensity).
@export var lava_intensity: float = 1.3
## Slow emissive pulse (molten worlds); 0 = none.
@export var emissive_pulse_speed: float = 0.0

# ── Close-range detail (system-solar_system.md §3.2a) ───────────────────────
@export_group("Close detail")
## Detail noise frequency on the unit sphere (6 fbm octaves above it).
@export var close_detail_scale: float = 260.0
## Albedo modulation by the detail height.
@export var close_detail_strength: float = 0.35
## Bump strength of the detail height.
@export var close_bump_strength: float = 0.6
## Detail fades in between these camera distance / body radius ratios (end = none).
@export var close_fade_start: float = 0.15
@export var close_fade_end: float = 0.6
## Lookup warp near the surface, in bake texels (breaks texel edges into fractal coasts).
@export var close_warp: float = 2.0
