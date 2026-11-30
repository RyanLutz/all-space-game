extends SubViewportContainer
class_name WarpStreakView

## In-system warp view (client, system-warp_transition.md §2.2). Its own World3D: visual
## stand-ins of the warping fleet (lead + escorts that warp with it), bright streaks that pass
## in the travel direction, and the system backdrop (galaxy stars, system nebula, star lights at
## the fleet's map position), and the planet / star bodies of both ends, which slide away and in
## on transit time (emulated distance). No other location content is in this world. Driven each frame by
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

const _STREAK_PRIORITY := 10   # above the sky bodies (system-warp_transition.md §2.2)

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
var _nebula: Node3D = null       # system nebula, follows the camera
var _lights: Array[DirectionalLight3D] = []
var _light_src: Dictionary = {}  # { stars, kind, system_id } of the departure location
var _light_timer: float = 0.0
## Sky bodies of one end: { node: LocationBackdrop, items: [[child: Node3D, base: Transform3D]] }.
var _sky_from: Dictionary = {}
var _sky_to: Dictionary = {}
var _sky_to_id: StringName = &""
var _arrived: bool = false       # sky bodies hidden: the location's own backdrop shows them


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
	_sky_from = _build_sky(w.from_id)
	_sky_to = _build_sky(w.to_id)
	_sky_to_id = w.to_id
	_arrived = false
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
		var nb := LocationBackdrop.sky_basis(_cam.global_basis.orthonormalized(), layer.tilt_follow)
		_nebula.global_transform = Transform3D(nb.scaled(Vector3.ONE * k), _cam.global_position)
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


## Planet and star-body layers of location `id`, on the view camera, scaled into the far plane.
## Their shaders write ALPHA (transparent pass, no depth), so they sort after the galaxy stars
## (priority +1) and before the streaks (_STREAK_PRIORITY).
func _build_sky(id: StringName) -> Dictionary:
	var def := LocationDirectory.get_definition(id)
	if def == null:
		return {}
	var bd := LocationBackdrop.new()
	bd.visible = false
	_vp.add_child(bd)
	var items: Array = []
	for r: Array in bd.build_sky_bodies(def, LocationDirectory.config()):
		var root: Node3D = r[0]
		var k := _cfg.camera_far * 0.5 / float(r[1])
		var b := LocationBackdrop.sky_basis(_cam.global_basis.orthonormalized(), float(r[2]))
		root.global_transform = Transform3D(b.scaled(Vector3.ONE * k), _cam.global_position)
		for c in root.get_children():
			if c is Node3D:
				items.append([c, (c as Node3D).transform])
		for g in root.find_children("*", "GeometryInstance3D", true, false):
			var m := (g as GeometryInstance3D).material_override
			if m != null:
				m.render_priority += 1
	return { "node": bd, "items": items }


## Moves one sky set: `off` tangent units along the screen direction `screen_dir`, scale `s`.
static func _place_sky(sky: Dictionary, show: bool, screen_dir: Vector3, off: float, s: float) -> void:
	if sky.is_empty():
		return
	(sky.node as Node3D).visible = show
	if not show:
		return
	for it: Array in sky.items:
		var base: Transform3D = it[1]
		var d0 := base.origin.normalized()
		if d0.z > -0.01:
			continue
		var t := Vector3(d0.x / -d0.z, d0.y / -d0.z, 0.0) + screen_dir * off
		var d := Vector3(t.x, t.y, -1.0).normalized()
		var r := Basis(Quaternion(d0, d))
		(it[0] as Node3D).transform = Transform3D(r * base.basis * Basis.from_scale(Vector3.ONE * s), r * base.origin)


## Departure set leaves, destination set arrives, on transit time (§2.2).
func _update_sky(dir: Vector3) -> void:
	var b := _cam.global_basis
	var sd := Vector3(b.x.dot(dir), b.y.dot(dir), 0.0)
	sd = sd.normalized() if sd.length_squared() > 0.000001 else Vector3.UP
	var t := _w.now()
	var end_t := _w.end_time()
	var a := maxf(minf(_cfg.sky_approach_sec, end_t * 0.5), 0.01)
	var u := clampf(t / a, 0.0, 1.0)
	var e := u * u * u
	_place_sky(_sky_from, u < 1.0, sd, -_cfg.sky_entry_offset * e, lerpf(1.0, _cfg.sky_start_scale, e))
	u = clampf((t - (end_t - a)) / a, 0.0, 1.0)
	e = 1.0 - pow(1.0 - u, 3.0)
	_place_sky(_sky_to, u > 0.0, sd, _cfg.sky_entry_offset * (1.0 - e), lerpf(_cfg.sky_start_scale, 1.0, e))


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


## Arrival (shown_location_changed): the view fades out over the location, which draws the same
## bodies in the same place. Hide ours now, or they cover the arriving ships during the fade.
func arrive() -> void:
	_arrived = true
	_place_sky(_sky_from, false, Vector3.ZERO, 0.0, 1.0)
	_place_sky(_sky_to, false, Vector3.ZERO, 0.0, 1.0)


static func _free_sky(sky: Dictionary) -> void:
	if not sky.is_empty():
		(sky.node as Node).queue_free()


## Retarget: same stand-ins, new kinematics; a new destination gets its own sky bodies.
func set_transit(w: WarpTransit) -> void:
	_w = w
	if w.to_id != _sky_to_id:
		_free_sky(_sky_to)
		_sky_to = _build_sky(w.to_id)
		_sky_to_id = w.to_id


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
	_free_sky(_sky_from)
	_free_sky(_sky_to)
	_sky_from = {}
	_sky_to = {}
	_sky_to_id = &""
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
	if not _arrived:
		_update_sky(dir)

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
