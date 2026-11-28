extends SubViewportContainer
class_name WarpStreakView

## In-system warp view (client, system-warp_transition.md §2.2). Its own World3D: only visual
## stand-ins of the warping fleet (lead + escorts that warp with it) and bright streaks that pass
## in the travel direction. Everything else (location, other ships, backdrop) is not in this
## world. Driven each frame by WarpTransit.sample(): streak speed follows the fleet speed, the
## ships face the travel direction and flip 180° when the fleet starts to decelerate. The camera
## frames the formation. Built in code; WarpEffect owns it.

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
var _frame_yaw: float = 0.0      # formation frame (travel direction)
var _ship_yaw: float = 0.0       # ship facing (travel direction, +180° while decelerating)
var _snap: bool = true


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
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(_cfg.view_sun_pitch_deg), deg_to_rad(_cfg.view_sun_yaw_deg), 0.0)
	_vp.add_child(sun)

	_cam = Camera3D.new()
	_cam.fov = _cfg.camera_fov
	_cam.far = _cfg.camera_far
	_vp.add_child(_cam)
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
	_snap = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_update(0.0)


## Retarget: same stand-ins, new kinematics.
func set_transit(w: WarpTransit) -> void:
	_w = w


func end() -> void:
	_w = null
	for s: Array in _ships:
		(s[0] as Node).queue_free()
	_ships.clear()
	if _vp:
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _process(delta: float) -> void:
	if _w != null:
		_update(delta)


func _update(delta: float) -> void:
	var st := _w.sample(_w.now())
	var dir: Vector3 = st.dir
	var travel_yaw := atan2(-dir.x, -dir.z)
	var face_yaw := travel_yaw + (PI if st.decelerating else 0.0)
	var turn := PI / maxf(_cfg.flip_sec, 0.01) * delta
	if _snap:
		_frame_yaw = travel_yaw
		_ship_yaw = face_yaw
		_snap = false
	else:
		_frame_yaw = rotate_toward(_frame_yaw, travel_yaw, turn)
		_ship_yaw = rotate_toward(_ship_yaw, face_yaw, turn)
	var frame := Basis(Vector3.UP, _frame_yaw)
	for s: Array in _ships:
		var n: Node3D = s[0]
		n.position = frame * (s[1] as Vector3)
		n.rotation = Vector3(0.0, _ship_yaw, 0.0)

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
