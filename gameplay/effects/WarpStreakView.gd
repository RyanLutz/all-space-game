extends SubViewportContainer
class_name WarpStreakView

## In-system warp view (client, system-warp_transition.md §2.2). Its own World3D: visual
## stand-ins of the warping fleet (lead + escorts that warp with it), bright streaks that pass
## in the travel direction, and the system backdrop (galaxy stars, system nebula, star lights at
## the fleet's map position), and the system sky texture (SystemSky, system-locations.md §4.7:
## its camera copies this view's camera and flies the warp path). No other location content is in this world. Driven each frame by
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

const _STREAK_PRIORITY := 10   # above the system sky composite (system-warp_transition.md §2.2)

var _cfg: WarpConfig
var _factory: ShipFactory
var _vp: SubViewport
var _cam: Camera3D
var _mat: ShaderMaterial          # streak material (energy dims at low speed)
var _frame_pose: Transform3D     # framing pose (camera_pitch_deg, height from the formation)
var _shown_pose: Transform3D     # shown camera pose at begin (cut match)
var _fleet: Node3D
var _mm: MultiMesh
var _ships: Array = []          # [[Node3D, offset: Vector3]]
var _streaks: PackedVector3Array = []
var _w: WarpTransit = null
var _half: float = 100.0         # streak box half-width
var _depth: float = 100.0
var _yaw: float = 0.0            # formation frame and ship facing (travel direction)
var _snap: bool = true
var _sky_quad: MeshInstance3D    # system sky composite on the view camera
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
	# System sky composite: depth pinned to the far plane, after the galaxy stars (§2.2).
	_sky_quad = MeshInstance3D.new()
	_sky_quad.mesh = QuadMesh.new()
	_sky_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sky_quad.extra_cull_margin = 1.0e6
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = preload("res://gameplay/camera/scene_backdrop.gdshader")
	sky_mat.render_priority = -1
	_sky_quad.material_override = sky_mat
	_cam.add_child(_sky_quad)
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
	mat.render_priority = _STREAK_PRIORITY
	_mat = mat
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
	_frame_pose = _cam.transform
	_shown_pose = _shown_camera_pose()
	_cam.transform = _shown_pose
	_half = h * _cfg.streak_field_scale
	_depth = h * _cfg.streak_depth_scale
	_streaks.resize(_cfg.streak_count)
	for i in _streaks.size():
		_streaks[i] = Vector3(randf_range(-_half, _half), -randf_range(5.0, _depth), randf_range(-_half, _half))
	_build_backdrop(w)
	if SystemSky.active != null:
		SystemSky.active.set_view_camera(_cam)
		(_sky_quad.material_override as ShaderMaterial).set_shader_parameter("backdrop", SystemSky.active.get_texture())
	_snap = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_update(0.0)


## Star lights of the departure location's system (§2.2).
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


## Star lights for map position `pos`: the light comes from the star toward the fleet.
func _update_lights(pos: Vector3) -> void:
	var bd := { "center": [-pos.x, -pos.z], "stars": _light_src.stars }
	var ls := LocationBackdrop.star_lights(bd, _light_src.kind, LocationDirectory.config(), _light_src.system_id)
	for i in mini(ls.size(), _lights.size()):
		var dir: Vector3 = ls[i].direction
		_lights[i].basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.999 else Vector3.FORWARD)
		_lights[i].light_color = ls[i].color
		_lights[i].light_energy = ls[i].energy


## Pose of the shown (location) camera relative to its ground focus point (forward ray at Y = 0):
## the view starts and ends there, so the cuts match (§2.2). Framing pose if there is none.
func _shown_camera_pose() -> Transform3D:
	var c := get_tree().root.get_camera_3d()
	if c == null:
		return _frame_pose
	var t := c.global_transform.orthonormalized()
	var fwd := -t.basis.z
	if fwd.y > -0.01:
		return _frame_pose
	return Transform3D(t.basis, t.origin - (t.origin + fwd * (-t.origin.y / fwd.y)))


## Shown pose → framing pose over camera_blend_sec, and back before end_time.
func _update_camera() -> void:
	var now := _w.now()
	var span := maxf(_w.end_time(), 0.001)
	var blend := clampf(_cfg.camera_blend_sec, 0.001, span * 0.5)
	var k := minf(clampf(now / blend, 0.0, 1.0),
		clampf((_w.end_time() - now) / blend, 0.0, 1.0))
	k = smoothstep(0.0, 1.0, k)
	_cam.transform = Transform3D(_shown_pose.basis.slerp(_frame_pose.basis, k),
		_shown_pose.origin.lerp(_frame_pose.origin, k))


## Arrival (shown_location_changed). The system sky is one model, so nothing to hide.
func arrive() -> void:
	pass


## Retarget: same stand-ins, new kinematics (SystemSky follows the new path itself).
func set_transit(w: WarpTransit) -> void:
	_w = w


## The composite quad fills the view camera's near frustum (same rule as GameCamera).
func _fit_sky_quad() -> void:
	var z := _cam.near + 0.05
	var vs := _vp.size
	var aspect := float(vs.x) / float(vs.y) if vs.y > 0 else 1.0
	var half_h := z * tan(deg_to_rad(_cam.fov * 0.5))
	_sky_quad.position = Vector3(0.0, 0.0, -z)
	_sky_quad.scale = Vector3(half_h * 2.0 * aspect, half_h * 2.0, 1.0)


func end() -> void:
	_w = null
	for s: Array in _ships:
		(s[0] as Node).queue_free()
	_ships.clear()
	for l in _lights:
		l.queue_free()
	_lights.clear()
	_light_src = {}
	if SystemSky.active != null:
		SystemSky.active.set_view_camera(null)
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
	_update_camera()
	_fit_sky_quad()

	# Streaks move past the fleet opposite to its velocity; speed ∝ sqrt(map speed).
	var speed := _cfg.streak_speed_scale * sqrt(float(st.speed))
	var step := -dir * speed * delta
	var length := _cfg.streak_min_length + speed * _cfg.streak_length_per_speed
	var look := Basis.looking_at(dir if dir.length() > 0.5 else Vector3.FORWARD, Vector3.UP)
	var b := Basis(look.x * _cfg.streak_width, look.y, look.z * length)
	_mat.set_shader_parameter("energy", _cfg.streak_energy * smoothstep(0.0, maxf(_cfg.streak_dim_speed, 0.001), speed))
	for i in _streaks.size():
		var p := _streaks[i] + step
		p.x = wrapf(p.x, -_half, _half)
		p.z = wrapf(p.z, -_half, _half)
		_streaks[i] = p
		_mm.set_instance_transform(i, Transform3D(b, p))
