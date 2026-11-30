extends Node3D
class_name LocationBackdrop

## Star lights and background layers of one location (system-locations.md §4.5).
## Child of a LocationInstance: lights and meshes live in that instance's World3D.
## Built once; per frame only each layer root follows the camera (parallax).

const _PLANET_SCENE := preload("res://gameplay/world/Planet.tscn")
const _CORONA_SHADER := preload("res://gameplay/world/star_corona.gdshader")
const _NEBULA_SHADER := preload("res://gameplay/world/backdrop_nebula.gdshader")
const _DEBRIS_SHADER := preload("res://gameplay/world/backdrop_debris.gdshader")
const _BACKDROP_LAYER := 1 << 1   # visual Layer 2: backdrop pass only (system-camera.md)
## Reference rotation of sky layers: the straight-down camera (§4.5, tilt_follow).
const SKY_REF := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))

static var _corona_noise: NoiseTexture2D = null
static var _nebula_noise: NoiseTexture2D = null

var _lights: Array[DirectionalLight3D] = []
var _light_energy: Array[float] = []
var _star_colors: Array[Color] = []   # light colour per star (corona tint)
## [root: Node3D, parallax: float, tilt_follow: float] per sky layer.
var _layers: Array = []
## [root, parallax, debris material, mean depth, wrap] per asteroid_field layer (height-scaled).
var _fields: Array = []


## Lights and layers for `def` (kind from ContentRegistry; none = lights only).
func build(def: LocationDefinition, cfg: LocationsConfig) -> void:
	PerformanceMonitor.begin("LocationBackdrop.build")
	var kind: LocationKind = ContentRegistry.location_kinds.get(String(def.kind))
	var bd := def.backdrop
	for l: Dictionary in star_lights(bd, kind, cfg, def.system_id):
		var light := DirectionalLight3D.new()
		light.name = "StarLight%d" % _lights.size()
		light.light_color = l.color
		light.light_energy = l.energy
		light.shadow_enabled = false
		var dir: Vector3 = l.direction
		light.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.999 else Vector3.FORWARD)
		add_child(light)
		_lights.append(light)
		_light_energy.append(l.energy)
		_star_colors.append(l.color)
	var star0_color: Color = _lights[0].light_color if not _lights.is_empty() else Color.WHITE
	var bodies := _build_bodies(def, cfg, star0_color)
	if bodies != null:
		_layers.append([bodies, 0.0, cfg.sky_body_tilt_follow])
	if kind != null:
		for layer: LocationBackgroundLayer in kind.background_layers:
			var root := Node3D.new()
			root.name = "Layer_%s" % layer.source.get_file().get_basename()
			add_child(root)
			var mat := _build_layer(root, layer, def, star0_color)
			if mat != null:
				var p := layer.params
				_fields.append([root, layer.parallax, mat,
					(float(p.get("depth_min", 1.0)) + float(p.get("depth_max", 4.0))) * 0.5,
					float(p.get("spread", 12.0)) * 2.0])
			else:
				_layers.append([root, layer.parallax, layer.tilt_follow])
	PerformanceMonitor.end("LocationBackdrop.build")


## Only the sky bodies and the `star_body` layer, no lights and no per-frame follow: the warp
## view's approach (system-warp_transition.md §2.2). Returns [[root, distance, tilt_follow], …].
func build_sky_bodies(def: LocationDefinition, cfg: LocationsConfig) -> Array:
	var out: Array = []
	var kind: LocationKind = ContentRegistry.location_kinds.get(String(def.kind))
	for l: Dictionary in star_lights(def.backdrop, kind, cfg, def.system_id):
		_star_colors.append(l.color)
	var c0: Color = _star_colors[0] if not _star_colors.is_empty() else Color.WHITE
	var bodies := _build_bodies(def, cfg, c0)
	if bodies != null:
		out.append([bodies, cfg.sky_body_distance, cfg.sky_body_tilt_follow])
	if kind == null:
		return out
	for layer: LocationBackgroundLayer in kind.background_layers:
		if layer.source != "star_body":
			continue
		var root := Node3D.new()
		add_child(root)
		_build_layer(root, layer, def, c0)
		out.append([root, float(layer.params.get("distance", 1.0e6)), layer.tilt_follow])
	return out


