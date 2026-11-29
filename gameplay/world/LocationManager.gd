extends Node3D
class_name LocationManager

## Server: location instance lifecycle and warp transfers
## (system-locations.md §3, §5.4; system-warp_transition.md §2–§6). Every instance a
## peer is in runs (P6, Option A).
## Each instance has its own World3D (system-locations.md §3.1); the shown one is
## rendered by pointing the root viewport's world at it. The server tells each peer
## which location to show (client_enter). On a remote client this node only builds
## the replica instance and its replicas (system-netcode.md §5.3).

var _cfg: LocationsConfig
var _warp_cfg: WarpConfig
var _start_system: StringName = &"sol_start"
var _start_location: StringName = &""   # resolved new-game location (_resolve_start)

var _instances: Dictionary = {}       # StringName id → LocationInstance
var _shown: LocationInstance = null
var _factory: ShipFactory = null
var _pending: Dictionary = {}         # net_id → [StringName target location id, peer_id, WarpFormUp]
var _arrivals: Dictionary = {}        # lead net_id → WarpFormUp (arrival brake, system-warp_transition.md §5)
var _last_combat: Dictionary = {}     # net_id → msec of last damage taken or dealt
var _report_t: float = 0.0
var _perf: Node
var _boot_world: World3D = null   # the root's original world, kept referenced
var _occupied: Dictionary = {}    # LocationInstance → true (had a peer at the last check)
var _world_cfg: WorldConfig
## In-system transits (Q4, system-warp_transition.md §2.1): owner peer → { transit: WarpTransit,
## records: Array of ShipTransferRecord }. Arrival when transit.now() passes end_time().
var _transits: Dictionary = {}
## Client: fire events waiting for render time, [local due ms, signal, args, hardpoint index] (Q7).
var _fire_queue: Array = []
const _BALANCE = preload("res://core/resources/default_balance.tres")


func _ready() -> void:
	_perf = PerformanceMonitor
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	_world_cfg = world_cfg
	_cfg = LocationDirectory.config()
	_warp_cfg = world_cfg.warp
	_start_system = StringName(world_cfg.orchestrator.get("starting_system_id", "sol_start"))

	_factory = ShipFactory.new()
	_factory.name = "ShipFactory"
	add_child(_factory)

	if Session.is_client():
		return   # remote client: the server sends client_enter / client_spawn
	_start_location = _resolve_start(StringName(world_cfg.orchestrator.get("start_location_id", "")))

	# Warp requests arrive from RequestRouter after its ownership check (P5).
	GameEventBus.warp_requested.connect(_on_warp_requested)
	GameEventBus.warp_retarget_requested.connect(_on_warp_retarget_requested)
	GameEventBus.peer_joined.connect(_on_peer_joined)

	_start.call_deferred()


## world_config `start_location_id` if it exists, else the arrival location of the
## starting system (system-locations.md §3.1).
func _resolve_start(id: StringName) -> StringName:
	if id != &"" and LocationDirectory.get_definition(id) != null:
		return id
	if id != &"":
		push_warning("[LocationManager] Start location '%s' not found; using arrival." % id)
	return LocationDirectory.arrival_of(_start_system)


## New game: the player appears at the start location, at its first entry point.
func _start() -> void:
	var inst := _activate(_start_location)
	if inst == null:
		push_error("[LocationManager] Start location '%s' does not exist." % _start_location)
		return
	var rec := Session.local_record()   # new game: the local peer's identity
	if rec == null:   # dedicated server (P7): no local player; peers spawn on join
		print("[LocationManager] Dedicated server: %s ready, waiting for players" % inst.definition.id)
		return
	var entry := _pick_entry(inst.definition, Vector3.ZERO)
	var ship := _factory.spawn_ship(rec.ship_class, rec.ship_variant,
		_scatter(inst, entry), rec.faction, true, rec.loadout,
		"default", inst, 0, false, deg_to_rad(float(entry.get("heading_deg", 0.0))))
	if ship:
		ship.owner_peer = rec.peer_id
	inst.set_state(LocationInstance.State.ACTIVE)
	print("[LocationManager] New game at %s" % inst.definition.id)
	if ship:
		_spawn_starting_escorts(ship, rec, inst)


