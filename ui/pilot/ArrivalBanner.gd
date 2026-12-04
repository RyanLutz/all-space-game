extends Control
class_name ArrivalBanner

## Client arrival banner (system-ui_design.md, Arrival Banner; Q6). On shown_location_changed
## (game start, warp, jump) shows the location name and "SYSTEM · kind" top centre: fade in,
## hold, fade out. Waits while a cinematic (the warp view) is active, so it appears after
## WarpEffect's arrival fade. Timings and offset in UITokens.

var _name: Label
var _sub: Label
var _box: VBoxContainer
var _cinematic := false
var _pending: StringName = &""
var _tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box = VBoxContainer.new()
	add_child(_box)
	_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)   # full width, labels centred
	_box.offset_top = UITokens.BANNER_TOP_MARGIN
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name = _make_label(_box)
	UITokens.apply_font_label_weight(_name, UITokens.SIZE_DISPLAY, UITokens.WEIGHT_BOLD)
	_name.add_theme_color_override("font_color", UITokens.TEXT_PRIMARY)
	_sub = _make_label(_box)
	UITokens.apply_font_label(_sub, UITokens.SIZE_LABEL)
	_sub.add_theme_color_override("font_color", UITokens.TEXT_SECONDARY)
	_box.modulate.a = 0.0

	GameEventBus.shown_location_changed.connect(_on_shown_location_changed)
	GameEventBus.cinematic_active_changed.connect(_on_cinematic_active_changed)


static func _make_label(parent: Control) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _on_shown_location_changed(location_id: StringName) -> void:
	_pending = location_id
	if _tween:
		_tween.kill()
	_box.modulate.a = 0.0
	if not _cinematic:
		_show_pending()


func _on_cinematic_active_changed(active: bool) -> void:
	_cinematic = active
	if active:
		if _tween:
			_tween.kill()
		_box.modulate.a = 0.0
	elif _pending != &"":
		_show_pending()


func _show_pending() -> void:
	var def := LocationDirectory.get_definition(_pending)
	_pending = &""
	if def == null:
		return
	_name.text = def.display_name.to_upper()
	_sub.text = "%s · %s" % [String(def.system_id).to_upper(), String(def.kind).replace("_", " ")]
	_tween = create_tween()
	_tween.tween_property(_box, "modulate:a", 1.0, UITokens.BANNER_FADE_IN_SEC)
	_tween.tween_interval(UITokens.BANNER_HOLD_SEC)
	_tween.tween_property(_box, "modulate:a", 0.0, UITokens.BANNER_FADE_OUT_SEC)
