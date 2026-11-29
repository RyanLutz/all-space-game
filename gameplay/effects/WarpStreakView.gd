extends SubViewportContainer
class_name WarpStreakView

## In-system warp view (client, system-warp_transition.md §2.2). Its own World3D: visual
## stand-ins of the warping fleet (lead + escorts that warp with it), bright streaks that pass
## in the travel direction, and the system backdrop (galaxy stars, system nebula, star lights at
## the fleet's map position). No location content is in this world. Driven each frame by
## WarpTransit.sample(): streak speed follows the fleet speed, the ships face the travel
## direction (no flip to brake). The camera frames the formation. Built in code; WarpEffect owns it.

const _STREAK_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color;
uniform float energy = 4.0;
void fragment() {
	float f = (1.0 - abs(UV.x * 2.0 - 1.0)) * (1.0 - abs(UV.y * 2.0 - 1.0));
	ALBEDO = tint.rgb * energy;
	ALPHA = f * tint.a;
}
"""

var _cfg: WarpConfig
var _factory: ShipFactory
var _vp: SubViewport
var _cam: Camera3D
var _fleet: Node3D
var _mm: MultiMesh
var _ships: Array = []          # [[Node3D, offset: Vector3]]
var _streaks: PackedVector3Array = []
var _w: WarpTransit = null
var _half: float = 100.0         # streak box half-width
var _depth: float = 100.0
var _yaw: float = 0.0            # formation frame and ship facing (travel direction)
var _snap: bool = true
var _nebula: Node3D = null       # system nebula, follows the camera
var _lights: Array[DirectionalLight3D] = []
var _light_src: Dictionary = {}  # { stars, kind, system_id } of the departure location
var _light_timer: float = 0.0


func setup(cfg: WarpConfig, factory: ShipFactory) -> void:
	_cfg = cfg
	_factory = factory
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = _cfg.view_ambient_color
	env.ambient_light_energy = _cfg.view_ambient_energy
	env.glow_enabled = true
	env.glow_intensity = _cfg.view_glow_intensity
	env.glow_bloom = _cfg.view_glow_bloom
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)

	_cam = Camera3D.new()
	_cam.fov = _cfg.camera_fov
	_cam.far = _cfg.camera_far
	_vp.add_child(_cam)
	# Galaxy stars as in Pilot mode: its own container, bound to this view's camera.
	_vp.add_child(GalaxyContainer.new())
	_fleet = Node3D.new()
	_vp.add_child(_fleet)

	var quad := QuadMesh.new()
	quad.orientation = PlaneMesh.FACE_Y
	quad.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = _STREAK_SHADER
	mat.shader = sh
	mat.set_shader_parameter("tint", _cfg.streak_color)
	mat.set_shader_parameter("energy", _cfg.streak_energy)
	quad.material = mat
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = quad
	_mm.instance_count = _cfg.streak_count
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vp.add_child(mmi)


## Start the view for a transit: stand-ins, camera framing, streak field.
func begin(w: WarpTransit) -> void:
	end()
	_w = w
	var radius := 0.0
	for s: Array in w.ships:
		var n := _factory.build_visual(String(s[0]), String(s[1]), String(s[2]))
		if n == null:
			continue
		_fleet.add_child(n)
		var off: Vector3 = s[3]
		off.y = 0.0
		_ships.append([n, off])
		radius = maxf(radius, off.length())
	var h := maxf(_cfg.camera_min_height, (radius + _cfg.camera_ship_radius) * _cfg.camera_frame_factor)
	var pitch := deg_to_rad(_cfg.camera_pitch_deg)
	_cam.position = Vector3(0.0, h, h / tan(pitch))
	_cam.look_at(Vector3.ZERO, Vector3.UP)
	_half = h * _cfg.streak_field_scale
	_depth = h * _cfg.streak_depth_scale
	_streaks.resize(_cfg.streak_count)
	for i in _streaks.size():
		_streaks[i] = Vector3(randf_range(-_half, _half), -randf_range(5.0, _depth), randf_range(-_half, _half))
	_build_backdrop(w)
	_snap = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_update(0.0)


## System nebula and star lights of the departure location's system (§2.2).
func _build_backdrop(w: WarpTransit) -> void:
	var def := LocationDirectory.get_definition(w.from_id)
	if def == null:
		return
	var kind: LocationKind = ContentRegistry.location_kinds.get(String(def.kind))
	_light_src = { "stars": def.backdrop.get("stars", []), "kind": kind, "system_id": def.system_id }
	for i in (_light_src.stars as Array).size():
		var light := DirectionalLight3D.new()
		light.shadow_enabled = false
		_vp.add_child(light)
		_lights.append(light)
	_light_timer = 0.0
	if kind == null:
		return
	for layer: LocationBackgroundLayer in kind.background_layers:
		if layer.source != "nebula":
			continue
		_nebula = Node3D.new()
		_vp.add_child(_nebula)
		if not LocationBackdrop.build_nebula(_nebula, layer, def.system_id):
			break
		# Sky quads sit at `distance`; scale them inside the far plane (angular size kept).
		var k := _cfg.camera_far * 0.5 / float(layer.params.get("distance", 1.0e6))
		_nebula.global_transform = Transform3D(_cam.global_basis.scaled(Vector3.ONE * k), _cam.global_position)
		break


## Star lights for map position `pos`: the light comes from the star toward the fleet.
func _update_lights(pos: Vector3) -> void:
	var bd := { "center": [-pos.x, -pos.z], "stars": _light_src.stars }
	var ls := LocationBackdrop.star_lights(bd, _light_src.kind, LocationDirectory.config(), _light_src.system_id)
	for i in mini(ls.size(), _lights.size()):
		var dir: Vector3 = ls[i].direction
		_lights[i].basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.999 else Vector3.FORWARD)
		_lights[i].light_color = ls[i].color
		_lights[i].light_energy = ls[i].energy


## Retarget: same stand-ins, new kinematics.
func set_transit(w: WarpTransit) -> void:
	_w = w


func end() -> void:
	_w = null
	for s: Array in _ships:
		(s[0] as Node).queue_free()
	_ships.clear()
	for l in _lights:
		l.queue_free()
	_lights.clear()
	_light_src = {}
	if _nebula != null:
		_nebula.queue_free()
		_nebula = null
	if _vp:
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _process(delta: float) -> void:
	if _w != null:
		_update(delta)


func _update(delta: float) -> void:
	var st := _w.sample(_w.now())
	var dir: Vector3 = st.dir
	var travel_yaw := atan2(-dir.x, -dir.z)
	if _snap:
		_yaw = travel_yaw
		_light_timer = 0.0
		_snap = false
	else:
		_yaw = rotate_toward(_yaw, travel_yaw, PI / maxf(_cfg.turn_sec, 0.01) * delta)
	var frame := Basis(Vector3.UP, _yaw)
	for s: Array in _ships:
		var n: Node3D = s[0]
		n.position = frame * (s[1] as Vector3)
		n.rotation = Vector3(0.0, _yaw, 0.0)
	_light_timer -= delta
	if _light_timer <= 0.0 and not _lights.is_empty():
		_light_timer = _cfg.light_update_sec
		_update_lights(st.pos)

	# Streaks move past the fleet opposite to its velocity; speed ∝ sqrt(map speed).
	var speed := _cfg.streak_speed_scale * sqrt(float(st.speed))
	var step := -dir * speed * delta
	var length := _cfg.streak_min_length + speed * _cfg.streak_length_per_speed
	var look := Basis.looking_at(dir if dir.length() > 0.5 else Vector3.FORWARD, Vector3.UP)
	var b := Basis(look.x * _cfg.streak_width, look.y, look.z * length)
	for i in _streaks.size():
		var p := _streaks[i] + step
		p.x = wrapf(p.x, -_half, _half)
		p.z = wrapf(p.z, -_half, _half)
		_streaks[i] = p
		_mm.set_instance_transform(i, Transform3D(b, p))
