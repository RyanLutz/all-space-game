extends MeshInstance3D
class_name ShieldMesh

## Shield mesh effect. Set up after instantiate() but before add_child()
## so ShieldEffectPlayer._ready() sees the configured effect_id.

func setup(radius: float, shader: Shader, effect_id: String) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 16
	sphere.rings = 8

	var shield_mat := ShaderMaterial.new()
	shield_mat.shader = shader
	shield_mat.set_shader_parameter("u_hit_time", -1.0)
	shield_mat.set_shader_parameter("u_color", Color(0.4, 0.7, 1.0, 0.8))
	shield_mat.set_shader_parameter("u_ripple_speed", 2.5)
	shield_mat.set_shader_parameter("u_ripple_falloff", 1.8)

	mesh = sphere
	material_override = shield_mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var shield_player := get_node_or_null("ShieldEffectPlayer") as ShieldEffectPlayer
	if shield_player:
		shield_player.effect_id = effect_id
