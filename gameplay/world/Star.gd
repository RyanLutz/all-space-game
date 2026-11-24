class_name StarBody
extends Node3D

## Visual star node. No solid body mesh (the old SDF/sphere is abandoned).
## Representation is two parts:
##   1. A distant landmark — OmniLight3D + an additive corona-haze billboard
##      far below the play plane (visual Layer 2, seen by the scene camera).
##   2. A wall of fire at the exclusion radius (Y = 0, Layer 1) whose intensity
##      ignites as the nearest ship approaches. Visual only — never collides.
## Exclusion damage + entry/exit signals use the flat-distance check below; the
## same per-ship distance drives the fire wall's proximity intensity.
## See docs/spec/system-solar_system/system-solar_system.md §3, §6.3.

var star_type: String = "yellow_dwarf"
var star_center_depth: float = 2000.0
var corona_radius: float = 3500.0
var exclusion_radius: float = 2800.0
var damage_per_second: float = 150.0
var light_energy: float = 4.0
var light_range: float = 100000.0

# Fire-wall tunables (from StarTypeResource / manifest data).
var fire_wall_height: float = 1200.0
var fire_scroll_speed: float = 0.6
var fire_ignite_distance: float = 4000.0
var fire_color_hot: Color = Color(1.0, 0.85, 0.30)
var fire_color_cool: Color = Color(0.9, 0.20, 0.05)

# Ember tunables — rising sparks that accent the wall of fire (spec §4 Layer 1).
var ember_count: int = 64
var ember_lifetime: float = 2.6
var ember_rise: float = 900.0
var ember_size: float = 110.0

var _omni_light: OmniLight3D
var _dir_light: DirectionalLight3D
var _corona: MeshInstance3D
var _fire_wall: MeshInstance3D
var _fire_mat: ShaderMaterial
var _embers: GPUParticles3D

# Crossfade control — owned here so other systems never poke the corona/fire/light
# uniforms directly (feature_spec-pilot_galaxy_transition.md §10). 1 = fully lit.
var _fade_alpha: float = 1.0
var _base_dir_energy: float = 1.5


func setup(data: Dictionary) -> void:
	star_type          = data.get("star_type", "yellow_dwarf")
	star_center_depth  = float(data.get("star_center_depth", 2000.0))
	# Accept the legacy "visual_radius" key as the corona size fallback.
	corona_radius      = float(data.get("corona_radius", data.get("visual_radius", 3500.0)))
	exclusion_radius   = float(data.get("exclusion_radius", 2800.0))
	damage_per_second  = float(data.get("damage_per_second", 150.0))
	light_energy       = float(data.get("light_energy", 1.2))
	light_range        = float(data.get("light_range", 100000.0))
	fire_wall_height   = float(data.get("fire_wall_height", 1200.0))
	fire_scroll_speed  = float(data.get("fire_scroll_speed", 0.6))
	fire_ignite_distance = float(data.get("fire_ignite_distance", 4000.0))
	if data.has("fire_color_hot"):
		fire_color_hot = data.get("fire_color_hot")
	if data.has("fire_color_cool"):
		fire_color_cool = data.get("fire_color_cool")
	ember_count        = int(data.get("ember_count", 64))
	ember_lifetime     = float(data.get("ember_lifetime", 2.6))
	# Embers rise roughly the height of the wall by default.
	ember_rise         = float(data.get("ember_rise", fire_wall_height * 0.75))
	ember_size         = float(data.get("ember_size", 110.0))
	_build_visuals()


