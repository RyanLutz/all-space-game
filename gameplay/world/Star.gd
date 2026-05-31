class_name StarBody
extends Node3D

## Visual star node. No solid body mesh (the old SDF/sphere is abandoned).
## Representation is two parts:
##   1. A distant landmark — OmniLight3D + an additive corona-haze billboard
##      far below the play plane (visual Layer 2, seen by the scene camera).
##   2. A wall of fire at the exclusion radius (Y = 0, Layer 1) whose intensity
##      ignites as the nearest ship approaches. Visual only — never collides.
## Exclusion damage + entry/exit signals use the flat-distance check below; the
## same per-ship distance drives the fire wall's proximity intensity.
## See docs/spec/system-solar_system/system-solar_system.md §3, §6.3.

var star_type: String = "yellow_dwarf"
var star_center_depth: float = 2000.0
var corona_radius: float = 3500.0
var exclusion_radius: float = 2800.0
var damage_per_second: float = 150.0
var light_energy: float = 1.2
var light_range: float = 100000.0

# Fire-wall tunables (from StarTypeResource / manifest data).
var fire_wall_height: float = 1200.0
var fire_scroll_speed: float = 0.6
var fire_ignite_distance: float = 4000.0
var fire_color_hot: Color = Color(1.0, 0.85, 0.30)
var fire_color_cool: Color = Color(0.9, 0.20, 0.05)

var _omni_light: OmniLight3D
var _corona: MeshInstance3D
var _fire_wall: MeshInstance3D
var _fire_mat: ShaderMaterial


func setup(data: Dictionary) -> void:
	star_type          = data.get("star_type", "yellow_dwarf")
	star_center_depth  = float(data.get("star_center_depth", 2000.0))
	# Accept the legacy "visual_radius" key as the corona size fallback.
	corona_radius      = float(data.get("corona_radius", data.get("visual_radius", 3500.0)))
	exclusion_radius   = float(data.get("exclusion_radius", 2800.0))
	damage_per_second  = float(data.get("damage_per_second", 150.0))
	light_energy       = float(data.get("light_energy", 1.2))
	light_range        = float(data.get("light_range", 100000.0))
	fire_wall_height   = float(data.get("fire_wall_height", 1200.0))
	fire_scroll_speed  = float(data.get("fire_scroll_speed", 0.6))
	fire_ignite_distance = float(data.get("fire_ignite_distance", 4000.0))
	if data.has("fire_color_hot"):
		fire_color_hot = data.get("fire_color_hot")
	if data.has("fire_color_cool"):
		fire_color_cool = data.get("fire_color_cool")
	_build_visuals()


func _build_visuals() -> void:
	# ── OmniLight — the star's contribution to scene lighting ────────────────
	_omni_light = OmniLight3D.new()
	_omni_light.name = "StarLight"
	_omni_light.position = Vector3(0.0, -star_center_depth * 0.1, 0.0)
	_omni_light.light_energy = light_energy
	_omni_light.omni_range = light_range
	_omni_light.light_color = _star_color()
	add_child(_omni_light)

	# ── Corona haze billboard — distant landmark (backdrop, Layer 2) ─────────
	_corona = MeshInstance3D.new()
	_corona.name = "CoronaHaze"
	_corona.position = Vector3(0.0, -star_center_depth, 0.0)
	_corona.layers = 1 << 1   # Layer 2 — seen only by the scene camera
	_corona.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	# Generous billboard footprint so the haze reads from gameplay height.
	quad.size = Vector2(corona_radius * 4.0, corona_radius * 4.0)
	_corona.mesh = quad
	var corona_mat := ShaderMaterial.new()
	corona_mat.shader = preload("res://gameplay/world/star_corona.gdshader")
	corona_mat.set_shader_parameter("corona_color", _star_color())
	_corona.material_override = corona_mat
	add_child(_corona)

	# ── Wall of fire — the danger boundary (gameplay, Layer 1) ───────────────
	_fire_wall = MeshInstance3D.new()
	_fire_wall.name = "FireWall"
	# Base sits at Y = 0; the wall rises upward.
	_fire_wall.position = Vector3(0.0, fire_wall_height * 0.5, 0.0)
	_fire_wall.layers = 1 << 0   # Layer 1 — composites with gameplay
	_fire_wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var cyl := CylinderMesh.new()
	cyl.top_radius = exclusion_radius
	cyl.bottom_radius = exclusion_radius
	cyl.height = fire_wall_height
	cyl.radial_segments = 64
	cyl.cap_top = false
	cyl.cap_bottom = false
	_fire_wall.mesh = cyl

	_fire_mat = ShaderMaterial.new()
	_fire_mat.shader = preload("res://gameplay/world/star_fire_wall.gdshader")
	_fire_mat.set_shader_parameter("noise_tex", _make_fire_noise())
	_fire_mat.set_shader_parameter("color_hot", Vector3(fire_color_hot.r, fire_color_hot.g, fire_color_hot.b))
	_fire_mat.set_shader_parameter("color_cool", Vector3(fire_color_cool.r, fire_color_cool.g, fire_color_cool.b))
	_fire_mat.set_shader_parameter("scroll_speed", fire_scroll_speed)
	_fire_mat.set_shader_parameter("intensity", 0.0)
	_fire_wall.material_override = _fire_mat
	add_child(_fire_wall)


