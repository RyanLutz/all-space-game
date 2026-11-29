extends Node
class_name ShipFactory

## Spawns ships from JSON data. One Ship.tscn for all types — configuration
## happens entirely at spawn time from class/variant data.

var _content_registry: Node
var _perf: Node

func _ready() -> void:
	_content_registry = ContentRegistry
	_perf = PerformanceMonitor


# ─── Public API ─────────────────────────────────────────────────────────────

func spawn_ship(
	class_id: String,
	variant_id: String,
	pos: Vector3,
	faction: String,
	is_player: bool = false,
	weapon_loadout_override: Dictionary = {},
	ai_profile_id: String = "default",
	parent: Node = null,
	net_id: int = 0,
	replica: bool = false,
	yaw: float = 0.0,
	velocity: Vector3 = Vector3.ZERO
) -> RigidBody3D:
	## parent: the location instance node (null = scene root, used by test scenes).
	## net_id: keep an existing id when a warp rebuilds a ship (system-warp_transition.md §5).
	## replica: client copy driven by snapshots (system-netcode.md §5.3): frozen, no AI.
	## velocity: initial velocity (warp arrival exit speed, system-warp_transition.md §5).
	var class_data: ShipDefinition = _content_registry.get_ship(class_id)
	if class_data == null:
		push_error("ShipFactory: unknown class '%s'" % class_id)
		return null

	if not class_data.variants.has(variant_id):
		push_error("ShipFactory: unknown variant '%s' for class '%s'" % [variant_id, class_id])
		return null

	_perf.begin("ShipFactory.assemble")

	# 1. Resolve stats
	var resolved_stats := _resolve_stats(class_data, variant_id)

	# 2. Instantiate base scene
	var ship_scene := preload("res://gameplay/entities/Ship.tscn")
	var ship: RigidBody3D = ship_scene.instantiate()
	# Spawn state (the only allowed motion write besides replicas, physics spec §2.1): position,
	# heading and initial velocity are set once here, before the body enters the tree.
	ship.position = pos
	ship.position.y = 0.0
	ship.rotation.y = yaw
	ship.linear_velocity = Vector3(velocity.x, 0.0, velocity.z)

	# 3. Resolve loadout
	var loadout: Dictionary = class_data.default_loadout.duplicate(true)
	if weapon_loadout_override.has("weapons"):
		loadout["weapons"].merge(weapon_loadout_override["weapons"], true)
	if weapon_loadout_override.has("fire_groups"):
		loadout["fire_groups"].merge(weapon_loadout_override["fire_groups"], true)

	# 4. Assemble parts from GLB
	var variant_data: Dictionary = class_data.variants[variant_id]
	var ship_visual := ship.get_node("ShipVisual")

	# Clear placeholder hardpoints from base scene immediately — queue_free() leaves
	# nodes in get_children() until end-of-frame, which corrupts hardpoint discovery.
	for child in ship_visual.get_children():
		child.free()

	var parts_path: String = _content_registry.get_asset_path(class_data, "parts")
	if not parts_path.is_empty() and ResourceLoader.exists(parts_path):
		_assemble_parts(ship, ship_visual, variant_data, parts_path)
	else:
		push_warning("ShipFactory: no parts.glb found for %s" % class_id)

	# 5. Discover and configure hardpoints
	var discovered := _discover_hardpoints(ship_visual)
	_configure_hardpoints(ship, discovered, class_data, loadout)

	var ship_script: Ship = ship as Ship

	# 6. Shield mesh — only for ships with shields
	if resolved_stats.get("shield_max", 0.0) > 0.0:
		var class_effects: Dictionary = class_data.effects
		_create_shield_mesh(ship_script, ship_visual,
				class_effects.get("shield_hit", ""),
				resolved_stats.get("mass", 1000.0))

	# 7. Resolve name
	var display_name := _resolve_display_name(variant_data, class_data.class_type, faction, variant_id)

	# 8. Apply color material
	_apply_color_material(ship, class_data, faction)

	# 9. Apply resolved stats
	ship_script.initialize_stats(resolved_stats)

	# Set identity
	ship_script.class_id = class_id
	ship_script.variant_id = variant_id
	ship_script.faction = faction
	ship_script.display_name = display_name
	ship_script.is_player = is_player

	_perf.end("ShipFactory.assemble")

	# 10. Identity and groups
	if is_player:
		ship.add_to_group("player")
		ship.add_to_group("player_fleet")
		ship.collision_layer |= AIController.PLAYER_DETECT_LAYER
	else:
		ship.add_to_group("ai_ships")
	if replica:
		ship_script.replica = true
		ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		ship.freeze = true
		ship.set_physics_process(false)
	else:
		# Player ship gets an AIPilot (tactical move orders, formation, emergency stop)
		# and an attack-only AIController (tactical attack orders).
		_attach_ai_components(ship, ai_profile_id, is_player)

	ship.add_to_group("ships")
	ship.add_to_group("physics_bodies")

	# WarpDrive — attached to all ships for scalability (player + AI)
	const _WARP_SCENE := preload("res://gameplay/world/WarpDrive.tscn")
	var warp := _WARP_SCENE.instantiate() as WarpDrive
	warp.name = "WarpDrive"
	warp.setup(resolved_stats.get("warp", {}))
	ship.add_child(warp)

	# Identity: net_id from the instance registry (system-instance_isolation.md §4).
	if parent == null:
		parent = get_tree().get_root()
	ship_script.net_id = net_id
	EntityRegistry.of(parent if parent.is_inside_tree() else self).register(ship, &"ship")

	parent.add_child.call_deferred(ship)
	# The controlled ship reaches the client through Session (ship_spawned → PlayerState).
	LocationEventBus.of(parent if parent.is_inside_tree() else self).ship_spawned.emit.call_deferred(ship)

	print("[ShipFactory] Spawned %s (%s) for %s at %s" % [display_name, variant_id, faction, pos])
	return ship


