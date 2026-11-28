extends Node
class_name FoldCharge

## Client fold visuals in the world (system-warp_transition.md §2.4), owned by WarpEffect:
##   charge  — on warp_charge_started(jump): a halo + light that grow on the lead ship and the
##             owner's fleet ships within escort_warp_radius, and a screen-space distortion disc.
##             Leaving CHARGING ends it: IDLE (interrupt) fades it out, IN_TRANSIT pops it.
##   ring    — arrival_ring(): an expanding ring of light around the arriving player ship.
## Nodes are children of the ships (or of their instance), so they render in the shown world.

const _HALO_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color;
uniform float energy = 6.0;
uniform float amount = 0.0;
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float a = pow(clamp(1.0 - r, 0.0, 1.0), 2.0) * amount;
	ALBEDO = tint.rgb * energy * a;
}
"""

const _DISTORT_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength = 0.04;
uniform float amount = 0.0;
void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	float fall = smoothstep(1.0, 0.3, r) * smoothstep(0.0, 0.25, r);
	float wave = sin(r * 18.0 - TIME * 6.0);
	vec2 dir = r > 0.001 ? normalize(p) : vec2(0.0);
	ALBEDO = texture(screen_tex, SCREEN_UV + dir * wave * strength * amount * fall).rgb;
	ALPHA = fall;
}
"""