## New game: the escorts from world_config `player_starting_escorts` appear in
## formation behind the player ship and join its escort queue. They spawn with the player's
## heading (spawn placement, R2); nothing turns them after.
func _spawn_starting_escorts(player: Ship, rec: PlayerRecord, inst: LocationInstance) -> void:
	var ids: Array[int] = []
	var yaw := player.rotation.y
	for e: Dictionary in _world_cfg.orchestrator.get("player_starting_escorts", []):
		var o: Array = e.get("offset", [0.0, 0.0])
		var pos := player.position + Vector3(float(o[0]), 0.0, float(o[1])).rotated(Vector3.UP, yaw)
		var w := _factory.spawn_ship(String(e.get("ship_class", rec.ship_class)),
			String(e.get("variant", rec.ship_variant)), pos, rec.faction, false, {},
			String(e.get("ai_profile", "fleet_default")), inst, 0, false, yaw) as Ship
		if w == null:
			continue
		w.owner_peer = rec.peer_id
		w.add_to_group("player_fleet")
		ids.append(w.net_id)
	# Ships enter the tree and register on the next frames (deferred add).
	await get_tree().process_frame
	await get_tree().process_frame
	for id in ids:
		rec.escort.add(id)   # server side: straight to the record, not the client request (A-5)


## A remote peer joined (P6): its ship appears in the host's current location, at the
## entry point nearest the host ship (system-netcode.md §3.1.1).
func _on_peer_joined(peer_id: int) -> void:
	var rec: PlayerRecord = Session.records.get(peer_id)
	var host := Session.local_record()
	var host_ship := host.controlled_ship() if host else null
	var inst := host_ship.get_parent() as LocationInstance if host_ship else null
	if inst == null:
		inst = _activate(_start_location)
	if rec == null or inst == null:
		return
	var entry := _pick_entry(inst.definition, host_ship.position if host_ship else Vector3.ZERO)
	var ship := _factory.spawn_ship(rec.ship_class, rec.ship_variant, _scatter(inst, entry),
		rec.faction, true, rec.loadout, "default", inst, 0, false,
		deg_to_rad(float(entry.get("heading_deg", 0.0))))
	if ship:
		ship.owner_peer = peer_id
	inst.set_state(LocationInstance.State.ACTIVE)
	print("[LocationManager] Peer %d spawned at %s" % [peer_id, inst.definition.id])
	for t: Dictionary in _transits.values():   # fleets already in transit (map markers)
		Session.to_peer(peer_id, Session.client_emit,
			[&"warp_transit_changed", [(t.transit as WarpTransit).to_dict()]], true, 256)


# ─── Lifecycle ───────────────────────────────────────────────────────────────

## Returns the instance for `id`, creating it (SLEEPING, spawn tables run) if DORMANT.
func _activate(id: StringName) -> LocationInstance:
	if _instances.has(id):
		return _instances[id]
	var def := LocationDirectory.get_definition(id)
	if def == null:
		return null
	_perf.begin("LocationManager.activate")
	var inst := LocationInstance.create(self, def, _cfg)
	# Server listens on every instance's own bus (system-instance_isolation.md §3).
	inst.bus.warp_state_changed.connect(_on_warp_state_changed)
	inst.bus.ship_damaged.connect(_on_ship_damaged)
	_instances[id] = inst
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(StarField.get_galaxy_seed()) + String(id))
	var max_entities := def.entity_budget_override if def.entity_budget_override > 0 else _cfg.max_physics_entities
	LocationSpawner.run(inst, def.spawn_tables, rng, _factory, max_entities, _cfg.max_active_ships)
	_perf.end("LocationManager.activate")
	_report_counts()
	return inst