## Visual-only hull (parts + faction colours; no body, weapons, stats or registry entry), for
## client stand-ins such as the warp streak view (system-warp_transition.md §2.2).
func build_visual(class_id: String, variant_id: String, faction: String) -> Node3D:
	var class_data: ShipDefinition = _content_registry.get_ship(class_id)
	if class_data == null or not class_data.variants.has(variant_id):
		return null
	var root := Node3D.new()
	var visual := Node3D.new()
	visual.name = "ShipVisual"
	root.add_child(visual)
	var parts_path: String = _content_registry.get_asset_path(class_data, "parts")
	if not parts_path.is_empty() and ResourceLoader.exists(parts_path):
		var tmp := RigidBody3D.new()   # receives the -colonly collision shapes; dropped
		_assemble_parts(tmp, visual, class_data.variants[variant_id], parts_path)
		tmp.free()
	_apply_color_material(root, class_data, faction)
	return root


# ─── AI Component Attachment ────────────────────────────────────────────────

func _attach_ai_components(ship: RigidBody3D, profile_id: String, is_player: bool) -> void:
	var profile_data: AIProfile = _content_registry.get_ai_profile(profile_id)
	if profile_data == null:
		push_warning("ShipFactory: AI profile '%s' not found, using empty profile" % profile_id)
		profile_data = AIProfile.new()  # default values; avoids null deref below

	# DetectionVolume — only for combat AI ships, not the player.
	if not is_player:
		var detection := Area3D.new()
		detection.name = "DetectionVolume"
		detection.collision_layer = 0
		# Player ships only (P7 budget: a mask of 1 overlapped every body in a battle);
		# AIController widens it for escort fleet ships (system-ai_behavior.md §9).
		detection.collision_mask = AIController.PLAYER_DETECT_LAYER
		detection.monitoring = true
		detection.monitorable = false

		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = profile_data.detection_range
		shape.shape = sphere
		detection.add_child(shape)
		ship.add_child(detection)

	# AIPilot flies the ship (system-ai_pilot.md); AIController is the behavior node
	# (attack-only on player ships). AIController must come before AIPilot in the tree
	# (it sets the goal, then the pilot writes inputs in the same physics frame) and after
	# DetectionVolume so its _ready() can find both siblings.
	var pilot := AIPilot.new()
	pilot.name = "AIPilot"
	pilot.profile = profile_data
	ship.add_child(pilot)
	const _AI_SCENE := preload("res://gameplay/ai/AIController.tscn")
	var ai := _AI_SCENE.instantiate() as AIController
	ai.name = "AIController"
	ai.profile = profile_data
	ship.add_child(ai)
	ship.move_child(ai, pilot.get_index())


