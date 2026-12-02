extends SubViewport
class_name SystemSky

## System backdrop (client, system-locations.md §4.7): a small 3D model of the shown system
## (stars, planets, moons, nebula) in its own World3D, built once per system from the laid-out
## manifest (SystemLayout). The camera stays at the origin on the Site Plane and copies the shown
## camera's rotation; the model moves by −eye each frame. The eye is the shown site's map
## position (+ play parallax), or a point on the warp path. Every body's top is `offset` below
## the plane (Option 1). GameCamera owns it and composites its texture; the warp view composites
## the same texture (`SystemSky.active`, `set_view_camera`).

const _PLANET_SCENE := preload("res://gameplay/world/Planet.tscn")
const _CORONA_SHADER := preload("res://gameplay/world/star_corona.gdshader")
const _LAYER := 1 << 1   # bodies are built on visual Layer 2 (Planet.gd); the camera sees it

## The live instance (one per client). Visual service lookup, like StarField.
static var active: SystemSky = null

var _cfg: SystemSkyConfig
var _cam: Camera3D
var _model: Node3D = null
var _nebula: Node3D = null
var _stars: Array[MeshInstance3D] = []
var _system_id: StringName = &""
var _loc: LocationDefinition = null      # shown location
var _obstacles: Array = []               # star clearance circles for the warp path
var _transit: WarpTransit = null
var _path_from: Vector3 = Vector3.ZERO   # eye at warp start (or retarget)
var _pos_from: Vector3 = Vector3.ZERO    # fleet map position at warp start (or retarget)
var _eye: Vector3 = Vector3.ZERO         # last eye position (Site Plane, y = 0)
var _view_cam: Camera3D = null           # warp view camera while it is shown
var _shown: bool = true
var _near: float = 45.0                  # offset of the nearest body × near_ratio


func _ready() -> void:
	active = self
	own_world_3d = true
	transparent_bg = true
	handle_input_locally = false
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_cfg = LocationDirectory.config().system_sky
	if _cfg == null:
		_cfg = SystemSkyConfig.new()
	_cam = Camera3D.new()
	_cam.name = "SystemCamera"
	_cam.cull_mask = _LAYER
	_cam.current = true
	add_child(_cam)
	GameEventBus.shown_location_changed.connect(_on_shown_location_changed)
	GameEventBus.warp_transit_changed.connect(_on_transit_changed)


func _exit_tree() -> void:
	if active == self:
		active = null


## Hidden over the galaxy map (GameCamera._set_backdrop_shown).
func set_shown(on: bool) -> void:
	_shown = on
	if _model != null:
		_model.visible = on
		_nebula.visible = on


## Camera whose rotation the system camera copies (warp view); null = the root viewport camera.
func set_view_camera(cam: Camera3D) -> void:
	_view_cam = cam


func _on_shown_location_changed(id: StringName) -> void:
	_transit = null
	var def := LocationDirectory.get_definition(id)
	if def == null:
		return
	_loc = def
	if def.system_id != _system_id or _model == null:
		_build(def)


func _on_transit_changed(d: Dictionary) -> void:
	if int(d.get("owner_peer", 0)) != Session.local_peer:
		return
	_transit = WarpTransit.from_dict(d)
	_path_from = _eye   # start, or retarget from the current eye
	_pos_from = _transit.sample(_transit.now()).pos


# ── Model ──────────────────────────────────────────────────────────────────────

func _build(def: LocationDefinition) -> void:
	PerformanceMonitor.begin("SystemSky.build")
	if _model != null:
		_model.queue_free()
	if _nebula != null:
		_nebula.queue_free()
	_stars.clear()
	_system_id = def.system_id
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	var sys := LocationDirectory.bodies_of(def.system_id)
	var stars: Array = sys.get("stars", [])
	var lights := LocationBackdrop.star_lights(def.backdrop, null, LocationDirectory.config(), def.system_id)
	var star0_color: Color = lights[0].color if not lights.is_empty() else Color.WHITE
	var star0 := Vector3.ZERO
	for i in stars.size():
		var s: Dictionary = stars[i]
		var r := SystemLayout.star_radius(s, _cfg)
		var mi := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(2.0 * r, 2.0 * r)
		mi.mesh = quad
		var mat := ShaderMaterial.new()
		mat.shader = _CORONA_SHADER
		mat.set_shader_parameter("corona_color", lights[i].color if i < lights.size() else star0_color)
		mat.set_shader_parameter("corona_noise", LocationBackdrop.sky_noise(true))
		mi.material_override = mat
		mi.layers = _LAYER
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = SystemLayout.star_pos(s) + Vector3.DOWN * r * _cfg.star_depth
		_model.add_child(mi)
		_stars.append(mi)
		if i == 0:
			star0 = mi.position
	_obstacles = SystemLayout.star_zones(stars, _cfg)
	var min_off := _cfg.offset
	for b: Dictionary in bodies(sys.get("planets", []), _cfg):
		min_off = minf(min_off, -(b.pos as Vector3).y - float(b.radius))
		var planet := _PLANET_SCENE.instantiate() as PlanetBody
		_model.add_child(planet)
		planet.position = b.pos
		planet.scale = Vector3.ONE * float(b.radius) / maxf(float((b.data as Dictionary).get("visual_radius", 1.0)), 0.001)
		planet.setup(b.data, star0_color, star0 - (b.pos as Vector3), true)
	_near = maxf(min_off * _cfg.near_ratio, 0.01)
	_nebula = Node3D.new()
	_nebula.name = "Nebula"
	add_child(_nebula)
	var layer := LocationBackgroundLayer.new()
	layer.source = "nebula"
	layer.params = _cfg.nebula_params
	LocationBackdrop.build_nebula(_nebula, layer, def.system_id)
	set_shown(_shown)
	PerformanceMonitor.end("SystemSky.build")