## One entry per star: { direction (light travel, unit), energy, color }. Pure (§4.5).
static func star_lights(bd: Dictionary, kind: LocationKind, cfg: LocationsConfig,
		system_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var elev := cfg.light_min_elevation_deg
	if kind != null and kind.override_light_elevation:
		elev = kind.light_min_elevation_deg
	elev = deg_to_rad(minf(elev, 89.0))
	var stars: Array = bd.get("stars", [])
	for i in stars.size():
		var s: Dictionary = stars[i]
		var to_star := _star_offset(bd, s)
		var d := to_star.length()
		var yaw_dir := to_star / d if d > 0.001 else Vector3.FORWARD
		var falloff := 1.0
		if d > cfg.light_reference_distance:
			falloff = maxf(cfg.light_floor, pow(cfg.light_reference_distance / d, 2.0))
		var color := _star_color(s, i, cfg, system_id).lerp(Color.WHITE, cfg.light_color_white_mix)
		out.append({
			"direction": -(yaw_dir * cos(elev) + Vector3.UP * sin(elev)),
			"energy": float(s.get("light_energy", 1.0)) * cfg.light_energy_scale * falloff,
			"color": color,
		})
	return out


## Star position relative to the location origin, map plane.
static func _star_offset(bd: Dictionary, s: Dictionary) -> Vector3:
	var c: Array = bd.get("center", [0.0, 0.0])
	var off: Array = s.get("position_offset", [0.0, 0.0, 0.0])
	return Vector3(float(c[0]) + float(off[0]), 0.0, float(c[1]) + float(off[2]))


static func _star_color(s: Dictionary, index: int, cfg: LocationsConfig, system_id: StringName) -> Color:
	if index == 0:
		for rec: SFStarRecord in StarField.get_destinations():
			if rec.system_id == system_id:
				var t: Dictionary = StarField.get_config().star_types.get(String(rec.star_type), {})
				if t.has("color"):
					return StarFieldAutoload._arr_to_color(t["color"])
				break
	return cfg.star_light_colors.get(String(s.get("star_type", "")), Color.WHITE)


## Builds one layer under `root`. Returns the debris material for an asteroid_field, else null.
func _build_layer(root: Node3D, layer: LocationBackgroundLayer, def: LocationDefinition,
		light_color: Color) -> ShaderMaterial:
	var p := layer.params
	var bd := def.backdrop
	match layer.source:
		"nebula":
			build_nebula(root, layer, def.system_id)
		"star_body":
			var planets: Array = bd.get("planets", [])
			var first := INF
			for pl: Dictionary in planets:
				first = minf(first, float(pl.get("orbit_radius", INF)))
			var c: Array = bd.get("center", [0.0, 0.0])
			var from_centre := Vector2(float(c[0]), float(c[1])).length()
			if from_centre >= first * float(p.get("orbit_fraction", 1.0)):
				return null
			var stars: Array = bd.get("stars", [])
			for i in stars.size():
				var s: Dictionary = stars[i]
				var to_star := _star_offset(bd, s)
				var mat := ShaderMaterial.new()
				mat.shader = _CORONA_SHADER
				mat.set_shader_parameter("corona_color", _star_colors[i] if i < _star_colors.size() else light_color)
				mat.set_shader_parameter("corona_noise", _noise(true))
				_sky_quad(root, to_star, p, _apparent(layer.scale * float(s.get("visual_radius", 3000.0)),
					to_star.length(), p), mat)
		"asteroid_field":
			return _asteroid_field(root, p, layer.scale, hash(String(def.id) + ("/dust" if p.has("emission") else "/debris")))
		_:
			if layer.source.begins_with("res://") and ResourceLoader.exists(layer.source):
				var scene := ResourceLoader.load(layer.source) as PackedScene
				if scene != null:
					root.add_child(scene.instantiate())
					return null
			push_warning("[LocationBackdrop] Unknown background layer source '%s'" % layer.source)
	return null


## Planets and moons this location sees (§4.5 Sky bodies): [{data, to_body, to_sun, angle}],
## largest apparent radius first, at most sky_body_max_count. Pure.
static func visible_bodies(bd: Dictionary, cfg: LocationsConfig) -> Array:
	var c: Array = bd.get("center", [0.0, 0.0])
	var centre := Vector3(float(c[0]), 0.0, float(c[1]))
	var stars: Array = bd.get("stars", [])
	var star := Vector3.ZERO
	if not stars.is_empty():
		var off: Array = (stars[0] as Dictionary).get("position_offset", [0.0, 0.0, 0.0])
		star = Vector3(float(off[0]), 0.0, float(off[2]))
	var min_a := deg_to_rad(cfg.sky_body_min_angular_radius_deg)
	var max_a := deg_to_rad(cfg.sky_body_max_angular_radius_deg)
	var out: Array = []
	var add := func(data: Dictionary, map_pos: Vector3) -> void:
		var to_body := centre + map_pos
		var a := atan(cfg.sky_body_scale * float(data.get("visual_radius", 600.0)) / maxf(to_body.length(), 1.0))
		if a >= min_a:
			out.append({ "data": data, "to_body": to_body, "to_sun": star - map_pos, "angle": minf(a, max_a) })
	for pd: Dictionary in bd.get("planets", []):
		var ppos := _orbit_pos(pd)
		add.call(pd, ppos)
		for md: Dictionary in pd.get("moons", []):
			var m := md.duplicate()
			m["planet_type"] = String(md.get("planet_type", "barren"))
			add.call(m, ppos + _orbit_pos(md))
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.angle > y.angle)
	return out.slice(0, maxi(cfg.sky_body_max_count, 0))


