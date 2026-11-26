extends Control
class_name SystemMap

## System map (client, system-locations.md §8). A window (~80 % of the screen) with the drawn
## map (SystemMapView: star(s), orbits, belts, clickable location dots) and a location list;
## a click on a dot or a list button emits request_warp(id). Reads definitions from
## LocationDirectory, never instance state. Also turns a galaxy-map jump confirm
## (warp_destination_selected) into request_warp to that system's arrival location.
## Owns the SYSTEM / GALAXY view switch of the map screen (system-galaxy_map.md §4.1).

var _current: StringName = &""
var _panel: PanelContainer
var _title: Label
var _map: SystemMapView
var _list: VBoxContainer
var _cancel: Button
var _switch: HBoxContainer
var _btn_system: Button
var _btn_galaxy: Button
var _galaxy_open: bool = false
var _layer: CanvasLayer   # own layer so the window draws above HUD and tactical panels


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
		UITokens.PANEL_PAD_H)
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
	var font := UITokens.get_font_label()
	if font:
		b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", UITokens.SIZE_PANEL_HDR)
	b.pressed.connect(action)
	_switch.add_child(b)
	return b


func _style_switch_button(b: Button, active: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITokens.SURFACE_RAISED if active else UITokens.SURFACE
	sb.border_color = UITokens.ACCENT if active else UITokens.GREY_20
	sb.set_border_width_all(1)
	sb.set_content_margin_all(UITokens.COMPACT_PAD_H)
	for state in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, sb)
	var fg := UITokens.ACCENT if active else UITokens.GREY_80
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", UITokens.GREY_100)
	b.add_theme_color_override("font_pressed_color", fg)


func _refresh() -> void:
	var system_id := LocationDirectory.system_of(_current)
	_title.text = "SYSTEM MAP — %s" % String(system_id).to_upper()
	_map.set_system(system_id, _current)
	for c in _list.get_children():
		c.queue_free()
	for d in LocationDirectory.get_system(system_id):
		var b := Button.new()
		b.text = "%s   [%s]%s" % [d.display_name, String(d.kind).replace("_", " "),
			"   (here)" if d.id == _current else ""]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", UITokens.get_font_data())
		b.add_theme_font_size_override("font_size", UITokens.SIZE_DATA_VALUE)
		b.disabled = d.id == _current
		b.pressed.connect(_on_location_pressed.bind(d.id))
		_list.add_child(b)


func _on_location_pressed(id: StringName) -> void:
	GameEventBus.request_warp.emit(id)
	_set_open(false)


func _build() -> void:
	_panel = PanelContainer.new()
	var margin := (1.0 - UITokens.MAP_WINDOW_FRACTION) * 0.5
	_panel.anchor_left = margin
	_panel.anchor_top = margin
	_panel.anchor_right = 1.0 - margin
	_panel.anchor_bottom = 1.0 - margin
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITokens.SURFACE
	sb.border_color = UITokens.GREY_20
	sb.set_border_width_all(1)
	sb.set_content_margin_all(UITokens.PANEL_PAD_H)
	_panel.add_theme_stylebox_override("panel", sb)
	_layer.add_child(_panel)

	var vb := VBoxContainer.new()
	_panel.add_child(vb)
	_title = Label.new()
	UITokens.apply_font_label(_title, UITokens.SIZE_SHIP_NAME)
	_title.add_theme_color_override("font_color", UITokens.GREY_100)
	vb.add_child(_title)

	var hb := HBoxContainer.new()
	hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(hb)
	_map = SystemMapView.new()
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.location_clicked.connect(_on_location_pressed)
	hb.add_child(_map)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = UITokens.MAP_LIST_RATIO
	hb.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)

	_cancel = Button.new()
	_cancel.text = "Cancel warp charge"
	_cancel.visible = false
	_cancel.pressed.connect(func() -> void: GameEventBus.request_warp.emit(&""))
	vb.add_child(_cancel)

	var hint := Label.new()
	hint.text = "Click a location to warp.  Y / Esc to close.  M or GALAXY for the galaxy map."
	UITokens.apply_font_data(hint, UITokens.SIZE_COORD)
	hint.add_theme_color_override("font_color", UITokens.GREY_50)
	vb.add_child(hint)
