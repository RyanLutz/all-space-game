extends Control
class_name SystemMap

## System map (client, system-locations.md §8). Lists the locations of the
## current system; clicking one emits request_warp(id). Reads definitions from
## LocationDirectory, never instance state. Also turns a galaxy-map jump confirm
## (warp_destination_selected) into request_warp to that system's arrival location.
## Owns the SYSTEM / GALAXY view switch of the map screen (system-galaxy_map.md §4.1).

const PANEL_SIZE := Vector2(760, 480)
const MAP_SIZE := 380.0

var _current: StringName = &""
var _panel: PanelContainer
var _title: Label
var _map: Control
var _list: VBoxContainer
var _cancel: Button
var _defs: Array[LocationDefinition] = []
var _switch: HBoxContainer
var _btn_system: Button
var _btn_galaxy: Button
var _galaxy_open: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	add_child(_switch)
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
	_defs = LocationDirectory.get_system(LocationDirectory.system_of(_current))
	_title.text = "SYSTEM MAP — %s" % String(LocationDirectory.system_of(_current)).to_upper()
	for c in _list.get_children():
		c.queue_free()
	for d in _defs:
		var b := Button.new()
		b.text = "%s   [%s]%s" % [d.display_name, String(d.kind).replace("_", " "),
			"   (here)" if d.id == _current else ""]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = d.id == _current
		b.pressed.connect(_on_location_pressed.bind(d.id))
		_list.add_child(b)
	_map.queue_redraw()


func _on_location_pressed(id: StringName) -> void:
	GameEventBus.request_warp.emit(id)
	_set_open(false)


func _draw_map() -> void:
	var c := Vector2(MAP_SIZE, MAP_SIZE) * 0.5
	var extent := 1.0
	for d in _defs:
		extent = maxf(extent, Vector2(d.system_position.x, d.system_position.z).length())
	var k := (MAP_SIZE * 0.45) / extent
	_map.draw_circle(c, 6.0, Color(1.0, 0.85, 0.4))   # star at the system centre
	for d in _defs:
		var p := c + Vector2(d.system_position.x, d.system_position.z) * k
		var here := d.id == _current
		_map.draw_circle(p, 5.0 if here else 3.5, UITokens.ACCENT if here else UITokens.GREY_80)
		_map.draw_string(UITokens.get_font_data(), p + Vector2(7, 4), d.display_name,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITokens.GREY_80 if not here else UITokens.ACCENT)


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = PANEL_SIZE
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITokens.SURFACE
	sb.border_color = UITokens.GREY_20
	sb.set_border_width_all(1)
	sb.set_content_margin_all(UITokens.PANEL_PAD_H)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var vb := VBoxContainer.new()
	_panel.add_child(vb)
	_title = Label.new()
	UITokens.apply_font_label(_title, UITokens.SIZE_SHIP_NAME)
	_title.add_theme_color_override("font_color", UITokens.GREY_100)
	vb.add_child(_title)

	var hb := HBoxContainer.new()
	hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(hb)
	_map = Control.new()
	_map.custom_minimum_size = Vector2(MAP_SIZE, MAP_SIZE)
	_map.draw.connect(_draw_map)
	hb.add_child(_map)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	hint.text = "Select a location to warp.  Y / Esc to close.  M or GALAXY for the galaxy map."
	UITokens.apply_font_data(hint, UITokens.SIZE_COORD)
	hint.add_theme_color_override("font_color", UITokens.GREY_50)
	vb.add_child(hint)
