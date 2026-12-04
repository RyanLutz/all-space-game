extends Node

## Checks StationBuilderModel (system-stations.md §13.6): reset, ghost snap and auto-turn, reasons,
## place and remove, select, stage, save and load round trip, station A rebuilt through the model.
## Prints [StationBuilderModelCheck] lines and quits.
## Headless: Godot --headless --path . res://test/StationBuilderModelCheck.tscn

var _fail: int = 0
var _cfg: StationConfig
var _changed: int = 0


func _ready() -> void:
	_cfg = ContentRegistry.get_station_config()
	_check_basic()
	_check_reasons()
	_check_edit()
	_check_station_a()
	_check_ghost_state()
	_log("RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit()


func _lookup(id: StringName) -> StationModuleDefinition:
	return ContentRegistry.get_station_module(String(id))


func _new_model() -> StationBuilderModel:
	var m := StationBuilderModel.new(_cfg, _lookup)
	m.reset(&"independent_core_hub")
	return m


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	_log("%s: %s" % ["ok  " if ok else "FAIL", what])


func _log(msg: String) -> void:
	print("[StationBuilderModelCheck] ", msg)


## Mouse position (m) at the centre of a cell.
func _centre(cell: Vector3i, size: Vector3i = Vector3i(1, 0, 1)) -> Vector3:
	return Vector3(cell.x + size.x * 0.5, 0.0, cell.z + size.z * 0.5) * _cfg.grid_unit


func _check_basic() -> void:
	var m := _new_model()
	_expect(m.layout.modules.size() == 1 and m.layout.modules[0]["cell"] == Vector3i.ZERO, "reset gives the hub at (0,0,0)")
	_expect(m.layout.faction == &"independent", "reset sets the faction")
	_expect(m.ghost_at(Vector3.ZERO).is_empty(), "no module chosen: empty ghost")
	# Hangar bay near the hub west socket (hub cell (0,0,1), face nx).
	m.set_module(&"independent_hangar_bay")
	var g: Dictionary = m.ghost_at(_centre(Vector3i(-3, 0, 0), Vector3i(3, 0, 3)))
	_expect(g["snap"] == true and g["reason"] == &"ok", "hangar near west socket snaps")
	var def: StationModuleDefinition = _lookup(&"independent_hangar_bay")
	_expect(m.layout.can_place(def, g["cell"], g["rotation"], _cfg) == &"ok", "snapped cell is accepted by can_place")
	_expect(g["load"] == def.load_cost, "ghost carries the load")
	_expect(m.last_ghost == g, "last_ghost stored")
	# Auto turn: end cap east of the hub needs a socket facing west.
	m.set_module(&"independent_end_cap")
	g = m.ghost_at(_centre(Vector3i(3, 0, 1)))
	var cap: StationModuleDefinition = _lookup(&"independent_end_cap")
	var faces_west: bool = false
	for s in StationLayout.placed_sockets(cap, g["cell"], g["rotation"]):
		faces_west = faces_west or s["face"] == "nx"
	_expect(g["snap"] and faces_west and g["rotation"] == 1, "auto_turn turns the end cap to face west (rotation %d)" % g["rotation"])
	# Manual rotation is kept.
	m.rotate_manual()
	_expect(m.rotation == 2 and not m.auto_turn, "rotate_manual turns from the ghost rotation (1 -> 2) and clears auto_turn")
	m.rotate_manual()
	g = m.ghost_at(_centre(Vector3i(3, 0, 1)))
	_expect(g["rotation"] == 3, "auto_turn false keeps the manual rotation")
	# Far away: free ghost, no link.
	m.auto_turn = true
	g = m.ghost_at(Vector3(40.0 * _cfg.grid_unit, 0.0, 40.0 * _cfg.grid_unit))
	_expect(g["snap"] == false and g["reason"] == &"no_link", "far mouse: free ghost, no_link (got %s)" % g["reason"])


func _check_reasons() -> void:
	var m := _new_model()
	m.set_module(&"independent_end_cap")
	var g: Dictionary = m.ghost_at(_centre(Vector3i(1, 0, 1)))
	# Mouse on the hub: nearest snap may be within range, so test the free ghost directly.
	m.auto_turn = false
	m.rotation = 0
	var far := _new_model()
	far.set_module(&"independent_reactor")
	var over: StationModuleDefinition = _lookup(&"independent_core_hub").duplicate()
	over.capacity = 5
	far.layout.modules[0]["def"] = over
	g = far.ghost_at(_centre(Vector3i(3, 0, 1), Vector3i(2, 0, 2)))
	_expect(g["reason"] == &"over_capacity" and not far.fits_capacity(&"independent_reactor"), "over_capacity and fits_capacity false")
	_expect(far.remaining_capacity() == 5 and far.capacity() == 5 and far.used_capacity() == 0, "capacity numbers")
	_expect(not m.fits_capacity(&"independent_core_hub"), "core never fits")
	_expect(m.fits_capacity(&"independent_reactor"), "reactor fits a fresh hub")
	# Overlap: free ghost on the hub. Snap candidates are far from the hub centre? Use a big snap-less check.
	var saved: int = _cfg.builder_snap_cells
	_cfg.builder_snap_cells = 0
	m.set_module(&"independent_end_cap")
	g = m.ghost_at(_centre(Vector3i(1, 0, 1)))
	_expect(g["snap"] == false and g["reason"] == &"overlap", "free ghost on the hub gives overlap (got %s)" % g["reason"])
	_cfg.builder_snap_cells = saved


func _check_edit() -> void:
	var m := _new_model()
	_changed = 0
	m.changed.connect(func() -> void: _changed += 1)
	m.set_module(&"independent_spine_2")
	_changed = 0
	var g: Dictionary = m.ghost_at(_centre(Vector3i(3, 0, 1), Vector3i(2, 0, 1)))
	_expect(_changed == 0, "ghost_at does not emit changed")
	_expect(m.place_ghost() == &"ok" and m.layout.modules.size() == 2 and _changed == 1, "place_ghost adds a module, one changed")
	var spine_rot: int = m.layout.modules[1]["rotation"]
	_expect(m.rotation == spine_rot and m.selected == -1, "place_ghost keeps the ghost rotation")
	m.set_module(&"independent_end_cap")
	m.ghost_at(_centre(Vector3i(5, 0, 1)))
	_expect(m.place_ghost() == &"ok" and m.layout.modules.size() == 3, "end cap placed behind the spine")
	# Selection and removal.
	m.set_tool(&"select")
	_expect(m.select_at(_centre(Vector3i(1, 0, 1))) == 0 and m.selected == 0, "select_at finds the hub")
	_expect(m.remove_selected() == &"is_core", "removing the hub gives is_core")
	var i: int = m.select_at(_centre(Vector3i(3, 0, 1)))
	_expect(i == 1, "select_at finds the spine")
	_expect(m.remove_selected() == &"disconnects", "removing a spine that cuts off the cap gives disconnects")
	m.selected = -1
	_expect(m.remove_selected() == &"bad_index", "nothing selected gives bad_index")
	_expect(m.select_at(Vector3(900.0, 0.0, 900.0)) == -1, "select_at misses empty space")
	m.select_at(_centre(Vector3i(5, 0, 1)))
	_expect(m.remove_selected() == &"ok" and m.layout.modules.size() == 2 and m.selected == -1, "removing the cap is ok")
	# Stage.
	m.set_stage(1, 3)
	_expect(m.layout.modules[1]["stage"] == 3, "set_stage sets")
	m.set_stage(1, -4)
	_expect(m.layout.modules[1]["stage"] == 0, "set_stage clamps at 0")
	m.set_stage(1, 2)
	# Round trip.
	var sdef: StationDefinition = m.to_definition(&"test_station", "Test")
	_expect(sdef.faction == &"independent" and sdef.stage_max == 2, "to_definition faction and stage_max")
	var m2 := _new_model()
	m2.set_module(&"independent_end_cap")
	_expect(m2.load_definition(sdef), "load_definition ok")
	_expect(_same_entries(m2.layout.to_entries(), m.layout.to_entries()), "round trip gives equal entries")
	var bad := StationDefinition.new()
	bad.modules = [{"module_id": &"nope", "cell": Vector3i.ZERO, "rotation": 0}]
	var before: int = m2.layout.modules.size()
	_expect(not m2.load_definition(bad) and m2.layout.modules.size() == before, "bad definition: false, no change")
	var bb: Dictionary = m.footprint_bounds()
	_expect(bb["min"] == Vector3i(0, 0, 0), "bounds min of a small layout")
	_expect(StationBuilderModel.new(_cfg, _lookup).footprint_bounds().is_empty(), "empty layout: empty bounds")


func _same_entries(a: Array[Dictionary], b: Array[Dictionary]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		for k in ["module_id", "cell", "rotation", "stage"]:
			if a[i][k] != b[i][k]:
				return false
	return true


func _check_station_a() -> void:
	var sdef: StationDefinition = ContentRegistry.get_station(&"independent_station_a")
	var m := StationBuilderModel.new(_cfg, _lookup)
	m.reset(sdef.modules[0]["module_id"])
	var direct: int = 0
	for n in range(1, sdef.modules.size()):
		var e: Dictionary = sdef.modules[n]
		var def: StationModuleDefinition = _lookup(e["module_id"])
		m.set_module(e["module_id"])
		m.auto_turn = false
		m.rotation = e["rotation"]
		var cells: Array[Vector3i] = StationLayout.placed_cells(def, e["cell"], e["rotation"])
		var bb: Dictionary = StationBuilderModel._bounds_of(cells)
		var size: Vector3i = bb["max"] - bb["min"]
		var g: Dictionary = m.ghost_at(_centre(bb["min"], size))
		if g["snap"] and g["cell"] == e["cell"] and m.place_ghost() == &"ok":
			pass
		else:
			direct += 1
			m.layout.place(def, e["cell"], e["rotation"], 0, _cfg)
		if e.get("stage", 0) > 0:
			m.set_stage(m.layout.modules.size() - 1, e["stage"])
	_log("station A: %d of %d modules placed directly (not by snap)" % [direct, sdef.modules.size() - 1])
	_expect(direct == 0, "all station A modules placed by exact snap")
	_expect(_same_entries(m.layout.to_entries(), sdef.modules), "rebuilt station A equals the .tres")
	var bnd: Dictionary = m.footprint_bounds()
	var cells: Array[Vector3i] = []
	for e in sdef.modules:
		cells.append_array(StationLayout.placed_cells(_lookup(e["module_id"]), e["cell"], e["rotation"]))
	_log("station A bounds %s" % [bnd])
	_expect(bnd == StationBuilderModel._bounds_of(cells) and bnd["min"].x < bnd["max"].x, "footprint_bounds of station A")


func _check_ghost_state() -> void:
	var m := _new_model()
	m.set_module(&"independent_end_cap")
	_expect(m.place_ghost() == &"no_ghost", "no ghost yet: place_ghost gives no_ghost")
	m.ghost_at(_centre(Vector3i(3, 0, 1)))
	_expect(m.last_ghost.get("module_id", &"") == &"independent_end_cap", "ghost stores the module id")
	m.set_module(&"independent_reactor")
	_expect(m.last_ghost.is_empty() and m.place_ghost() == &"no_ghost", "set_module clears the ghost")
	m.ghost_at(_centre(Vector3i(3, 0, 1)))
	m.set_tool(&"select")
	_expect(m.last_ghost.is_empty(), "set_tool clears the ghost")
	m.set_tool(&"build")
	m.ghost_at(_centre(Vector3i(3, 0, 1)))
	m.rotate_manual()
	_expect(m.last_ghost.is_empty(), "rotate_manual clears the ghost")
	m.ghost_at(_centre(Vector3i(3, 0, 1)))
	m.reset(&"independent_core_hub")
	_expect(m.last_ghost.is_empty(), "reset clears the ghost")
	# A ghost for another module is refused.
	m.ghost_at(_centre(Vector3i(3, 0, 1)))
	m.module_id = &"independent_end_cap"
	_expect(m.place_ghost() == &"no_ghost", "ghost of another module is refused")
	# Remove emits changed once; deselect too.
	m.auto_turn = true
	m.ghost_at(_centre(Vector3i(3, 0, 1)))
	_expect(m.place_ghost() == &"ok", "end cap placed")
	_changed = 0
	m.changed.connect(func() -> void: _changed += 1)
	var idx: int = m.index_at(_centre(Vector3i(3, 0, 1)))
	_expect(idx == 1 and _changed == 0 and m.selected == -1, "index_at changes and emits nothing")
	m.selected = idx
	_expect(m.remove_selected() == &"ok" and _changed == 1, "remove emits changed once")
	m.select_at(_centre(Vector3i(1, 0, 1)))
	_changed = 0
	m.deselect()
	_expect(m.selected == -1 and _changed == 1, "deselect clears the selection with one changed")
	# Pre-filter: a far mouse gives a free ghost without scanning sockets, same as before.
	var far: Dictionary = m.ghost_at(Vector3(5000.0, 0.0, 5000.0))
	_expect(far["snap"] == false, "far mouse: no snap with the distance pre-filter")