func _build_visuals() -> void:
	# ── OmniLight — the star's contribution to scene lighting ────────────────
	_omni_light = OmniLight3D.new()
	_omni_light.name = "StarLight"
	_omni_light.position = Vector3(0.0, star_center_depth * 0.5, 0.0)
	_omni_light.light_energy = light_energy
	_omni_light.omni_range = light_range
	_omni_light.light_color = _resolve_color()
	add_child(_omni_light)

	# ── DirectionalLight — star-direction key light for gameplay objects ────────
	_dir_light = DirectionalLight3D.new()
	_dir_light.name = "StarDirLight"
	_dir_light.light_energy = 1.5
	_dir_light.light_color = _resolve_color()
	_base_dir_energy = _dir_light.light_energy
	add_child(_dir_light)

	# ── Corona haze billboard — distant landmark (backdrop, Layer 2) ─────────
	_corona = MeshInstance3D.new()
	_corona.name = "CoronaHaze"
	_corona.position = Vector3(0.0, -star_center_depth, 0.0)
	_corona.layers = 1 << 1   # Layer 2 — seen only by the scene camera
	_corona.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	# Generous billboard footprint so the haze reads from gameplay height.
	quad.size = Vector2(corona_radius * 4.0, corona_radius * 4.0)
	_corona.mesh = quad
	var corona_mat := ShaderMaterial.new()
	corona_mat.shader = preload("res://gameplay/world/star_corona.gdshader")
	corona_mat.set_shader_parameter("corona_color", _resolve_color())
	corona_mat.set_shader_parameter("corona_noise", _make_fbm_noise(0.5))
	_corona.material_override = corona_mat
	add_child(_corona)

	# ── Wall of fire — the danger boundary (gameplay, Layer 1) ───────────────
	_fire_wall = MeshInstance3D.new()
	_fire_wall.name = "FireWall"
	# Base sits at Y = 0; the wall rises upward.
	_fire_wall.position = Vector3(0.0, fire_wall_height * 0.5, 0.0)
	_fire_wall.layers = 1 << 0   # Layer 1 — composites with gameplay
	_fire_wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var cyl := CylinderMesh.new()
	cyl.top_radius = exclusion_radius
	cyl.bottom_radius = exclusion_radius
	cyl.height = fire_wall_height
	cyl.radial_segments = 64
	cyl.cap_top = false
	cyl.cap_bottom = false
	_fire_wall.mesh = cyl

	_fire_mat = ShaderMaterial.new()
	_fire_mat.shader = preload("res://gameplay/world/star_fire_wall.gdshader")
	_fire_mat.set_shader_parameter("noise_tex", _make_fire_noise())
	_fire_mat.set_shader_parameter("color_hot", Vector3(fire_color_hot.r, fire_color_hot.g, fire_color_hot.b))
	_fire_mat.set_shader_parameter("color_cool", Vector3(fire_color_cool.r, fire_color_cool.g, fire_color_cool.b))
	# White-hot core, biased toward the hot color so it stays in the star's palette.
	var core := fire_color_hot.lerp(Color(1.0, 1.0, 1.0), 0.6)
	_fire_mat.set_shader_parameter("color_core", Vector3(core.r, core.g, core.b))
	_fire_mat.set_shader_parameter("scroll_speed", fire_scroll_speed)
	_fire_mat.set_shader_parameter("intensity", 0.0)
	_fire_wall.material_override = _fire_mat
	add_child(_fire_wall)

	_build_embers()


## Rising spark field that accents the wall of fire. Ring emission at the
## exclusion radius (Y = 0), Layer 1 so it composites with gameplay. Emission is
## gated by player proximity in _update_fire_intensity — silent when far away.
func _build_embers() -> void:
	if ember_count <= 0:
		return

	_embers = GPUParticles3D.new()
	_embers.name = "FireEmbers"
	_embers.layers = 1 << 0   # Layer 1 — composites with gameplay
	_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_embers.local_coords = true   # ride origin shifts with the star, no streaking
	_embers.amount = ember_count
	_embers.lifetime = ember_lifetime
	_embers.randomness = 1.0
	_embers.emitting = false   # lit by proximity (see _update_fire_intensity), not at spawn
	# Cull box large enough to contain the ring of rising embers.
	var reach := exclusion_radius + ember_rise
	_embers.visibility_aabb = AABB(
		Vector3(-reach, 0.0, -reach), Vector3(reach * 2.0, ember_rise * 1.5, reach * 2.0))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = exclusion_radius
	pm.emission_ring_inner_radius = exclusion_radius * 0.97
	pm.emission_ring_height = fire_wall_height * 0.15
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.gravity = Vector3.ZERO
	pm.initial_velocity_min = ember_rise / ember_lifetime * 0.7
	pm.initial_velocity_max = ember_rise / ember_lifetime * 1.2
	pm.damping_min = 0.0
	pm.damping_max = ember_rise * 0.15
	pm.scale_min = ember_size * 0.4
	pm.scale_max = ember_size
	# Fade up from the hot core to the cool tip, alpha falling to zero so embers
	# wink out instead of popping.
	var ramp := Gradient.new()
	ramp.set_color(0, fire_color_hot)
	ramp.set_color(1, Color(fire_color_cool.r, fire_color_cool.g, fire_color_cool.b, 0.0))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	_embers.process_material = pm

	# Soft additive billboarded sprite so embers glow rather than read as squares.
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	spark_mat.vertex_color_use_as_albedo = true
	spark_mat.albedo_texture = _make_spark_texture()
	spark_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	quad.material = spark_mat
	_embers.draw_pass_1 = quad

	add_child(_embers)


func _make_fire_noise() -> NoiseTexture2D:
	return _make_fbm_noise(0.04)


## Seamless fractal-Brownian simplex noise. Shared by the fire wall (scrolling
## flame field) and the corona haze (animated flares). `frequency` sets scale.
func _make_fbm_noise(frequency: float) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	return tex


## Soft round additive sprite for embers: white with a radial alpha falloff so
## particles read as glowing points rather than hard quads. Generated in code so
## there is no external asset dependency.
func _make_spark_texture() -> ImageTexture:
	const SIZE := 32
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var c := float(SIZE - 1) * 0.5
	for y in SIZE:
		for x in SIZE:
			var d := Vector2(float(x) - c, float(y) - c).length() / c
			var a := pow(clampf(1.0 - d, 0.0, 1.0), 1.8)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)


