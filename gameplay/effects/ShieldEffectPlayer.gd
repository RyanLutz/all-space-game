extends Node3D
class_name ShieldEffectPlayer

## Attached as a child of ShieldMesh by ShipFactory. Drives the shield ripple
## shader on the parent MeshInstance3D's material when GameEventBus.shield_hit
## fires for this player's own ship. The ripple's static look (color, speed,
## falloff) lives in the shield_ripple.gdshader material's uniform defaults
## (placeholder; tuned in the art pass). Empty effect_id = inactive.
## See docs/spec/system-vfx/system-effects.md §6.

var effect_id: String = ""
var _material: ShaderMaterial = null
var _event_bus: Node = null


func _ready() -> void:
	var shield_mesh := get_parent() as MeshInstance3D
	if shield_mesh != null and shield_mesh.material_override is ShaderMaterial:
		_material = shield_mesh.material_override as ShaderMaterial

	if effect_id.is_empty() or _material == null:
		return

	_event_bus = GameEventBus
	if _event_bus:
		_event_bus.shield_hit.connect(_on_shield_hit)


func play_hit(hit_position_local: Vector3) -> void:
	if _material == null:
		return
	_material.set_shader_parameter("u_hit_origin", hit_position_local)
	_material.set_shader_parameter("u_hit_time", Time.get_ticks_msec() * 0.001)


func _on_shield_hit(ship: Node3D, hit_position_local: Vector3) -> void:
	# Child of ShieldMesh, which is a child of Ship — react only to our own ship.
	if ship == get_parent().get_parent():
		play_hit(hit_position_local)
