extends RefCounted
class_name StationBuilderModel

## Pure editing model of the station builder (system-stations.md §13.6).
## No scene, no autoloads. The UI calls these functions and listens to `changed`.

signal changed

var layout: StationLayout
var module_id: StringName = &""
var rotation: int = 0
var auto_turn: bool = true
var tool: StringName = &"build"  # &"build" or &"select"
var selected: int = -1
## Result of the last ghost_at call.
var last_ghost: Dictionary = {}

var _config: StationConfig
var _lookup: Callable


func _init(config: StationConfig, lookup: Callable) -> void:
	_config = config
	_lookup = lookup
	layout = StationLayout.new()


func _def(id: StringName) -> StationModuleDefinition:
	return _lookup.call(id) if id != &"" else null


## New layout with this core at cell (0, 0, 0).
func reset(core_id: StringName) -> void:
	layout = StationLayout.new()
	var def: StationModuleDefinition = _def(core_id)
	if def != null:
		layout.place(def, Vector3i.ZERO, 0, 0, _config)
	selected = -1
	last_ghost = {}
	changed.emit()


## Centre of the footprint box of a placed module, in metres (y = 0).
func _box_centre(def: StationModuleDefinition, cell: Vector3i, rot: int) -> Vector3:
	var b: Dictionary = _bounds_of(StationLayout.placed_cells(def, cell, rot))
	var lo: Vector3i = b["min"]
	var hi: Vector3i = b["max"]
	return Vector3(lo.x + hi.x, 0.0, lo.z + hi.z) * 0.5 * _config.grid_unit


## {"min", "max"} over cells, max exclusive.
static func _bounds_of(cells: Array[Vector3i]) -> Dictionary:
	if cells.is_empty():
		return {}
	var lo: Vector3i = cells[0]
	var hi: Vector3i = cells[0]
	for c in cells:
		lo = Vector3i(mini(lo.x, c.x), 0, mini(lo.z, c.z))
		hi = Vector3i(maxi(hi.x, c.x), 0, maxi(hi.z, c.z))
	return {"min": lo, "max": hi + Vector3i(1, 0, 1)}


func ghost_at(mouse: Vector3) -> Dictionary:
	var def: StationModuleDefinition = _def(module_id)
	if def == null:
		last_ghost = {}
		return last_ghost
	var best_cell := Vector3i.ZERO
	var best_rot: int = 0
	var best_dist: float = INF
	var rots: Array[int] = [rotation]
	if auto_turn:
		rots = [0, 1, 2, 3]
	var opens: Array[Dictionary] = layout.open_sockets()
	# A socket farther from the mouse than this cannot give a snap: skip it before can_place.
	var reach: float = (_config.builder_snap_cells + maxi(def.size_cells.x, def.size_cells.z)) * _config.grid_unit
	for r in rots:
		var base: Array[Dictionary] = StationLayout.placed_sockets(def, Vector3i.ZERO, r)
		for o in opens:
			if o["blocked"]:
				continue
			var face_mid: Vector3 = (Vector3(o["cell"]) + Vector3(0.5, 0.0, 0.5)
					+ Vector3(StationLayout.face_dir(o["face"])) * 0.5) * _config.grid_unit
			if face_mid.distance_to(mouse) > reach:
				continue
			var target: Vector3i = o["cell"] + StationLayout.face_dir(o["face"])
			for ps in base:
				if ps["face"] != StationLayout.opposite(o["face"]):
					continue
				var cell: Vector3i = target - ps["cell"]
				if layout.can_place(def, cell, r, _config) != &"ok":
					continue
				var d: float = _box_centre(def, cell, r).distance_to(mouse)
				if d < best_dist:
					best_dist = d
					best_cell = cell
					best_rot = r
	if best_dist < _config.builder_snap_cells * _config.grid_unit:
		last_ghost = {"cell": best_cell, "rotation": best_rot, "reason": &"ok", "snap": true, "load": def.load_cost, "module_id": module_id}
		return last_ghost
	# Free ghost: footprint box centred on the mouse.
	var b: Dictionary = _bounds_of(StationLayout.placed_cells(def, Vector3i.ZERO, rotation))
	var size: Vector3i = b["max"] - b["min"]
	var cell := Vector3i(
		roundi(mouse.x / _config.grid_unit - size.x * 0.5),
		0,
		roundi(mouse.z / _config.grid_unit - size.z * 0.5))
	last_ghost = {"cell": cell, "rotation": rotation, "reason": layout.can_place(def, cell, rotation, _config),
		"snap": false, "load": def.load_cost, "module_id": module_id}
	return last_ghost


