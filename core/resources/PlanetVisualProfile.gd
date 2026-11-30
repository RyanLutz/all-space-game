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
@export_range(0.0, 0.5) var ambient: float = 0.04

# ── Atmosphere shell ─────────────────────────────────────────────────────────
@export_group("Atmosphere")
@export var has_atmosphere: bool = false
@export var atmo_day_color: Color = Color(0.35, 0.6, 1.0)
@export var atmo_twilight_color: Color = Color(1.0, 0.45, 0.2)
@export_range(0.0, 4.0) var atmo_density: float = 1.0
## Shell thickness as a fraction of the planet radius.
@export_range(0.0, 0.3) var atmo_height: float = 0.05
@export_range(0.5, 8.0) var atmo_rim_power: float = 3.0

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
## Width (px) of the baked band texture (height = width / 2). Baked once per planet.
@export var band_texture_width: int = 1024