## Make `inst` the shown instance on this machine. Its state is the server's business
## (occupancy, _update_occupancy); a replica instance is always active.
func _show(inst: LocationInstance) -> void:
	_shown = inst
	# Client side: render the shown world and mirror its bus (system-instance_isolation.md §2.1, §3).
	# Keep the boot world alive: freeing the world the root viewport just left makes
	# the RenderingServer touch a freed scenario (error, then a crash).
	if _boot_world == null:
		_boot_world = get_tree().root.world_3d
	get_tree().root.world_3d = inst.viewport.world_3d
	# Nodes outside any instance resolve the shown instance (system-locations.md §3.1).
	get_tree().current_scene.set_meta(EntityRegistry.INSTANCE_META, inst.registry)
	get_tree().current_scene.set_meta(LocationEventBus.META, inst.bus)
	_report_counts()
	GameEventBus.shown_location_changed.emit(inst.definition.id)


# ─── Client view (system-netcode.md §3.1.1, §5.3) ─────────────────────────────

## The server names the location this peer shows. The host shows its server instance;
## a remote client builds a replica instance (no spawn tables except stations).
func client_enter(location_id: StringName) -> void:
	if not Session.is_client():
		var own: LocationInstance = _instances.get(location_id)
		if own != null:
			_show(own)
		return
	var def := LocationDirectory.get_definition(location_id)
	if def == null:
		return
	var old := _shown
	var inst := LocationInstance.create(self, def, _cfg, true)
	LocationSpawner.run(inst, def.spawn_tables.filter(func(e: Dictionary) -> bool:
		return String(e.get("type", "")) == "station"), RandomNumberGenerator.new(), null, 0, 0)
	inst.set_state(LocationInstance.State.ACTIVE)
	_instances = { location_id: inst }
	_fire_queue.clear()
	_show(inst)
	if old != null:
		old.viewport.queue_free()
	print("[LocationManager] Client shows %s" % location_id)


func client_spawn(kind: StringName, net_id: int, d: Dictionary) -> void:
	if _shown == null or _shown.registry.get_entity(net_id) != null:
		return
	var pos := Vector3(float(d.get("x", 0.0)), 0.0, float(d.get("z", 0.0)))
	if kind == &"asteroid":
		var a := LocationSpawner.spawn_asteroid(_shown, pos, String(d.get("tier", "medium")), _world_cfg, net_id)
		a.rotation.y = float(d.get("yaw", 0.0))
		return
	var ship := _factory.spawn_ship(String(d.get("class", "")), String(d.get("variant", "")), pos,
		String(d.get("faction", "")), bool(d.get("player", false)), d.get("loadout", {}),
		"default", _shown, net_id, true, float(d.get("yaw", 0.0))) as Ship
	if ship == null:
		return
	ship.owner_peer = int(d.get("owner", 0))
	if d.get("enemy", false):
		ship.add_to_group("enemies")
	if d.get("fleet", false):
		ship.add_to_group("player_fleet")


func client_despawn(net_id: int) -> void:
	Session.client_snapshots.forget(net_id)
	var e := _shown.registry.get_entity(net_id) if _shown else null
	if e != null:
		e.queue_free()


## Fire events (system-netcode.md §5.3): re-emitted on the replica bus for visuals once
## render time reaches the server time of the shot (at most interp_delay_ms later), so
## shots start where the replica is drawn. `hp` = firing hardpoint (muzzle flash) or -1.
func client_fire(sig: StringName, args: Array, server_ms: int, hp: int) -> void:
	if _shown == null or not sig in SnapshotServer.FIRE:
		return
	var wait := clampf(server_ms - Session.client_snapshots.render_time(), 0.0, Session.net.interp_delay_ms)
	_fire_queue.append([Time.get_ticks_msec() + int(wait), sig, args, hp])


