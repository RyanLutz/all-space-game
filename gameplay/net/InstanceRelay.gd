extends RefCounted
class_name InstanceRelay

## Client mirror (core_spec.md §5.1, system-instance_isolation.md §3): re-emits the
## I+M signals of the shown instance's LocationEventBus on GameEventBus with the
## same names and arguments. Client systems (HUD, EffectsService, Radar, camera)
## only ever listen to GameEventBus. From P5 the source is the server event stream.

## Mirrored signals: [I+M] and [I+M owner] in SIGNAL_CATALOG.md (single player:
## the local player owns every fleet, so owner-only signals are mirrored too).
const MIRRORED: Array[StringName] = [
	&"projectile_hit", &"missile_detonated", &"ship_destroyed", &"weapon_fired",
	&"hardpoint_state_changed", &"hardpoint_destroyed", &"shield_hit", &"effect_requested",
	&"ship_spawned", &"shield_depleted", &"hull_critical", &"explosion_triggered",
	&"ship_damaged", &"warp_state_changed", &"warp_interrupted", &"escort_queue_changed",
	&"escort_stance_changed", &"dock_complete", &"loadout_changed", &"location_boundary_warning",
	&"ship_hull_changed", &"ship_shield_changed", &"ship_power_changed",
	&"navigation_order_completed",
]

static var _bus: LocationEventBus = null
static var _links: Array = []   # [signal name, Callable]


## Mirror `bus` (the shown instance). Disconnects the previous bus first.
static func show(bus: LocationEventBus) -> void:
	if bus == _bus and is_instance_valid(_bus):
		return
	if _bus != null and is_instance_valid(_bus):
		for l: Array in _links:
			if _bus.is_connected(l[0], l[1]):
				_bus.disconnect(l[0], l[1])
	_links.clear()
	_bus = bus
	if bus == null:
		return
	var gb: Node = (Engine.get_main_loop() as SceneTree).root.get_node("GameEventBus")
	for sig in MIRRORED:
		var fwd := func(...args: Array) -> void: gb.emit_signal.callv([sig] + args)
		bus.connect(sig, fwd)
		_links.append([sig, fwd])
	# Ships that spawned while this instance was not shown.
	for ship in bus.registry.query(&"ship"):
		gb.ship_spawned.emit(ship)