# ─── Stat Resolution ────────────────────────────────────────────────────────

## Top speed of a class variant: max_speed, or the speed where full thrust equals drag
## (warp arrival exit speed cap, system-warp_transition.md §5). INF when unknown.
func top_speed(class_id: String, variant_id: String) -> float:
	var class_data: ShipDefinition = _content_registry.get_ship(class_id)
	if class_data == null or not class_data.variants.has(variant_id):
		return INF
	var st := _resolve_stats(class_data, variant_id)
	var top := float(st.get("max_speed", 300.0))
	var drag := float(st.get("linear_drag", 0.05))
	if drag > 0.0:
		top = minf(top, float(st.get("thruster_force", 12000.0)) / float(st.get("mass", 1000.0)) / drag)
	return top


func _resolve_stats(class_data: ShipDefinition, variant_id: String) -> Dictionary:
	var stats: Dictionary = class_data.base_stats.duplicate(true)
	var variant: Dictionary = class_data.variants[variant_id]
	var part_stats: Dictionary = class_data.part_stats

	for category in variant["parts"]:
		var node_name: String = variant["parts"][category]
		var deltas: Dictionary = part_stats.get(node_name, {})
		if deltas.is_empty():
			push_warning("ShipFactory: no part_stats entry for '%s'" % node_name)
		for stat in deltas:
			stats[stat] = stats.get(stat, 0.0) + deltas[stat]

	return stats


# ─── Part Assembly ──────────────────────────────────────────────────────────

func _assemble_parts(ship: RigidBody3D, ship_visual: Node3D, variant_data: Dictionary, parts_path: String) -> void:
	var parts_scene: PackedScene = load(parts_path)
	if parts_scene == null:
		push_error("ShipFactory: failed to load parts from %s" % parts_path)
		return

	var parts_root := parts_scene.instantiate()
	var has_per_part_collision := false

	for category in variant_data["parts"]:
		var node_name: String = variant_data["parts"][category]
		var part_node := parts_root.find_child(node_name, true, false)
		if part_node == null:
			push_error("ShipFactory: part '%s' not found in parts.glb" % node_name)
			continue
		var part := part_node.duplicate()
		ship_visual.add_child(part)
		_add_engine_points(part, category)

		# Matching collision body: Blender "<part>-hitbox-convcolonly" imports as "<part>-hitbox"
		# (system-ship.md §5 Collision Meshes).
		var col_name := node_name + "-hitbox"
		var col_node := parts_root.find_child(col_name, true, false)
		if col_node != null:
			_extract_and_attach_collision(ship, col_node, category)
			has_per_part_collision = true

	parts_root.queue_free()

	# Remove placeholder collision if we have per-part collisions
	if has_per_part_collision:
		var placeholder_col := ship.get_node_or_null("CollisionShape3D")
		if placeholder_col != null:
			placeholder_col.queue_free()


