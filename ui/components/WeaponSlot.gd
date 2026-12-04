extends PanelContainer
class_name WeaponSlot

## Single weapon slot panel for the Pilot HUD weapon grid.
## Layout: slot number / weapon name / ammo count (header row) + heat bar.
##
## Inactive: panel style, weapon name in TEXT_SECONDARY.
## Active:   active panel style (raised, accent-dim border), weapon name in ACCENT.
##
## Empty slot (no weapon): dims all labels, heat bar stays at 0.

var _slot_label: Label         # "01", "02", etc. — grey-50
var _weapon_label: Label       # weapon name — TEXT_SECONDARY / ACCENT when active
var _ammo_label: Label         # ammo count or "∞" — grey-50
var _heat_bar: HeatBar

var _style_inactive: StyleBoxFlat
var _style_active: StyleBoxFlat

const _HEAT_BAR_SCENE := preload("res://ui/components/HeatBar.tscn")


func _ready() -> void:
	_build_styles()
	add_theme_stylebox_override("panel", _style_inactive)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	add_child(outer)

	# ── Content margin ────────────────────────────────────────────────────
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", UITokens.SPACE_MD)
	margin.add_theme_constant_override("margin_right", UITokens.SPACE_MD)
	margin.add_theme_constant_override("margin_top", UITokens.SPACE_SM)
	margin.add_theme_constant_override("margin_bottom", UITokens.SPACE_SM)
	outer.add_child(margin)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	margin.add_child(inner)

	# ── Header row: [slot num] [weapon name] [ammo] ─────────────────────
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 6)
	inner.add_child(header_row)

	_slot_label = Label.new()
	_slot_label.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	UITokens.apply_font_label(_slot_label, UITokens.SIZE_LABEL)
	header_row.add_child(_slot_label)

	_weapon_label = Label.new()
	_weapon_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_label.add_theme_color_override("font_color", UITokens.TEXT_SECONDARY)
	UITokens.apply_font_label(_weapon_label, UITokens.SIZE_LABEL)
	header_row.add_child(_weapon_label)

	_ammo_label = Label.new()
	_ammo_label.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	UITokens.apply_font_data(_ammo_label, UITokens.SIZE_DATA)
	_ammo_label.text = "--"
	header_row.add_child(_ammo_label)

	# ── Heat bar ─────────────────────────────────────────────────────────
	_heat_bar = _HEAT_BAR_SCENE.instantiate() as HeatBar
	inner.add_child(_heat_bar)


func _build_styles() -> void:
	_style_inactive = UITokens.panel_style()
	_style_active = UITokens.panel_style(false, true)


## Populate the slot. Call with weapon display name; use "" for an empty slot.
func set_weapon_name(name: String) -> void:
	if _weapon_label:
		_weapon_label.text = name.to_upper() if name != "" else "EMPTY"


## Set the slot index label (1-based display, e.g. slot_index=1 → "01").
func set_slot_index(index: int) -> void:
	if _slot_label:
		_slot_label.text = "%02d" % index


## Switch active/inactive visual state.
func set_active(active: bool) -> void:
	if active:
		add_theme_stylebox_override("panel", _style_active)
		if _weapon_label:
			_weapon_label.add_theme_color_override("font_color", UITokens.ACCENT)
	else:
		add_theme_stylebox_override("panel", _style_inactive)
		if _weapon_label:
			_weapon_label.add_theme_color_override("font_color", UITokens.TEXT_SECONDARY)


## ratio is 0.0–1.0. Delegates to HeatBar.
func set_heat(ratio: float) -> void:
	if _heat_bar:
		_heat_bar.set_heat(ratio)


## Ammo display string. Pass "∞" for energy weapons, "--" for unknown.
func set_ammo_text(text: String) -> void:
	if _ammo_label:
		_ammo_label.text = text


## Dim all labels for an empty/unavailable slot.
func set_empty(is_empty: bool) -> void:
	var alpha := 0.35 if is_empty else 1.0
	modulate.a = alpha
