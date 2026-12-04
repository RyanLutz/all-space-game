extends Control
class_name SystemMapView

## Drawn system map (client, system-locations.md §8): star(s), planet orbits, belt rings and
## location dots of one system. A click on a dot emits location_clicked (select, no travel). Later phases draw
## markers and paths on top through the overlay API (set_overlay / clear_overlay).

signal location_clicked(id: StringName)

var _defs: Array[LocationDefinition] = []
var _bodies: Dictionary = {}
var _current: StringName = &""
var _hovered: StringName = &""
var _list_hovered: StringName = &""      # row under the mouse in the location list
var _selected: StringName = &""
var _extent: float = 1.0                 # map units at MAP_FIT_FRACTION of the half-size
var _overlays: Dictionary = {}           # key → { points: PackedVector3Array, color, label }


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)


## Show one system. Data is cached by LocationDirectory; this only reads it.
func set_system(system_id: StringName, current: StringName) -> void:
	_defs = LocationDirectory.get_system(system_id)
	_bodies = LocationDirectory.bodies_of(system_id)
	_current = current
	_hovered = &""
	_list_hovered = &""
	_selected = &""
	_extent = 1.0
	for d in _defs:
		_extent = maxf(_extent, _flat(d.system_position).length())
	for p: Dictionary in _bodies.get("planets", []):
		_extent = maxf(_extent, float(p.get("orbit_radius", 0.0)))
	for b: Dictionary in _bodies.get("belts", []):
		_extent = maxf(_extent, float(b.get("outer_radius", 0.0)))
	for s: Dictionary in _bodies.get("stars", []):
		_extent = maxf(_extent, _star_pos(s).length())
	queue_redraw()


func set_list_hover(id: StringName) -> void:
	if id != _list_hovered:
		_list_hovered = id
		queue_redraw()


func set_selected(id: StringName) -> void:
	_selected = id
	queue_redraw()


# ─── Overlay API (Q4 transit marker / flip point, routes) ────────────────────

## One point draws a marker, two or more a polyline. Points are system-map coordinates (Y = 0).
func set_overlay(key: StringName, points: PackedVector3Array, color: Color, label: String = "") -> void:
	_overlays[key] = { "points": points, "color": color, "label": label }
	queue_redraw()


func clear_overlay(key: StringName) -> void:
	if _overlays.erase(key):
		queue_redraw()


## System-map position (Y = 0) → local pixel position in this control.
func map_to_view(map_pos: Vector3) -> Vector2:
	return size * 0.5 + _flat(map_pos) * _scale()


func _scale() -> float:
	return minf(size.x, size.y) * 0.5 * UITokens.MAP_FIT_FRACTION / _extent


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


static func _star_pos(s: Dictionary) -> Vector2:
	var off: Array = s.get("position_offset", [0.0, 0.0, 0.0])
	return Vector2(float(off[0]), float(off[2]))


# ─── Input ───────────────────────────────────────────────────────────────────

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var hit := _pick(event.position)
		if hit != _hovered:
			_hovered = hit
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var hit := _pick(event.position)
		if hit != &"" and hit != _current:
			location_clicked.emit(hit)
			accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hovered != &"":
		_hovered = &""
		queue_redraw()


func _pick(pos: Vector2) -> StringName:
	var best := &""
	var best_d := UITokens.MAP_HIT_RADIUS
	for d in _defs:
		var dist := pos.distance_to(map_to_view(d.system_position))
		if dist <= best_d:
			best_d = dist
			best = d.id
	return best


# ─── Drawing ─────────────────────────────────────────────────────────────────

func _draw() -> void:
	var c := size * 0.5
	var k := _scale()
	var w := UITokens.MAP_LINE_WIDTH
	for b: Dictionary in _bodies.get("belts", []):
		var r_in := float(b.get("inner_radius", 0.0)) * k
		var r_out := float(b.get("outer_radius", 0.0)) * k
		draw_arc(c, (r_in + r_out) * 0.5, 0.0, TAU, 128, UITokens.FILL_SUBTLE, maxf(r_out - r_in, w))
	for p: Dictionary in _bodies.get("planets", []):
		draw_arc(c, float(p.get("orbit_radius", 0.0)) * k, 0.0, TAU, 128, UITokens.BORDER, w, true)
	for s: Dictionary in _bodies.get("stars", []):
		draw_circle(c + _star_pos(s) * k, UITokens.MAP_STAR_RADIUS, UITokens.STATUS_WARNING)

	var font := UITokens.get_font_data()
	var fs := UITokens.SIZE_DATA_SMALL
	for d in _defs:
		var p := map_to_view(d.system_position)
		var here := d.id == _current
		var named := d.id == _hovered or d.id == _list_hovered
		var hot := here or named or d.id == _selected
		var col := UITokens.ACCENT if here else (UITokens.TEXT_PRIMARY if named or d.id == _selected else UITokens.TEXT_SECONDARY)
		draw_circle(p, UITokens.MAP_DOT_RADIUS_HOT if hot else UITokens.MAP_DOT_RADIUS, col)
		if here:
			draw_arc(p, UITokens.MAP_RING_RADIUS, 0.0, TAU, 32, col, w, true)
		if named:
			draw_string(font, p + Vector2(UITokens.MAP_RING_RADIUS, fs * 0.5), d.display_name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

	for o: Dictionary in _overlays.values():
		var pts: PackedVector3Array = o.points
		if pts.is_empty():
			continue
		var view := PackedVector2Array()
		for q in pts:
			view.append(map_to_view(q))
		if view.size() == 1:
			draw_circle(view[0], UITokens.MAP_DOT_RADIUS_HOT, o.color)
		else:
			draw_polyline(view, o.color, w, true)
		if o.label != "":
			draw_string(font, view[-1] + Vector2(UITokens.MAP_RING_RADIUS, fs * 0.5), o.label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, o.color)
