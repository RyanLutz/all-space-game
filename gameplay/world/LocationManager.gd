extends Node3D
class_name LocationManager

## Server: location instance lifecycle and warp transfers
## (system-locations.md §3, §5.4; system-warp_transition.md §2–§6).
## Each instance has its own World3D (system-locations.md §3.1); the shown one is
## rendered by pointing the root viewport's world at it.

var _cfg: LocationsConfig
var _warp_cfg: WarpConfig
var _start_system: StringName = &"sol_start"

var _instances: Dictionary = {}       # StringName id → LocationInstance
var _shown: LocationInstance = null
var _factory: ShipFactory = null
var _pending: Dictionary = {}         # net_id → [StringName target location id, peer_id]
var _last_combat: Dictionary = {}     # net_id → msec of last damage taken or dealt
var _report_t: float = 0.0
var _temp_records: Dictionary = {}    # system_id → SFStarRecord for systems outside the catalog
var _perf: Node
var _boot_world: World3D = null   # the root's original world, kept referenced


func _ready() -> void:
	_perf = PerformanceMonitor
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	_cfg = LocationDirectory.config()
	_warp_cfg = world_cfg.warp
	_start_system = StringName(world_cfg.orchestrator.get("starting_system_id", "sol_start"))

	_factory = ShipFactory.new()
	_factory.name = "ShipFactory"
	add_child(_factory)

	# Warp requests arrive from RequestRouter after its ownership check (P5).
	GameEventBus.warp_requested.connect(_on_warp_requested)

	_start.call_deferred()


## New game: the player appears at the arrival location of the starting system.
func _start() -> void:
	var inst := _activate(LocationDirectory.arrival_of(_start_system))
	if inst == null:
		push_error("[LocationManager] Starting system '%s' has no arrival location." % _start_system)
		return
	var entry := _pick_entry(inst.definition, Vector3.ZERO)
	var rec := Session.local_record()   # new game: the local peer's identity
	var ship := _factory.spawn_ship(rec.ship_class, rec.ship_variant,
		_scatter(inst, entry), rec.faction, true, rec.loadout,
		"default", inst)
	if ship:
		ship.rotation.y = deg_to_rad(float(entry.get("heading_deg", 0.0)))
	_show(inst)
	print("[LocationManager] New game at %s" % inst.definition.id)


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


## Make `inst` the shown, active instance. The previous one sleeps: in single
## player it has no player left once the player ship has moved.
func _show(inst: LocationInstance) -> void:
	if _shown != null and _shown != inst:
		_perf.begin("LocationManager.deactivate")
		_shown.set_state(LocationInstance.State.SLEEPING)
		_perf.end("LocationManager.deactivate")
	var system_changed := _shown == null or _shown.definition.system_id != inst.definition.system_id
	_shown = inst
	inst.set_state(LocationInstance.State.ACTIVE)
	# Client side: render the shown world and mirror its bus (system-instance_isolation.md §2.1, §3).
	# Keep the boot world alive: freeing the world the root viewport just left makes
	# the RenderingServer touch a freed scenario (error, then a crash).
	if _boot_world == null:
		_boot_world = get_tree().root.world_3d
	get_tree().root.world_3d = inst.viewport.world_3d
	# Nodes outside any instance resolve the shown instance (system-locations.md §3.1).
	get_tree().current_scene.set_meta(EntityRegistry.INSTANCE_META, inst.registry)
	get_tree().current_scene.set_meta(LocationEventBus.META, inst.bus)
	if system_changed:
		StarField.current_system = _star_record(inst.definition.system_id)
	_report_counts()
	GameEventBus.shown_location_changed.emit(inst.definition.id)


func _process(delta: float) -> void:
	for id in _instances.keys():
		var inst: LocationInstance = _instances[id]
		if inst == _shown or inst.state != LocationInstance.State.SLEEPING:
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
	_pending[ship.net_id] = [location_id, peer_id]
	warp.begin_charge()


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
		if target.kind != &"arrival" or StarField.current_system == null \
				or StarField.current_system.galaxy_position.distance_to(dest.galaxy_position) > dest.warp_range:
			return "out_of_range"
	var inst: LocationInstance = _instances.get(target_id)
	if inst != null and inst.registry.query(&"ship").size() >= _cfg.max_active_ships:
		return "full"
	return ""


func _reject(peer_id: int, reason: String) -> void:
	print("[LocationManager] Warp rejected: %s" % reason)
	Session.to_peer(peer_id, GameEventBus.warp_request_rejected.emit, [reason], true, 16)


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
	if new_state == "IN_TRANSIT":
		_depart(ship as Ship, _pending[id][0], _pending[id][1])
		_pending.erase(id)
	elif old_state == "CHARGING" and new_state == "IDLE":
		_pending.erase(id)


# ─── Transfer (system-warp_transition.md §5) ─────────────────────────────────

