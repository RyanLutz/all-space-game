extends Control
class_name SystemMap

## System map (client, system-locations.md §8). A window (~80 % of the screen) with the drawn
## map (SystemMapView: star(s), orbits, belts, location dots) and a location list; a click on a
## dot or a row selects, the row's WARP button emits request_warp(id). Reads definitions from
## LocationDirectory, never instance state. Also turns a galaxy-map jump confirm
## (warp_destination_selected) into request_warp to that system's arrival location.
## Owns the SYSTEM / GALAXY view switch of the map screen (system-galaxy_map.md §4.1).

var _current: StringName = &""
var _panel: PanelContainer
var _title: Label
var _map: SystemMapView
var _list: VBoxContainer
var _rows: Dictionary = {}   # location id → { row, select: Button, warp: Button (null = current) }
var _selected: StringName = &""
var _cancel: Button
var _switch: HBoxContainer
var _btn_system: Button
var _btn_galaxy: Button
var _galaxy_open: bool = false
var _layer: CanvasLayer   # own layer so the window draws above HUD and tactical panels
var _transits: Dictionary = {}   # lead net_id → WarpTransit (every player's in-system transit, Q4)
var _hint: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer = CanvasLayer.new()
	_layer.layer = UITokens.MAP_CANVAS_LAYER
	add_child(_layer)
	_build()
	_panel.visible = false
	_build_switch()
	GameEventBus.shown_location_changed.connect(func(id: StringName) -> void:
		_current = id
		if _panel.visible:
			_refresh())
	GameEventBus.warp_transit_changed.connect(func(d: Dictionary) -> void:
		var w := WarpTransit.from_dict(d)
		var had_own := _own_transit() != null
		_transits[w.net_id] = w
		if _panel.visible and had_own != (_own_transit() != null):
			_refresh())
	GameEventBus.warp_transit_ended.connect(func(net_id: int) -> void:
		_transits.erase(net_id)
		for k in [&"path", &"flip", &"fleet"]:
			_map.clear_overlay(StringName("tr_%d_%s" % [net_id, k])))
	GameEventBus.warp_destination_selected.connect(func(system_id: StringName) -> void:
		GameEventBus.request_warp.emit(LocationDirectory.arrival_of(system_id)))
	GameEventBus.game_mode_changed.connect(func(_o: String, n: String) -> void:
		_galaxy_open = n == "galaxy_map"
		if _galaxy_open:
			_set_open(false)
		_update_switch())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_system_map"):
		if _galaxy_open:
			_show_system_view()
		else:
			_set_open(not _panel.visible)
		get_viewport().set_input_as_handled()
	elif _panel.visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_set_open(false)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	var ship = PlayerState.get_active_ship()
	_cancel.visible = is_instance_valid(ship) and ship.warp_state == "CHARGING"
	if _panel.visible:
		_draw_transits()
		_update_rows()


## Own fleet's transit, or null.
func _own_transit() -> WarpTransit:
	for w: WarpTransit in _transits.values():
		if w.owner_peer == Session.local_peer:
			return w
	return null


## Transit markers (system-warp_transition.md §2.3): fleet marker with ETA, remaining path, and the
## flip point until it is passed. Positions come from the transit state, no network per frame.
func _draw_transits() -> void:
	var system_id := LocationDirectory.system_of(_current)
	for w: WarpTransit in _transits.values():
		var key := "tr_%d_" % w.net_id
		if w.system_id != system_id:
			for k in ["path", "flip", "fleet"]:
				_map.clear_overlay(StringName(key + k))
			continue
		var t := w.now()
		var own := w.owner_peer == Session.local_peer
		var col := UITokens.ACCENT if own else UITokens.TAC_ACCENT
		var pos: Vector3 = w.sample(t).pos
		var path := PackedVector3Array([pos])
		for l: Dictionary in w.legs:
			if float(l.t0) > t:
				path.append(l.p0)
		path.append(w.destination())
		_map.set_overlay(StringName(key + "path"), path, Color(col, 0.5))
		var last: Dictionary = w.legs[-1]
		if t < float(last.t0) + float(last.flip):
			_map.set_overlay(StringName(key + "flip"), PackedVector3Array([w.flip_point()]),
				Color(col, 0.6), "FLIP")
		else:
			_map.clear_overlay(StringName(key + "flip"))
		var eta := maxf(0.0, w.end_time() - t)
		_map.set_overlay(StringName(key + "fleet"), PackedVector3Array([pos]), col,
			("ETA %.1f s" if own else "P%d  ETA %%.1f s" % w.owner_peer) % eta)


func _set_open(open: bool) -> void:
	if open == _panel.visible:
		return
	_panel.visible = open
	if open:
		_refresh()
	_update_switch()
	GameEventBus.system_map_toggled.emit(open)


# ─── View switch (system-galaxy_map.md §4.1) ─────────────────────────────────

func _show_system_view() -> void:
	if _galaxy_open:
		PlayerState.request_mode("pilot")
	_set_open(true)


func _show_galaxy_view() -> void:
	_set_open(false)
	PlayerState.request_mode("galaxy_map")


