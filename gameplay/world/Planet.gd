class_name PlanetBody
extends Node3D

## Planetary body. Visual only — no physics collider. Built at the local origin;
## SystemSky places and scales it in the system model (system-locations.md §4.7).
##
## Appearance is procedural, baked once into equirectangular textures (SubViewport, one
## render) and shaded per frame (system-solar_system.md §3.1, §3.2). A per-type
## PlanetVisualProfile (data/planet_visuals.tres) configures the bake and shading, with small per-instance
## jitter from a derived seed so no two worlds of a type look identical. The surface
## mesh spins slowly so continents scroll through a world-fixed day/night terminator
## lit by the system star (sun_direction: planet → system centre, from the orbit).
## See docs/spec/system-solar_system/system-solar_system.md §3.

const _SURFACE_SHADER: Shader = preload("res://gameplay/world/planet_surface.gdshader")
const _GAS_GIANT_SHADER: Shader = preload("res://gameplay/world/planet_gas_giant.gdshader")
const _GAS_GIANT_BAKE_SHADER: Shader = preload("res://gameplay/world/planet_gas_giant_bake.gdshader")
const _SURFACE_BAKE_SHADER: Shader = preload("res://gameplay/world/planet_surface_bake.gdshader")
const _ATMOSPHERE_SHADER: Shader = preload("res://gameplay/world/planet_atmosphere.gdshader")
const _LIBRARY_PATH := "res://data/planet_visuals.tres"

const _BACKDROP_LAYER := 1 << 1   # visual Layer 2 — seen only by the scene camera

# Cached once per run — the library is read-only shared data.
static var _library: PlanetVisualLibrary = null

var planet_type: String   = "terrestrial"
var orbit_radius: float   = 5000.0
var orbit_angle: float    = 0.0
var visual_radius: float  = 600.0
var sun_color: Color      = Color(1.0, 0.96, 0.9)
var _visual_seed: int     = 0

var _mesh_instance: MeshInstance3D
var _surface_mat: ShaderMaterial
var _atmo_instance: MeshInstance3D
var _atmo_mat: ShaderMaterial
var _spin_speed: float = 0.0
var _spin_angle: float = 0.0
var _last_sun_dir: Vector3 = Vector3.FORWARD
var _sun_local: Vector3 = Vector3.FORWARD   # to_sun in the sky-root frame (SKY_REF⁻¹ × world)


