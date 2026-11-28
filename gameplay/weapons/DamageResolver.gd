extends Node
class_name DamageResolver

## One per location instance (system-instance_isolation.md §5). Sole subscriber to its
## instance bus's `projectile_impact`; turns weapon hits into `apply_damage()` calls.

var _event_bus: Node = null
var _content_registry: Node = null

func _ready() -> void:
	_event_bus = LocationEventBus.of(self)
	_content_registry = ContentRegistry
	if _event_bus:
		_event_bus.projectile_impact.connect(_on_projectile_impact)

func _on_projectile_impact(position: Vector3, weapon_id: String, owner_id: int, target: Node) -> void:
	PerformanceMonitor.begin("HitDetection.component_resolve")
	_resolve(position, weapon_id, owner_id, target)
	PerformanceMonitor.end("HitDetection.component_resolve")


func _resolve(position: Vector3, weapon_id: String, owner_id: int, target: Node) -> void:
	# A target already queued for deletion died earlier this frame. Skip it so
	# extra impacts in the same frame cannot emit ship_destroyed again.
	if target == null or not is_instance_valid(target) or target.is_queued_for_deletion():
		return

	# 1. Resolve weapon data (typed resource — get_weapon returns WeaponDefinition or null)
	var weapon_data: WeaponDefinition = null
	if _content_registry and _content_registry.has_method("get_weapon"):
		weapon_data = _content_registry.get_weapon(weapon_id)
	if weapon_data == null:
		return

	var stats: Dictionary = weapon_data.stats
	var raw_damage: float = float(stats.get("damage", 0.0))
	# Beams hit once per physics tick: damage per hit = damage_per_second × tick (D-3).
	if raw_damage == 0.0 and stats.has("damage_per_second"):
		raw_damage = float(stats.get("damage_per_second", 0.0)) * get_physics_process_delta_time()

	var component_ratio: float = float(stats.get("component_damage_ratio", 0.1))
	var archetype: String = weapon_data.archetype

	# 2. Determine hit region (query hardpoint at position)
	var hardpoint = _query_hardpoint_at_position(target, position)

	# 3. Damage type multipliers — data/damage_types/<type>.tres (weapons spec §11).
	# Missile archetypes share one damage type, same mapping as ProjectileManager.
	var damage_type_id: String = "missile" if archetype.begins_with("missile") else archetype
	var damage_type: DamageTypeData = _content_registry.get_damage_type(damage_type_id) if _content_registry else null
	var vs_shields: float = damage_type.vs_shields if damage_type else 1.0
	var vs_hull: float = damage_type.vs_hull if damage_type else 1.0

	# 4. Shield absorption
	var shield_hp: float = 0.0
	if target.has_method("get_shield"):
		shield_hp = target.get_shield()
	elif "shield_hp" in target:
		shield_hp = target.shield_hp

	var shield_absorbed: float = 0.0
	var remaining_damage: float = raw_damage

	# No bleed-through (N-01): the hull takes only the raw damage the shield could not absorb.
	if shield_hp > 0.0 and vs_shields > 0.0:
		shield_absorbed = minf(raw_damage * vs_shields, shield_hp)
		remaining_damage = maxf(0.0, raw_damage - shield_absorbed / vs_shields)

		# Update target shield
		var new_shield_hp: float = maxf(0.0, shield_hp - shield_absorbed)
		if target.has_method("set_shield"):
			target.set_shield(new_shield_hp)
		elif "shield_hp" in target:
			target.shield_hp = new_shield_hp

		# Any hit, shield or hull, resets the shield regen delay (weapons spec §7, D-2).
		if "time_since_last_hit" in target:
			target.time_since_last_hit = 0.0

		# Emit shield hit for VFX
		if _event_bus and target is Node3D:
			_event_bus.shield_hit.emit(target as Node3D, (target as Node3D).to_local(position))

		# Emit shield depleted if shield reached zero
		if new_shield_hp <= 0.0 and _event_bus:
			_event_bus.shield_depleted.emit(target)

	# 5. Hull damage multiplier
	var hull_damage: float = remaining_damage * vs_hull

	# 6. Component split
	var hardpoint_damage: float = 0.0
	if hardpoint != null and component_ratio > 0.0:
		hardpoint_damage = hull_damage * component_ratio
		hull_damage = hull_damage * (1.0 - component_ratio)

	# 7-8. Apply damage
	# owner_id is the attacker's net_id (system-instance_isolation.md §4).
	var attacker_node: Node = EntityRegistry.of(target).get_entity(owner_id) if owner_id > 0 else null

	if hull_damage > 0.0 and target.has_method("apply_damage"):
		target.apply_damage(hull_damage, owner_id)
	# F5: shield hits count as damage taken too (warp interrupt sum, combat lock, stance, hit flash).
	var taken := shield_absorbed + hull_damage
	if taken > 0.0 and _event_bus:
		_event_bus.ship_damaged.emit(target, attacker_node, taken)

	if hardpoint != null and hardpoint_damage > 0.0:
		if hardpoint.has_method("apply_damage"):
			hardpoint.apply_damage(hardpoint_damage)

	# 9. Hardpoint state check
	if hardpoint != null and hardpoint.has_method("get_hp_current"):
		if hardpoint.get_hp_current() <= 0.0:
			var hp_id: String = hardpoint.hardpoint_id if "hardpoint_id" in hardpoint else ""
			if _event_bus:
				_event_bus.hardpoint_destroyed.emit(target, hp_id)

	# 10. Ship destruction check
	if not is_instance_valid(target):
		return

	var target_hull: float = 999.0
	if target.has_method("get_hull"):
		target_hull = target.get_hull()
	elif "hull_hp" in target:
		target_hull = target.hull_hp

	if target_hull <= 0.0:
		var faction: String = "unknown"
		if "faction" in target:
			faction = target.faction
		if _event_bus:
			_event_bus.ship_destroyed.emit(target, target.global_position if target is Node3D else position, faction)

func _query_hardpoint_at_position(target: Node, _position: Vector3) -> Node:
	# For MVP: if target has a HardpointComponent as child, return it
	# Future: raycast or spatial query to determine which hardpoint was hit
	if target == null:
		return null
	for child in target.get_children():
		if child is HardpointComponent:
			return child
	return null
