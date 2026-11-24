extends Node
class_name LocationEventBus

## Instance-scoped signals, one bus per location instance (core_spec.md §5.1,
## system-instance_isolation.md §3). Signal block = SIGNAL_CATALOG.md Block B.
## Systems inside an instance use LocationEventBus.of(self). The bus also routes
## G→I requests from GameEventBus to its own ships (RequestRouter from P5).

const META := &"location_event_bus"

## Registry of the instance this bus belongs to (set by install_services).
var registry: EntityRegistry = null

# ─── Combat ────────────────────────────────────────────────────────────────────
signal projectile_hit(position: Vector3, normal: Vector3, surface_type: String)   # [I+M]
signal projectile_impact(position: Vector3, weapon_id: String, owner_id: int, target: Node) # [I]
signal missile_detonated(position: Vector3, explosion_id: String)                 # [I+M]
signal ship_destroyed(ship: Node, position: Vector3, faction: String)             # [I+M]
signal weapon_fired(ship: Node, weapon_id: String, position: Vector3)             # [I+M]
signal hardpoint_state_changed(ship: Node, hardpoint_id: String, new_state: String) # [I+M]
signal hardpoint_destroyed(ship: Node, hardpoint_id: String)                      # [I+M]
signal shield_hit(ship: Node3D, hit_position_local: Vector3)                      # [I+M]
signal effect_requested(effect_id: String, position: Vector3, params: Dictionary) # [I+M]
signal explosion_triggered(position: Vector3, radius: float, intensity: float)    # [I+M]

# ─── Requests ──────────────────────────────────────────────────────────────────
signal request_spawn_dumb(position: Vector3, velocity: Vector3, lifetime: float,
                          weapon_id: String, owner_id: int)                       # [I]
signal request_fire_hitscan(origin: Vector3, direction: Vector3, range_val: float,
                            weapon_id: String, owner_id: int, hardpoint_id: String) # [I]
signal hitscan_resolved(origin: Vector3, end: Vector3, hit: bool,
                        weapon_id: String, owner_id: int, hardpoint_id: String)   # [I]
signal request_spawn_guided(position: Vector3, velocity: Vector3,
                            guidance_mode: String, weapon_data: Dictionary,
                            owner_id: int)                                        # [I]

# ─── Ship State ────────────────────────────────────────────────────────────────
signal ship_spawned(ship: Node)                                                   # [I+M]
signal shield_depleted(ship: Node)                                                # [I+M]
signal hull_critical(ship: Node, percent: float)                                  # [I+M]
signal ship_hull_changed(ship: Node, hull_hp: float, hull_max: float)             # [I+M] on change only
signal ship_shield_changed(ship: Node, shield_hp: float, shield_max: float)       # [I+M] on change only
signal ship_power_changed(ship: Node, power_current: float, power_capacity: float) # [I+M] on change only
signal ship_damaged(victim: Node, attacker: Node, amount: float)                  # [I+M]

# ─── AI ────────────────────────────────────────────────────────────────────────
signal ai_state_changed(ship_id: int, old_state: String, new_state: String)       # [I]
signal ai_target_acquired(ship_id: int, target_id: int)                           # [I]
signal ai_target_lost(ship_id: int)                                               # [I]

# ─── Tactical orders (re-emitted here by the bus's request routing; ownership check P5) ─
signal request_tactical_move(ship_ids: Array, destination: Vector3, queue_mode: String)
signal request_tactical_attack(ship_ids: Array, target_id: int, queue_mode: String)
signal request_tactical_mine(ship_ids: Array, asteroid_id: int, queue_mode: String)
signal request_tactical_dock(ship_ids: Array, station_id: int)
signal request_tactical_stop(ship_ids: Array)
signal request_tactical_set_stance(ship_id: int, stance: int)
signal request_tactical_set_escort_stance(stance: int)
signal request_tactical_add_to_escort(ship_id: int)
signal request_tactical_remove_from_escort(ship_id: int)

# ─── Escort & Formation ────────────────────────────────────────────────────────
signal escort_queue_changed(ship_ids: Array)                                      # [I+M owner]
signal escort_stance_changed(stance: int)                                         # [I+M owner]
signal request_formation_destination(ship_id: int, destination: Vector3)          # routed [G→I]
signal navigation_order_completed(ship_id: int)                                   # [I+M]

# ─── Warp drive ────────────────────────────────────────────────────────────────
signal warp_state_changed(ship: Node, old_state: String, new_state: String)       # [I+M]
signal warp_interrupted(ship: Node, reason: String)                               # [I+M]

# ─── Location ──────────────────────────────────────────────────────────────────
signal location_boundary_warning(ship: Node, distance_outside: float)             # [I+M owner]

# ─── Station (reserved) ────────────────────────────────────────────────────────
signal dock_requested(ship: Node, station: Node)                                  # [I]
signal dock_complete(ship: Node, station: Node)                                   # [I+M owner]
signal undock_requested(ship: Node)                                               # [I]
signal loadout_changed(ship: Node, slot_id: String, item_id: String)              # [I+M owner]


## The bus of the instance that holds `context`. With no instance root above it,
## the current scene is the instance (single-scene test scenes): its services are
## installed on first use and shown through InstanceRelay.
static func of(context: Node) -> LocationEventBus:
	var n: Node = context
	while n != null:
		if n.has_meta(META):
			return n.get_meta(META)
		n = n.get_parent()
	var root: Node = context.get_tree().current_scene if context.is_inside_tree() else null
	if root == null:
		push_error("LocationEventBus.of(): no instance root for %s" % context)
		return null
	if root.has_meta(META):
		return root.get_meta(META)   # context lives outside the instance (autoloads)
	var bus := LocationInstance.install_services(root, EntityRegistry.of(root), 0.0)
	InstanceRelay.show(bus)
	return bus


func _ready() -> void:
	# G→I routing: re-emit requests that name ships held by this instance.
	var gb: Node = get_node("/root/GameEventBus")
	gb.request_tactical_move.connect(func(ids: Array, dest: Vector3, mode: String) -> void:
		var mine := _mine(ids)
		if not mine.is_empty(): request_tactical_move.emit(mine, dest, mode))
	gb.request_tactical_attack.connect(func(ids: Array, target_id: int, mode: String) -> void:
		var mine := _mine(ids)
		if not mine.is_empty(): request_tactical_attack.emit(mine, target_id, mode))
	gb.request_tactical_mine.connect(func(ids: Array, asteroid_id: int, mode: String) -> void:
		var mine := _mine(ids)
		if not mine.is_empty(): request_tactical_mine.emit(mine, asteroid_id, mode))
	gb.request_tactical_dock.connect(func(ids: Array, station_id: int) -> void:
		var mine := _mine(ids)
		if not mine.is_empty(): request_tactical_dock.emit(mine, station_id))
	gb.request_tactical_stop.connect(func(ids: Array) -> void:
		var mine := _mine(ids)
		if not mine.is_empty(): request_tactical_stop.emit(mine))
	gb.request_formation_destination.connect(func(ship_id: int, dest: Vector3) -> void:
		if registry.get_entity(ship_id) != null: request_formation_destination.emit(ship_id, dest))


func _mine(ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		if registry.get_entity(int(id)) != null:
			out.append(id)
	return out