func _flush_fire() -> void:
	var now := Time.get_ticks_msec()
	while not _fire_queue.is_empty() and int(_fire_queue[0][0]) <= now:
		var f: Array = _fire_queue.pop_front()
		if _shown == null:
			continue
		_shown.bus.emit_signal.callv([f[1]] + f[2])
		var ship := _shown.registry.get_entity(int(f[2][4])) as Ship if f[3] >= 0 else null
		if ship != null and f[3] < ship.get_hardpoints().size():
			(ship.get_hardpoints()[f[3]] as HardpointComponent).get_weapon().play_muzzle_flash()


# ─── Server lifecycle ────────────────────────────────────────────────────────

## Option A (system-locations.md §5.4): wake an instance when a peer enters it, sleep
## it when its last peer leaves. Instances nobody occupied keep their state (tests).
func _update_occupancy() -> void:
	var now: Dictionary = {}
	for rec: PlayerRecord in Session.records.values():
		if rec.bus != null and is_instance_valid(rec.bus):
			var inst := rec.bus.get_parent() as LocationInstance
			if inst != null:
				now[inst] = true
	for inst: LocationInstance in now:
		if inst.state != LocationInstance.State.ACTIVE:
			inst.set_state(LocationInstance.State.ACTIVE)
			_report_counts()
	for inst in _occupied:
		if not now.has(inst) and is_instance_valid(inst):
			_perf.begin("LocationManager.deactivate")
			(inst as LocationInstance).set_state(LocationInstance.State.SLEEPING)
			_perf.end("LocationManager.deactivate")
			print("[LocationManager] %s sleeps (no player)" % (inst as LocationInstance).definition.id)
			_report_counts()
	_occupied = now


func _process(delta: float) -> void:
	if Session.is_client():
		_flush_fire()
		return
	_update_occupancy()
	_update_forming(delta)
	_update_arrivals()
	for peer in _transits.keys():
		var tr: Dictionary = _transits[peer]
		var w: WarpTransit = tr.transit
		if w.now() >= w.end_time():
			_transits.erase(peer)
			_broadcast(&"warp_transit_ended", [w.net_id], 8)
			var dir: Vector3 = w.legs[-1].dir
			_arrive(tr.records, w.to_id, dir)
	for id in _instances.keys():
		var inst: LocationInstance = _instances[id]
		if inst == _shown or inst.state != LocationInstance.State.SLEEPING or _is_transit_target(id):
			continue
		inst.sleep_elapsed += delta
		if inst.sleep_elapsed >= _cfg.sleep_timeout_sec:
			_perf.begin("LocationManager.deactivate")
			_instances.erase(id)
			inst.viewport.queue_free()
			_perf.end("LocationManager.deactivate")
			print("[LocationManager] Freed sleeping instance %s" % id)
	_report_t += delta
	if _report_t >= _cfg.budget_report_interval_sec:
		_report_t = 0.0
		_report_counts()


func _report_counts() -> void:
	var active := 0
	for inst: LocationInstance in _instances.values():
		if inst.state == LocationInstance.State.ACTIVE:
			active += 1
	_perf.set_count("LocationManager.active_instances", active)
	_perf.set_count("LocationManager.sleeping_instances", _instances.size() - active)
	if _shown != null:
		var ships := _shown.registry.query(&"ship").size()
		_perf.set_count("LocationManager.ship_count", ships)
		_perf.set_count("LocationManager.entity_count", ships + _shown.registry.query(&"asteroid").size())


# ─── Warp requests (system-warp_transition.md §4) ────────────────────────────

