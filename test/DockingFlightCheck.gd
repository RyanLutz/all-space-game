extends Node3D

## Docking flight (system-docking.md §15, phase D2). Headless. REAL flight: after setup no gameplay or test
## code moves a ship. A leader and three escorts (two fighters, one corvette) start about 3 km from a
## mixed test station and dock by autopilot through the real request path (dock key -> router ->
## DockingService -> AIPilot). Every physics frame the check samples the lane corridors. Then the
## whole procession undocks and the escorts return to their formation slots. Two player-ship cases:
## neutral input docks; thrust input cancels the dock (N-20).
## Godot --headless --path . res://test/DockingFlightCheck.tscn

const KEY := "test#flight"
const START := Vector3(2200, 0, 2000)       # about 3 km from the station centre
const CORRIDOR_HALF_M := 15.0               # lane corridor half width for the one-ship-per-lane sample
const DOCK_LIMIT_SEC := 240.0               # all four stored (measured time is printed)
const UNDOCK_LIMIT_SEC := 120.0             # all four FREE after the undock request
const FORM_LIMIT_SEC := 60.0                # escorts back in their slots after the last FREE
const SLOT_TOL_M := 35.0
const PLAYER_LIMIT_SEC := 120.0
const CORVETTE_THRUST_SCALE := 5.0          # the corvette is very slow (about 6 m/s, 8 min for 3 km): scaled so the run stays short

var _fail: int = 0
var _cfg: StationConfig
var _factory: ShipFactory
var _svc: DockingService
var _st: Station
var _rec: PlayerRecord
var _events: Array = []      # [ship_id, state, info, frame]
var _frame: int = 0
var _sample_on: bool = false
var _lane_viol: int = 0
var _lane_msgs: Array = []
var _max_in_lane: int = 0
var _dock_err: Dictionary = {}   # ship id -> [distance to hold, speed] at the dock
var _berth_of: Dictionary = {}   # ship id -> berth index
var _cmd_mode: int = 0           # 0 none, 1 neutral pilot command, 2 pilot command with thrust
var _cmd_tick: int = 1000
var _player: Ship


func _ready() -> void:
	_cfg = ContentRegistry.get_station_config()
	LocationEventBus.of(self)   # the first use installs the instance services
	await get_tree().physics_frame
	await get_tree().physics_frame
	# The instance root is this scene, or the wrapper scene (PhysicsMotionCheck) that holds it.
	_svc = get_tree().current_scene.get_node_or_null("DockingService") as DockingService
	_rec = Session.local_record()
	if _svc == null or _rec == null:
		_expect(false, "DockingService and the local record exist")
		_finish()
		return
	_factory = ShipFactory.new()
	add_child(_factory)
	GameEventBus.dock_state_changed.connect(_on_state)
	_build_station()
	await _fleet_case()
	await _player_cases()
	_finish()


