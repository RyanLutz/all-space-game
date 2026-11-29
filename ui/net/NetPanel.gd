extends PanelContainer
class_name NetPanel

## Host / join panel (system-netcode.md §3.1.1). Direct IP only. F2 shows / hides it.
## Calls the Session API; shows the session state and the last message.

const MARGIN := 16.0
const WIDTH := 260.0

var _status: Label
var _message: Label
var _ip: LineEdit
var _host_btn: Button
var _join_btn: Button
var _leave_btn: Button
var _t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -WIDTH - MARGIN
	offset_right = -MARGIN
	offset_top = MARGIN
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var bg := StyleBoxFlat.new()
	bg.bg_color = UITokens.SURFACE
	bg.border_color = UITokens.GREY_20
	bg.set_border_width_all(1)
	bg.set_content_margin_all(UITokens.COMPACT_PAD_H)
	add_theme_stylebox_override("panel", bg)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)

	var title := Label.new()
	title.text = "SESSION  [F2]"
	UITokens.apply_font_label(title, UITokens.SIZE_PANEL_HDR)
	title.add_theme_color_override("font_color", UITokens.GREY_50)
	box.add_child(title)

	_status = _data_label(box, UITokens.GREY_100)

	var row := HBoxContainer.new()
	box.add_child(row)
	_ip = LineEdit.new()
	_ip.text = "127.0.0.1"
	_ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip.add_theme_font_override("font", UITokens.get_font_data())
	_ip.add_theme_font_size_override("font_size", UITokens.SIZE_DATA_VALUE)
	row.add_child(_ip)
	_join_btn = _button(row, "JOIN", func() -> void: Session.join(_ip.text.strip_edges()))

	var row2 := HBoxContainer.new()
	box.add_child(row2)
	_host_btn = _button(row2, "HOST", func() -> void: Session.host())
	_leave_btn = _button(row2, "LEAVE", func() -> void: Session.leave("Left the session"))

	_message = _data_label(box, UITokens.STATUS_WARNING)
	_refresh()


func _data_label(parent: Node, color: Color) -> Label:
	var l := Label.new()
	UITokens.apply_font_data(l, UITokens.SIZE_DATA_VALUE)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	parent.add_child(l)
	return l


func _button(parent: Node, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", UITokens.get_font_label())
	b.add_theme_font_size_override("font_size", UITokens.SIZE_BUTTON_LBL)
	b.add_theme_color_override("font_color", UITokens.ACCENT)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F2:
		visible = not visible


func _process(delta: float) -> void:
	_t += delta
	if _t >= 0.5:
		_t = 0.0
		_refresh()


func _refresh() -> void:
	var peers := PerformanceMonitor.get_count("Net.peer_count")
	match Session.mode:
		Session.Mode.OFFLINE:
			_status.text = "Single player"
		Session.Mode.HOST:
			_status.text = "Hosting :%d  |  %d players" % [Session.net.default_port, peers]
		Session.Mode.CLIENT:
			var st := multiplayer.multiplayer_peer.get_connection_status()
			_status.text = ("Connected  |  peer %d  |  rtt %d ms" % [Session.local_peer,
				PerformanceMonitor.get_count("Net.rtt_ms")]) \
				if st == MultiplayerPeer.CONNECTION_CONNECTED else "Connecting..."
	var offline := Session.mode == Session.Mode.OFFLINE
	_host_btn.visible = offline
	_join_btn.visible = offline
	_ip.editable = offline
	_leave_btn.visible = not offline
	_message.text = Session.last_message
	_message.visible = Session.last_message != ""
