extends Node
class_name LocationEventBus

## Instance-scoped signals, one bus per location instance (core_spec.md §5.1,
## system-instance_isolation.md §3). Signal block = SIGNAL_CATALOG.md Block B.
## Systems inside an instance use LocationEventBus.of(self). Requests reach it only
## through RequestRouter (ownership check, P5).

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
signal ship_hull_changed(ship: Node, hull_hp: float, hull_max: float)             # [I] on change only (P5: HUD polls)
signal ship_shield_changed(ship: Node, shield_hp: float, shield_max: float)       # [I] on change only (P5: HUD polls)
signal ship_power_changed(ship: Node, power_current: float, power_capacity: float) # [I] on change only (P5: HUD polls)
signal ship_damaged(victim: Node, attacker: Node, amount: float)                  # [I+M]

# ─── AI ────────────────────────────────────────────────────────────────────────
signal ai_state_changed(ship_id: int, old_state: String, new_state: String)       # [I]
signal ai_target_acquired(ship_id: int, target_id: int)                           # [I]
signal ai_target_lost(ship_id: int)                                               # [I]

# ─── Tactical orders (emitted here by RequestRouter after the ownership check, P5) ─
signal request_tactical_move(ship_ids: Array, destination: Vector3, queue_mode: String)
signal request_tactical_attack(ship_ids: Array, target_id: int, queue_mode: String)
signal request_tactical_mine(ship_ids: Array, asteroid_id: int, queue_mode: String)
signal request_tactical_dock(ship_ids: Array, station_id: int)
signal request_tactical_stop(ship_ids: Array)
signal ship_stance_changed(ship_id: int, stance: int)                             # [I] P5; owner's StanceController → AIController

# ─── Formation ─────────────────────────────────────────────────────────────────
signal request_formation_destination(ship_id: int, destination: Vector3, facing: Vector3)  # [I] P5; FormationController (facing ZERO); WarpFormUp (travel heading)
signal navigation_order_completed(ship_id: int)                                   # [I] P5; heard by the server fleet layer
signal request_group_move(group_id: int, ship_ids: Array, offsets: Array, speed: float)  # [I] F4; server GroupMove after request_tactical_move (ship_ids[0] = leader) → AIPilot
signal group_path_changed(ship: Node, path: Array)                               # [I+M owner] F4; group leader's remaining waypoints, empty = order ended

# ─── Warp drive ────────────────────────────────────────────────────────────────
signal warp_state_changed(ship: Node, old_state: String, new_state: String)       # [I+M]
signal warp_interrupted(ship: Node, reason: String)                               # [I+M]
signal warp_charge_started(ship: Node, charge_time: float, jump: bool)            # [I+M] Q5
signal warp_forming_changed(ship: Node, forming: bool)                           # [I+M] pre-merge; forming up before a warp

# ─── Location ──────────────────────────────────────────────────────────────────
signal location_boundary_warning(ship: Node, distance_outside: float)             # [I+M owner]

# ─── Station (reserved) ────────────────────────────────────────────────────────
signal dock_requested(ship: Node, station: Node)                                  # [I]
signal dock_complete(ship: Node, station: Node)                                   # [I+M owner]
signal undock_requested(ship: Node)                                               # [I]
signal loadout_changed(ship: Node, slot_id: String, item_id: String)              # [I+M owner]


## The bus of the instance that holds `context`. With no instance root above it,
## the current scene is the instance (single-scene test scenes): its services are
## installed on first use.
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
	return LocationInstance.install_services(root, EntityRegistry.of(root), 0.0)


func _ready() -> void:
	# Server systems outside instances (Session, RequestRouter, SnapshotServer) connect
	# here (system-netcode.md §3.1). G→I request routing moved to RequestRouter (P5).
	get_node("/root/GameEventBus").instance_bus_ready.emit(self)
