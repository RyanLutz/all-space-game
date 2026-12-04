extends Node
class_name PlayerRecord

## One peer's server-side state (system-netcode.md §3.1): identity and loadout,
## controlled and owned ships, the instance the peer is in, and the per-player
## fleet data (N-14) as children: EscortQueue, StanceController, FormationController.

const _STANCE := preload("res://gameplay/fleet_command/StanceController.gd")

var peer_id: int = 0
var display_name: String = ""
var ship_class: String = ""
var ship_variant: String = ""
var faction: String = ""
## Same schema as ShipDefinition.default_loadout. Empty → ShipFactory default.
var loadout: Dictionary = {}

var controlled_id: int = 0
var owned: Dictionary = {}                 # net_id → true
var bus: LocationEventBus = null           # instance the peer is in
var pilot: bool = false                    # latest command was built in Pilot mode
## Forming up before a warp (system-warp_transition.md §2.5): travel heading, ZERO = none.
## Session aims the controlled ship along it (neutral command); FormationController pauses.
var warp_heading: Vector3 = Vector3.ZERO
## Thrust Session applies while warp_heading is set: +1 departure burn, < 0 arrival brake (§2.5, §5).
var warp_thrust: float = 0.0
## Station key while the controlled ship is stored in a station (system-docking.md §3.6).
## Set and cleared only by DockingService. RequestRouter refuses a warp while it is set.
var docked_at: String = ""

var escort: EscortQueue
var stance: Node                           # StanceController.gd
var formation: FormationController

var _controlled: Ship = null


## New game identity from the world_config orchestrator block.
func setup(peer: int, cfg: Dictionary) -> void:
	peer_id = peer
	name = "Player%d" % peer
	display_name = "Player %d" % peer
	ship_class = cfg.get("player_ship_class", "axum-fighter-1")
	ship_variant = cfg.get("player_ship_variant", "axum_fighter_patrol")
	faction = cfg.get("player_faction", "independent")
	loadout = cfg.get("player_starting_loadout", {}).duplicate(true)

	escort = EscortQueue.new()
	escort.name = "EscortQueue"
	add_child(escort)
	stance = _STANCE.new()
	stance.name = "StanceController"
	add_child(stance)
	formation = FormationController.new()
	formation.name = "FormationController"
	formation.record = self
	add_child(formation)

	escort.queue_changed.connect(func(ids: Array) -> void:
		stance.on_queue_changed(ids)
		Session.to_peer(peer_id, Session.client_emit, [&"escort_queue_changed", [ids]], true, 4 + 4 * ids.size()))
	escort.stance_changed.connect(func(s: int) -> void:
		stance.on_escort_stance_changed(s)
		Session.to_peer(peer_id, Session.client_emit, [&"escort_stance_changed", [s]], true, 1))


func owns(ship_id: int) -> bool:
	return owned.has(ship_id)


func controlled_ship() -> Ship:
	return _controlled if is_instance_valid(_controlled) else null


func set_controlled(ship: Ship) -> void:
	_controlled = ship
	controlled_id = ship.net_id
	ship.tree_exiting.connect(func() -> void:
		if _controlled == ship:
			_controlled = null
			Session.to_peer(peer_id, PlayerState.client_set_controlled, [0], true, 4), CONNECT_ONE_SHOT)


# ─── Events from every instance (through Session) ─────────────────────────────

func on_ship_spawned(ship: Node) -> void:
	stance.on_ship_spawned(ship)


func on_ship_destroyed(ship_id: int) -> void:
	escort.on_ship_destroyed(ship_id)
	stance.on_ship_destroyed(ship_id)
	owned.erase(ship_id)


func on_ship_damaged(victim: Node, attacker: Node) -> void:
	stance.on_ship_damaged(victim, attacker)


func on_order_completed(ship_id: int) -> void:
	escort.on_order_completed(ship_id)


## Every order the router emits (client or server origin).
func note_order(sig: StringName, ids: Array) -> void:
	escort.note_order(sig, ids)
