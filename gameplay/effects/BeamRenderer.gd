extends Node3D
class_name BeamRenderer

## Local beam renderer. Attached as a child of WeaponModel by ShipFactory.
## WeaponComponent calls update(from, to) every physics frame while firing and
## stop() when done. A beam is a sustained mesh stretched along its length —
## it is driven per-frame here rather than through the compositor (the compositor
## is fire-and-forget). Colour comes from the weapon's beam effect slot
## (`effects.beam.color` in weapon.tres) when set, else falls back to the beam
## composite's MeshAtom colour; widths/flicker/linger are weapon overrides.
## See docs/spec/system-vfx/system-effects.md §6.

const SHADER := preload("res://assets/shaders/beam_core.gdshader")
const _DEFAULT_WIDTH_CORE := 0.08
const _DEFAULT_WIDTH_GLOW := 0.35

var effect_id: String = ""
var flicker_hz: float = 14.0
var flicker_intensity: float = 0.15
var _width_core: float = _DEFAULT_WIDTH_CORE
var _width_glow: float = _DEFAULT_WIDTH_GLOW
var _color_override: Color = Color.WHITE
var _use_color_override: bool = false
var _core: MeshInstance3D = null
var _glow: MeshInstance3D = null
var _active: bool = false
var _linger_timer: float = 0.0
var _linger_duration: float = 0.15
var _hit_flash_timer: float = 0.0


func _ready() -> void:
	var color := _resolve_beam_color()
	_build_beam(color)


func _process(delta: float) -> void:
	if _linger_timer > 0.0:
		_linger_timer -= delta
		var progress := clampf(_linger_timer / _linger_duration, 0.0, 1.0)
		_core.visible = progress > 0.0
		_glow.visible = progress > 0.0
		_set_param("u_linger_progress", progress)
		if _linger_timer <= 0.0:
			_active = false
			_core.visible = false
			_glow.visible = false

	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if _hit_flash_timer <= 0.0:
			_set_param("u_hit_intensity", 0.0)


func update(from: Vector3, to: Vector3) -> void:
	if _core == null:
		return
	var length := from.distance_to(to)
	if length < 0.001:
		return
	_active = true
	_core.visible = true
	_glow.visible = true
	var midpoint := (from + to) * 0.5
	midpoint.y = 0.0
	global_position = midpoint
	look_at(to, Vector3.UP)
	_core.scale.z = length
	_glow.scale.z = length
	_linger_timer = 0.0
	_set_param("u_linger_progress", 1.0)


func stop() -> void:
	if not _active:
		return
	_active = false
	_linger_timer = _linger_duration   # _process fades it out


func trigger_hit_flash(duration: float = 0.1) -> void:
	_hit_flash_timer = duration
	_set_param("u_hit_intensity", 1.0)


## Must be called before add_child() — _ready() builds the segments.
func set_color_override(c: Color) -> void:
	_color_override = c
	_use_color_override = true


## Must be called before add_child() — _ready() builds the segments.
func set_width_scale(s: float) -> void:
	_width_core = _DEFAULT_WIDTH_CORE * maxf(0.1, s)
	_width_glow = _DEFAULT_WIDTH_GLOW * maxf(0.1, s)


func set_visual_params(linger_duration: float) -> void:
	_linger_duration = linger_duration


# ── Construction ────────────────────────────────────────────────────────────────

func _resolve_beam_color() -> Color:
	if _use_color_override:
		return _color_override
	if effect_id.is_empty():
		return Color(0.55, 0.85, 1.0, 1.0)
	var composite: EffectResource = ContentRegistry.get_composite(effect_id)
	if composite == null:
		return Color(0.55, 0.85, 1.0, 1.0)
	for layer in composite.layers:
		if layer != null and layer.atom is MeshAtomResource:
			return (layer.atom as MeshAtomResource).color
	return Color(0.55, 0.85, 1.0, 1.0)


func _build_beam(color: Color) -> void:
	_core = _make_segment(_width_core, color)
	add_child(_core)
	_glow = _make_segment(_width_glow, Color(color.r, color.g, color.b, color.a * 0.4))
	add_child(_glow)


func _make_segment(width: float, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(width, width, 1.0)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("beam_color", color)
	mat.set_shader_parameter("flicker_hz", flicker_hz)
	mat.set_shader_parameter("flicker_intensity", flicker_intensity)
	mat.set_shader_parameter("u_linger_progress", 0.0)
	mat.set_shader_parameter("u_hit_intensity", 0.0)
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.visible = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _material(mi: MeshInstance3D) -> ShaderMaterial:
	if mi == null or mi.mesh == null:
		return null
	return mi.mesh.material as ShaderMaterial


func _set_param(param_name: String, value: Variant) -> void:
	for mi in [_core, _glow]:
		var mat := _material(mi)
		if mat != null:
			mat.set_shader_parameter(param_name, value)