func _on_warp_requested(peer_id: int, ship_node: Node, location_id: StringName) -> void:
	var ship := ship_node as Ship
	if ship == null or not (ship.get_parent() is LocationInstance):
		_reject(peer_id, "not_owner")
		return
	var warp := ship.get_node_or_null("WarpDrive") as WarpDrive
	if location_id == &"":
		if warp:
			warp.interrupt("input")
		return
	var reason := _validate(ship, warp, location_id)
	if reason != "":
		_reject(peer_id, reason)
		return
	var here := (ship.get_parent() as LocationInstance).definition
	var target := LocationDirectory.get_definition(location_id)
	if target.system_id == here.system_id:
		warp.begin_charge()
	else:
		warp.begin_charge(_jump_charge_time(here, target), true)   # fold (Q5): distance sets the charge
	# Forming up during the charge (system-warp_transition.md §2.5): the drive holds at full
	# charge until the coming escorts are in their warp slots and aligned, or the timeout.
	var owner := Session.record_of_ship(ship.net_id)
	var ids := _coming_escorts(ship, owner)
	var stop: Array = [ship.net_id]   # the lead's own tactical order ends too
	for id in ids:
		if owner.escort.is_away(id):
			stop.append(id)
	Session.router.emit_server(&"request_tactical_stop", stop, [])
	var fu := WarpFormUp.create(ship, owner, ids, _travel_dir(here, target), _warp_cfg,
		_BALANCE.formation_tick_interval)
	_pending[ship.net_id] = [location_id, peer_id, fu]
	warp.hold = true
	LocationEventBus.of(ship).warp_forming_changed.emit(ship, true)
	print("[LocationManager] %s forming up (%d escorts)" % [ship.display_name, ids.size()])


## Escort-queue ships of the owner within escort_warp_radius of the lead (§5): they warp with it.
func _coming_escorts(ship: Ship, owner: PlayerRecord) -> Array:
	var out: Array = []
	if owner == null:
		return out
	var reg := EntityRegistry.of(ship)
	for eid in owner.escort.get_queue():
		var e := reg.get_entity(eid) as Ship
		if e != null and e != ship and not e.is_queued_for_deletion() \
				and e.position.distance_to(ship.position) <= _warp_cfg.escort_warp_radius:
			out.append(eid)
	return out


## Server, each frame: push the warp slots; once formed up and charged, fly the departure burn,
## then release the hold (§2.5).
func _update_forming(delta: float) -> void:
	for id in _pending.keys():
		var fu: WarpFormUp = _pending[id][2]
		if not is_instance_valid(fu.lead) or fu.lead.is_queued_for_deletion():
			fu.end()
			_pending.erase(id)
			continue
		var warp := fu.lead.get_node_or_null("WarpDrive") as WarpDrive
		if fu.update(delta) and not fu.formed:
			fu.formed = true
			LocationEventBus.of(fu.lead).warp_forming_changed.emit(fu.lead, false)
			print("[LocationManager] %s formed up" % fu.lead.display_name)
		if not warp.hold:
			continue
		if fu.formed and fu.burn_left < 0.0 and warp.get_charge_ratio() >= 1.0:
			fu.burn_left = _warp_cfg.departure_burn_sec
			fu.ahead_sec = _warp_cfg.departure_burn_sec
			if fu.rec:
				fu.rec.warp_thrust = 1.0
		elif fu.burn_left >= 0.0:
			fu.burn_left -= delta
			if fu.burn_left <= 0.0:
				warp.hold = false   # departs next physics frame (IN_TRANSIT)


## Server, each frame: arriving fleets brake to a stop in their slots with thrust (§5).
func _update_arrivals() -> void:
	for id in _arrivals.keys():
		var fu: WarpFormUp = _arrivals[id]
		var lead := fu.lead
		if not is_instance_valid(lead) or lead.is_queued_for_deletion():
			fu.end()
			_arrivals.erase(id)
			continue
		if not lead.is_inside_tree():
			continue   # deferred add
		fu.update(get_process_delta_time())
		var accel := lead.thruster_force / maxf(lead.mass, 0.001)
		if fu.rec:
			fu.rec.warp_thrust = -clampf(lead.linear_velocity.dot(fu.heading)
				/ maxf(accel * _warp_cfg.arrival_brake_response_sec, 0.001), 0.0, 1.0)
		if lead.linear_velocity.length() < _warp_cfg.arrival_stop_speed or fu.timed_out():
			fu.end()
			_arrivals.erase(id)
			print("[LocationManager] %s stopped after arrival" % lead.display_name)


