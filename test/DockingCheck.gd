extends Node3D

## Docking server core (system-docking.md, phase D1). Headless, prints [DockingCheck] lines and
## quits. The scene is the instance: DockingService is installed on first use of the bus.
## Test stations are built in memory (core hub + dock arm + landing pad + capital dock) next to
## the authored station A. Ships are spawned with ShipFactory. A ship that is placed at a hold
## point or a far point is SETUP only (meta test_teleport / test_driven): no gameplay code moves it.
## Godot --headless --path . res://test/DockingCheck.tscn

const PEER_FAKE: int = 77

var _fail: int = 0
var _cfg: StationConfig
var _factory: ShipFactory
var _svc: DockingService
var _bus: LocationEventBus
var _events: Array = []     # [ship_id, state, info] from dock_state_changed
var _goals: Array = []      # [ship_id, goal] from request_dock_goal
var _rejects: Array = []    # warp_request_rejected reasons
var _mixed: Station
var _station_a: Station
var _bare: Station
var _arm_only: Station
var _cons: Station


func _ready() -> void:
	_cfg = ContentRegistry.get_station_config()
	_bus = LocationEventBus.of(self)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_svc = get_node_or_null("DockingService") as DockingService
	_expect(_svc != null, "DockingService is installed on the instance root")
	if _svc == null:
		_finish()
		return
	_factory = ShipFactory.new()
	add_child(_factory)
	GameEventBus.dock_state_changed.connect(func(id: int, state: StringName, info: Dictionary) -> void:
		_events.append([id, state, info]))
	GameEventBus.warp_request_rejected.connect(func(reason: String) -> void: _rejects.append(reason))
	_bus.request_dock_goal.connect(func(id: int, goal: Dictionary) -> void: _goals.append([id, goal]))

	_check_pure()
	_build_stations()
	_check_station_data()
	await _check_refusals()
	await _check_dock_and_undock(_mixed, "mixed")
	await _check_dock_and_undock(_station_a, "station A")
	await _check_berth_sizes()
	await _check_single_lane()
	await _check_procession()
	await _check_exit_blocked()
	await _check_peer_removed()
	await _check_destroyed_timeout_cancel()
	_finish()