## `data`: a manifest planet or moon. `light_color`: the colour of the star light that lights it.
## `to_sun`: body → star on the map (zero = from the planet orbit angle). `model_frame`: the body
## sits in the system sky model (system-locations.md §4.7), where `to_sun` is already in the
## parent frame (no sky-root rotation rule).
func setup(data: Dictionary, light_color: Color, to_sun: Vector3 = Vector3.ZERO,
		model_frame: bool = false) -> void:
	planet_type   = data.get("planet_type", "terrestrial")
	orbit_radius  = float(data.get("orbit_radius", 5000.0))
	orbit_angle   = float(data.get("orbit_angle", 0.0))
	visual_radius = float(data.get("visual_radius", 600.0))
	_visual_seed  = int(data.get("visual_seed", 0))
	sun_color     = light_color
	# Body → star, horizontal (bodies are static, N-05).
	if to_sun.length_squared() < 0.000001:
		to_sun = -Vector3(cos(orbit_angle), 0.0, sin(orbit_angle))
	to_sun = to_sun.normalized()
	_last_sun_dir = to_sun
	_sun_local = to_sun if model_frame else Vector3(to_sun.x, -to_sun.z, to_sun.y)   # SKY_REFᵀ × to_sun
	_build_visual()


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
	sphere.radial_segments = 128
	sphere.rings = 64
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
	# Draw order of rng calls is fixed: it keeps every generated planet the same.
	var bake := {
		"surface_mode": p.surface_mode,
		"seed": rng.randf() * 100.0,   # small offset: keeps noise coordinates precise
		"noise_scale": p.noise_scale * rng.randf_range(0.9, 1.15),
		"color_low": _jitter(p.color_low, rng, 0.05),
		"color_high": _jitter(p.color_high, rng, 0.05),
		"color_accent": _jitter(p.color_accent, rng, 0.06),
		"color_polar": p.color_polar,
		"has_water": p.has_water,
		"water_level": clampf(p.water_level + rng.randf_range(-0.06, 0.06), 0.1, 0.85),
		"color_water_deep": p.color_water_deep,
		"color_water_shallow": p.color_water_shallow,
		"water_specular": p.water_specular,
		"polar_extent": clampf(p.polar_extent + rng.randf_range(-0.08, 0.08), 0.0, 0.9),
		"has_cities": p.has_cities,
		"city_density": clampf(p.city_density * rng.randf_range(0.6, 1.3), 0.0, 1.0),
		"lava_color": p.lava_color,
		"rock_color": p.rock_color,
		"relief_strength": p.relief_strength,
	}
	_surface_mat.shader = _SURFACE_SHADER
	_surface_mat.set_shader_parameter("colour_tex", _bake(_SURFACE_BAKE_SHADER, bake, 0, p))
	_surface_mat.set_shader_parameter("detail_tex", _bake(_SURFACE_BAKE_SHADER, bake, 1, p))
	var molten := p.surface_mode == 2
	_set_shading(p)
	_surface_mat.set_shader_parameter("emissive_color", p.lava_color if molten else p.city_color)
	_surface_mat.set_shader_parameter("emissive_intensity", p.lava_intensity if molten else p.city_intensity)
	_surface_mat.set_shader_parameter("emissive_on_day", molten)
	_surface_mat.set_shader_parameter("close_seed", bake.seed)
	_surface_mat.set_shader_parameter("close_detail_scale", p.close_detail_scale)
	_surface_mat.set_shader_parameter("close_detail_strength", p.close_detail_strength)
	_surface_mat.set_shader_parameter("close_bump_strength", p.close_bump_strength)
	_surface_mat.set_shader_parameter("close_fade_start", p.close_fade_start)
	_surface_mat.set_shader_parameter("close_fade_end", p.close_fade_end)
	_surface_mat.set_shader_parameter("close_warp", p.close_warp)


func _configure_gas_giant(p: PlanetVisualProfile, rng: RandomNumberGenerator) -> void:
	var bake := {
		"seed": rng.randf() * 100.0,   # small offset: keeps noise coordinates precise
		"noise_scale": p.noise_scale * rng.randf_range(0.9, 1.15),
		"band_color_a": _jitter(p.band_color_a, rng, 0.06),
		"band_color_b": _jitter(p.band_color_b, rng, 0.06),
		"band_color_c": _jitter(p.band_color_c, rng, 0.05),
		"band_count": maxf(3.0, p.band_count + rng.randf_range(-2.0, 2.0)),
		"band_turbulence": p.band_turbulence,
		"relief_strength": p.relief_strength,
	}
	var flow := p.flow_speed * rng.randf_range(0.8, 1.3)
	bake["storm_color"] = _jitter(p.storm_color, rng, 0.08)
	bake["storm_strength"] = p.storm_strength * rng.randf_range(0.7, 1.2)
	_surface_mat.shader = _GAS_GIANT_SHADER
	_surface_mat.set_shader_parameter("band_tex", _bake(_GAS_GIANT_BAKE_SHADER, bake, 0, p))
	_surface_mat.set_shader_parameter("detail_tex", _bake(_GAS_GIANT_BAKE_SHADER, bake, 1, p))
	_surface_mat.set_shader_parameter("flow_speed", flow)
	_set_shading(p)


