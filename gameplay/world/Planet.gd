class_name PlanetBody
extends Node3D

## Planetary body with orbital drift. Visual only — no physics collider.
## When moon_mode = true, orbits its parent PlanetBody instead of system center.
## Mesh center sits at Y = -planet_depth (below play plane); ships fly over.
##
## Appearance is procedural: a per-type PlanetVisualProfile (data/planet_visuals.tres)
## configures the surface / gas-giant / atmosphere shaders, with small per-instance
## jitter from a derived seed so no two worlds of a type look identical. The surface
## mesh spins slowly so continents scroll through a world-fixed day/night terminator
## lit by the system star (sun_direction, refreshed each orbit update).
## See docs/spec/system-solar_system/system-solar_system.md §3.

const _SURFACE_SHADER: Shader = preload("res://gameplay/world/planet_surface.gdshader")
const _GAS_GIANT_SHADER: Shader = preload("res://gameplay/world/planet_gas_giant.gdshader")
const _ATMOSPHERE_SHADER: Shader = preload("res://gameplay/world/planet_atmosphere.gdshader")
const _LIBRARY_PATH := "res://data/planet_visuals.tres"

const _BACKDROP_LAYER := 1 << 1   # visual Layer 2 — seen only by the scene camera

# Cached once per run — the library is read-only shared data.
static var _library: PlanetVisualLibrary = null

var planet_type: String   = "terrestrial"
var orbit_radius: float   = 5000.0
var orbit_angle: float    = 0.0
var orbit_speed: float    = 0.005
var planet_depth: float   = 800.0
var visual_radius: float  = 600.0
var moon_mode: bool        = false

var _mesh_instance: MeshInstance3D
var _surface_mat: ShaderMaterial
var _atmo_instance: MeshInstance3D
var _atmo_mat: ShaderMaterial
var _spin_speed: float = 0.0
var _spin_angle: float = 0.0
var _last_sun_dir: Vector3 = Vector3.FORWARD


func setup(data: Dictionary, is_moon: bool = false) -> void:
	planet_type   = data.get("planet_type", "terrestrial")
	orbit_radius  = float(data.get("orbit_radius", 5000.0))
	orbit_angle   = float(data.get("orbit_angle", 0.0))
	orbit_speed   = float(data.get("orbit_speed", 0.005))
	planet_depth  = float(data.get("planet_depth", 800.0))
	visual_radius = float(data.get("visual_radius", 600.0))
	moon_mode     = is_moon
	_build_visual()
	# Initialise world position immediately so the very first rendered frame shows
	# the planet at its correct orbit position instead of the group origin.
	update_orbit(0.0)


# ── Visual construction ────────────────────────────────────────────────────────

func _build_visual() -> void:
	var profile := _resolve_profile(planet_type)
	var rng := RandomNumberGenerator.new()
	rng.seed = _derive_seed()

	_build_surface(profile, rng)
	if profile != null and profile.has_atmosphere:
		_build_atmosphere(profile, rng)


func _build_surface(profile: PlanetVisualProfile, rng: RandomNumberGenerator) -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "PlanetMesh"
	_mesh_instance.position = Vector3.ZERO
	# Backdrop body — rendered by the scene camera, not the gameplay camera.
	_mesh_instance.layers = _BACKDROP_LAYER
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var sphere := SphereMesh.new()
	sphere.radius = visual_radius
	sphere.height = visual_radius * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	_mesh_instance.mesh = sphere

	_surface_mat = ShaderMaterial.new()
	if profile == null:
		# No data — fall back to a flat unshaded sphere so something renders.
		_surface_mat.shader = _SURFACE_SHADER
		_mesh_instance.material_override = _surface_mat
		add_child(_mesh_instance)
		return

	_spin_speed = profile.spin_speed

	if profile.shader_kind == 1:
		_configure_gas_giant(profile, rng)
	else:
		_configure_surface(profile, rng)

	_mesh_instance.material_override = _surface_mat
	add_child(_mesh_instance)