func _update_switch() -> void:
	_switch.visible = _panel.visible or _galaxy_open
	_style_switch_button(_btn_system, _panel.visible and not _galaxy_open)
	_style_switch_button(_btn_galaxy, _galaxy_open)


func _build_switch() -> void:
	_switch = HBoxContainer.new()
	_switch.name = "ViewSwitch"
	_switch.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE,
		UITokens.SPACE_LG)
	_switch.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_switch.add_theme_constant_override("separation", 4)
	_layer.add_child(_switch)
	_btn_system = _make_switch_button("SYSTEM", _show_system_view)
	_btn_galaxy = _make_switch_button("GALAXY", _show_galaxy_view)
	_update_switch()


func _make_switch_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(120, 32)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	_switch.add_child(b)
	return b


func _style_switch_button(b: Button, active: bool) -> void:
	UITokens.style_button(b, active)


func _refresh() -> void:
	var system_id := LocationDirectory.system_of(_current)
	_title.text = "SYSTEM MAP — %s" % String(system_id).to_upper()
	# In transit every location (the one left too) is a valid new destination.
	var here := &"" if _own_transit() != null else _current
	_hint.text = "WARP changes the destination.  Y / Esc to close." if here == &"" \
		else "WARP on a list row to travel.  Y / Esc to close.  M or GALAXY for the galaxy map."
	_map.set_system(system_id, here)
	_rows.clear()
	_selected = &""
	for c in _list.get_children():
		c.queue_free()
	for d in LocationDirectory.get_system(system_id):
		_add_row(d, d.id == here)


func _add_row(d: LocationDefinition, is_here: bool) -> void:
	var row := HBoxContainer.new()
	_list.add_child(row)
	var select := _list_button("%s   [%s]%s" % [d.display_name, String(d.kind).replace("_", " "),
		"   (here)" if is_here else ""])
	select.alignment = HORIZONTAL_ALIGNMENT_LEFT
	select.clip_text = true
	select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	select.disabled = is_here
	select.pressed.connect(_select.bind(d.id))
	row.add_child(select)
	var warp: Button = null
	if not is_here:
		warp = _list_button("WARP")
		warp.visible = false
		warp.pressed.connect(_on_warp_pressed.bind(d.id))
		row.add_child(warp)
	_rows[d.id] = { "row": row, "select": select, "warp": warp }


func _list_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	_style_list_button(b, false)
	return b


func _style_list_button(b: Button, active: bool) -> void:
	UITokens.style_button(b, active)
	UITokens.apply_font_data(b, UITokens.SIZE_DATA)


func _select(id: StringName) -> void:
	if not _rows.has(id) or _rows[id].warp == null:
		return
	_selected = id
	for k: StringName in _rows:
		_style_list_button(_rows[k].select, k == id)
	_map.set_selected(id)


## Row hover is polled: the row's own buttons take the mouse, so enter / exit signals would flicker.
func _update_rows() -> void:
	var mouse := get_global_mouse_position()
	var in_list := (_list.get_parent() as Control).get_global_rect().has_point(mouse)
	var hovered := &""
	for id: StringName in _rows:
		var r: Dictionary = _rows[id]
		var on := in_list and (r.row as Control).get_global_rect().has_point(mouse)
		if on:
			hovered = id
		if r.warp != null:
			r.warp.visible = on or id == _selected
	_map.set_list_hover(hovered)


func _on_warp_pressed(id: StringName) -> void:
	if _own_transit() != null:
		GameEventBus.request_warp_retarget.emit(id)   # map stays open to show the new course
		return
	GameEventBus.request_warp.emit(id)
	_set_open(false)


func _build() -> void:
	_panel = PanelContainer.new()
	var margin := (1.0 - UITokens.MAP_WINDOW_FRACTION) * 0.5
	_panel.anchor_left = margin
	_panel.anchor_top = margin
	_panel.anchor_right = 1.0 - margin
	_panel.anchor_bottom = 1.0 - margin
	var sb := UITokens.panel_style()
	sb.set_content_margin_all(UITokens.SPACE_LG)
	_panel.add_theme_stylebox_override("panel", sb)
	_layer.add_child(_panel)

	var vb := VBoxContainer.new()
	_panel.add_child(vb)
	_title = Label.new()
	UITokens.apply_font_label_weight(_title, UITokens.SIZE_TITLE, UITokens.WEIGHT_BOLD)
	_title.add_theme_color_override("font_color", UITokens.TEXT_PRIMARY)
	vb.add_child(_title)

	var hb := HBoxContainer.new()
	hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(hb)
	_map = SystemMapView.new()
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.location_clicked.connect(_select)
	hb.add_child(_map)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = UITokens.MAP_LIST_RATIO
	hb.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)

	_cancel = Button.new()
	_cancel.text = "CANCEL WARP CHARGE"
	UITokens.style_button(_cancel)
	_cancel.visible = false
	_cancel.pressed.connect(func() -> void: GameEventBus.request_warp.emit(&""))
	vb.add_child(_cancel)

	_hint = Label.new()
	UITokens.apply_font_data(_hint, UITokens.SIZE_DATA_SMALL)
	_hint.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	vb.add_child(_hint)
