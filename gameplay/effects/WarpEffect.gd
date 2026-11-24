extends CanvasLayer
class_name WarpEffect

## Client warp tunnel + arrival effect (system-warp_transition.md §2, steps 5–8).
## Shows while the local player's ship is IN_TRANSIT and hides the instance swap.
## Emits cinematic_active_changed so InputManager sends neutral commands.

@export var fade_in_sec: float = 0.4
@export var arrival_fade_sec: float = 0.8
@export var tunnel_color: Color = Color(0.35, 0.7, 1.0)

const _SHADER := """
shader_type canvas_item;
uniform vec4 tint : source_color;
uniform float speed = 1.0;
void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p);
	float a = atan(p.y, p.x);
	float streak = pow(abs(sin(a * 40.0 + floor(a * 7.0) * 3.1)), 24.0);
	float flow = fract(1.0 / max(r, 0.02) * 0.15 - TIME * speed);
	float lines = streak * smoothstep(0.0, 0.2, flow) * smoothstep(1.0, 0.6, flow);
	vec3 col = mix(vec3(0.0, 0.01, 0.03), tint.rgb, lines * smoothstep(0.05, 0.5, r));
	col += tint.rgb * 0.25 * exp(-r * 6.0);
	COLOR = vec4(col, 1.0);
}
"""

var _rect: ColorRect
var _label: Label
var _dest_name: String = ""
var _ends_at: int = 0
var _active: bool = false


func _ready() -> void:
	layer = 90
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = _SHADER
	mat.shader = sh
	mat.set_shader_parameter("tint", tunnel_color)
	_rect.material = mat
	add_child(_rect)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_label.position.y -= 80
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITokens.apply_font_label(_label, UITokens.SIZE_SHIP_NAME)
	add_child(_label)
	visible = false
	GameEventBus.warp_transition_started.connect(_on_started)
	GameEventBus.shown_location_changed.connect(_on_shown_changed)


func _process(_delta: float) -> void:
	if _active:
		var left := maxf(0.0, float(_ends_at - Time.get_ticks_msec()) / 1000.0)
		_label.text = "WARP → %s   %.1f s" % [_dest_name, left]


func _on_started(to_location_id: StringName, travel_time: float) -> void:
	var def := LocationDirectory.get_definition(to_location_id)
	_dest_name = def.display_name if def else String(to_location_id)
	_ends_at = Time.get_ticks_msec() + int(travel_time * 1000.0)
	_active = true
	visible = true
	_rect.modulate.a = 0.0
	_label.modulate.a = 1.0
	create_tween().tween_property(_rect, "modulate:a", 1.0, fade_in_sec)
	GameEventBus.cinematic_active_changed.emit(true)


func _on_shown_changed(_location_id: StringName) -> void:
	if not _active:
		return
	_active = false
	_label.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_rect, "modulate:a", 0.0, arrival_fade_sec)
	tw.finished.connect(func() -> void:
		visible = false
		GameEventBus.cinematic_active_changed.emit(false))