func _extract_and_attach_collision(ship: RigidBody3D, col_node: Node, category: String) -> void:
	# -convcolonly imports as StaticBody3D with CollisionShape3D child
	# Extract the CollisionShape3D and attach directly to RigidBody3D
	var collision_shape: CollisionShape3D = null

	if col_node is CollisionShape3D:
		collision_shape = col_node.duplicate() as CollisionShape3D
	elif col_node is StaticBody3D or col_node is Node3D:
		# Find CollisionShape3D inside the imported node
		for child in col_node.get_children():
			if child is CollisionShape3D:
				collision_shape = child.duplicate() as CollisionShape3D
				break

	if collision_shape == null:
		push_warning("ShipFactory: no CollisionShape3D found in '%s'" % col_node.name)
		return

	collision_shape.name = "CollisionShape3D_" + category
	ship.add_child(collision_shape)
	collision_shape.owner = ship

	# Store part category on the shape for hit resolution
	collision_shape.set_meta("part_category", category)


# ─── Hardpoint Discovery ────────────────────────────────────────────────────

func _discover_hardpoints(ship_visual: Node3D) -> Array[Node3D]:
	var found: Array[Node3D] = []
	_find_hardpoints_recursive(ship_visual, found)
	return found


func _find_hardpoints_recursive(node: Node, result: Array[Node3D]) -> void:
	if node.name.begins_with("HardpointEmpty_"):
		result.append(node as Node3D)
	for child in node.get_children():
		_find_hardpoints_recursive(child, result)


func _parse_hardpoint_name(node_name: String) -> Dictionary:
	# "HardpointEmpty_sharps_hp_wing_port_small" → { id: "sharps_hp_wing_port", size: "small" }
	# Format: HardpointEmpty_{part}_{location}_{size} — part prefix ensures uniqueness across tree
	var tokens := node_name.split("_")
	var size := tokens[-1]
	# Remove "HardpointEmpty" prefix and size suffix; everything in between is the id
	var id := "_".join(tokens.slice(1, tokens.size() - 1))
	return { "id": id, "size": size }


# ─── Hardpoint Configuration ────────────────────────────────────────────────

func _configure_hardpoints(ship: RigidBody3D, discovered: Array[Node3D],
						  class_data: ShipDefinition, loadout: Dictionary) -> void:
	var type_map: Dictionary = class_data.hardpoint_types
	var weapon_map: Dictionary = loadout.get("weapons", {})
	var group_map: Dictionary = loadout.get("fire_groups", {})

	var ship_script: Ship = ship as Ship

	for hp_node in discovered:
		var parsed := _parse_hardpoint_name(hp_node.name)
		var hp_id := parsed["id"] as String

		var component := HardpointComponent.new()
		hp_node.add_child(component)
		component.owner_ship = ship_script
		component.hardpoint_id = hp_id
		component.hardpoint_type = type_map.get(hp_id, "fixed")
		component.size = parsed["size"]

		# Fire groups: convert from 1-based JSON to 0-based internal
		var groups_1based: Array = group_map.get(hp_id, [1])
		component.fire_groups.clear()
		for g in groups_1based:
			component.fire_groups.append(int(g) - 1)

		# Set arc based on type
		match component.hardpoint_type:
			"fixed":
				component.fire_arc_degrees = 5.0
			"gimbal":
				component.fire_arc_degrees = 25.0
			"partial_turret":
				component.fire_arc_degrees = 120.0
			"full_turret":
				component.fire_arc_degrees = 360.0

		# Attach weapon if specified
		var weapon_id: String = weapon_map.get(hp_id, "")
		if not weapon_id.is_empty():
			_attach_weapon(hp_node, component, weapon_id)