func _configure_surface(p: PlanetVisualProfile, rng: RandomNumberGenerator) -> void:
	_surface_mat.shader = _SURFACE_SHADER
	var m := _surface_mat
	m.set_shader_parameter("surface_mode", p.surface_mode)
	m.set_shader_parameter("seed", rng.randf() * 1000.0)
	m.set_shader_parameter("noise_scale", p.noise_scale * rng.randf_range(0.9, 1.15))
	m.set_shader_parameter("color_low", _jitter(p.color_low, rng, 0.05))
	m.set_shader_parameter("color_high", _jitter(p.color_high, rng, 0.05))
	m.set_shader_parameter("color_accent", _jitter(p.color_accent, rng, 0.06))
	m.set_shader_parameter("color_polar", p.color_polar)
	m.set_shader_parameter("has_water", p.has_water)
	m.set_shader_parameter("water_level", clampf(p.water_level + rng.randf_range(-0.06, 0.06), 0.1, 0.85))
	m.set_shader_parameter("color_water_deep", p.color_water_deep)
	m.set_shader_parameter("color_water_shallow", p.color_water_shallow)
	m.set_shader_parameter("water_specular", p.water_specular)
	m.set_shader_parameter("polar_extent", clampf(p.polar_extent + rng.randf_range(-0.08, 0.08), 0.0, 0.9))
	m.set_shader_parameter("has_cities", p.has_cities)
	m.set_shader_parameter("city_color", p.city_color)
	m.set_shader_parameter("city_intensity", p.city_intensity)
	m.set_shader_parameter("city_density", clampf(p.city_density * rng.randf_range(0.6, 1.3), 0.0, 1.0))
	m.set_shader_parameter("lava_color", p.lava_color)
	m.set_shader_parameter("rock_color", p.rock_color)
	m.set_shader_parameter("ambient", p.ambient)
	m.set_shader_parameter("sun_color", _star_color())
	m.set_shader_parameter("sun_direction", _last_sun_dir)


func _configure_gas_giant(p: PlanetVisualProfile, rng: RandomNumberGenerator) -> void:
	_surface_mat.shader = _GAS_GIANT_SHADER
	var m := _surface_mat
	m.set_shader_parameter("seed", rng.randf() * 1000.0)
	m.set_shader_parameter("noise_scale", p.noise_scale * rng.randf_range(0.9, 1.15))
	m.set_shader_parameter("band_color_a", _jitter(p.band_color_a, rng, 0.06))
	m.set_shader_parameter("band_color_b", _jitter(p.band_color_b, rng, 0.06))
	m.set_shader_parameter("band_color_c", _jitter(p.band_color_c, rng, 0.05))
	m.set_shader_parameter("band_count", maxf(3.0, p.band_count + rng.randf_range(-2.0, 2.0)))
	m.set_shader_parameter("band_turbulence", p.band_turbulence)
	m.set_shader_parameter("flow_speed", p.flow_speed * rng.randf_range(0.8, 1.3))
	m.set_shader_parameter("storm_color", _jitter(p.storm_color, rng, 0.08))
	m.set_shader_parameter("storm_strength", p.storm_strength * rng.randf_range(0.7, 1.2))
	m.set_shader_parameter("ambient", p.ambient)
	m.set_shader_parameter("sun_color", _star_color())
	m.set_shader_parameter("sun_direction", _last_sun_dir)


func _build_atmosphere(p: PlanetVisualProfile, _rng: RandomNumberGenerator) -> void:
	_atmo_instance = MeshInstance3D.new()
	_atmo_instance.name = "Atmosphere"
	_atmo_instance.position = Vector3.ZERO
	_atmo_instance.layers = _BACKDROP_LAYER
	_atmo_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var shell_radius := visual_radius * (1.0 + p.atmo_height)
	var sphere := SphereMesh.new()
	sphere.radius = shell_radius
	sphere.height = shell_radius * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	_atmo_instance.mesh = sphere

	_atmo_mat = ShaderMaterial.new()
	_atmo_mat.shader = _ATMOSPHERE_SHADER
	_atmo_mat.set_shader_parameter("day_color", p.atmo_day_color)
	_atmo_mat.set_shader_parameter("twilight_color", p.atmo_twilight_color)
	_atmo_mat.set_shader_parameter("density", p.atmo_density)
	_atmo_mat.set_shader_parameter("rim_power", p.atmo_rim_power)
	_atmo_mat.set_shader_parameter("sun_direction", _last_sun_dir)
	# Draw the shell after the opaque surface so it adds on top.
	_atmo_mat.render_priority = 1
	_atmo_instance.material_override = _atmo_mat
	add_child(_atmo_instance)