func _validate(ship: Ship, warp: WarpDrive, target_id: StringName) -> String:
	if warp == null or warp.is_warp_active():
		return "busy"
	if Time.get_ticks_msec() - int(_last_combat.get(ship.net_id, -1000000)) < int(_warp_cfg.combat_lock_sec * 1000.0):
		return "combat"
	var target := LocationDirectory.get_definition(target_id)
	if target == null:
		return "unknown_location"
	var here := (ship.get_parent() as LocationInstance).definition
	if target.id == here.id:
		return "same_location"
	if target.system_id != here.system_id:
		var dest := _star_record(target.system_id)
		if target.kind != &"arrival" \
				or _star_record(here.system_id).galaxy_position.distance_to(dest.galaxy_position) > dest.warp_range:
			return "out_of_range"
	var inst: LocationInstance = _instances.get(target_id)
	if inst != null and inst.registry.query(&"ship").size() >= _cfg.max_active_ships:
		return "full"
	return ""


func _reject(peer_id: int, reason: String) -> void:
	print("[LocationManager] Warp rejected: %s" % reason)
	Session.to_peer(peer_id, Session.client_emit, [&"warp_request_rejected", [reason]], true, 16)


func _on_ship_damaged(victim: Node, attacker: Node, _amount: float) -> void:
	var now := Time.get_ticks_msec()
	for n in [victim, attacker]:
		var id := EntityRegistry.id_of(n)
		if id != 0:
			_last_combat[id] = now


func _on_warp_state_changed(ship: Node, old_state: String, new_state: String) -> void:
	var id := EntityRegistry.id_of(ship)
	if not _pending.has(id):
		return
	var fu: WarpFormUp = _pending[id][2]
	if new_state == "IN_TRANSIT":
		fu.end()
		_depart(ship as Ship, _pending[id][0], _pending[id][1], fu)
		_pending.erase(id)
	elif old_state == "CHARGING" and new_state == "IDLE":
		fu.end()
		LocationEventBus.of(ship).warp_forming_changed.emit(ship, false)
		_pending.erase(id)


# ─── Transfer (system-warp_transition.md §5) ─────────────────────────────────

func _depart(ship: Ship, target_id: StringName, peer_id: int, fu: WarpFormUp) -> void:
	_perf.begin("LocationManager.warp_transfer")
	var from := ship.get_parent() as LocationInstance
	var owner := Session.record_of_ship(ship.net_id)
	var records: Array = [_capture(ship, ship)]
	# The escort set fixed at the request (§2.5), with its warp slot offsets: the streak view and
	# the arrival show the same formation.
	for e_: Array in fu.escorts:
		var e := from.registry.get_entity(e_[0]) as Ship
		if e != null and not e.is_queued_for_deletion():
			var r := _capture(e, ship)
			if e_[1] != null:
				r["offset"] = e_[1]
			records.append(r)
	for r: Dictionary in records:
		(r["node"] as Node).queue_free()
		r.erase("node")
	if owner:
		owner.bus = null   # in no instance until it spawns in B (also lets a return to A re-enter A)
	_perf.end("LocationManager.warp_transfer")

	var to_def := LocationDirectory.get_definition(target_id)
	_activate(target_id)   # created asleep; the travel time hides the load
	if to_def.system_id == from.definition.system_id:
		_start_transit(ship, records, from.definition, to_def, peer_id)
		return
	var travel := _warp_cfg.jump_flash_sec + _warp_cfg.jump_dark_sec   # fold: fixed (Q5)
	print("[LocationManager] %s jumping %s → %s (%d ships, %.1f s)" % [
		ship.display_name, from.definition.id, target_id, records.size(), travel])
	Session.to_peer(peer_id, Session.client_emit, [&"warp_transition_started", [target_id, travel]], true, 24)
	get_tree().create_timer(travel, false).timeout.connect(
		_arrive.bind(records, target_id, _travel_dir(from.definition, to_def)), CONNECT_ONE_SHOT)