func _attach_weapon(hp_node: Node3D, hardpoint: HardpointComponent, weapon_id: String) -> void:
	var weapon_data: WeaponDefinition = _content_registry.get_weapon(weapon_id)
	if weapon_data == null:
		push_warning("ShipFactory: weapon '%s' not found in ContentRegistry" % weapon_id)
		return

	# Load weapon model
	var model_path: String = _content_registry.get_asset_path(weapon_data, "model")
	if model_path.is_empty() or not ResourceLoader.exists(model_path):
		push_warning("ShipFactory: weapon model not found for '%s'" % weapon_id)
		return

	var model_scene: PackedScene = load(model_path)
	if model_scene == null:
		push_warning("ShipFactory: failed to load weapon model for '%s'" % weapon_id)
		return

	var weapon_model: Node3D = model_scene.instantiate()
	hp_node.add_child(weapon_model)

	# Create and configure WeaponComponent
	var weapon_component := WeaponComponent.new()
	weapon_model.add_child(weapon_component)
	weapon_component.weapon_id = weapon_id
	weapon_component.initialize_from_data(weapon_data)

	# Copy heat per shot from weapon data to hardpoint
	var stats: Dictionary = weapon_data.stats
	hardpoint.heat_per_shot = stats.get("heat_per_shot", 10.0)

	# Link hardpoint and weapon
	hardpoint.set_weapon_model(weapon_model, weapon_component)

	# MuzzleFlashPlayer — always; graceful no-op if effect_id is empty.
	# Effect slot is a bare id String or a { "id":..., <params> } Dictionary.
	var effects: Dictionary = weapon_data.effects
	var muzzle_slot: Array = EffectsUtils.resolve_slot(effects.get("muzzle_flash", ""))
	var muzzle_player := MuzzleFlashPlayer.new()
	muzzle_player.name = "MuzzleFlashPlayer"
	muzzle_player.effect_id = muzzle_slot[0]
	muzzle_player.effect_params = muzzle_slot[1]
	if muzzle_slot[1] is Dictionary:
		muzzle_player.sustained = muzzle_slot[1].get("sustained", false)
	weapon_model.add_child(muzzle_player)

	# BeamRenderer — energy_beam and energy_pulse archetypes
	if weapon_data.archetype in ["energy_beam", "energy_pulse"]:
		var beam_slot: Array = EffectsUtils.resolve_slot(effects.get("beam", ""))
		var beam_params: Dictionary = beam_slot[1]
		var beam_renderer := BeamRenderer.new()
		beam_renderer.name = "BeamRenderer"
		beam_renderer.effect_id = beam_slot[0]
		# Color, width, and flicker must be set before add_child() (BeamRenderer builds in _ready).
		if beam_params.has("color"):
			beam_renderer.set_color_override(beam_params["color"])
		if beam_params.has("width"):
			beam_renderer.set_width_scale(float(beam_params["width"]))
		if beam_params.has("flicker_hz"):
			beam_renderer.flicker_hz = float(beam_params["flicker_hz"])
		if beam_params.has("flicker_intensity"):
			beam_renderer.flicker_intensity = float(beam_params["flicker_intensity"])
		weapon_model.add_child(beam_renderer)
		# linger_duration is weapon behaviour (stats); alpha lives in the Color.
		var linger: float = float(weapon_data.stats.get("linger_duration", 0.15))
		beam_renderer.set_visual_params(linger)

	# Sustained muzzle glow is handled by MuzzleFlashPlayer (spawn_attached/stop)
	# when the effect resource is marked sustained — no extra setup needed here.


# ─── Name Resolution ────────────────────────────────────────────────────────

func _resolve_display_name(variant_data: Dictionary, class_type: String,
						   faction: String, variant_id: String) -> String:
	# 1. Explicit faction name
	var faction_names: Dictionary = variant_data.get("faction_display_names", {})
	if faction_names.has(faction):
		return faction_names[faction]

	# 2. Faction vocabulary fallback
	var faction_data: FactionData = _content_registry.get_faction(faction)
	if faction_data == null:
		return variant_data.get("display_name", "Unknown Ship")
	var vocab: Dictionary = faction_data.name_vocabulary
	var class_vocab: Dictionary = vocab.get(class_type, {})
	var name_pool: Array = []

	if not class_vocab.is_empty():
		var category := _dominant_part_category(variant_data)
		name_pool = class_vocab.get(category, [])
		if name_pool.is_empty():
			# Fallback to first available category
			var keys := class_vocab.keys()
			if not keys.is_empty():
				name_pool = class_vocab[keys[0]]

	if not name_pool.is_empty():
		# Deterministic selection
		var idx: int = abs(variant_id.hash() + faction.hash()) % name_pool.size()
		return name_pool[idx]

	# 3. Default display_name
	return variant_data.get("display_name", "Unknown Ship")