func place_ghost() -> StringName:
	var def: StationModuleDefinition = _def(module_id)
	if def == null or last_ghost.is_empty() or last_ghost.get("module_id", &"") != module_id:
		return &"no_ghost"
	var res: StringName = layout.place(def, last_ghost["cell"], last_ghost["rotation"], 0, _config)
	if res == &"ok":
		rotation = last_ghost["rotation"]
		selected = -1
		last_ghost = {}
		changed.emit()
	return res


func remove_selected() -> StringName:
	var res: StringName = layout.remove(selected, _config)
	if res == &"ok":
		selected = -1
		last_ghost = {}
		changed.emit()
	return res


## Turns from the rotation the ghost shows (auto-turn may have changed it).
func rotate_manual() -> void:
	rotation = (int(last_ghost.get("rotation", rotation)) + 1) % 4
	auto_turn = false
	last_ghost = {}
	changed.emit()


func set_tool(t: StringName) -> void:
	tool = t
	last_ghost = {}
	if t == &"build":
		selected = -1
	changed.emit()


## Topmost (last placed) module whose cell holds the mouse, else -1.
func select_at(mouse: Vector3) -> int:
	selected = index_at(mouse)
	changed.emit()
	return selected


## Same lookup as select_at, but changes nothing and emits nothing.
func index_at(mouse: Vector3) -> int:
	var cell := Vector3i(floori(mouse.x / _config.grid_unit), 0, floori(mouse.z / _config.grid_unit))
	for i in range(layout.modules.size() - 1, -1, -1):
		var m: Dictionary = layout.modules[i]
		if StationLayout.placed_cells(m["def"], m["cell"], m["rotation"]).has(cell):
			return i
	return -1


func deselect() -> void:
	selected = -1
	changed.emit()


func set_stage(index: int, stage: int) -> void:
	if index < 0 or index >= layout.modules.size():
		return
	layout.modules[index]["stage"] = maxi(0, stage)
	changed.emit()


func set_module(id: StringName) -> void:
	module_id = id
	tool = &"build"
	selected = -1
	last_ghost = {}
	changed.emit()


func capacity() -> int:
	return layout.capacity()


func used_capacity() -> int:
	return layout.used_capacity()


func remaining_capacity() -> int:
	return capacity() - used_capacity()


func fits_capacity(id: StringName) -> bool:
	var def: StationModuleDefinition = _def(id)
	return def != null and def.role != "core" and def.load_cost <= remaining_capacity()


func to_definition(id: StringName, display_name: String) -> StationDefinition:
	var sdef := StationDefinition.new()
	sdef.id = id
	sdef.display_name = display_name
	sdef.faction = layout.faction
	sdef.modules = layout.to_entries()
	var top: int = 0
	for m in layout.modules:
		top = maxi(top, m["stage"])
	sdef.stage_max = top
	return sdef


func load_definition(sdef: StationDefinition) -> bool:
	var loaded: StationLayout = StationLayout.from_definition(sdef, _lookup, _config)
	if loaded == null:
		return false
	layout = loaded
	selected = -1
	last_ghost = {}
	changed.emit()
	return true


## {"min": Vector3i, "max": Vector3i} over all placed cells (max exclusive), or {} when empty.
func footprint_bounds() -> Dictionary:
	var cells: Array[Vector3i] = []
	for m in layout.modules:
		cells.append_array(StationLayout.placed_cells(m["def"], m["cell"], m["rotation"]))
	return _bounds_of(cells)