## In-system flip-and-burn (Q4, system-warp_transition.md §2.1): the server keeps the transit
## state; every peer gets it on start and retarget and computes the map position itself.
func _start_transit(ship: Ship, records: Array, from_def: LocationDefinition,
		to_def: LocationDefinition, peer_id: int) -> void:
	var w := WarpTransit.create(from_def.system_position, to_def.system_position, _warp_cfg)
	w.net_id = ship.net_id
	w.owner_peer = peer_id
	w.system_id = from_def.system_id
	w.from_id = from_def.id
	w.to_id = to_def.id
	for r: Dictionary in records:
		w.ships.append([r["class_id"], r["variant_id"], r["faction"], r["offset"]])
	_transits[peer_id] = { "transit": w, "records": records }
	print("[LocationManager] %s warping %s → %s (%d ships, %.2f s, flip at %.2f s)" % [
		ship.display_name, from_def.id, to_def.id, records.size(), w.end_time(), w.end_time() * 0.5])
	_broadcast(&"warp_transit_changed", [w.to_dict()], 256)


## A new destination during a transit (system-warp_transition.md §4.1). Rejected once the
## transit has arrived (the fleet is being spawned or is in the new location).
func _on_warp_retarget_requested(peer_id: int, location_id: StringName) -> void:
	var tr: Dictionary = _transits.get(peer_id, {})
	if tr.is_empty():
		_reject(peer_id, "not_in_transit")
		return
	var w: WarpTransit = tr.transit
	var target := LocationDirectory.get_definition(location_id)
	var reason := ""
	if target == null:
		reason = "unknown_location"
	elif target.system_id != w.system_id:
		reason = "out_of_range"
	elif target.id == w.to_id:
		reason = "same_location"
	else:
		var inst: LocationInstance = _instances.get(target.id)
		if inst != null and inst.registry.query(&"ship").size() + (tr.records as Array).size() > _cfg.max_active_ships:
			reason = "full"
	if reason != "":
		_reject(peer_id, reason)
		return
	var t := w.now()
	w.retarget(t, target.id, target.system_position, _warp_cfg)
	_activate(target.id)
	print("[LocationManager] Transit of %d retargeted at %.2f s → %s (arrive at %.2f s)" % [
		w.net_id, t, target.id, w.end_time()])
	_broadcast(&"warp_transit_changed", [w.to_dict()], 256)


func _is_transit_target(id: StringName) -> bool:
	for t: Dictionary in _transits.values():
		if (t.transit as WarpTransit).to_id == id:
			return true
	return false


## A GameEventBus event to every peer (transit markers are shown to all players).
func _broadcast(sig: StringName, args: Array, size: int) -> void:
	for peer in Session.records.keys():
		Session.to_peer(int(peer), Session.client_emit, [sig, args], true, size)


## ShipTransferRecord (a Dictionary in P3). `offset` is the escort's position
## relative to the lead ship in its local frame, for formation on arrival.
func _capture(ship: Ship, lead: Ship) -> Dictionary:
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


func _loadout_of(ship: Ship) -> Dictionary:
	var owner := Session.record_of_ship(ship.net_id) if ship.is_player else null
	return owner.loadout if owner else {}