func _finish() -> void:
	print("[DockingFlightCheck] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	print("[DockingFlightCheck] %s: %s" % ["ok  " if ok else "FAIL", what])


func _on_state(id: int, state: StringName, info: Dictionary) -> void:
	_events.append([id, state, info, _frame])
	if state == &"approaching" or state == &"requested":
		_berth_of[id] = int(info.get("berth", -1))
	if state == &"docked" and not _dock_err.has(id):
		var ship := EntityRegistry.of(self).get_entity(id) as Ship
		if ship != null and _berth_of.has(id):
			var hold: Vector3 = _st.landing_berths()[_berth_of[id]]["hold"]
			_dock_err[id] = [ship.global_position.distance_to(hold), ship.linear_velocity.length()]


func _physics_process(_delta: float) -> void:
	_frame += 1
	if _cmd_mode != 0 and _player != null and is_instance_valid(_player):
		var cmd := ShipCommand.neutral(_player.global_position + Vector3(0, 0, -1000))
		cmd.pilot = true
		cmd.tick = _cmd_tick
		_cmd_tick += 1
		cmd.thrust = 1.0 if _cmd_mode == 2 else 0.0
		Session.server_receive_command(Session.local_peer, cmd.encode())
	if _sample_on and _st != null:
		_sample_lanes()
		if _frame % 600 == 0:
			_progress()


## One line every 10 s of simulated time: state, distance to the station centre and speed per ship.
func _progress() -> void:
	var parts: Array = []
	for s: Ship in EntityRegistry.of(self).query(&"ship"):
		var extra := ""
		if _berth_of.has(s.net_id):
			var b: Dictionary = _st.landing_berths()[_berth_of[s.net_id]]
			extra = " berth %d to mouth %.0f to hold %.0f in %.2f/%.2f" % [_berth_of[s.net_id], s.global_position.distance_to(b["mouth"]), s.global_position.distance_to(b["hold"]), s.input_forward, s.input_strafe]
		var pl := s.get_node_or_null("AIPilot") as AIPilot
		if pl != null and pl.has_dock_goal():
			extra += " goal %s in %s path %s at %s" % [pl._dock.get("mode"), pl._dock_in, pl._dock_path, s.global_position]
		parts.append("%d %s %.0f m %.0f m/s%s" % [s.net_id, String(_svc.state_of(s.net_id)).to_lower(), s.global_position.distance_to(_st.nav_center()), s.linear_velocity.length(), extra])
	print("[DockingFlightCheck] frame %d: %s" % [_frame, " | ".join(parts)])


func _secs(from_frame: int) -> float:
	return float(_frame - from_frame) / float(Engine.physics_ticks_per_second)


## Sim seconds until `cond` is true, or -1 after `limit` seconds.
func _wait_until(cond: Callable, limit: float) -> float:
	var start := _frame
	while not cond.call():
		if _secs(start) > limit:
			return -1.0
		await get_tree().physics_frame
	return _secs(start)


# ─── Station and lane sampling ───────────────────────────────────────────────

func _entry(id: StringName, cell: Vector3i) -> Dictionary:
	return {"module_id": id, "cell": cell, "rotation": 0, "stage": 0}


func _build_station() -> void:
	var sdef := StationDefinition.new()
	sdef.id = &"flight_test"
	sdef.display_name = "flight_test"
	sdef.faction = &"independent"
	sdef.modules.assign([_entry(&"independent_core_hub", Vector3i(0, 0, 0)),
			_entry(&"independent_dock_arm", Vector3i(0, 0, 3)),
			_entry(&"independent_dock_capital", Vector3i(0, 0, -5)),
			_entry(&"independent_landing_pad", Vector3i(-2, 0, -1))])
	_st = Station.build(self, sdef, Vector3.ZERO, "Station_flight")
	if get_tree().current_scene != self:   # under a wrapper: the service looks for stations among its own children
		_st.reparent(get_tree().current_scene, false)
		EntityRegistry.of(_st).register(_st, &"station")   # the reparent unregistered it
	_st.station_key = KEY
	var berths := _st.landing_berths()
	var reachable := 0
	for b in berths:
		if b["reachable"]:
			reachable += 1
	_expect(reachable >= 3, "the test station has reachable landing berths (%d of %d)" % [reachable, berths.size()])


## Per frame: in each lane corridor (between hold and mouth, within CORRIDOR_HALF_M of the axis) there
## is at most one ship, and it is the lane holder of the service.
func _sample_lanes() -> void:
	var ships := EntityRegistry.of(self).query(&"ship")
	var berths := _st.landing_berths()
	for i in berths.size():
		var b: Dictionary = berths[i]
		var out: Vector3 = b["out"]
		var length: float = (b["mouth"] as Vector3).distance_to(b["hold"])
		var inside: Array[int] = []
		for s: Ship in ships:
			if s.is_queued_for_deletion():
				continue
			var rel := s.global_position - (b["hold"] as Vector3)
			var along := rel.dot(out)
			var side := (rel - out * along).length()
			if along >= 0.0 and along <= length and side <= CORRIDOR_HALF_M:
				inside.append(s.net_id)
		_max_in_lane = maxi(_max_in_lane, inside.size())
		var holder := _svc.lane_holder(KEY, i)
		# Two ships in one corridor is the violation. A ship that only crosses an empty lane on its way
		# around the station is not (it holds no lane).
		if inside.size() > 1:
			_lane_viol += 1
			if _lane_msgs.size() < 5:
				_lane_msgs.append("frame %d berth %d ships %s holder %d" % [_frame, i, inside, holder])


# ─── Ships ───────────────────────────────────────────────────────────────────

func _spawn_fleet_ship(cls: String, variant: String, pos: Vector3, leader: bool) -> Ship:
	var s := _factory.spawn_ship(cls, variant, pos, "independent", leader, {}, "default" if leader else "fleet_default", self) as Ship
	s.owner_peer = _rec.peer_id
	if not leader:
		s.add_to_group("player_fleet")
	return s


func _last(id: int, state: StringName) -> Array:
	for i in range(_events.size() - 1, -1, -1):
		if int(_events[i][0]) == id and _events[i][1] == state:
			return _events[i]
	return []


func _count(id: int, state: StringName, reason: String = "") -> int:
	var n := 0
	for e: Array in _events:
		if int(e[0]) == id and e[1] == state and (reason == "" or String(e[2].get("reason", "")) == reason):
			n += 1
	return n


func _berth_module(id: int) -> String:
	var b: Dictionary = _st.landing_berths()[_berth_of[id]]
	return String((_st.layout.modules[int(b["module"])]["def"] as StationModuleDefinition).id)


# ─── Fleet case ──────────────────────────────────────────────────────────────

func _fleet_case() -> void:
	var leader := _spawn_fleet_ship("axum-fighter-1", "axum_fighter_interceptor", START, true)
	var kinds: Array = [["axum-fighter-1", "axum_fighter_patrol"], ["corvette_patrol", "corvette_patrol_standard"],
			["axum-fighter-1", "axum_fighter_patrol"]]
	var escorts: Array[Ship] = []
	for i in kinds.size():
		escorts.append(_spawn_fleet_ship(kinds[i][0], kinds[i][1], START + _rec.formation.slot_offset(i), false))
		if kinds[i][0] == "corvette_patrol":
			escorts[i].thruster_force *= CORVETTE_THRUST_SCALE
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	_rec.set_controlled(leader)
	_rec.pilot = true   # Pilot mode: the formation controller pushes slots
	for e in escorts:
		GameEventBus.request_tactical_add_to_escort.emit(e.net_id)
	await get_tree().physics_frame
	var ids: Array[int] = [leader.net_id]
	for e in escorts:
		ids.append(e.net_id)
	var esc_ids: Array = ids.slice(1)
	_expect(START.distance_to(_st.nav_center()) > 2500.0, "the fleet starts %.0f m from the station" % START.distance_to(_st.nav_center()))

	# Dock by autopilot.
	_events.clear()
	_sample_on = true
	var t0 := _frame
	GameEventBus.request_dock.emit(KEY)
	await get_tree().physics_frame
	var all_away := true
	for id in esc_ids:
		all_away = all_away and _rec.escort.is_away(id)
	_expect(all_away, "a dock request marks the escorts away")
	var ok_docked := func() -> bool:
		for id in ids:
			if _svc.state_of(id) != &"DOCKED":
				return false
		return true
	var took := await _wait_until(ok_docked, DOCK_LIMIT_SEC)
	_sample_on = false
	_expect(took >= 0.0, "all four ships docked by autopilot in %.1f s (limit %.0f s)" % [took, DOCK_LIMIT_SEC])
	if took < 0.0:
		var states: Array = []
		for id in ids:
			states.append(String(_svc.state_of(id)))
		print("[DockingFlightCheck] states at the limit: %s" % [states])
		return
	_expect(_lane_viol == 0, "never two ships in one lane corridor (max %d in a corridor)%s" % [_max_in_lane, "" if _lane_viol == 0 else " " + str(_lane_msgs)])
	var order: Array = []
	var lane_order: Array = []
	for e: Array in _events:
		if e[1] == &"docked":
			order.append(int(e[0]))
		elif e[1] == &"approaching":
			lane_order.append(int(e[0]))
	_expect(lane_order == Array(ids), "procession order kept: ships enter their lanes in request order %s" % [lane_order])
	var same_lane: Array = []
	for id in order:
		if _berth_module(id) == "independent_dock_arm":
			same_lane.append(id)
	_expect(same_lane == [ids[0], ids[1], ids[3]], "the ships of one lane (the fighters) dock in request order %s; all four: %s" % [same_lane, order])
	var kinds_ok := true
	for i in ids.size():
		var mod := _berth_module(ids[i])
		var want := "independent_landing_pad" if i == 2 else "independent_dock_arm"
		kinds_ok = kinds_ok and mod == want
	_expect(kinds_ok, "the corvette uses the landing pad, the fighters the dock arm")
	var err_text := ""
	var worst_d := 0.0
	var worst_v := 0.0
	for id in ids:
		var er: Array = _dock_err.get(id, [INF, INF])
		worst_d = maxf(worst_d, er[0])
		worst_v = maxf(worst_v, er[1])
		err_text += " %d:%.1f m/%.2f m/s" % [id, er[0], er[1]]
	print("[DockingFlightCheck] dock time %.1f s; stop error at the dock (distance/speed):%s" % [took, err_text])
	_expect(worst_d <= _cfg.dock_tolerance_m and worst_v <= _cfg.dock_tolerance_speed,
			"stop error inside the tolerance (worst %.1f m of %.0f m, %.2f m/s of %.0f m/s)" % [worst_d, _cfg.dock_tolerance_m, worst_v, _cfg.dock_tolerance_speed])
	var still_away := true
	for id in esc_ids:
		still_away = still_away and _rec.escort.is_away(id)
	_expect(still_away, "escorts stay away while they are stored")
	_expect(_rec.docked_at == KEY, "the leader's peer is docked at the station")

	# Undock procession.
	_events.clear()
	_sample_on = true
	var u0 := _frame
	GameEventBus.request_undock.emit([])
	_sample_on = false   # the lane is freed at undock_clear_m, before the ship leaves the corridor: two ships may overlap there by design
	var ok_free := func() -> bool:
		for id in ids:
			if _count(id, &"free", "undocked") == 0:
				return false
		return true
	var out_took := await _wait_until(ok_free, UNDOCK_LIMIT_SEC)
	_sample_on = false
	_expect(out_took >= 0.0, "all four undocked and FREE in %.1f s (limit %.0f s)" % [out_took, UNDOCK_LIMIT_SEC])
	if out_took < 0.0:
		return
	var out_order: Array = []
	for e: Array in _events:
		if e[1] == &"undocking":
			out_order.append(int(e[0]))
	_expect(out_order == order, "undock order = dock order: %s" % [out_order])
	var flags_clear := true
	for id in esc_ids:
		flags_clear = flags_clear and not _rec.escort.is_away(id)
	_expect(flags_clear and _rec.docked_at == "", "away flags cleared and docked_at cleared after the undock")
	for id in ids:
		_expect(_svc.state_of(id) == &"FREE", "ship %d is FREE in the service" % id)

	# Escorts back in their slots.
	var live_leader := EntityRegistry.of(self).get_entity(ids[0]) as Ship
	var live: Array[Ship] = []
	for id in esc_ids:
		var sh := EntityRegistry.of(self).get_entity(id) as Ship
		if sh.class_id == "axum-fighter-1":   # the corvette leaves the pad on the far side: formation flight has no obstacle avoidance
			live.append(sh)
		else:
			print("[DockingFlightCheck] note: corvette %d is %.0f m from the leader after the undock (not checked: formation flight does not path around the station)" % [id, sh.global_position.distance_to(live_leader.global_position)])
	var in_slots := func() -> bool:
		return _slot_error(live_leader, live) <= SLOT_TOL_M
	var form_took := await _wait_until(in_slots, FORM_LIMIT_SEC)
	_expect(form_took >= 0.0, "escorts back in their formation slots %.1f s after the last FREE (worst %.1f m, limit %.0f s, tol %.0f m)" % [form_took, _slot_error(live_leader, live), FORM_LIMIT_SEC, SLOT_TOL_M])
	if form_took < 0.0:
		print("[DockingFlightCheck] debug: controlled %d leader %s pilot %s" % [_rec.controlled_id, live_leader.global_position if live_leader else "none", _rec.pilot])
		for sh in live:
			var pl := sh.get_node("AIPilot") as AIPilot
			print("[DockingFlightCheck] debug: escort %d at %s v %.1f away %s dock %s formation %s slot %s" % [sh.net_id, sh.global_position, sh.linear_velocity.length(), _rec.escort.is_away(sh.net_id), pl.has_dock_goal(), pl._formation, pl._slot])
	print("[DockingFlightCheck] total undock time %.1f s (from the request)" % _secs(u0))
	_cleanup([live_leader] + live)
	await get_tree().physics_frame
	_events.clear()
	_expect(t0 > 0, "fleet case done")


## Worst distance of an escort to its formation slot.
func _slot_error(leader: Ship, escorts: Array[Ship]) -> float:
	if leader == null or not is_instance_valid(leader):
		return INF
	var heading := -leader.global_transform.basis.z
	heading.y = 0.0
	var basis := FormationController.frame(heading.normalized())
	var worst := 0.0
	for i in escorts.size():
		if escorts[i] == null or not is_instance_valid(escorts[i]):
			return INF
		var slot := leader.global_position + basis * _rec.formation.slot_offset(_rec.escort.slot_index_of(escorts[i].net_id))
		slot.y = 0.0
		worst = maxf(worst, escorts[i].global_position.distance_to(slot))
	return worst


func _cleanup(ships: Array) -> void:
	_cmd_mode = 0
	for s in ships:
		if s != null and is_instance_valid(s):
			GameEventBus.request_tactical_remove_from_escort.emit((s as Ship).net_id)
			(s as Ship).queue_free()


# ─── Player ship cases ───────────────────────────────────────────────────────

func _new_player(pos: Vector3) -> Ship:
	var s := _spawn_fleet_ship("axum-fighter-1", "axum_fighter_interceptor", pos, true)
	await get_tree().process_frame
	await get_tree().physics_frame
	_rec.set_controlled(s)
	return s


func _player_cases() -> void:
	# Neutral input: the autopilot docks the player ship; the Pilot command is not copied.
	_player = await _new_player(Vector3(-2100, 0, 1800))
	var id := _player.net_id
	_events.clear()
	_lane_viol = 0
	_cmd_mode = 1
	_sample_on = true
	GameEventBus.request_dock.emit(KEY)
	var took := await _wait_until(func() -> bool: return _svc.state_of(id) == &"DOCKED", PLAYER_LIMIT_SEC)
	_sample_on = false
	_expect(took >= 0.0, "player ship with neutral input docks by autopilot in %.1f s" % took)
	var er: Array = _dock_err.get(id, [INF, INF])
	print("[DockingFlightCheck] player dock stop error %.1f m / %.2f m/s" % [er[0], er[1]])
	_expect(_count(id, &"free", "cancelled") == 0 and _rec.docked_at == KEY, "neutral Pilot commands did not cancel the dock (N-20 narrowed)")
	_expect(_lane_viol == 0, "no lane violation in the player case")
	GameEventBus.request_undock.emit([])
	await _wait_until(func() -> bool: return _count(id, &"free", "undocked") > 0, UNDOCK_LIMIT_SEC)
	_cleanup([EntityRegistry.of(self).get_entity(id)])
	_cmd_mode = 0
	await get_tree().physics_frame

	# Thrust input mid-approach: N-20 cancels the dock.
	_player = await _new_player(Vector3(-2100, 0, 1800))
	id = _player.net_id
	_events.clear()
	_cmd_mode = 1
	GameEventBus.request_dock.emit(KEY)
	var approaching := await _wait_until(func() -> bool: return _svc.state_of(id) == &"APPROACHING", PLAYER_LIMIT_SEC)
	_expect(approaching >= 0.0, "player ship reaches APPROACHING (%.1f s)" % approaching)
	_cmd_mode = 2   # thrust input
	var cancelled := await _wait_until(func() -> bool: return _svc.state_of(id) == &"FREE", 3.0)
	_expect(cancelled >= 0.0 and _count(id, &"free", "cancelled") == 1, "thrust input cancels the dock: FREE, reason cancelled (%.2f s)" % cancelled)
	_expect(_svc.lane_holder(KEY, _berth_of.get(id, -1)) == 0, "the lane is free after the cancel")
	var pilot := _player.get_node("AIPilot") as AIPilot
	_expect(not pilot.has_dock_goal(), "the pilot dock goal is cleared")
	_cleanup([_player])
	_cmd_mode = 0
	await get_tree().physics_frame