## One bake pass (system-solar_system.md §3.1): a SubViewport that renders `shader` once into
## an equirectangular texture. The viewport lives under the scene root, not under the planet: a
## location instance is a SubViewport with UPDATE_DISABLED, and a bake nested in it rendered late
## (planet missing for a moment at arrival). It is freed with the planet; its texture is the source.
func _bake(shader: Shader, params: Dictionary, bake_pass: int, p: PlanetVisualProfile) -> ViewportTexture:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for k: String in params:
		mat.set_shader_parameter(k, params[k])
	var w := maxi(p.bake_texture_width, 2)
	mat.set_shader_parameter("bake_pass", bake_pass)
	mat.set_shader_parameter("texel_angle", TAU / float(w))
	var vp := SubViewport.new()
	vp.name = "Bake%d" % bake_pass
	vp.size = Vector2i(w, w / 2)   # texture pixels (screen-space type, not world space)
	vp.disable_3d = true
	vp.transparent_bg = true       # keep the A channel (specular / emissive mask)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var rect := ColorRect.new()
	rect.size = Vector2(vp.size)
	rect.material = mat
	vp.add_child(rect)
	get_tree().root.add_child(vp)
	tree_exiting.connect(vp.queue_free)
	return vp.get_texture()


## Shading-model uniforms (planet_shading.gdshaderinc, §3.2).
func _set_shading(p: PlanetVisualProfile) -> void:
	var m := _surface_mat
	m.set_shader_parameter("sun_color", sun_color)
	m.set_shader_parameter("sun_direction", _last_sun_dir)
	m.set_shader_parameter("normal_detail_weight", p.normal_detail_weight)
	m.set_shader_parameter("terminator_width", p.terminator_width)
	m.set_shader_parameter("brightness_add", p.brightness_add)
	m.set_shader_parameter("brightness_mul", p.brightness_mul)
	m.set_shader_parameter("contrast", p.contrast)
	m.set_shader_parameter("night_ambient", p.night_ambient)
	m.set_shader_parameter("night_rim_color", p.night_rim_color)
	m.set_shader_parameter("emissive_pulse_speed", p.emissive_pulse_speed)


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
	sphere.radial_segments = 128
	sphere.rings = 64
	_atmo_instance.mesh = sphere

	_atmo_mat = ShaderMaterial.new()
	_atmo_mat.shader = _ATMOSPHERE_SHADER
	_atmo_mat.set_shader_parameter("day_color", p.atmo_day_color)
	_atmo_mat.set_shader_parameter("twilight_color", p.atmo_twilight_color)
	_atmo_mat.set_shader_parameter("density", p.atmo_density)
	_atmo_mat.set_shader_parameter("shell_radius", shell_radius)
	_atmo_mat.set_shader_parameter("inner_ratio", visual_radius / shell_radius)
	_atmo_mat.set_shader_parameter("scale_height", p.atmo_scale_height)
	_atmo_mat.set_shader_parameter("glow_scale", p.atmo_glow)
	_atmo_mat.set_shader_parameter("sun_direction", _last_sun_dir)
	# Draw the shell after the opaque surface so it adds on top.
	_atmo_mat.render_priority = 1
	_atmo_instance.material_override = _atmo_mat
	add_child(_atmo_instance)


## Slow surface spin → continents scroll through the fixed terminator.
func _process(delta: float) -> void:
	if _spin_speed != 0.0 and _mesh_instance != null:
		_spin_angle += _spin_speed * delta
		_mesh_instance.rotation.y = _spin_angle
	# The sky root turns with the camera; turn the light with it (system-solar_system.md, Lighting).
	var parent := get_parent_node_3d()
	if parent == null:
		return
	var sun := (parent.global_basis.orthonormalized() * _sun_local).normalized()
	if sun.is_equal_approx(_last_sun_dir):
		return
	_last_sun_dir = sun
	if _surface_mat != null:
		_surface_mat.set_shader_parameter("sun_direction", sun)
	if _atmo_mat != null:
		_atmo_mat.set_shader_parameter("sun_direction", sun)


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
	if _visual_seed != 0:
		return _visual_seed   # set by SystemLayout from the original orbit (§4.7)
	return hash("%s|%f|%f|%f" % [planet_type, orbit_radius, orbit_angle, visual_radius])


## Small per-channel colour jitter so worlds of the same type vary in hue.
func _jitter(base: Color, rng: RandomNumberGenerator, amount: float) -> Color:
	return Color(
		clampf(base.r + rng.randf_range(-amount, amount), 0.0, 1.0),
		clampf(base.g + rng.randf_range(-amount, amount), 0.0, 1.0),
		clampf(base.b + rng.randf_range(-amount, amount), 0.0, 1.0),
		base.a)