# ── Per-frame update ───────────────────────────────────────────────────────────

## Called each frame by SolarSystem._process — not a built-in _process.
## system_origin is SolarSystem._world_origin (cumulative origin-shift offset).
## Passing it here keeps non-moon orbit centers correct after origin shifts.
func update_orbit(delta: float, system_origin: Vector3 = Vector3.ZERO) -> void:
	orbit_angle += orbit_speed * delta
	var c := _get_orbit_center(system_origin)
	global_position = Vector3(
		c.x + cos(orbit_angle) * orbit_radius,
		c.y - planet_depth,
		c.z + sin(orbit_angle) * orbit_radius)

	# Slow surface spin → continents scroll through the fixed terminator.
	if _spin_speed != 0.0 and _mesh_instance != null:
		_spin_angle += _spin_speed * delta
		_mesh_instance.rotation.y = _spin_angle

	_update_sun_direction(system_origin)


## Direction from this body toward the system star (always at the system center,
## even for moons). Horizontal — gives a clean terminator the camera reads well.
func _update_sun_direction(system_origin: Vector3) -> void:
	var sun_center := Vector3(system_origin.x, global_position.y, system_origin.z)
	var to_sun := sun_center - global_position
	to_sun.y = 0.0
	if to_sun.length_squared() < 1.0:
		return
	_last_sun_dir = to_sun.normalized()
	if _surface_mat != null:
		_surface_mat.set_shader_parameter("sun_direction", _last_sun_dir)
	if _atmo_mat != null:
		_atmo_mat.set_shader_parameter("sun_direction", _last_sun_dir)


func _get_orbit_center(system_origin: Vector3) -> Vector3:
	if moon_mode:
		var p := get_parent()
		while p != null and not (p is PlanetBody):
			p = p.get_parent()
		if p is PlanetBody:
			var pp: Vector3 = (p as PlanetBody).global_position
			return Vector3(pp.x, 0.0, pp.z)
	return Vector3(system_origin.x, 0.0, system_origin.z)


# ── Helpers ────────────────────────────────────────────────────────────────────

func _resolve_profile(type_name: String) -> PlanetVisualProfile:
	if _library == null:
		_library = ResourceLoader.load(_LIBRARY_PATH) as PlanetVisualLibrary
	if _library == null:
		push_warning("[PlanetBody] Cannot load %s — planets render flat." % _LIBRARY_PATH)
		return null
	return _library.get_profile(type_name)


## Stable per-instance seed from the planet's orbit so the same system always
## generates the same worlds (no hidden RNG state, no flicker between loads).
func _derive_seed() -> int:
	return hash("%s|%f|%f|%f" % [planet_type, orbit_radius, orbit_angle, visual_radius])


## Small per-channel colour jitter so worlds of the same type vary in hue.
func _jitter(base: Color, rng: RandomNumberGenerator, amount: float) -> Color:
	return Color(
		clampf(base.r + rng.randf_range(-amount, amount), 0.0, 1.0),
		clampf(base.g + rng.randf_range(-amount, amount), 0.0, 1.0),
		clampf(base.b + rng.randf_range(-amount, amount), 0.0, 1.0),
		base.a)


## The system star's light colour, so planets warm/cool with their sun.
func _star_color() -> Color:
	if StarField != null and StarField.current_system != null:
		var c: Color = StarField.current_system.color
		# Lift toward white a touch so surfaces aren't over-tinted.
		return c.lerp(Color.WHITE, 0.35)
	return Color(1.0, 0.96, 0.9)
