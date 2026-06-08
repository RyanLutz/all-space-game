class_name ParticleAtomNode
extends GPUParticles3D

## Runtime node for a ParticleAtomResource. Implements the shared atom interface
## the compositor calls uniformly: play() / stop() / is_alive() / is_sustained().
## Built once and reused from an EffectPool; positioned in world space at play().

var _res: ParticleAtomResource = null
var _sustained: bool = false
var _age: float = 0.0
var _active: bool = false
# Placeholder material refs kept for per-spawn colour override. Null when the
# resource supplies authored materials (those manage their own appearance).
var _proc_placeholder: ParticleProcessMaterial = null
var _draw_placeholder: StandardMaterial3D = null


func configure(res: ParticleAtomResource) -> void:
	_res = res
	_sustained = res.sustained
	one_shot = not _sustained
	explosiveness = 1.0 if not _sustained else 0.0
	emitting = false
	local_coords = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lifetime = maxf(0.05, res.lifetime)
	amount = maxi(1, res.particle_count)
	visibility_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))

	if res.process_material != null:
		process_material = res.process_material
	else:
		_proc_placeholder = _build_placeholder_process(res)
		process_material = _proc_placeholder
	draw_pass_1 = _build_draw_mesh(res)

	set_process(false)


func play(global_xform: Transform3D, scale_mult: float, params: Dictionary) -> void:
	var t := global_xform
	t.basis = t.basis.scaled(Vector3.ONE * maxf(0.01, scale_mult))
	global_transform = t
	if params.has("intensity"):
		amount_ratio = clampf(float(params["intensity"]), 0.0, 1.0)
	_apply_particle_params(params)
	_apply_color_override(params)
	_age = 0.0
	_active = true
	emitting = true
	restart()
	set_process(true)


## Override placeholder process-material fields from per-spawn params. Duplicates
## authored materials so pooled reuse is safe; mutates placeholders in-place
## (each pooled node owns its own placeholder instance).
func _apply_particle_params(params: Dictionary) -> void:
	var pm := process_material
	if pm == null:
		return

	# Always duplicate before mutating so Godot detects all property changes
	# (especially scale_curve) when the material is re-assigned.
	pm = pm.duplicate()
	process_material = pm
	if _proc_placeholder != null:
		_proc_placeholder = pm

	if params.has("speed"):
		# speed is a multiplier on the authored material values, not an absolute.
		var s := float(params["speed"])
		pm.initial_velocity_min *= s
		pm.initial_velocity_max *= s

	if params.has("particle_lifetime"):
		lifetime = float(params["particle_lifetime"])

	if params.has("spread"):
		pm.spread = float(params["spread"])

	if params.has("start_size"):
		var ss := float(params["start_size"])
		pm.scale_min = ss
		pm.scale_max = ss

	if params.has("end_size"):
		var es := float(params["end_size"])
		var start_s := float(params.get("start_size", 1.0))
		var ratio := es / maxf(start_s, 0.001)
		var curve := Curve.new()
		curve.add_point(Vector2(0.0, 1.0))
		curve.add_point(Vector2(1.0, ratio))
		curve.bake()
		var ct := CurveTexture.new()
		ct.curve = curve
		pm.scale_curve = ct

	if params.has("direction"):
		pm.direction = params["direction"] as Vector3

	if params.has("sustained"):
		var sustained := bool(params["sustained"])
		one_shot = not sustained
		explosiveness = 1.0 if not sustained else 0.0

	if params.has("local_coords"):
		local_coords = bool(params["local_coords"])

	if params.has("particle_count"):
		amount = maxi(1, int(params["particle_count"]))

	if params.has("explosiveness"):
		explosiveness = clampf(float(params["explosiveness"]), 0.0, 1.0)


## Per-spawn colour/alpha override. Always reapply so pooled reuse falls back
## to the resource default when a param is absent.
func _apply_color_override(params: Dictionary) -> void:
	var col: Color = params.get("color", _res.color)
	if params.has("alpha"):
		col.a *= float(params["alpha"])
	if _proc_placeholder != null:
		_proc_placeholder.color = col
		if _res.use_color_ramp:
			var end_col: Color = params.get("color_end", _res.color_end)
			var ramp := Gradient.new()
			ramp.set_color(0, col)
			ramp.set_color(1, end_col)
			var ramp_tex := GradientTexture1D.new()
			ramp_tex.gradient = ramp
			_proc_placeholder.color_ramp = ramp_tex
	if _draw_placeholder != null:
		_draw_placeholder.albedo_color = col
		_draw_placeholder.emission = Color(col.r, col.g, col.b)
	# Authored ShaderMaterial on draw mesh — override the color uniform
	if draw_pass_1 != null and draw_pass_1.material is ShaderMaterial:
		(draw_pass_1.material as ShaderMaterial).set_shader_parameter("color", col)


func stop() -> void:
	emitting = false
	_active = false
	set_process(false)


func is_alive() -> bool:
	return _active


func is_sustained() -> bool:
	return _sustained


func _process(delta: float) -> void:
	if _sustained:
		return   # sustained atoms live until stop()
	_age += delta
	if _age >= lifetime:
		_active = false
		set_process(false)


# ── Placeholder construction (used when the resource supplies no materials) ──────

func _build_placeholder_process(res: ParticleAtomResource) -> ParticleProcessMaterial:
	var mat := ParticleProcessMaterial.new()
	mat.gravity = res.gravity
	mat.initial_velocity_min = res.speed_min
	mat.initial_velocity_max = res.speed_max
	mat.scale_min = res.particle_size * 0.5
	mat.scale_max = res.particle_size
	match res.emit_shape:
		"sphere":
			mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			mat.emission_sphere_radius = res.emit_radius
			mat.direction = Vector3.ZERO
			mat.spread = 180.0
		"normal":
			# Local +Y, oriented by the spawn basis (surface normal in world space).
			mat.direction = Vector3.UP
			mat.spread = res.spread_degrees
		"ring":
			mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			mat.emission_ring_axis = Vector3.UP
			mat.emission_ring_radius = res.emit_radius
			mat.emission_ring_inner_radius = res.emit_radius * 0.9
			mat.direction = Vector3.UP
			mat.spread = res.spread_degrees
		_:
			mat.direction = Vector3.UP
			mat.spread = res.spread_degrees
	mat.color = res.color
	if res.use_color_ramp:
		var ramp := Gradient.new()
		ramp.set_color(0, res.color)
		ramp.set_color(1, res.color_end)
		var ramp_tex := GradientTexture1D.new()
		ramp_tex.gradient = ramp
		mat.color_ramp = ramp_tex
	return mat


func _build_draw_mesh(res: ParticleAtomResource) -> Mesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE * res.particle_size
	if res.draw_material != null:
		mesh.material = res.draw_material
		return mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	if res.billboard:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_color = res.color
	mat.emission_enabled = true
	mat.emission = Color(res.color.r, res.color.g, res.color.b)
	mat.emission_energy_multiplier = 2.0
	mesh.material = mat
	_draw_placeholder = mat
	return mesh