func _dominant_part_category(variant_data: Dictionary) -> String:
	# Simple heuristic: look at part names for keywords
	var parts: Dictionary = variant_data.get("parts", {})
	for category in parts:
		var part_name: String = parts[category]
		if part_name.find("heavy") != -1:
			return "heavy_hull"
		if part_name.find("fast") != -1 or part_name.find("overdriven") != -1:
			return "fast_engine"

	# Default to standard
	return "standard"


# ─── Color Material Application ─────────────────────────────────────────────

## One shared material per (class, faction) (system-ship.md §Faction colour scheme).
static var _material_cache: Dictionary = {}   # "class|faction" -> ShaderMaterial


func _apply_color_material(ship: Node3D, class_data: ShipDefinition, faction: String) -> void:
	var key := "%s|%s" % [class_data.get_id(), faction]
	var material: ShaderMaterial = _material_cache.get(key)
	if material == null:
		material = _build_color_material(class_data, faction)
		_material_cache[key] = material
	_apply_material_recursive(ship.get_node("ShipVisual"), material)


func _build_color_material(class_data: ShipDefinition, faction: String) -> ShaderMaterial:
	var faction_data: FactionData = _content_registry.get_faction(faction)
	if faction_data == null:
		faction_data = FactionData.new()   # defaults; avoids null deref below
	var scheme: Dictionary = faction_data.color_scheme
	if not class_data.color_scheme.is_empty():
		scheme = class_data.color_scheme
	var bal: GameplayBalance = preload("res://core/resources/default_balance.tres")

	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/ship_colorize.gdshader")
	m.set_shader_parameter("color_primary", Color.html(scheme.get("primary", "#808080")))
	m.set_shader_parameter("color_secondary", Color.html(scheme.get("secondary", "#AAAAAA")))
	m.set_shader_parameter("glow_color", faction_data.glow_color)
	m.set_shader_parameter("glow_strength", faction_data.glow_strength)
	m.set_shader_parameter("engine_color", faction_data.engine_color)
	m.set_shader_parameter("engine_strength", bal.engine_glow_strength)
	var detail_path: String = _content_registry.get_asset_path(class_data, "detail_normal")
	if not detail_path.is_empty() and ResourceLoader.exists(detail_path):
		m.set_shader_parameter("detail_normal", load(detail_path))
	for slot in ["primary", "secondary"]:
		var surf: ShipSurface = faction_data.get(slot + "_surface")
		if surf == null:
			surf = ShipSurface.new()
		m.set_shader_parameter("surface_" + slot,
				Vector4(surf.roughness, surf.metallic, surf.clearcoat, surf.clearcoat_roughness))
		m.set_shader_parameter("rim_" + slot, Vector2(surf.rim, surf.rim_tint))
	return m


func _apply_material_recursive(node: Node, material: Material) -> void:
	if node is ShieldMesh:
		return  # ShieldMesh manages its own shader; colorize must not override it
	if node is EngineStreamer:
		(node as EngineStreamer).color = material.get_shader_parameter("engine_color")
		return  # own additive material; takes the faction engine colour
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = material
	for child in node.get_children():
		_apply_material_recursive(child, material)


# ─── Engine Points ──────────────────────────────────────────────────────────

## Engine points per mesh, computed once (system-ship.md §Faction colour scheme).
static var _engine_point_cache: Dictionary = {}   # Mesh -> Array[Transform3D]


## Adds EngineEmpty_<category>_<n> markers (-Z = exhaust) for each island of B-coded faces.
func _add_engine_points(part: Node, category: String) -> void:
	if not part is MeshInstance3D or (part as MeshInstance3D).mesh == null:
		return
	var mesh: Mesh = (part as MeshInstance3D).mesh
	if not _engine_point_cache.has(mesh):
		_engine_point_cache[mesh] = _find_engine_points(mesh)
	var n := 0
	for xform: Transform3D in _engine_point_cache[mesh]:
		n += 1
		var marker := Marker3D.new()
		marker.name = "EngineEmpty_%s_%d" % [category, n]
		marker.transform = xform
		part.add_child(marker)
		var streamer := EngineStreamer.new()   # system-effects.md §6 Engine streamer
		streamer.name = "EngineStreamer"
		marker.add_child(streamer)


