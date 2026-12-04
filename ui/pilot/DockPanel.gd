extends Control
class_name DockPanel

## Dock key, text panel and lane drawing for docking (system-docking.md §12). Client UI only.
## Child of PilotHUD. Reads the `dock` action, tracks the controlled ship's dock state from
## GameEventBus.dock_state_changed (controlled = true) and sends requests on the bus.
## The panel is full-rect (mouse ignored) so `_draw` can paint the lane; the text box sits
## under the warp panel at the top left. Screen-space points are for UI drawing only.

const MAX_LINES := 5

var _state: StringName = &"free"
var _info: Dictionary = {}
var _own_id: int = 0                 # ship id of the last controlled-ship event
var _msg: String = ""                # refusal / cancel text
var _msg_until: int = 0
var _panel: PanelContainer
var _labels: Array[Label] = []
var _lines: Array[String] = []
var _over: bool = false             # speed above the current band limit


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_panel()
	GameEventBus.dock_state_changed.connect(_on_dock_state_changed)
	_refresh()


func _build_panel() -> void:
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = UITokens.SURFACE
	style.border_color = UITokens.GREY_20
	style.set_border_width_all(1)
	_panel.add_theme_stylebox_override("panel", style)
	_panel.offset_left = UITokens.DOCK_PANEL_LEFT
	_panel.offset_top = UITokens.DOCK_PANEL_TOP
	_panel.custom_minimum_size = Vector2(UITokens.DOCK_PANEL_WIDTH, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	_panel.add_child(margin)
	var vbox := VBoxContainer.new()
	margin.add_child(vbox)
	for i in MAX_LINES:
		var l := Label.new()
		l.add_theme_color_override("font_color", UITokens.GREY_80)
		UITokens.apply_font_data(l, UITokens.SIZE_COORD)
		vbox.add_child(l)
		_labels.append(l)


# ─── Read-only getters (tests) ───────────────────────────────────────────────

func lines() -> Array[String]:
	return _lines


func state() -> StringName:
	return _state


func is_panel_visible() -> bool:
	return _panel.visible


# ─── Events ──────────────────────────────────────────────────────────────────

func _on_dock_state_changed(ship_id: int, state: StringName, info: Dictionary) -> void:
	if not info.get("controlled", false):
		return
	_own_id = ship_id
	_state = state
	_info = info
	if state == &"free":
		var reason := String(info.get("reason", ""))
		_msg = ""
		_msg_until = 0
		if reason != "undocked":
			_msg = UITokens.DOCK_TEXT_FREE % UITokens.DOCK_REASON_TEXT.get(reason, reason.to_upper())
			_msg_until = Time.get_ticks_msec() + int(UITokens.WARP_MSG_SEC * 1000.0)
	else:
		_msg_until = 0
	_refresh()


func _process(_delta: float) -> void:
	if _state == &"approaching" or _msg_until > 0:
		_refresh()
	if _state in [&"requested", &"approaching", &"undocking"]:
		queue_redraw()


# ─── Dock key ────────────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"dock") and not event.is_echo():
		on_dock_key()
		get_viewport().set_input_as_handled()


## What the dock key does in the current state (§12.1).
func on_dock_key() -> void:
	if PlayerState.game_mode != "pilot":
		return
	match _state:
		&"requested", &"approaching":
			GameEventBus.request_tactical_stop.emit([_own_id])
		&"docked":
			GameEventBus.request_undock.emit([])
		&"undocking":
			pass
		_:
			var ship := PlayerState.get_active_ship()
			var key := nearest_station_key(ship.global_position, EntityRegistry.of(ship).query(&"station")) \
					if ship != null else ""
			if key == "":
				_msg = UITokens.DOCK_TEXT_NO_STATION
				_msg_until = Time.get_ticks_msec() + int(UITokens.WARP_MSG_SEC * 1000.0)
				_refresh()
			else:
				GameEventBus.request_dock.emit(key)


## Key of the nearest station (distance to the edge of its nav circle) within the request range,
## or "" when none. `stations` hold nodes with nav_center(), nav_radius and station_key.
static func nearest_station_key(pos: Vector3, stations: Array) -> String:
	var range_m := ContentRegistry.get_station_config().dock_request_range_m
	var best := ""
	var best_d := INF
	for st in stations:
		var c: Vector3 = st.nav_center()
		var d := Vector2(pos.x - c.x, pos.z - c.z).length() - float(st.nav_radius)
		if d <= range_m and d < best_d:
			best_d = d
			best = String(st.station_key)
	return best


# ─── Text ────────────────────────────────────────────────────────────────────

func _local_ship() -> Ship:
	return PlayerState.get_active_ship() as Ship


func _refresh() -> void:
	var out: Array[String] = []
	if _msg_until > 0 and Time.get_ticks_msec() >= _msg_until:
		_msg_until = 0
		_msg = ""
	match _state:
		&"requested":
			out.append(UITokens.DOCK_TEXT_HEAD % [String(_info.get("station_name", "")).to_upper(),
					int(_info.get("berth", 0)) + 1, String(_info.get("class_max", "")).to_upper()])
			var ahead := int(_info.get("ahead", 0))
			out.append(UITokens.DOCK_TEXT_RUNWAY if ahead == 0 else UITokens.DOCK_TEXT_WAITING % ahead)
			out.append(UITokens.DOCK_TEXT_AUTOPILOT)
		&"approaching":
			out.append(UITokens.DOCK_TEXT_APPROACH)
			var ship := _local_ship()
			var bands: Array = _info.get("bands", [])
			var hold: Vector3 = _info.get("hold", Vector3.ZERO)
			var dist := 0.0
			var speed := 0.0
			if ship != null:
				dist = Vector2(ship.global_position.x - hold.x, ship.global_position.z - hold.z).length()
				speed = ship.get_display_velocity().length()
			var limit := BerthDefinition.limit_at(bands, dist)
			_over = speed > limit
			out.append(UITokens.DOCK_TEXT_DIST % dist)
			out.append(UITokens.DOCK_TEXT_SPEED % speed)
			out.append(UITokens.DOCK_TEXT_LIMIT % limit if limit != INF else UITokens.DOCK_TEXT_NO_LIMIT)
			out.append(UITokens.DOCK_TEXT_AUTOPILOT)
		&"docked":
			out.append(UITokens.DOCK_TEXT_DOCKED % String(_info.get("station_name", "")).to_upper())
			var fleet := int(_info.get("fleet_docked", 0))
			if fleet > 0:
				out.append(UITokens.DOCK_TEXT_FLEET % fleet)
			out.append(UITokens.DOCK_TEXT_UNDOCK_WAIT if _info.get("waiting", false) else UITokens.DOCK_TEXT_UNDOCK)
		&"undocking":
			out.append(UITokens.DOCK_TEXT_UNDOCKING)
		_:
			if _msg != "":
				out.append(_msg)
	_lines = out
	_panel.visible = not out.is_empty()
	for i in MAX_LINES:
		_labels[i].text = out[i] if i < out.size() else ""
		_labels[i].visible = i < out.size()
	# Over the band limit: the SPEED line (row 2) turns warning colour; every other row is normal.
	for i in MAX_LINES:
		_labels[i].add_theme_color_override("font_color",
				UITokens.DOCK_OVER_LIMIT if (_state == &"approaching" and i == 2 and _over) else UITokens.GREY_80)
	_panel.size = Vector2(UITokens.DOCK_PANEL_WIDTH, 0)   # shrink to the content


# ─── Lane drawing ────────────────────────────────────────────────────────────

func _screen(cam: Camera3D, p: Vector3) -> Vector2:
	return cam.unproject_position(p)


func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or PlayerState.game_mode != "pilot":
		return
	match _state:
		&"requested":
			var mouth: Vector3 = _info.get("mouth", Vector3.ZERO)
			var hold: Vector3 = _info.get("hold", Vector3.ZERO)
			_lane(cam, mouth, hold)
			var wp: Vector3 = _info.get("wait_point", mouth)
			if not cam.is_position_behind(wp):
				draw_arc(_screen(cam, wp), UITokens.DOCK_MARKER_RADIUS, 0.0, TAU, 24, UITokens.DOCK_RING, UITokens.DOCK_LANE_WIDTH)
		&"approaching":
			var hold: Vector3 = _info.get("hold", Vector3.ZERO)
			_lane(cam, _info.get("mouth", hold), hold)
			if not cam.is_position_behind(hold):
				var tol := ContentRegistry.get_station_config().dock_tolerance_m
				var c := _screen(cam, hold)
				var r := c.distance_to(_screen(cam, hold + Vector3(tol, 0, 0)))
				draw_arc(c, maxf(r, UITokens.DOCK_MARKER_RADIUS), 0.0, TAU, 32, UITokens.DOCK_RING, UITokens.DOCK_LANE_WIDTH)
		&"undocking":
			var exit: Vector3 = _info.get("exit", Vector3.ZERO)
			var out := _lane_out(exit)
			if out != Vector3.ZERO:
				_lane(cam, exit, exit + out * ContentRegistry.get_station_config().undock_clear_m)


func _lane(cam: Camera3D, a: Vector3, b: Vector3) -> void:
	if cam.is_position_behind(a) or cam.is_position_behind(b):
		return
	draw_line(_screen(cam, a), _screen(cam, b), UITokens.DOCK_LANE, UITokens.DOCK_LANE_WIDTH)


## Unit vector out of the berth whose exit is `exit` (from the station's berth data), or ZERO.
func _lane_out(exit: Vector3) -> Vector3:
	var ship := _local_ship()
	if ship == null:
		return Vector3.ZERO
	for st in EntityRegistry.of(ship).query(&"station"):
		if String(st.station_key) != String(_info.get("station_key", "")):
			continue
		for b: Dictionary in st.landing_berths():
			if (b["exit"] as Vector3).distance_to(exit) < 1.0:
				return b["out"]
	return Vector3.ZERO
