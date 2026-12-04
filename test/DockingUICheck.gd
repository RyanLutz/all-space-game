extends Node3D

## DockPanel (system-docking.md §12, phase D3). Headless: feeds dock_state_changed events and checks
## the panel text lines, the request that the dock key sends per state, and PlayerState.docked_at.
## Godot --headless --path . res://test/DockingUICheck.tscn

class StubStation extends Node3D:
	var nav_radius: float = 100.0
	var station_key: String = ""
	func nav_center() -> Vector3:
		return global_position

var _fail: int = 0
var _panel: DockPanel
var _sent: Array = []   # [signal name, args]


func _ready() -> void:
	await get_tree().physics_frame
	_panel = DockPanel.new()
	add_child(_panel)
	GameEventBus.request_dock.connect(func(k: String) -> void: _sent.append(["dock", k]))
	GameEventBus.request_undock.connect(func(ids: Array) -> void: _sent.append(["undock", ids]))
	GameEventBus.request_tactical_stop.connect(func(ids: Array) -> void: _sent.append(["stop", ids]))
	var cfg := ContentRegistry.get_station_config()

	# Free, no ship: no station in range, nothing sent.
	_panel.on_dock_key()
	_expect(_sent.is_empty(), "free, no ship: nothing is sent")
	_expect(_panel.lines() == [UITokens.DOCK_TEXT_NO_STATION], "free, no ship: NO STATION IN RANGE")

	# Pure pick: nearest edge within range.
	var near := _stub("test#near", Vector3(1000, 0, 0))
	var far := _stub("test#far", Vector3(cfg.dock_request_range_m + 5000.0, 0, 0))
	_expect(DockPanel.nearest_station_key(Vector3.ZERO, [far, near]) == "test#near", "nearest station inside range is chosen")
	_expect(DockPanel.nearest_station_key(Vector3.ZERO, [far]) == "", "station beyond the range gives no key")

	# Key with a real ship and a station in the registry.
	var factory := ShipFactory.new()
	add_child(factory)
	var ship := factory.spawn_ship("axum-fighter-1", "axum_fighter_interceptor", Vector3.ZERO, "independent", true, {}, "default", self) as Ship
	await get_tree().physics_frame
	PlayerState.set_active_ship(ship)
	var reg := EntityRegistry.of(self)
	reg.register(near, &"station")
	reg.register(far, &"station")
	_panel.on_dock_key()
	_expect(_sent == [["dock", "test#near"]], "free, station in range: request_dock(nearest key)")
	_sent.clear()
	# The real action path too.
	var ev := InputEventAction.new()
	ev.action = &"dock"
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(_sent == [["dock", "test#near"]], "the dock action reaches the panel and sends request_dock")
	_sent.clear()

	# requested
	var info := {"controlled": true, "station_key": "test#near", "station_name": "ALPHA", "berth": 1, "class_max": "corvette",
			"mouth": Vector3(0, 0, 500), "entry": Vector3.ZERO, "hold": Vector3(0, 0, 100), "exit": Vector3.ZERO,
			"bands": [{"distance": 1000.0, "max_speed": 40.0}, {"distance": 100.0, "max_speed": 5.0}],
			"wait_point": Vector3(0, 0, 600), "ahead": 0}
	GameEventBus.dock_state_changed.emit(ship.net_id, &"requested", info)
	_expect(_panel.lines() == ["DOCKING  ALPHA · BERTH 2 · CORVETTE", UITokens.DOCK_TEXT_RUNWAY, UITokens.DOCK_TEXT_AUTOPILOT],
			"requested: head, TO RUNWAY, autopilot hint (%s)" % [_panel.lines()])
	var w := info.duplicate()
	w["ahead"] = 2
	GameEventBus.dock_state_changed.emit(ship.net_id, &"requested", w)
	_expect(_panel.lines()[1] == "WAITING · 2 AHEAD", "requested with ships ahead: WAITING · 2 AHEAD")
	_panel.on_dock_key()
	_expect(_sent == [["stop", [ship.net_id]]], "requested: the dock key sends request_tactical_stop([own id])")
	_sent.clear()

	# approaching: ship at 300 m from hold, at rest -> band 1000 applies (40)
	GameEventBus.dock_state_changed.emit(ship.net_id, &"approaching", info)
	ship.global_position = Vector3(0, 0, 100.0 - 300.0)   # test setup only
	_panel._refresh()
	var l := _panel.lines()
	_expect(l.size() == 5 and l[0] == UITokens.DOCK_TEXT_APPROACH and l[1] == "DIST 300 M" and l[3] == "LIMIT 40.0 M/S" and l[4] == UITokens.DOCK_TEXT_AUTOPILOT,
			"approaching: DIST, SPEED, LIMIT from the bands (%s)" % [l])
	ship.global_position = Vector3(0, 0, 100.0 - 5000.0)
	_panel._refresh()
	_expect(_panel.lines()[3] == UITokens.DOCK_TEXT_NO_LIMIT, "approaching beyond the bands: no limit")
	_panel.on_dock_key()
	_expect(_sent == [["stop", [ship.net_id]]], "approaching: the dock key cancels")
	_sent.clear()
	_expect(PlayerState.docked_at == "", "docked_at empty while approaching")

	# docked
	GameEventBus.dock_state_changed.emit(ship.net_id, &"docked", {"controlled": true, "station_key": "test#near", "station_name": "ALPHA",
			"role": "hub", "services": [&"repair"], "fleet_docked": 2, "waiting": false})
	_expect(PlayerState.docked_at == "test#near", "docked_at follows the docked event")
	_expect(_panel.lines() == ["DOCKED  ALPHA", "FLEET DOCKED: 2", UITokens.DOCK_TEXT_UNDOCK], "docked: station, fleet, undock hint (%s)" % [_panel.lines()])
	_panel.on_dock_key()
	_expect(_sent == [["undock", []]], "docked: the dock key sends request_undock([])")
	_sent.clear()
	GameEventBus.dock_state_changed.emit(ship.net_id, &"docked", {"controlled": true, "station_key": "test#near", "station_name": "ALPHA",
			"role": "hub", "services": [], "fleet_docked": 0, "waiting": true})
	_expect(_panel.lines()[-1] == UITokens.DOCK_TEXT_UNDOCK_WAIT, "docked, waiting: UNDOCK: WAITING FOR LANE")
	# An escort event must not change the view.
	GameEventBus.dock_state_changed.emit(999, &"free", {"controlled": false, "reason": "cancelled"})
	_expect(PlayerState.docked_at == "test#near" and _panel.state() == &"docked", "a non-controlled event is ignored")

	# undocking
	GameEventBus.dock_state_changed.emit(ship.net_id, &"undocking", {"controlled": true, "station_key": "test#near", "exit": Vector3.ZERO})
	_expect(_panel.lines() == [UITokens.DOCK_TEXT_UNDOCKING] and PlayerState.docked_at == "", "undocking: UNDOCKING, docked_at cleared")
	_panel.on_dock_key()
	_expect(_sent.is_empty(), "undocking: the dock key sends nothing")

	# free with reasons
	for reason in UITokens.DOCK_REASON_TEXT:
		GameEventBus.dock_state_changed.emit(ship.net_id, &"free", {"controlled": true, "reason": reason})
		_expect(_panel.lines() == ["DOCK " + UITokens.DOCK_REASON_TEXT[reason]], "free '%s': DOCK %s" % [reason, UITokens.DOCK_REASON_TEXT[reason]])
	GameEventBus.dock_state_changed.emit(ship.net_id, &"free", {"controlled": true, "reason": "undocked"})
	_expect(_panel.lines().is_empty() and not _panel.is_panel_visible(), "free 'undocked': panel hidden")
	_expect(UITokens.WARP_REASON_TEXT.has("docked"), "WARP_REASON_TEXT has docked")

	print("[DockingUICheck] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _stub(key: String, pos: Vector3) -> StubStation:
	var s := StubStation.new()
	s.station_key = key
	add_child(s)
	s.global_position = pos
	return s


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	print("[DockingUICheck] %s: %s" % ["ok  " if ok else "FAIL", what])