static func _orbit_pos(d: Dictionary) -> Vector3:
	var a := float(d.get("orbit_angle", 0.0))
	return Vector3(cos(a), 0.0, sin(a)) * float(d.get("orbit_radius", 0.0))


## One root holding the visible bodies (null when none). Nearer (larger) bodies sit closer.
func _build_bodies(def: LocationDefinition, cfg: LocationsConfig, light_color: Color) -> Node3D:
	var list := visible_bodies(def.backdrop, cfg)
	if list.is_empty():
		return null
	var root := Node3D.new()
	root.name = "Layer_bodies"
	add_child(root)
	var p := { "offset_deg": cfg.sky_body_offset_deg }
	var n := list.size()
	for i in n:
		var b: Dictionary = list[i]
		var t := float(i) / float(n - 1) if n > 1 else 0.0
		var dist := cfg.sky_body_distance * (1.0 - cfg.sky_body_depth_spread * (1.0 - t))
		var planet := _PLANET_SCENE.instantiate() as PlanetBody
		root.add_child(planet)
		planet.setup(b.data, light_color, b.to_sun)
		var vr := float((b.data as Dictionary).get("visual_radius", 600.0))
		planet.position = _sky_dir(b.to_body, p) * dist
		planet.scale = Vector3.ONE * (dist * tan(float(b.angle)) / vr)
	return root


## The system nebula of a `nebula` layer under `root` (same seed in every location of the
## system; also used by the warp view, system-warp_transition.md §2.2). False if it rolled none.
static func build_nebula(root: Node3D, layer: LocationBackgroundLayer, system_id: StringName) -> bool:
	var p := layer.params
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(StarField.get_galaxy_seed()) + String(system_id) + "/nebula")
	if rng.randf() >= float(p.get("chance", 1.0)):
		return false
	var colors: Array = StarField.get_config().nebula_colors
	var col := StarFieldAutoload._arr_to_color(colors[rng.randi() % colors.size()]) \
		if not colors.is_empty() else Color.WHITE
	col.a = rng.randf_range(float(p.get("opacity_min", 0.3)), float(p.get("opacity_max", 0.6)))
	var yaw := rng.randf() * TAU
	var mat := ShaderMaterial.new()
	mat.shader = _NEBULA_SHADER
	mat.set_shader_parameter("nebula_color", col)
	mat.set_shader_parameter("noise_offset", Vector2(rng.randf(), rng.randf()))
	mat.set_shader_parameter("noise_tex", _noise(false))
	_sky_quad(root, Vector3(cos(yaw), 0.0, sin(yaw)), p,
		deg_to_rad(float(p.get("angular_radius_deg", 50.0))) * layer.scale, mat)
	return true


## Direction of a sky body in the layer root's space (the root carries the camera basis,
## so this is view space): `offset_deg` from the screen centre, toward the screen side of
## the map yaw (+X = right, -Z = up). Stays on screen at every zoom; never moves.
static func _sky_dir(toward: Vector3, p: Dictionary) -> Vector3:
	var h := Vector3(toward.x, 0.0, toward.z)
	h = h.normalized() if h.length_squared() > 0.000001 else Vector3.FORWARD
	var o := deg_to_rad(float(p.get("offset_deg", 20.0)))
	return Vector3(h.x * sin(o), -h.z * sin(o), -cos(o))


## Apparent radius (rad) of a body of radius `r` at map distance `d`, clamped.
static func _apparent(r: float, d: float, p: Dictionary) -> float:
	return minf(atan(r / maxf(d, 1.0)), deg_to_rad(float(p.get("max_angular_radius_deg", 40.0))))


## Quad on the sky sphere, facing the camera.
static func _sky_quad(root: Node3D, toward: Vector3, p: Dictionary, ang_radius: float, mat: Material) -> void:
	var dist := float(p.get("distance", 1.0e6))
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	var size := 2.0 * dist * tan(minf(ang_radius, deg_to_rad(80.0)))
	quad.size = Vector2(size, size)
	mi.mesh = quad
	mi.material_override = mat
	mi.layers = _BACKDROP_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir := _sky_dir(toward, p)
	mi.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), dir * dist)   # faces the camera
	root.add_child(mi)


