class_name LightAtomNode
extends Node3D

## Runtime node for a LightAtomResource (explosion flash, muzzle kick, warp glow).
## Wraps an Omni/Spot light and drives its energy from a Curve over the atom's
## normalized lifetime. Implements play() / stop() / is_alive() / is_sustained().

var _res: LightAtomResource = null
var _sustained: bool = false
var _lifetime: float = 0.18
var _age: float = 0.0
var _active: bool = false
var _light: Light3D = null
var _curve: Curve = null
var _energy: float = 8.0
var _base_range: float = 12.0


func configure(res: LightAtomResource) -> void:
	_res = res
	_sustained = res.sustained
	_lifetime = maxf(0.02, res.lifetime)
	_energy = res.energy
	_base_range = res.range

	if res.light_type == "spot":
		_light = SpotLight3D.new()
		(_light as SpotLight3D).spot_range = res.range
	else:
		_light = OmniLight3D.new()
		(_light as OmniLight3D).omni_range = res.range
	_light.light_color = res.color
	_light.light_energy = 0.0
	_light.shadow_enabled = false
	add_child(_light)

	_curve = res.energy_curve if res.energy_curve != null else _default_flash_curve()
	set_process(false)


func play(global_xform: Transform3D, scale_mult: float, params: Dictionary) -> void:
	if params.has("sustained"):
		_sustained = bool(params["sustained"])

	global_transform = global_xform
	var r := _base_range * maxf(0.01, scale_mult)
	if _light is OmniLight3D:
		(_light as OmniLight3D).omni_range = r
	elif _light is SpotLight3D:
		(_light as SpotLight3D).spot_range = r
	# Per-spawn colour/energy override. Always reapply so pooled reuse falls
	# back to the resource default when a param is absent.
	_light.light_color = params.get("color", _res.color)
	_energy = float(params.get("energy", _res.energy))
	_age = 0.0
	_active = true
	_light.light_energy = _energy if _sustained else _curve.sample_baked(0.0) * _energy
	set_process(true)


func stop() -> void:
	_active = false
	_light.light_energy = 0.0
	set_process(false)


func is_alive() -> bool:
	return _active


func is_sustained() -> bool:
	return _sustained


func _process(delta: float) -> void:
	if _sustained:
		return
	_age += delta
	var t := clampf(_age / _lifetime, 0.0, 1.0)
	_light.light_energy = _curve.sample_baked(t) * _energy
	if _age >= _lifetime:
		_active = false
		_light.light_energy = 0.0
		set_process(false)


## Fast attack, quick decay — the default flash shape when no curve is authored.
func _default_flash_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.0))
	c.add_point(Vector2(0.12, 1.0))
	c.add_point(Vector2(1.0, 0.0))
	c.bake()
	return c
