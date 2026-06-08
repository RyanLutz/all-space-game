class_name MeshAtomNode
extends MeshInstance3D

## Runtime node for a MeshAtomResource (shockwave rings, warp shells, beam bodies).
## Implements the shared atom interface: play() / stop() / is_alive() / is_sustained().
## One-shot atoms expand (start_scale→end_scale) and fade over their lifetime when
## driven by the placeholder material; sustained atoms live until stop().

var _res: MeshAtomResource = null
var _sustained: bool = false
var _lifetime: float = 0.5
var _age: float = 0.0
var _active: bool = false
var _base_scale: float = 1.0
var _placeholder_mat: StandardMaterial3D = null
var _base_alpha: float = 1.0


func configure(res: MeshAtomResource) -> void:
	_res = res
	_sustained = res.sustained
	_lifetime = maxf(0.05, res.lifetime)
	mesh = res.mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false

	if res.material != null:
		material_override = res.material
	else:
		_placeholder_mat = _build_placeholder_material(res)
		_base_alpha = res.color.a
		material_override = _placeholder_mat

	set_process(false)


func play(global_xform: Transform3D, scale_mult: float, params: Dictionary) -> void:
	if params.has("sustained"):
		_sustained = bool(params["sustained"])

	_base_scale = maxf(0.01, scale_mult)
	var t := global_xform
	if _res != null and _res.orient_to_z:
		t.basis = t.basis * EffectsUtils.Y_TO_Z
	t.basis = t.basis.scaled(Vector3.ONE * _base_scale * _start_scale())
	global_transform = t
	_age = 0.0
	_active = true
	visible = true
	# Per-spawn colour/alpha override. Always reapply so pooled reuse falls
	# back to the resource default when a param is absent.
	var col: Color = params.get("color", _res.color)
	if params.has("alpha"):
		col.a *= float(params["alpha"])
	_base_alpha = col.a
	if _placeholder_mat != null:
		_placeholder_mat.albedo_color = col
		_placeholder_mat.emission = Color(col.r, col.g, col.b)
	elif material_override is ShaderMaterial:
		(material_override as ShaderMaterial).set_shader_parameter("color", col)
	set_process(true)


func stop() -> void:
	_active = false
	visible = false
	set_process(false)


func is_alive() -> bool:
	return _active


func is_sustained() -> bool:
	return _sustained


func _process(delta: float) -> void:
	if _sustained:
		# Subtle energy throb while sustained (e.g. laser muzzle glow)
		_age += delta
		var pulse := 1.0 + 0.15 * sin(_age * 30.0)
		var s := _start_scale() * _base_scale * pulse
		var xf := global_transform
		xf.basis = xf.basis.orthonormalized().scaled(Vector3.ONE * s)
		global_transform = xf
		if _placeholder_mat != null:
			_placeholder_mat.albedo_color.a = _base_alpha * pulse
		return

	_age += delta
	var t := clampf(_age / _lifetime, 0.0, 1.0)
	# Expand from start→end scale and fade out (placeholder animation).
	var s := lerpf(_start_scale(), _end_scale(), t) * _base_scale
	var xf := global_transform
	xf.basis = xf.basis.orthonormalized().scaled(Vector3.ONE * s)
	global_transform = xf
	if _placeholder_mat != null:
		_placeholder_mat.albedo_color.a = _base_alpha * (1.0 - t)
	if _age >= _lifetime:
		_active = false
		visible = false
		set_process(false)


func _start_scale() -> float:
	return _res.start_scale if _res != null else 1.0


func _end_scale() -> float:
	return _res.end_scale if _res != null else 1.0


func _build_placeholder_material(res: MeshAtomResource) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = res.color
	mat.emission_enabled = true
	mat.emission = Color(res.color.r, res.color.g, res.color.b)
	mat.emission_energy_multiplier = 2.0
	if res.billboard:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	return mat