## Rocks in camera-height units (the root is scaled by the camera height each frame, so the
## field looks the same at every zoom): `depth_min`..`depth_max` below the play plane, in a
## square of side 2 × `spread` that wraps around the camera (debris shader).
func _asteroid_field(root: Node3D, p: Dictionary, scale_mult: float, seed_value: int) -> ShaderMaterial:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var count := int(p.get("count", 300))
	var spread := float(p.get("spread", 12.0))
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 7
	sphere.rings = 4
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var dust := p.has("emission")   # space dust: one flat triangle per speck, facing the camera
	mm.mesh = _dust_triangle() if dust else sphere
	mm.instance_count = count
	for i in count:
		var sz := rng.randf_range(float(p.get("size_min", 0.05)), float(p.get("size_max", 0.3))) * scale_mult
		var b: Basis
		if dust:
			b = Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sz)
		else:
			b = Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
			b = b * Basis.from_scale(Vector3(sz * rng.randf_range(0.6, 1.4), sz * rng.randf_range(0.5, 1.0), sz))
		# Root sits at the camera: 1 height unit down is the play plane.
		var pos := Vector3(rng.randf_range(-spread, spread),
			-1.0 - rng.randf_range(float(p.get("depth_min", 1.0)), float(p.get("depth_max", 4.0))),
			rng.randf_range(-spread, spread))
		mm.set_instance_transform(i, Transform3D(b, pos))
	var mat := ShaderMaterial.new()
	mat.shader = _DEBRIS_SHADER
	mat.set_shader_parameter("albedo", p.get("color", Color(0.35, 0.33, 0.31)))
	mat.set_shader_parameter("emission", p.get("emission", Color.BLACK))
	mat.set_shader_parameter("tumble_speed", float(p.get("tumble_speed", 0.0)))
	mat.set_shader_parameter("glint_power", float(p.get("glint_power", 1.0)))
	mat.set_shader_parameter("pixel_size", float(p.get("pixel_size", 0.0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.layers = _BACKDROP_LAYER
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Never culled: the shader moves rocks around the camera, outside the multimesh AABB.
	mmi.custom_aabb = AABB(Vector3.ONE * -1.0e5, Vector3.ONE * 2.0e5)
	root.add_child(mmi)
	return mat


## One triangle in the XZ plane, front face up (toward the top-down camera), unit radius.
static func _dust_triangle() -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0.0, 0.0, -1.0),
		Vector3(0.866, 0.0, 0.5), Vector3(-0.866, 0.0, 0.5)])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Shared noise textures: high frequency for coronae, low for nebulae.
static func _noise(corona: bool) -> NoiseTexture2D:
	var cached := _corona_noise if corona else _nebula_noise
	if cached != null:
		return cached
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = 0.5 if corona else 0.012
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 4 if corona else 5
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = n
	if corona:
		_corona_noise = tex
	else:
		_nebula_noise = tex
	return tex


## Layer roots follow the camera while this instance is shown (§4.5): parallax 0 = sky
## (position and rotation of the camera: static on screen), 1 = world. asteroid_field roots are also scaled by the camera height; their XZ lag is set
## so rocks move on screen at `parallax` × the play plane's speed.
func _process(_delta: float) -> void:
	if get_tree().root.world_3d != get_world_3d():
		return
	var cam := get_tree().root.get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	var cb := cam.global_basis.orthonormalized()
	for l: Array in _layers:
		(l[0] as Node3D).global_transform = Transform3D(sky_basis(cb, float(l[2])), cp * (1.0 - float(l[1])))
	var h := maxf(cp.y, 1.0)
	for f: Array in _fields:
		var k := minf(float(f[1]) * (1.0 + float(f[3])), 1.0)
		var root := f[0] as Node3D
		root.global_position = Vector3(cp.x * (1.0 - k), cp.y, cp.z * (1.0 - k))
		root.scale = Vector3.ONE * h
		(f[2] as ShaderMaterial).set_shader_parameter("wrap_size", float(f[4]) * h)


## Sky-layer root rotation (§4.5): between the straight-down reference (0, world-fixed like the
## stars) and the camera rotation (1, fixed on screen).
static func sky_basis(camera_basis: Basis, tilt_follow: float) -> Basis:
	return SKY_REF.slerp(camera_basis, clampf(tilt_follow, 0.0, 1.0))


## Galaxy-map crossfade hook (GameCamera._set_sun_alpha): 1 = fully lit, 0 = dark.
func set_fade_alpha(a: float) -> void:
	for i in _lights.size():
		_lights[i].light_energy = _light_energy[i] * clampf(a, 0.0, 1.0)
