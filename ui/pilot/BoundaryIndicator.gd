extends Control
class_name BoundaryIndicator

## Client boundary visuals (system-locations.md §6, system-camera.md Location
## Boundary Hold): a faint ring at the location radius when the player ship is
## near it, and an edge arrow toward the ship with the distance left before it
## is lost once it is past the radius. Polls the local ship (N-10 decision A).

const RING_SEGMENTS := 256
const EDGE_INSET := 48.0
const ARROW_SIZE := 18.0

var _radius: float = INF
var _lost_margin: float = 0.0
var _show_fraction: float = 0.1
var _ring: MeshInstance3D
var _arrow_at := Vector2.ZERO
var _arrow_dir := Vector2.ZERO
var _text := ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cfg := LocationDirectory.config()
	_lost_margin = cfg.lost_margin
	_show_fraction = cfg.ring_show_fraction
	_ring = MeshInstance3D.new()
	_ring.name = "BoundaryRing"
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = cfg.ring_color
	_ring.material_override = mat
	_ring.visible = false
	add_child(_ring)
	GameEventBus.shown_location_changed.connect(_on_shown_location_changed)


func _on_shown_location_changed(location_id: StringName) -> void:
	var def := LocationDirectory.get_definition(location_id)
	_radius = LocationDirectory.radius_of(def) if def else INF
	var am := ArrayMesh.new()
	var pts := PackedVector3Array()
	for i in RING_SEGMENTS + 1:
		var a := TAU * float(i) / RING_SEGMENTS
		pts.append(Vector3(cos(a), 0.0, sin(a)) * _radius)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pts
	am.add_surface_from_arrays(Mesh.PRIMITIVE_LINE_STRIP, arrays)
	_ring.mesh = am


func _process(_delta: float) -> void:
	var active = PlayerState.get_active_ship()
	var ship: Node3D = active if is_instance_valid(active) else null
	var cam := get_viewport().get_camera_3d()
	_text = ""
	if ship == null or not ship.is_inside_tree() or cam == null or _radius == INF:
		_ring.visible = false
		queue_redraw()
		return
	var p := ship.global_position
	var d := Vector2(p.x, p.z).length()
	_ring.visible = d > _radius * (1.0 - _show_fraction)
	if d > _radius:
		var screen := get_viewport_rect().size
		var centre := screen * 0.5
		var target := cam.unproject_position(p)
		_arrow_dir = (target - centre).normalized() if target != centre else Vector2.UP
		# Point on the inset screen rectangle along the direction to the ship.
		var half := centre - Vector2(EDGE_INSET, EDGE_INSET)
		var t := minf(half.x / maxf(absf(_arrow_dir.x), 0.0001), half.y / maxf(absf(_arrow_dir.y), 0.0001))
		_arrow_at = centre + _arrow_dir * t
		_text = "LOST IN %.1f km" % (maxf(0.0, _radius + _lost_margin - d) / 1000.0)
	queue_redraw()


func _draw() -> void:
	if _text == "":
		return
	var perp := Vector2(-_arrow_dir.y, _arrow_dir.x)
	var tip := _arrow_at + _arrow_dir * ARROW_SIZE
	draw_colored_polygon(PackedVector2Array([tip, _arrow_at + perp * ARROW_SIZE * 0.6,
		_arrow_at - perp * ARROW_SIZE * 0.6]), UITokens.STATUS_DANGER)
	var font := UITokens.get_font_data()
	var text_size := font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, UITokens.SIZE_DATA)
	var label_pos := _arrow_at - _arrow_dir * (text_size.x * 0.5 + 24.0) - Vector2(text_size.x * 0.5, -4.0)
	draw_string(font, label_pos, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, UITokens.SIZE_DATA, UITokens.STATUS_DANGER)
