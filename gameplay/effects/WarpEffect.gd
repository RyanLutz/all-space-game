extends CanvasLayer
class_name WarpEffect

## Client warp transition controller (system-warp_transition.md §2, §2.2). Shows while the local
## player's fleet is in transit, hides the instance swap, and emits cinematic_active_changed
## (InputManager: neutral commands; PlayerState: Tactical locked). Two transition views:
##   in-system  WarpStreakView   (warp_transit_changed for the local owner; retarget updates it)
##   jump       tunnel shader    (warp_transition_started; Q5 replaces it with the fold view)
## Each view starts on its own signal; the arrival (shown_location_changed) fades either out.
## Layer WARP_CANVAS_LAYER: the system map window draws above it; the view hides while the
## galaxy map is open.

const _TUNNEL_SHADER := """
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

@export var tunnel_color: Color = Color(0.35, 0.7, 1.0)

var _cfg: WarpConfig
var _root: Control          # faded as a whole
var _streak: WarpStreakView
var _tunnel: ColorRect
var _label: Label
var _dest_name: String = ""
var _transit: WarpTransit = null   # in-system
var _ends_at: int = 0              # jump
var _active: bool = false
var _tween: Tween


func _ready() -> void:
	layer = UITokens.WARP_CANVAS_LAYER
	_cfg = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var factory := ShipFactory.new()   # visual-only stand-ins (build_visual)
	factory.name = "StandInFactory"
	add_child(factory)
	_streak = WarpStreakView.new()
	_root.add_child(_streak)
	_streak.setup(_cfg, factory)

	_tunnel = ColorRect.new()
	_tunnel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tunnel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = _TUNNEL_SHADER
	mat.shader = sh
	mat.set_shader_parameter("tint", tunnel_color)
	_tunnel.material = mat
	_root.add_child(_tunnel)

	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_label.position.y -= 80
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITokens.apply_font_label(_label, UITokens.SIZE_SHIP_NAME)
	_root.add_child(_label)
	visible = false

	GameEventBus.warp_transition_started.connect(_on_jump_started)
	GameEventBus.warp_transit_changed.connect(_on_transit_changed)
	GameEventBus.shown_location_changed.connect(_on_shown_changed)
	GameEventBus.game_mode_changed.connect(func(_o: String, _n: String) -> void: _update_visible())


func _process(_delta: float) -> void:
	if not _active:
		return
	var left: float
	if _transit != null:
		left = maxf(0.0, _transit.end_time() - _transit.now())
	else:
		left = maxf(0.0, float(_ends_at - Time.get_ticks_msec()) / 1000.0)
	_label.text = "WARP → %s   %.1f s" % [_dest_name, left]


func _on_jump_started(to_location_id: StringName, travel_time: float) -> void:
	_ends_at = Time.get_ticks_msec() + int(travel_time * 1000.0)
	_transit = null
	_streak.visible = false
	_tunnel.visible = true
	_begin(to_location_id)


func _on_transit_changed(d: Dictionary) -> void:
	if int(d.get("owner_peer", 0)) != Session.local_peer:
		return   # another player's fleet: system map marker only
	var w := WarpTransit.from_dict(d)
	if _active and _transit != null:
		_transit = w   # retarget
		_streak.set_transit(w)
		_dest_name = _name_of(w.to_id)
		return
	_transit = w
	_tunnel.visible = false
	_streak.visible = true
	_streak.begin(w)
	_begin(w.to_id)


func _begin(to_id: StringName) -> void:
	_dest_name = _name_of(to_id)
	_active = true
	_update_visible()
	_root.modulate.a = 0.0
	_label.modulate.a = 1.0
	_fade(1.0, _cfg.fade_in_sec)
	GameEventBus.cinematic_active_changed.emit(true)


func _on_shown_changed(_location_id: StringName) -> void:
	if not _active:
		return
	_active = false
	_label.modulate.a = 0.0
	_fade(0.0, _cfg.arrival_fade_sec).finished.connect(func() -> void:
		_streak.end()
		_transit = null
		_update_visible()
		GameEventBus.cinematic_active_changed.emit(false))


func _fade(to: float, sec: float) -> Tween:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_root, "modulate:a", to, sec)
	return _tween


## Shown during a transition (and its fade-out), except over the galaxy map.
func _update_visible() -> void:
	visible = (_active or (_tween != null and _tween.is_running())) and PlayerState.game_mode != "galaxy_map"


static func _name_of(id: StringName) -> String:
	var def := LocationDirectory.get_definition(id)
	return def.display_name if def else String(id)