# ── Exclusion zone tracking ──────────────────────────────────────────────────
var _ships_inside: Dictionary = {}   # { ship_instance_id: bool }
var _event_bus: Node = null
var _registry: EntityRegistry = null

func _ready() -> void:
	EntityRegistry.of(self).register(self, &"star")
	_event_bus = GameEventBus


func _physics_process(delta: float) -> void:
	if _registry == null:
		_registry = EntityRegistry.of(self)
	var ships := _registry.query(&"ship")
	var my_pos_xz := Vector3(global_position.x, 0.0, global_position.z)
	var star_idx := get_index()
	var nearest_dist := INF

	for ship in ships:
		if not is_instance_valid(ship):
			continue
		var ship_pos_xz := Vector3(ship.global_position.x, 0.0, ship.global_position.z)
		var flat_dist := ship_pos_xz.distance_to(my_pos_xz)
		nearest_dist = minf(nearest_dist, flat_dist)
		var was_inside: bool = _ships_inside.get(ship.net_id, false)
		var is_inside := flat_dist < exclusion_radius

		if is_inside:
			ship.apply_damage(damage_per_second * delta, 0)

		if is_inside and not was_inside:
			_ships_inside[ship.net_id] = true
			if _event_bus:
				_event_bus.exclusion_zone_entered.emit(ship, star_idx)
		elif was_inside and not is_inside:
			_ships_inside.erase(ship.net_id)
			if _event_bus:
				_event_bus.exclusion_zone_exited.emit(ship, star_idx)

	_update_fire_intensity(nearest_dist)
	_update_dir_light()


## Fire is fully lit at/inside the boundary and fades to nothing once the
## nearest ship is fire_ignite_distance beyond the exclusion radius.
func _update_dir_light() -> void:
	if _dir_light == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var to_cam := cam.global_position - global_position
	to_cam.y = 0.0
	if to_cam.length_squared() < 1.0:
		return
	# 30° downward tilt so flat ship tops receive light (NdotL ≈ 0.5)
	var light_dir := (to_cam.normalized() + Vector3.DOWN * 0.577).normalized()
	_dir_light.basis = Basis.looking_at(light_dir, Vector3.UP)


func _update_fire_intensity(nearest_dist: float) -> void:
	if _fire_mat == null:
		return
	var intensity := 0.0
	if nearest_dist < INF and fire_ignite_distance > 0.0:
		var beyond := maxf(0.0, nearest_dist - exclusion_radius)
		intensity = clampf(1.0 - beyond / fire_ignite_distance, 0.0, 1.0)
	# Crossfade attenuates the wall along with the rest of the star.
	intensity *= _fade_alpha
	_fire_mat.set_shader_parameter("intensity", intensity)

	# Embers ride the same proximity curve: silent far away, thickening as the
	# wall ignites. amount_ratio thins the ring without reallocating the pool.
	if _embers != null:
		_embers.emitting = intensity > 0.02
		_embers.amount_ratio = intensity


## Crossfade hook for the pilot ↔ galaxy-map transition. Fades the whole star
## (corona, light, fire wall) in/out as the galaxy-map star takes its place. The
## star owns its own uniforms here so callers never reach into the shaders.
## a = 1 fully lit, a = 0 fully faded out.
func set_fade_alpha(a: float) -> void:
	_fade_alpha = clampf(a, 0.0, 1.0)
	if _omni_light:
		_omni_light.light_energy = light_energy * _fade_alpha
	if _dir_light:
		_dir_light.light_energy = _base_dir_energy * _fade_alpha
	if _corona and _corona.material_override is ShaderMaterial:
		var base := _resolve_color()
		(_corona.material_override as ShaderMaterial).set_shader_parameter(
			"corona_color",
			Color(base.r * _fade_alpha, base.g * _fade_alpha, base.b * _fade_alpha, base.a))
	# Fire wall follows _fade_alpha via _update_fire_intensity next physics tick.
	visible = _fade_alpha > 0.001


func _star_color() -> Color:
	match star_type:
		"yellow_dwarf":     return Color(1.00, 0.90, 0.40)
		"red_giant":        return Color(1.00, 0.30, 0.10)
		"neutron":          return Color(0.80, 0.90, 1.00)
		"white_dwarf":      return Color(0.95, 0.97, 1.00)
		"binary_primary":   return Color(1.00, 0.85, 0.35)
		"binary_secondary": return Color(1.00, 0.55, 0.20)
		_:                  return Color(1.00, 0.90, 0.40)


func _resolve_color() -> Color:
	if StarField != null and StarField.current_system != null:
		return StarField.current_system.color
	return _star_color()
