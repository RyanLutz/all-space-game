extends MeshInstance3D
class_name EngineStreamer

## World-space ribbon behind one EngineEmpty_* marker (system-effects.md §6 Engine streamer).
## Pure visual: reads the marker's position, writes no ship state. Added by ShipFactory.

const _BALANCE = preload("res://core/resources/default_balance.tres")

## Faction engine colour, set by ShipFactory with the ship material.
var color: Color = Color(0.5, 0.75, 1.0)

static var _material: StandardMaterial3D

var _marker: Node3D
var _points := PackedVector3Array()
var _times := PackedFloat64Array()
var _ribbon := ArrayMesh.new()
var _perf: Node


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)   # _process can run before the free; _marker is not set
		queue_free()   # dedicated server: nothing to draw
		return
	_marker = get_parent() as Node3D
	_perf = PerformanceMonitor
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh = _ribbon
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.vertex_color_use_as_albedo = true
	material_override = _material


func _process(_delta: float) -> void:
	if not _marker.is_visible_in_tree():   # non-shown instance
		if not _points.is_empty():
			_points.clear(); _times.clear(); _ribbon.clear_surfaces()
		return
	_perf.begin("EngineStreamer.update")
	var now := Time.get_ticks_msec() * 0.001
	var head := _marker.global_position
	if _points.is_empty() or head.distance_to(_points[-1]) >= _BALANCE.streamer_sample_distance:
		_points.append(head)
		_times.append(now)
	var drop := 0
	while drop < _times.size() and now - _times[drop] > _BALANCE.streamer_lifetime:
		drop += 1
	drop = maxi(drop, _points.size() - _BALANCE.streamer_max_points)
	if drop > 0:
		_points = _points.slice(drop)
		_times = _times.slice(drop)
	_rebuild(head)
	_perf.end("EngineStreamer.update")


func _rebuild(head: Vector3) -> void:
	_ribbon.clear_surfaces()
	var pts := _points.duplicate()
	if pts.is_empty() or pts[-1] != head:
		pts.append(head)   # the ribbon always reaches the nozzle
	var n := pts.size()
	if n < 2:
		return
	var verts := PackedVector3Array(); verts.resize(n * 2)
	var cols := PackedColorArray(); cols.resize(n * 2)
	for i in n:
		var t := float(i) / float(n - 1)   # 0 tail, 1 head
		var dir := pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]
		var side := dir.cross(Vector3.UP).normalized() * (_BALANCE.streamer_width * 0.5 * t)
		verts[i * 2] = pts[i] + side
		verts[i * 2 + 1] = pts[i] - side
		var c := Color(color, _BALANCE.streamer_alpha * t)
		cols[i * 2] = c
		cols[i * 2 + 1] = c
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	_ribbon.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