## Planets and moons of a laid-out manifest below the Site Plane: [{data, pos, radius, key}].
## Centre y = −(radius + offset) (§4.7 Body offset). Pure.
static func bodies(planets: Array, cfg: SystemSkyConfig) -> Array:
	var out: Array = []
	for i in planets.size():
		var pd: Dictionary = planets[i]
		var ppos := SystemLayout.orbit_pos(pd)
		out.append(_body(pd, ppos, str(i), cfg))
		var moons: Array = pd.get("moons", [])
		for j in moons.size():
			var m: Dictionary = (moons[j] as Dictionary).duplicate()
			m["planet_type"] = String(m.get("planet_type", "barren"))
			out.append(_body(m, ppos + SystemLayout.orbit_pos(m), "%d/%d" % [i, j], cfg))
	return out


static func _body(data: Dictionary, pos: Vector3, key: String, cfg: SystemSkyConfig) -> Dictionary:
	var r := float(data.get("display_radius", data.get("visual_radius", 600.0)))
	return { "data": data, "pos": Vector3(pos.x, -(r + body_offset(r, key, cfg)), pos.z),
		"radius": r, "key": key }


## Distance from a body's top to the Site Plane (§4.7): fixed `offset`; Option 2 test when
## offset_min != offset_max (seeded per body); `proportional` scales by R / planet_radius_max.
static func body_offset(r: float, key: String, cfg: SystemSkyConfig) -> float:
	var o := cfg.offset
	if not is_equal_approx(cfg.offset_min, cfg.offset_max):
		o = lerpf(cfg.offset_min, cfg.offset_max, SystemLayout.hash01("offset/" + key))
	if cfg.offset_mode == "proportional":
		o *= r / maxf(cfg.planet_radius_max, 0.001)
	return o


# ── Eye ────────────────────────────────────────────────────────────────────────

func _root_cam() -> Camera3D:
	return get_tree().root.get_camera_3d()


## Eye of a location: its map position (one source of truth, §4.7) + play parallax.
func _location_eye(def: LocationDefinition, cam_m: Vector3) -> Vector3:
	var e := def.system_position + cam_m * _cfg.play_parallax
	return Vector3(e.x, 0.0, e.z)


## Warp: progress follows the fleet (fraction of the map distance to the destination flown);
## path points inside a star clearance circle are pushed out (§4.7 Warp).
func _eye_now(cam: Camera3D) -> Vector3:
	var cam_m := cam.global_position if cam != null else Vector3.ZERO
	if _transit == null:
		return _location_eye(_loc, cam_m) if _loc != null else _eye
	var to := LocationDirectory.get_definition(_transit.to_id)
	if to == null:
		return _eye
	var dest := _transit.destination()
	var total := _pos_from.distance_to(dest)
	var pos: Vector3 = _transit.sample(_transit.now()).pos
	var f := clampf(1.0 - pos.distance_to(dest) / total, 0.0, 1.0) if total > 0.001 else 1.0
	return SystemLayout.push_out(_path_from.lerp(_location_eye(to, Vector3.ZERO), f), _obstacles)


func _process(_delta: float) -> void:
	var src := _view_cam if is_instance_valid(_view_cam) else _root_cam()
	if src == null or _model == null:
		return
	var vs := get_tree().root.size
	if size != vs:
		size = vs
	_eye = _eye_now(_root_cam())
	var b := src.global_basis.orthonormalized()
	# Model moves, camera stays at the origin (§4.7): positions near the camera stay small.
	_model.position = -_eye
	_cam.global_transform = Transform3D(b, Vector3.ZERO)
	_cam.fov = src.fov
	_cam.keep_aspect = src.keep_aspect
	_cam.projection = src.projection
	_cam.near = _near
	_cam.far = _near * 1.0e6   # far / near < ~1e6 (system-camera.md)
	_nebula.global_transform = Transform3D(
		LocationBackdrop.sky_basis(b, _cfg.nebula_tilt_follow), Vector3.ZERO)
	for s in _stars:   # coronae face the camera
		s.global_basis = b