func _finish() -> void:
	print("[DockingCheck] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	print("[DockingCheck] %s: %s" % ["ok  " if ok else "FAIL", what])


# ─── Pure helpers ────────────────────────────────────────────────────────────

func _check_pure() -> void:
	var bands: Array = [{"distance": 100.0, "max_speed": 40.0}, {"distance": 60.0, "max_speed": 20.0},
			{"distance": 30.0, "max_speed": 8.0}, {"distance": 10.0, "max_speed": 2.0}]
	_expect(BerthDefinition.limit_at(bands, 5.0) == 2.0 and BerthDefinition.limit_at(bands, 10.0) == 2.0,
			"limit_at: inside the last band is 2")
	_expect(BerthDefinition.limit_at(bands, 20.0) == 8.0 and BerthDefinition.limit_at(bands, 60.0) == 20.0
			and BerthDefinition.limit_at(bands, 100.0) == 40.0, "limit_at: the smallest band that still covers d")
	_expect(BerthDefinition.limit_at(bands, 100.5) == INF and BerthDefinition.limit_at([], 5.0) == INF,
			"limit_at: INF beyond the farthest band or with no bands")

	var b := func(rank: int, mouth: Vector3, reachable: bool = true, working: bool = true) -> Dictionary:
		return {"rank": rank, "mouth": mouth, "reachable": reachable, "working": working}
	var list: Array = [
		b.call(2, Vector3(100, 0, 0)),
		b.call(3, Vector3(10, 0, 0)),
		b.call(2, Vector3(20, 0, 0), false),   # unreachable
		b.call(2, Vector3(30, 0, 0), true, false),   # module not working
		b.call(2, Vector3(50, 0, 0)),
		b.call(2, Vector3(0, 0, 50)),   # same distance as the one before
	]
	_expect(DockingService.choose_berth(list, 2, Vector3.ZERO) == 4,
			"choose_berth: smallest rank, then nearest; unreachable and not working are skipped; a tie takes the lower index")
	_expect(DockingService.choose_berth(list, 3, Vector3.ZERO) == 1, "choose_berth: a rank 3 ship takes the rank 3 berth")
	_expect(DockingService.choose_berth(list, 4, Vector3.ZERO) == -1, "choose_berth: nothing fits a rank 4 ship")
	_expect(DockingService.choose_berth([], 0, Vector3.ZERO) == -1, "choose_berth: no berths gives -1")

	var occupied := {Vector3i(2, 0, 0): true}
	var unit := _cfg.grid_unit
	_expect(not Station._lane_clear(Vector3(0, 0, 25), Vector3(300, 0, 25), occupied, unit),
			"lane test: a lane that crosses an occupied cell is not clear")
	_expect(Station._lane_clear(Vector3(0, 0, 125), Vector3(300, 0, 125), occupied, unit),
			"lane test: a lane that crosses no occupied cell is clear")
	var circle := Station._lane_mouth(Vector3(0, 0, 0), Vector3.RIGHT, Vector3.ZERO, 300.0)
	_expect(circle.is_equal_approx(Vector3(300, 0, 0)) and Station._lane_mouth(Vector3(400, 0, 0), Vector3.RIGHT, Vector3.ZERO, 300.0) == Vector3(400, 0, 0),
			"lane mouth: the first point outside the circle; the entry itself when already outside")


# ─── Stations ────────────────────────────────────────────────────────────────

func _entry(id: StringName, cell: Vector3i, rot: int = 0) -> Dictionary:
	return {"module_id": id, "cell": cell, "rotation": rot, "stage": 0}


func _station(id: String, mods: Array, centre: Vector3, key: String) -> Station:
	var sdef := StationDefinition.new()
	sdef.id = StringName(id)
	sdef.display_name = id
	sdef.faction = &"independent"
	sdef.modules.assign(mods)
	if StationLayout.from_definition(sdef, func(m: StringName) -> StationModuleDefinition: return ContentRegistry.get_station_module(m), _cfg) == null:
		_expect(false, "test station '%s' has a valid layout" % id)
		return null
	var st := Station.build(self, sdef, centre, "Station_" + id)
	st.station_key = key
	return st


func _build_stations() -> void:
	var hub := _entry(&"independent_core_hub", Vector3i(0, 0, 0))
	var arm := _entry(&"independent_dock_arm", Vector3i(0, 0, 3))
	var cap := _entry(&"independent_dock_capital", Vector3i(0, 0, -5))
	var pad := _entry(&"independent_landing_pad", Vector3i(-2, 0, -1))
	_mixed = _station("mixed", [hub, arm, cap, pad], Vector3(0, 0, 0), "test#mixed")
	_bare = _station("bare", [hub], Vector3(-4000, 0, 0), "test#bare")
	_arm_only = _station("armonly", [hub, arm], Vector3(0, 0, 4000), "test#armonly")
	# A copy of the landing pad that also has a construction berth: it must never be offered.
	var base := ContentRegistry.get_station_module(&"independent_landing_pad")
	var copy := base.duplicate() as StationModuleDefinition
	copy.id = &"test_pad_construction"
	var nb := BerthDefinition.new()
	nb.cell = Vector3i(1, 0, 0)
	nb.face = "nz"
	nb.kind = "construction"
	nb.ship_class_max = "capital"
	nb.entry = Vector3(75, 0, -100)
	nb.hold = Vector3(75, 0, 58)
	nb.exit = Vector3(75, 0, -100)
	var berths: Array[BerthDefinition] = []
	berths.append_array(base.berths)
	berths.append(nb)
	copy.berths = berths
	ContentRegistry.station_modules["test_pad_construction"] = copy
	_cons = _station("cons", [hub, _entry(&"test_pad_construction", Vector3i(-2, 0, -1))], Vector3(0, 0, -4000), "test#cons")
	_station_a = Station.build(self, ContentRegistry.get_station(&"independent_station_a"), Vector3(4000, 0, 0), "Station_A")
	_station_a.station_key = "test#a"


## Berth entries of a station with the "working" key, as DockingService builds its view.
func _view(st: Station) -> Array:
	var out: Array = []
	for b in st.landing_berths():
		var c: Dictionary = b.duplicate()
		c["working"] = st.module_working(int(b["module"]))
		out.append(c)
	return out


func _check_station_data() -> void:
	for st: Station in [_mixed, _station_a, _arm_only, _cons]:
		if st == null:
			_expect(false, "a test station exists")
			continue
		var berths := st.landing_berths()
		var good := not berths.is_empty()
		var reachable := 0
		for b in berths:
			var out: Vector3 = b["out"]
			var circle: float = st.nav_radius + _cfg.mouth_clearance_m
			good = good and (b["def"] as BerthDefinition).kind == "landing" and int(b["rank"]) >= 0 \
					and is_equal_approx(out.length(), 1.0) and out.y == 0.0 \
					and ((b["entry"] as Vector3).distance_to(st.nav_center()) >= circle - 0.01 or (b["mouth"] as Vector3).distance_to(st.nav_center()) >= circle - 0.5) \
					and (b["hold"] as Vector3).y == 0.0
			if b["reachable"]:
				reachable += 1
		_expect(good, "%s: %d landing berths (%d reachable), all kind landing, unit lane axis, mouth outside the nav circle" % [st.station_key, berths.size(), reachable])
		_expect(st.landing_berths() == berths, "%s: landing_berths is cached" % st.station_key)
	_expect(_cons.landing_berths().size() == (_mixed.layout.modules[3]["def"] as StationModuleDefinition).berths.size(),
			"a construction berth is never a landing berth")
	_expect(_bare.landing_berths().is_empty(), "a hub alone has no landing berth")
	var ranks: Array = []
	for b in _mixed.landing_berths():
		if b["reachable"] and not ranks.has(int(b["rank"])):
			ranks.append(int(b["rank"]))
	var order := _cfg.ship_size_order
	_expect(ranks.has(order.find(&"fighter")) and ranks.has(order.find(&"corvette")) and ranks.has(order.find(&"capital")),
			"the mixed station has reachable fighter, corvette and capital berths (ranks %s)" % [ranks])
	var svc_services := _mixed.services(_cfg.service_functions)
	_expect(svc_services.has(&"landing") and svc_services.has(&"storage") and not svc_services.has(&"power"),
			"services lists only service functions: %s" % [svc_services])


# ─── Ships and waiting ───────────────────────────────────────────────────────

func _spawn(cls: String, variant: String, pos: Vector3, peer: int = -1) -> Ship:
	# is_player: no wander AI, so the ship stays where it is put (the ship is not the controlled one).
	var s := _factory.spawn_ship(cls, variant, pos, "independent", true, {}, "default", self) as Ship
	s.owner_peer = Session.local_peer if peer < 0 else peer
	s.set_meta("test_driven", true)
	return s


func _fighter(pos: Vector3, peer: int = -1) -> Ship:
	return _spawn("axum-fighter-1", "axum_fighter_interceptor", pos, peer)


func _corvette(pos: Vector3) -> Ship:
	return _spawn("corvette_patrol", "corvette_patrol_standard", pos)


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().physics_frame


## Setup only: put a ship at a point, at rest (the gameplay code never does this).
func _place(ship: Ship, p: Vector3) -> void:
	ship.set_meta("test_teleport", true)
	ship.global_position = Vector3(p.x, 0.0, p.z)
	ship.linear_velocity = Vector3.ZERO
	ship.angular_velocity = Vector3.ZERO


func _request(ships: Array, st: Station, peer: int = -1) -> void:
	var ids: Array = []
	for s: Ship in ships:
		ids.append(s.net_id)
	_bus.dock_requested.emit(Session.local_peer if peer < 0 else peer, ids, st.station_key)


func _last(id: int, state: StringName = &"") -> Array:
	for i in range(_events.size() - 1, -1, -1):
		if int(_events[i][0]) == id and (state == &"" or _events[i][1] == state):
			return _events[i]
	return []


func _reason(id: int) -> String:
	var e := _last(id, &"free")
	return String((e[2] as Dictionary).get("reason", "")) if not e.is_empty() else ""


func _free_ships(ships: Array) -> void:
	for s in ships:
		if is_instance_valid(s):
			(s as Node).queue_free()
	await _frames(2)


# ─── Refusals ────────────────────────────────────────────────────────────────

func _check_refusals() -> void:
	var f := _fighter(Vector3(0, 0, 900))
	var far := _fighter(Vector3(0, 0, 60000))
	var near_bare := _fighter(Vector3(-4000, 0, 900))
	var near_arm := _fighter(Vector3(0, 0, 4900))
	var corv_arm := _corvette(Vector3(0, 0, 4800))
	var arm_id := near_arm.net_id
	await _frames(2)
	_bus.dock_requested.emit(Session.local_peer, [f.net_id], "nope#9")
	_expect(_reason(f.net_id) == "unknown_station" and _svc.state_of(f.net_id) == &"FREE", "unknown station key is refused: unknown_station")
	_request([far], _mixed)
	_expect(_reason(far.net_id) == "too_far", "a leader farther than dock_request_range_m is refused: too_far")
	_request([near_bare], _bare)
	_expect(_reason(near_bare.net_id) == "no_landing_dock", "a station with no landing berth: no_landing_dock")
	_request([corv_arm], _arm_only)
	_expect(_reason(corv_arm.net_id) == "no_berth", "a corvette at a fighter-only dock: no_berth")
	_request([near_arm], _arm_only)
	await _frames(1)
	_expect(_svc.state_of(near_arm.net_id) in [&"REQUESTED", &"APPROACHING"], "a fighter at the same dock is accepted (%s)" % _svc.state_of(near_arm.net_id))
	var def := ContentRegistry.get_ship("axum-fighter-1")
	var old := def.size_class
	def.size_class = &""
	_request([f], _mixed)
	def.size_class = old
	_expect(_reason(f.net_id) == "unknown_size_class", "a ship with no size class: unknown_size_class")
	_expect(_last(f.net_id, &"free")[2]["controlled"] == false, "a refusal message carries the controlled flag")
	await _free_ships([f, far, near_bare, near_arm, corv_arm])
	_expect(_svc.state_of(arm_id) == &"FREE" and _reason(arm_id) == "lost", "an entry ends when its ship leaves the registry: lost")


## A start point on the lane axis of the berth a fighter would pick, 500 m outside its mouth. The
## nearest mouth to that point is the berth's own, so the berth choice does not depend on rounding.
func _axis_start(st: Station, rank: int) -> Vector3:
	var first := DockingService.choose_berth(_view(st), rank, st.nav_center() + Vector3(0, 0, 900))
	var b: Dictionary = st.landing_berths()[first]
	return (b["mouth"] as Vector3) + (b["out"] as Vector3) * 500.0


# ─── Dock at the hold point, then undock ─────────────────────────────────────

func _check_dock_and_undock(st: Station, label: String) -> void:
	_events.clear()
	_goals.clear()
	var rec := Session.local_record()
	var start := _axis_start(st, _cfg.ship_size_order.find(&"fighter"))
	var ship := _fighter(start)
	await _frames(2)
	rec.set_controlled(ship)
	ship.hull_hp = 71.0
	ship.shield_hp = 13.0
	ship.power_current = 33.0
	var hp_heat: Dictionary = {}
	for hp in ship.find_children("*", "HardpointComponent", true, false):
		hp.heat_current = 12.5
		hp_heat[hp.hardpoint_id] = 12.5
	var id := ship.net_id
	var rank := _cfg.ship_size_order.find(&"fighter")
	var want := DockingService.choose_berth(_view(st), rank, start)
	_expect(want >= 0, "%s: a fighter gets a berth" % label)
	GameEventBus.request_dock.emit(st.station_key)   # the router: controlled ship + escort queue
	_expect(_svc.state_of(id) == &"REQUESTED", "%s: state REQUESTED after the dock request" % label)
	var req := _last(id, &"requested")
	_expect(not req.is_empty() and req[2]["controlled"] == true and int(req[2]["berth"]) == want and req[2]["station_key"] == st.station_key,
			"%s: owner gets `requested` with the berth (%d)" % [label, want])
	_expect(not _goals.is_empty() and _goals[0][0] == id and _goals[0][1]["mode"] == "wait", "%s: a `wait` goal is pushed first" % label)
	var b: Dictionary = st.landing_berths()[want]
	_place(ship, b["hold"])   # setup only
	await _frames(1)
	var docked := _svc.state_of(id) == &"DOCKED"
	if not docked:
		await _frames(1)
		docked = _svc.state_of(id) == &"DOCKED"
	_expect(docked, "%s: a ship at the hold point at rest docks in the next frame (%s, pos %s, speed %.2f, hold %s)" % [label, _svc.state_of(id), ship.global_position if is_instance_valid(ship) else "-", ship.linear_velocity.length() if is_instance_valid(ship) else 0.0, b["hold"]])
	await _frames(1)
	var reg := EntityRegistry.of(self)
	_expect(reg.get_entity(id) == null and not is_instance_valid(ship), "%s: the ship is gone from the registry" % label)
	var stored := _svc.stored_at(st.station_key)
	var r: Dictionary = stored[0] if stored.size() == 1 else {}
	_expect(not r.is_empty() and int(r["net_id"]) == id and r["hull"] == 71.0 and r["shield"] == 13.0 and r["power"] == 33.0
			and r["heat"] == hp_heat and r["station_key"] == st.station_key and int(r["berth"]) == want and int(r["leader_id"]) == id,
			"%s: the record keeps net_id, hull, shield, power, heat and the station keys" % label)
	_expect(_svc.lane_holder(st.station_key, want) == 0, "%s: the lane is free after the dock" % label)
	_expect(rec.docked_at == st.station_key, "%s: docked_at is set on the owner's record" % label)
	var d := _last(id, &"docked")
	_expect(not d.is_empty() and d[2]["controlled"] == true and d[2]["fleet_docked"] == 1 and (d[2]["services"] as Array).has(&"landing"),
			"%s: owner gets `docked` with the services list %s" % [label, d[2]["services"] if not d.is_empty() else []])
	_expect(_svc.stores_ships_of_connected_peer(), "%s: an instance that stores a connected player's ship must not be freed" % label)
	_rejects.clear()
	GameEventBus.request_warp.emit(&"sol_start/planet_1")
	_expect(_rejects == ["docked"], "%s: a warp request while docked is refused: docked" % label)

	# Undock through the router. Spawn state only: the exit, nose out along the lane, exit speed.
	_goals.clear()
	GameEventBus.request_undock.emit([])
	await _frames(2)
	var ship2 := reg.get_entity(id) as Ship
	_expect(ship2 != null and _svc.state_of(id) == &"UNDOCKING", "%s: the ship is rebuilt with the same net_id, state UNDOCKING" % label)
	if ship2 != null:
		var out: Vector3 = b["out"]
		var fwd := -ship2.global_transform.basis.z
		_expect(fwd.dot(out) > 0.999, "%s: the nose points along the lane out" % label)
		_expect(ship2.linear_velocity.length() <= _cfg.undock_exit_speed + 0.01 and ship2.linear_velocity.normalized().dot(out) > 0.99,
				"%s: exit speed %.1f m/s (limit %.1f) along the lane" % [label, ship2.linear_velocity.length(), _cfg.undock_exit_speed])
		_expect(ship2.hull_hp == 71.0 and ship2.shield_hp >= 13.0 and ship2.owner_peer == Session.local_peer, "%s: hull, shield and owner are restored (%.1f, %.1f, %d)" % [label, ship2.hull_hp, ship2.shield_hp, ship2.owner_peer])
		_expect(ship2.global_position.distance_to(b["exit"]) < 5.0, "%s: spawned at the berth exit" % label)
		_expect(_svc.lane_holder(st.station_key, want) == id, "%s: the undocked ship holds the lane" % label)
		_expect(rec.docked_at == "", "%s: docked_at is cleared" % label)
		var leave: Array = _goals.filter(func(g: Array) -> bool: return g[0] == id and g[1].get("mode", "") == "leave")
		_expect(leave.size() == 1, "%s: a `leave` goal is pushed when the ship is ready" % label)
		_expect(not _last(id, &"undocking").is_empty(), "%s: owner gets `undocking`" % label)
		# Setup: carry it out to the clear distance. The service frees the lane.
		_place(ship2, (b["exit"] as Vector3) + out * (_cfg.undock_clear_m + 5.0))
		await _frames(2)
		_expect(_svc.state_of(id) == &"FREE" and _svc.lane_holder(st.station_key, want) == 0 and _reason(id) == "undocked",
				"%s: FREE after undock_clear_m, lane free, owner gets free/undocked" % label)
		await _free_ships([ship2])
	rec.controlled_id = 0


# ─── Smallest fit ────────────────────────────────────────────────────────────

func _check_berth_sizes() -> void:
	var order := _cfg.ship_size_order
	var view := _view(_mixed)
	var f := DockingService.choose_berth(view, order.find(&"fighter"), Vector3(0, 0, 900))
	var c := DockingService.choose_berth(view, order.find(&"corvette"), Vector3(0, 0, -900))
	_expect(f >= 0 and int(view[f]["rank"]) == order.find(&"fighter"), "a fighter takes a fighter berth")
	_expect(c >= 0 and int(view[c]["rank"]) == order.find(&"corvette"), "a corvette takes the landing pad, not the capital dock")
	var corv := _corvette(Vector3(0, 0, -900))
	var cid := corv.net_id
	await _frames(2)
	_events.clear()
	_request([corv], _mixed)
	var b: Dictionary = _mixed.landing_berths()[c]
	_place(corv, b["hold"])
	await _frames(2)
	_expect(_svc.state_of(cid) == &"DOCKED", "a corvette docks at the pad hold point (%s)" % _svc.state_of(cid))
	_bus.undock_requested.emit(Session.local_peer, [cid])
	await _frames(2)
	var again := EntityRegistry.of(self).get_entity(cid) as Ship
	_expect(again != null, "the corvette is rebuilt")
	if again != null:
		_place(again, (b["exit"] as Vector3) + (b["out"] as Vector3) * (_cfg.undock_clear_m + 5.0))
		await _frames(2)
		await _free_ships([again])


# ─── Single lane ─────────────────────────────────────────────────────────────

func _check_single_lane() -> void:
	var rank := _cfg.ship_size_order.find(&"fighter")
	var start := _axis_start(_mixed, rank)
	var out: Vector3 = _mixed.landing_berths()[DockingService.choose_berth(_view(_mixed), rank, start)]["out"]
	var a := _fighter(start)
	var b := _fighter(start + out * 40.0)
	var ida := a.net_id
	var idb := b.net_id
	await _frames(2)
	var view := _view(_mixed)
	var berth := DockingService.choose_berth(view, rank, _pos_of(a))
	var berth_b := DockingService.choose_berth(view, rank, _pos_of(b))
	_expect(berth == berth_b and berth >= 0, "two ships ask for the same berth (%d, %d)" % [berth, berth_b])
	var hold: Vector3 = _mixed.landing_berths()[berth]["hold"]
	_events.clear()
	_request([a], _mixed)
	_request([b], _mixed)
	await _frames(1)
	_expect(_svc.state_of(ida) == &"APPROACHING" and _svc.state_of(idb) == &"REQUESTED"
			and _svc.lane_holder(_mixed.station_key, berth) == ida,
			"the lower seq gets the lane, the other waits (%s, %s)" % [_svc.state_of(ida), _svc.state_of(idb)])
	var wait := _last(idb, &"requested")
	_expect(not wait.is_empty() and int(wait[2]["ahead"]) >= 1, "the waiting ship is told how many are ahead (%d)" % int(wait[2]["ahead"] if not wait.is_empty() else -1))
	_place(a, hold)
	await _frames(1)
	var done := _svc.state_of(ida) == &"DOCKED"
	if not done:
		await _frames(1)
		done = _svc.state_of(ida) == &"DOCKED"
	_expect(done and _svc.state_of(idb) == &"APPROACHING" and _svc.lane_holder(_mixed.station_key, berth) == idb,
			"when the first docks the lane is freed and granted to the second in the same pass")
	_place(b, hold)
	await _frames(2)
	_expect(_svc.state_of(idb) == &"DOCKED", "the second ship docks in turn")
	_cleanup_stored(_mixed.station_key)
	await _free_ships([a, b])


func _pos_of(s: Ship) -> Vector3:
	return s.global_position


## Removes the stored records of a station through the peer-removal path (test cleanup).
func _cleanup_stored(_key: String) -> void:
	_bus.peer_ships_removed.emit(Session.local_peer)


# ─── Procession and wait points ──────────────────────────────────────────────

func _check_procession() -> void:
	var lead := _fighter(Vector3(0, 0, 900))
	var follower := _fighter(Vector3(40, 0, 900))
	var idl := lead.net_id
	var idf := follower.net_id
	await _frames(2)
	_goals.clear()
	_events.clear()
	_request([lead, follower], _mixed)
	await _frames(1)
	var l := _last(idl, &"approaching")
	var f := _last(idf, &"requested")
	_expect(_svc.state_of(idl) == &"APPROACHING" and _svc.state_of(idf) == &"REQUESTED",
			"a procession: the leader enters its lane first, the follower waits (%s, %s)" % [_svc.state_of(idl), _svc.state_of(idf)])
	var berth := int(l[2]["berth"]) if not l.is_empty() else -1
	var b: Dictionary = _mixed.landing_berths()[berth]
	_expect(not f.is_empty() and int(f[2]["berth"]) == berth, "the follower is given the leader's berth (same lane and side)")
	var goal: Array = []
	for g in _goals:
		if g[0] == idf and g[1].get("mode", "") == "wait":
			goal = g
	var expected: Vector3 = b["mouth"] + (b["out"] as Vector3) * _cfg.procession_spacing_m
	_expect(not goal.is_empty() and (goal[1]["point"] as Vector3).distance_to(expected) < 0.01 and (goal[1]["facing"] as Vector3).distance_to(-(b["out"] as Vector3)) < 0.001,
			"the follower's wait point is one spacing outside the lane mouth, facing the station")
	# The leader stops: the follower is cancelled too (the fleet follows its leader).
	_goals.clear()
	_bus.request_tactical_stop.emit([idl])
	_expect(_svc.state_of(idl) == &"FREE" and _svc.state_of(idf) == &"FREE"
			and _reason(idl) == "cancelled" and _reason(idf) == "cancelled",
			"stop on a leader cancels the procession (cancelled)")
	_expect(_svc.lane_holder(_mixed.station_key, berth) == 0, "the lane is free after the cancel")
	_expect(_goals.any(func(g: Array) -> bool: return g[0] == idl and (g[1] as Dictionary).is_empty()),
			"cancel clears the dock goal")
	await _free_ships([lead, follower])


# ─── Exit blocked ────────────────────────────────────────────────────────────

func _check_exit_blocked() -> void:
	var ship := _fighter(Vector3(0, 0, 900))
	var sid := ship.net_id
	await _frames(2)
	var rank := _cfg.ship_size_order.find(&"fighter")
	var want := DockingService.choose_berth(_view(_mixed), rank, _pos_of(ship))
	var b: Dictionary = _mixed.landing_berths()[want]
	_request([ship], _mixed)
	_place(ship, b["hold"])
	await _frames(2)
	_expect(_svc.state_of(sid) == &"DOCKED", "exit-blocked test: the ship is docked")
	var blocker := _fighter(b["exit"])
	await _frames(2)
	_events.clear()
	_bus.undock_requested.emit(Session.local_peer, [sid])
	await _frames(15)
	_expect(_svc.state_of(sid) == &"DOCKED" and EntityRegistry.of(self).get_entity(sid) == null,
			"no spawn while a ship sits at the exit")
	var w := _last(sid, &"docked")
	_expect(not w.is_empty() and w[2]["waiting"] == true, "the owner is told it waits: waiting true")
	blocker.queue_free()
	await _frames(3)
	var out_ship := EntityRegistry.of(self).get_entity(sid) as Ship
	_expect(out_ship != null and _svc.state_of(sid) == &"UNDOCKING", "the ship spawns when the exit is clear")
	if out_ship != null:
		_place(out_ship, (b["exit"] as Vector3) + (b["out"] as Vector3) * (_cfg.undock_clear_m + 5.0))
		await _frames(2)
		await _free_ships([out_ship])


# ─── Peer removal, stored count ──────────────────────────────────────────────

func _check_peer_removed() -> void:
	var s1 := _fighter(Vector3(0, 0, 900), PEER_FAKE)
	var pid := s1.net_id
	await _frames(2)
	var rank := _cfg.ship_size_order.find(&"fighter")
	var want := DockingService.choose_berth(_view(_mixed), rank, _pos_of(s1))
	_request([s1], _mixed, PEER_FAKE)
	_place(s1, (_mixed.landing_berths()[want])["hold"])
	await _frames(2)
	_expect(_svc.state_of(pid) == &"DOCKED", "a ship of another peer is docked")
	var before := PerformanceMonitor.get_count("Docking.stored_count")
	_expect(before >= 1 and not _svc.stores_ships_of_connected_peer(), "stored_count counts it; a peer that is not connected does not keep the instance (count %d)" % before)
	_bus.peer_ships_removed.emit(PEER_FAKE)
	_expect(_svc.stored_at(_mixed.station_key).is_empty() and _svc.state_of(pid) == &"FREE"
			and PerformanceMonitor.get_count("Docking.stored_count") == before - 1,
			"peer_ships_removed deletes the peer's records")
	await _free_ships([s1])


# ─── Destroyed, timeout, cancel ──────────────────────────────────────────────

func _check_destroyed_timeout_cancel() -> void:
	var rank := _cfg.ship_size_order.find(&"fighter")
	var s := _fighter(Vector3(0, 0, 900))
	var sid := s.net_id
	await _frames(2)
	var want := DockingService.choose_berth(_view(_mixed), rank, _pos_of(s))
	_events.clear()
	_request([s], _mixed)
	await _frames(1)
	_expect(_svc.state_of(sid) == &"APPROACHING" and _svc.lane_holder(_mixed.station_key, want) == sid, "far ship holds the lane while it approaches")
	_bus.ship_destroyed.emit(s, s.global_position, "independent")
	_expect(_svc.state_of(sid) == &"FREE" and _svc.lane_holder(_mixed.station_key, want) == 0 and _reason(sid) == "destroyed",
			"ship_destroyed frees the lane (destroyed)")
	await _free_ships([s])

	var t := _fighter(Vector3(0, 0, 900))
	var tid := t.net_id
	await _frames(2)
	var old := _cfg.lane_hold_timeout_sec
	_cfg.lane_hold_timeout_sec = 0.3
	_request([t], _mixed)
	await get_tree().create_timer(0.8).timeout
	_cfg.lane_hold_timeout_sec = old
	_expect(_svc.state_of(tid) == &"FREE" and _reason(tid) == "timeout" and _svc.lane_holder(_mixed.station_key, want) == 0,
			"a lane holder that does not dock is cancelled: timeout, lane free")

	_request([t], _mixed)
	await _frames(1)
	_bus.request_tactical_move.emit([tid], Vector3(10, 0, 10), "replace")
	_expect(_svc.state_of(tid) == &"FREE" and _reason(tid) == "cancelled", "a move order cancels the dock")
	_request([t], _mixed)
	await _frames(1)
	_expect(_svc.state_of(tid) == &"APPROACHING", "a new request after a cancel works")
	await _free_ships([t])
	_expect(_svc.state_of(tid) == &"FREE" and _reason(tid) == "lost", "a ship that leaves the registry ends its entry: lost")
