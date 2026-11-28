extends RefCounted
class_name InstanceRelay

## Client mirror (core_spec.md §5.1, system-netcode.md §5.1.1). From P5 its source is
## the server event stream: SnapshotServer forwards the I+M signals of the instance the
## peer is in, with node arguments as net_id, and receive() re-emits them on
## GameEventBus with the same names and arguments. Client systems only ever listen to
## GameEventBus.

## Mirrored signals: [I+M] and [I+M owner] in SIGNAL_CATALOG.md.
const MIRRORED: Array[StringName] = [
	&"projectile_hit", &"missile_detonated", &"ship_destroyed", &"weapon_fired",
	&"hardpoint_state_changed", &"hardpoint_destroyed", &"shield_hit", &"effect_requested",
	&"ship_spawned", &"shield_depleted", &"hull_critical", &"explosion_triggered",
	&"ship_damaged", &"warp_state_changed", &"warp_interrupted", &"warp_charge_started",
	&"warp_forming_changed",	&"dock_complete", &"loadout_changed", &"location_boundary_warning",
	&"group_path_changed",
]
## Sent only to the owner of the ship in the first argument.
const OWNER_ONLY: Array[StringName] = [&"dock_complete", &"loadout_changed", &"location_boundary_warning",
	&"group_path_changed"]

## Raw net_ids of the node arguments of the event being re-emitted (0 = none).
## Lets a listener identify a ship that is already gone (ship_destroyed).
static var event_net_ids: Array = []


## Server side: node arguments → net_id. Returns [args, node_mask].
static func encode(args: Array) -> Array:
	var out := args.duplicate()
	var mask := 0
	for i in out.size():
		if out[i] is Object:
			out[i] = EntityRegistry.id_of(out[i])
			mask |= 1 << i
	return [out, mask]


## Client side: resolve net_ids in the shown instance and re-emit on GameEventBus.
static func receive(sig: StringName, args: Array, mask: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var scene := tree.current_scene
	if scene == null or not scene.has_meta(EntityRegistry.INSTANCE_META):
		return   # nothing shown yet
	var reg: EntityRegistry = scene.get_meta(EntityRegistry.INSTANCE_META)
	var out := args.duplicate()
	var ids: Array = []
	for i in out.size():
		if mask & (1 << i):
			ids.append(out[i])
			out[i] = reg.get_entity(int(out[i])) if int(out[i]) != 0 else null
	if mask & 1 and out[0] == null and sig != &"ship_destroyed":
		return   # the subject is gone
	for v in out:
		if v is Node and not (v as Node).is_inside_tree():
			# A replica built this frame enters the tree deferred (P6): emit after it.
			InstanceRelay.receive.call_deferred(sig, args, mask)
			return
	event_net_ids = ids
	tree.root.get_node("GameEventBus").emit_signal.callv([sig] + out)
	event_net_ids = []
