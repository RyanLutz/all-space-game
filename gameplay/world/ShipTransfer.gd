class_name ShipTransfer
extends RefCounted

## ShipTransferRecord helpers (system-warp_transition.md §5, system-docking.md §3.5), shared by the
## warp transfer (LocationManager) and docking (DockingService). The record is a Dictionary.
## No code here writes position, rotation or velocity of a ship by hand: `rebuild` only passes the
## spawn state to ShipFactory.spawn_ship (physics spec §2.1, spawn state).


## Record of `ship`. `offset` = the ship's position relative to `lead`, in the lead's local frame
## (formation on arrival). "node" is the ship itself: the caller frees it and erases the key.
static func capture(ship: Ship, lead: Ship) -> Dictionary:
	var heat := {}
	for hp in ship.find_children("*", "HardpointComponent", true, false):
		heat[hp.hardpoint_id] = hp.heat_current
	var ai := ship.get_node_or_null("AIController") as AIController
	return {
		"node": ship,
		"net_id": ship.net_id,
		"is_player": ship.is_player,
		"owner_peer": ship.owner_peer,
		"class_id": ship.class_id,
		"variant_id": ship.variant_id,
		"faction": ship.faction,
		"hull": ship.hull_hp,
		"shield": ship.shield_hp,
		"power": ship.power_current,
		"heat": heat,
		"loadout": _loadout_of(ship),
		"ai_profile": ai.profile.id if ai and ai.profile and ai.profile.id != "" else "default",
		"fleet": ship.is_in_group("player_fleet"),
		"enemy": ship.is_in_group("enemies"),
		"offset": lead.basis.inverse() * (ship.position - lead.position),
	}


static func _loadout_of(ship: Ship) -> Dictionary:
	var owner := Session.record_of_ship(ship.net_id) if ship.is_player else null
	return owner.loadout if owner else {}


## A new ship from record `r` under `parent`, with the same net_id, at `pos` with heading `yaw` and
## `velocity` (spawn state). Hull, shield, power, groups and heat are restored. Null when the
## factory refuses the class.
static func rebuild(factory: ShipFactory, r: Dictionary, parent: Node, pos: Vector3, yaw: float,
		velocity: Vector3) -> Ship:
	var ship := factory.spawn_ship(r["class_id"], r["variant_id"], pos, r["faction"],
		r["is_player"], r["loadout"], r["ai_profile"], parent, r["net_id"], false,
		yaw, velocity) as Ship
	if ship == null:
		return null
	ship.owner_peer = r["owner_peer"]
	ship.hull_hp = r["hull"]
	ship.shield_hp = r["shield"]
	ship.power_current = r["power"]
	if r["enemy"]:
		ship.add_to_group("enemies")
	if r["fleet"]:
		ship.add_to_group("player_fleet")
	ship.ready.connect(restore_heat.bind(ship, r["heat"]), CONNECT_ONE_SHOT)
	return ship


static func restore_heat(ship: Ship, heat: Dictionary) -> void:
	for hp in ship.find_children("*", "HardpointComponent", true, false):
		hp.heat_current = float(heat.get(hp.hardpoint_id, 0.0))