static func _find_engine_points(mesh: Mesh) -> Array[Transform3D]:
	# Faces whose three corners carry the B code, grouped into islands that share a vertex position.
	var centres: Array[Vector3] = []
	var normals: Array[Vector3] = []   # area-weighted (length = 2 × area)
	var parent: Array[int] = []
	var by_pos: Dictionary = {}        # snapped position -> first face index
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var cols = arr[Mesh.ARRAY_COLOR]
		if cols == null or (cols as PackedColorArray).is_empty():
			continue
		var idx = arr[Mesh.ARRAY_INDEX]
		var count: int = (idx as PackedInt32Array).size() if idx != null else verts.size()
		for t in range(0, count, 3):
			var c: Array[int] = []
			for i in 3:
				c.append(idx[t + i] if idx != null else t + i)
			var engine := true
			for i in c:
				var col: Color = cols[i]
				if not (col.b > 0.5 and col.r <= 0.5 and col.g <= 0.5):
					engine = false
			if not engine:
				continue
			var f := centres.size()
			var a := verts[c[0]]; var b := verts[c[1]]; var d := verts[c[2]]
			centres.append((a + b + d) / 3.0)
			# Godot front faces wind clockwise: (d - a) × (b - a) points out.
			normals.append((d - a).cross(b - a))
			parent.append(f)
			for i in c:
				var key := verts[i].snapped(Vector3.ONE * 0.001)
				if by_pos.has(key):
					_union(parent, f, by_pos[key])
				else:
					by_pos[key] = f
	var sum_c: Dictionary = {}; var sum_n: Dictionary = {}; var sum_w: Dictionary = {}
	for f in centres.size():
		var r := _root(parent, f)
		var w := normals[f].length()
		sum_c[r] = sum_c.get(r, Vector3.ZERO) + centres[f] * w
		sum_w[r] = sum_w.get(r, 0.0) + w
		sum_n[r] = sum_n.get(r, Vector3.ZERO) + normals[f]
	var out: Array[Transform3D] = []
	for r in sum_c:
		var dir: Vector3 = (sum_n[r] as Vector3).normalized()
		if dir == Vector3.ZERO or sum_w[r] <= 0.0:
			continue
		var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
		out.append(Transform3D(Basis.looking_at(dir, up), sum_c[r] / sum_w[r]))
	return out


static func _root(parent: Array[int], i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


static func _union(parent: Array[int], a: int, b: int) -> void:
	parent[_root(parent, a)] = _root(parent, b)


# ─── Shield Mesh Creation ────────────────────────────────────────────────────

func _create_shield_mesh(ship: Ship, ship_visual: Node3D,
		shield_hit_effect_id: String, mass: float) -> void:
	var shader: Shader = load("res://assets/shaders/shield_ripple.gdshader")
	if shader == null:
		push_warning("ShipFactory: shield_ripple.gdshader not found — skipping shield mesh")
		return

	# Radius heuristic from mass (GameplayBalance shield_radius_*; R2: was hardcoded).
	var bal: GameplayBalance = preload("res://core/resources/default_balance.tres")
	var radius: float = maxf(bal.shield_radius_min,
		pow(mass / bal.shield_radius_mass_ref, bal.shield_radius_exponent) * bal.shield_radius_scale)

	const _SHIELD_MESH_SCENE := preload("res://gameplay/entities/ShieldMesh.tscn")
	var shield_mesh := _SHIELD_MESH_SCENE.instantiate() as ShieldMesh
	shield_mesh.setup(radius, shader, shield_hit_effect_id)
	shield_mesh.name = "ShieldMesh"

	ship_visual.add_child(shield_mesh)
	ship.shield_mesh = shield_mesh