const _RING_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color;
uniform float energy = 5.0;
uniform float progress = 0.0;
uniform float width = 0.05;
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float d = abs(r - progress) / max(width, 0.001);
	ALBEDO = tint.rgb * energy * exp(-d * d) * (1.0 - progress);
}
"""

var _cfg: WarpConfig
var _halo_sh := Shader.new()
var _distort_sh := Shader.new()
var _ring_sh := Shader.new()
## lead instance id → { lead: Ship, t: float, dur: float, parts: Array of [ship, halo, light, distort, radius] }
var _charges: Dictionary = {}
var _ring_pending: bool = false


func setup(cfg: WarpConfig) -> void:
	_cfg = cfg
	_halo_sh.code = _HALO_SHADER
	_distort_sh.code = _DISTORT_SHADER
	_ring_sh.code = _RING_SHADER
	GameEventBus.warp_charge_started.connect(_on_charge_started)
	GameEventBus.warp_state_changed.connect(_on_state_changed)
	GameEventBus.shown_location_changed.connect(func(_id: StringName) -> void: _clear())


## Arrival of the local player's jump: the ring starts on the player ship once it exists here.
func arrival_ring() -> void:
	_ring_pending = true


func _process(delta: float) -> void:
	for key in _charges.keys():
		var c: Dictionary = _charges[key]
		c.t += delta
		var k := clampf(c.t / maxf(c.dur, 0.01), 0.0, 1.0)
		for part: Array in c.parts:
			if not is_instance_valid(part[0]):
				continue   # left with the ship (freed)
			var g := k * k   # slow start, strong finish
			(part[1] as MeshInstance3D).scale = Vector3.ONE * lerpf(0.3, 1.0, k)
			((part[1] as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("amount", g)
			(part[2] as OmniLight3D).light_energy = _cfg.fold_glow_energy * g
			((part[3] as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("amount", k)
		if not is_instance_valid(c.lead):
			_charges.erase(key)
	if _ring_pending:
		var ship := PlayerState.get_active_ship() as Node3D
		if is_instance_valid(ship) and ship.is_inside_tree():
			_ring_pending = false
			_spawn_ring(ship)


func _on_charge_started(ship: Node, charge_time: float, jump: bool) -> void:
	var lead := ship as Ship
	if not jump or lead == null or not lead.is_inside_tree():
		return
	_end(lead.get_instance_id(), false)
	var parts: Array = []
	for s in _fleet_of(lead):
		parts.append(_attach(s))
	_charges[lead.get_instance_id()] = { "lead": lead, "t": 0.0, "dur": charge_time, "parts": parts }


func _on_state_changed(ship: Node, _old: String, new_state: String) -> void:
	if ship != null and new_state != "CHARGING":
		_end(ship.get_instance_id(), new_state == "IN_TRANSIT")


## The lead plus the owner's fleet ships within escort_warp_radius (client view of the escort rule:
## the server fixes the escort set at the request; on a client the owner's fleet ships stand in).
func _fleet_of(lead: Ship) -> Array:
	var out: Array = [lead]
	var reg := EntityRegistry.of(lead)
	if reg == null or lead.owner_peer == 0:
		return out
	for s in reg.query_radius(&"ship", lead.position, _cfg.escort_warp_radius):
		if s != lead and s is Ship and (s as Ship).owner_peer == lead.owner_peer \
				and s.is_in_group("player_fleet") and (s as Node).is_inside_tree():
			out.append(s)
	return out


func _attach(ship: Ship) -> Array:
	var r := _radius_of(ship)
	var halo := _plane(r * _cfg.fold_glow_radius, _halo_sh)
	var hm := halo.material_override as ShaderMaterial
	hm.set_shader_parameter("tint", _cfg.fold_glow_color)
	hm.set_shader_parameter("energy", _cfg.fold_glow_energy)
	halo.position.y = -2.0   # under the hull: reads as a halo around it from above
	var light := OmniLight3D.new()
	light.light_color = _cfg.fold_glow_color
	light.light_energy = 0.0
	light.omni_range = r * _cfg.fold_glow_radius * 2.0
	light.position.y = r
	var distort := _plane(r * _cfg.fold_distortion_radius, _distort_sh)
	(distort.material_override as ShaderMaterial).set_shader_parameter("strength", _cfg.fold_distortion_strength)
	distort.position.y = 1.0
	for n: Node in [halo, light, distort]:
		ship.add_child(n)
	return [ship, halo, light, distort, r]


## pop: the ship left (IN_TRANSIT) — halo flares and fades where it was; else a quiet fade out.
func _end(key: int, pop: bool) -> void:
	var c: Dictionary = _charges.get(key, {})
	if c.is_empty():
		return
	_charges.erase(key)
	for part: Array in c.parts:
		if not is_instance_valid(part[0]):
			continue
		var halo := part[1] as MeshInstance3D
		(part[2] as Node).queue_free()
		(part[3] as Node).queue_free()
		var mat := halo.material_override as ShaderMaterial
		var tw := halo.create_tween().set_parallel()
		if pop:
			var parent := (part[0] as Node).get_parent()
			if parent != null:
				halo.reparent(parent, true)   # stays where the ship was
			mat.set_shader_parameter("amount", 1.0)
			tw.tween_property(halo, "scale", halo.scale * 2.5, _cfg.fold_pop_sec)
		tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("amount", v),
			float(mat.get_shader_parameter("amount")), 0.0, _cfg.fold_pop_sec)
		tw.chain().tween_callback(halo.queue_free)


func _clear() -> void:
	for key in _charges.keys():
		_end(key, false)


func _spawn_ring(ship: Node3D) -> void:
	var parent := ship.get_parent()
	var size := _cfg.arrival_ring_radius
	var ring := _plane(size, _ring_sh)
	var mat := ring.material_override as ShaderMaterial
	mat.set_shader_parameter("tint", _cfg.arrival_ring_color)
	mat.set_shader_parameter("energy", _cfg.arrival_ring_energy)
	mat.set_shader_parameter("width", _cfg.arrival_ring_width / size)
	parent.add_child(ring)
	ring.global_position = Vector3(ship.global_position.x, -1.0, ship.global_position.z)
	var tw := ring.create_tween()
	tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("progress", v), 0.0, 1.0,
		_cfg.arrival_ring_sec).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(ring.queue_free)


## Flat square in XZ, `radius` from centre to edge.
func _plane(radius: float, sh: Shader) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * radius * 2.0
	mi.mesh = pm
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Hull radius in the XZ plane from the ship's meshes (once per charge).
static func _radius_of(ship: Node3D) -> float:
	var inv := ship.global_transform.affine_inverse()
	var r := 1.0
	for mi in ship.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = (inv * (mi as MeshInstance3D).global_transform) * (mi as MeshInstance3D).get_aabb()
		for i in 8:
			var p := box.get_endpoint(i)
			r = maxf(r, Vector3(p.x, 0.0, p.z).length())
	return r
