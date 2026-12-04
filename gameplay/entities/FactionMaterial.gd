class_name FactionMaterial
extends RefCounted

## Builds the faction colour material (ship_colorize shader) for ships and stations.
## `scheme_override`: a colour scheme that replaces the faction one (ship class), or empty.
## `engine_strength`: engine glow strength (0 on stations).
static func build(faction: String, scheme_override: Dictionary, engine_strength: float) -> ShaderMaterial:
	var faction_data: FactionData = ContentRegistry.get_faction(faction)
	if faction_data == null:
		faction_data = FactionData.new()   # defaults; avoids null deref below
	var scheme: Dictionary = faction_data.color_scheme
	if not scheme_override.is_empty():
		scheme = scheme_override

	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/ship_colorize.gdshader")
	m.set_shader_parameter("color_primary", Color.html(scheme.get("primary", "#808080")))
	m.set_shader_parameter("color_secondary", Color.html(scheme.get("secondary", "#AAAAAA")))
	m.set_shader_parameter("glow_color", faction_data.glow_color)
	m.set_shader_parameter("glow_strength", faction_data.glow_strength)
	m.set_shader_parameter("engine_color", faction_data.engine_color)
	m.set_shader_parameter("engine_strength", engine_strength)
	for slot in ["primary", "secondary"]:
		var surf: ShipSurface = faction_data.get(slot + "_surface")
		if surf == null:
			surf = ShipSurface.new()
		m.set_shader_parameter("surface_" + slot,
				Vector4(surf.roughness, surf.metallic, surf.clearcoat, surf.clearcoat_roughness))
		m.set_shader_parameter("rim_" + slot, Vector2(surf.rim, surf.rim_tint))
	return m