## `dir`: direction of travel (map / galaxy, XZ); the fleet arrives on the side it came from,
## facing and moving along `dir` at the fleet exit speed, then brakes (§5, _update_arrivals).
func _arrive(records: Array, target_id: StringName, dir: Vector3) -> void:
	var inst := _activate(target_id)
	_perf.begin("LocationManager.warp_transfer")
	var entry := _pick_entry(inst.definition, -dir)
	var pos := _scatter(inst, entry)
	var yaw := atan2(-dir.x, -dir.z)
	var arrive_basis := Basis(Vector3.UP, yaw)
	var speed := _warp_cfg.arrival_speed
	for r: Dictionary in records:
		speed = minf(speed, _factory.top_speed(r["class_id"], r["variant_id"]))
	var lead: Ship = null
	var pairs: Array = []
	for r: Dictionary in records:
		var p: Vector3 = pos + arrive_basis * (r["offset"] as Vector3)
		p.y = 0.0
		var ship := _factory.spawn_ship(r["class_id"], r["variant_id"], p, r["faction"],
			r["is_player"], r["loadout"], r["ai_profile"], inst, r["net_id"], false,
			yaw, dir * speed) as Ship
		if ship == null:
			continue
		if lead == null:
			lead = ship   # records[0] is the lead (_depart)
		else:
			pairs.append([ship.net_id, r["offset"]])
		ship.owner_peer = r["owner_peer"]
		ship.hull_hp = r["hull"]
		ship.shield_hp = r["shield"]
		ship.power_current = r["power"]
		if r["enemy"]:
			ship.add_to_group("enemies")
		if r["fleet"]:
			ship.add_to_group("player_fleet")
		ship.ready.connect(_restore_heat.bind(ship, r["heat"]), CONNECT_ONE_SHOT)
	_perf.end("LocationManager.warp_transfer")
	inst.set_state(LocationInstance.State.ACTIVE)   # the arriving peer's view follows (client_enter)
	if lead != null:
		_arrivals[lead.net_id] = WarpFormUp.create_with(lead, Session.records.get(lead.owner_peer),
			pairs, dir, _warp_cfg, _BALANCE.formation_tick_interval)
	print("[LocationManager] Arrived at %s (%.0f m/s)" % [target_id, speed])


func _restore_heat(ship: Ship, heat: Dictionary) -> void:
	for hp in ship.find_children("*", "HardpointComponent", true, false):
		hp.heat_current = float(heat.get(hp.hardpoint_id, 0.0))


## Interstellar jump charge (Q5, system-warp_transition.md §6): the only part the galaxy
## distance changes. In-system travel time: WarpTransit.travel_time.
func _jump_charge_time(from_def: LocationDefinition, to_def: LocationDefinition) -> float:
	var a := _star_record(from_def.system_id)
	var b := _star_record(to_def.system_id)
	var t := clampf(a.galaxy_position.distance_to(b.galaxy_position) / maxf(b.warp_range, 1.0), 0.0, 1.0)
	return lerpf(_warp_cfg.jump_charge_min_sec, _warp_cfg.jump_charge_max_sec, t)


## Direction of travel on the map (in-system) or in the galaxy (jump), XZ.
func _travel_dir(from_def: LocationDefinition, to_def: LocationDefinition) -> Vector3:
	var d: Vector3
	if from_def.system_id == to_def.system_id:
		d = to_def.system_position - from_def.system_position
	else:
		d = _star_record(to_def.system_id).galaxy_position - _star_record(from_def.system_id).galaxy_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.001 else Vector3.FORWARD


## Entry point whose bearing best matches `toward` (arrive on the side we came from).
func _pick_entry(def: LocationDefinition, toward: Vector3) -> Dictionary:
	var best: Dictionary = def.entry_points[0]
	var best_dot := -INF
	for e: Dictionary in def.entry_points:
		var dot := (e["position"] as Vector3).normalized().dot(toward)
		if dot > best_dot:
			best_dot = dot
			best = e
	return best


## Entry position plus a random offset within entry_scatter, clear of other bodies.
func _scatter(inst: LocationInstance, entry: Dictionary) -> Vector3:
	var base: Vector3 = entry["position"]
	var pos := base
	for _i in 8:
		var a := randf() * TAU
		pos = base + Vector3(cos(a), 0.0, sin(a)) * randf() * _warp_cfg.entry_scatter
		var clear := true
		for kind in [&"ship", &"asteroid"]:
			if not inst.registry.query_radius(kind, pos, _warp_cfg.entry_clearance).is_empty():
				clear = false
		if clear:
			break
	return pos


## Galaxy record for a system (StarField.record_for: catalog, else a temporary record).
func _star_record(system_id: StringName) -> SFStarRecord:
	return StarField.record_for(system_id)