func _make_fire_noise() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = 0.04
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	return tex


# ── Exclusion zone tracking ──────────────────────────────────────────────────
var _ships_inside: Dictionary = {}   # { ship_instance_id: bool }
var _event_bus: Node = null

func _ready() -> void:
	add_to_group("stars")
	_event_bus = GameEventBus


func _physics_process(delta: float) -> void:
	var ships := get_tree().get_nodes_in_group("ships")
	var my_pos_xz := Vector3(global_position.x, 0.0, global_position.z)
	var star_idx := get_index()
	var nearest_dist := INF

	for ship in ships:
		if not is_instance_valid(ship):
			continue
		var ship_pos_xz := Vector3(ship.global_position.x, 0.0, ship.global_position.z)
		var flat_dist := ship_pos_xz.distance_to(my_pos_xz)
		nearest_dist = minf(nearest_dist, flat_dist)
		var was_inside: bool = _ships_inside.get(ship.get_instance_id(), false)
		var is_inside := flat_dist < exclusion_radius

		if is_inside:
			ship.apply_damage(damage_per_second * delta, 0)

		if is_inside and not was_inside:
			_ships_inside[ship.get_instance_id()] = true
			if _event_bus:
				_event_bus.exclusion_zone_entered.emit(ship, star_idx)
		elif was_inside and not is_inside:
			_ships_inside.erase(ship.get_instance_id())
			if _event_bus:
				_event_bus.exclusion_zone_exited.emit(ship, star_idx)

	_update_fire_intensity(nearest_dist)


## Fire is fully lit at/inside the boundary and fades to nothing once the
## nearest ship is fire_ignite_distance beyond the exclusion radius.
func _update_fire_intensity(nearest_dist: float) -> void:
	if _fire_mat == null:
		return
	var intensity := 0.0
	if nearest_dist < INF and fire_ignite_distance > 0.0:
		var beyond := maxf(0.0, nearest_dist - exclusion_radius)
		intensity = clampf(1.0 - beyond / fire_ignite_distance, 0.0, 1.0)
	_fire_mat.set_shader_parameter("intensity", intensity)


func _star_color() -> Color:
	match star_type:
		"yellow_dwarf":     return Color(1.00, 0.90, 0.40)
		"red_giant":        return Color(1.00, 0.30, 0.10)
		"neutron":          return Color(0.80, 0.90, 1.00)
		"white_dwarf":      return Color(0.95, 0.97, 1.00)
		"binary_primary":   return Color(1.00, 0.85, 0.35)
		"binary_secondary": return Color(1.00, 0.55, 0.20)
		_:                  return Color(1.00, 0.90, 0.40)