func _depart(ship: Ship, target_id: StringName, peer_id: int) -> void:
	_perf.begin("LocationManager.warp_transfer")
	var from := ship.get_parent() as LocationInstance
	var owner := Session.record_of_ship(ship.net_id)
	var records: Array = [_capture(ship, ship)]
	for eid in (owner.escort.get_queue() if owner else []):
		var e := from.registry.get_entity(eid) as Ship
		if e != null and e != ship and not e.is_queued_for_deletion() \
				and e.position.distance_to(ship.position) <= _warp_cfg.escort_warp_radius:
			records.append(_capture(e, ship))
	for r: Dictionary in records:
		(r["node"] as Node).queue_free()
		r.erase("node")
	_perf.end("LocationManager.warp_transfer")

	var to_def := LocationDirectory.get_definition(target_id)
	var travel := _travel_time(from.definition, to_def)
	print("[LocationManager] %s warping %s → %s (%d ships, %.1f s)" % [
		ship.display_name, from.definition.id, target_id, records.size(), travel])
	Session.to_peer(peer_id, GameEventBus.warp_transition_started.emit, [target_id, travel], true, 24)
	_activate(target_id)   # created asleep; the travel time hides the load
	get_tree().create_timer(travel, false).timeout.connect(
		_arrive.bind(records, target_id, from.definition), CONNECT_ONE_SHOT)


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


func _arrive(records: Array, target_id: StringName, from_def: LocationDefinition) -> void:
	var inst := _activate(target_id)
	_perf.begin("LocationManager.warp_transfer")
	var dir := _travel_dir(from_def, inst.definition)
	var entry := _pick_entry(inst.definition, -dir)
	var pos := _scatter(inst, entry)
	var arrive_basis := Basis(Vector3.UP, deg_to_rad(float(entry.get("heading_deg", 0.0))))
	for r: Dictionary in records:
		var p: Vector3 = pos + arrive_basis * (r["offset"] as Vector3)
		p.y = 0.0
		var ship := _factory.spawn_ship(r["class_id"], r["variant_id"], p, r["faction"],
			r["is_player"], r["loadout"], r["ai_profile"], inst, r["net_id"]) as Ship
		if ship == null:
			continue
		ship.rotation.y = deg_to_rad(float(entry.get("heading_deg", 0.0)))
		ship.hull_hp = r["hull"]
		ship.shield_hp = r["shield"]
		ship.power_current = r["power"]
		if r["enemy"]:
			ship.add_to_group("enemies")
		if r["fleet"]:
			ship.add_to_group("player_fleet")
		ship.ready.connect(_restore_heat.bind(ship, r["heat"]), CONNECT_ONE_SHOT)
	_perf.end("LocationManager.warp_transfer")
	_show(inst)
	print("[LocationManager] Arrived at %s" % target_id)


func _restore_heat(ship: Ship, heat: Dictionary) -> void:
	for hp in ship.find_children("*", "HardpointComponent", true, false):
		hp.heat_current = float(heat.get(hp.hardpoint_id, 0.0))


func _travel_time(from_def: LocationDefinition, to_def: LocationDefinition) -> float:
	if from_def.system_id == to_def.system_id:
		var d := from_def.system_position.distance_to(to_def.system_position)
		return clampf(_warp_cfg.min_travel_sec + d * _warp_cfg.sec_per_map_unit,
			_warp_cfg.min_travel_sec, _warp_cfg.max_travel_sec)
	var a := _star_record(from_def.system_id)
	var b := _star_record(to_def.system_id)
	var t := clampf(a.galaxy_position.distance_to(b.galaxy_position) / maxf(b.warp_range, 1.0), 0.0, 1.0)
	return lerpf(_warp_cfg.jump_min_sec, _warp_cfg.jump_max_sec, t)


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


## Galaxy record for a system; hand-authored systems outside the catalog get a
## temporary record (same fallback the old GameOrchestrator used).
func _star_record(system_id: StringName) -> SFStarRecord:
	for star: SFStarRecord in StarField.get_destinations():
		if star.system_id == system_id:
			return star
	if _temp_records.has(system_id):
		return _temp_records[system_id]
	var manifest_pos: Array = []
	var res := ResourceLoader.load("res://content/systems/%s/system.tres" % system_id) as SystemData \
		if ResourceLoader.exists("res://content/systems/%s/system.tres" % system_id) else null
	if res != null:
		manifest_pos = res.galaxy_position
	var record := SFStarRecord.new()
	record.system_id = system_id
	record.galaxy_position = Vector3(float(manifest_pos[0]), float(manifest_pos[1]), float(manifest_pos[2])) \
		if manifest_pos.size() >= 3 else Vector3.ZERO
	record.star_type = &"yellow_dwarf"
	record.color = Color(1.0, 0.9, 0.5)
	record.brightness = 0.7
	record.apparent_size = 0.0006
	record.warp_range = 12000.0
	_temp_records[system_id] = record
	return record
