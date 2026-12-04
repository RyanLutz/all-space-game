extends Node

## Station layout rules (system-stations.md §4, §5) and the Independent kit data.
## 1. Every Independent module loads, its sockets lie inside its footprint, and its sockets match
##    the SOCK_ empties in parts.glb (cell from position, face from name).
## 2. Layout rules: one-link join, overlap, no link, faction, core rules, berth reservation,
##    rotation, remove, links / open sockets, save and load round trip.
## Prints [StationLayoutCheck] lines and quits.
## Headless: Godot --headless --path . res://test/StationLayoutCheck.tscn

const KIT: Array[StringName] = [
	&"independent_core_hub", &"independent_node_cross", &"independent_spine_2", &"independent_spine_4",
	&"independent_end_cap", &"independent_habitat_drum", &"independent_dock_arm", &"independent_hangar_bay",
	&"independent_dock_capital", &"independent_reactor", &"independent_industry_block",
	&"independent_defense_mount", &"independent_solar_array", &"independent_yard_gantry",
	# second wave (spec §6.1.2)
	&"independent_core_outpost", &"independent_core_citadel", &"independent_ore_processor", &"independent_refinery",
	&"independent_factory", &"independent_storage_depot", &"independent_market_hub", &"independent_survey_array",
	&"independent_repair_bay", &"independent_fuel_depot", &"independent_landing_pad", &"independent_slipway",
]
const PARTS_GLB := "res://content/station_modules/independent/parts.glb"

var _fail: int = 0
var _cfg: StationConfig


func _ready() -> void:
	_cfg = ContentRegistry.get_station_config()
	_check_kit_data()
	_check_glb_sockets()
	_check_rules()
	_log("RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit()


func _def(id: StringName) -> StationModuleDefinition:
	return ContentRegistry.get_station_module(String(id))


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	_log("%s: %s" % ["ok  " if ok else "FAIL", what])


# ------------------------------------------------------------------ 1. kit data
func _check_kit_data() -> void:
	for id in KIT:
		var d := _def(id)
		if d == null:
			_expect(false, "%s loads" % id)
			continue
		var problems := d.validate()
		_expect(problems.is_empty() and d.sockets.size() > 0,
			"%s data valid (%d footprint cells, %d sockets, %d berths) %s" % [id, d.footprint().size(), d.sockets.size(), d.berths.size(), problems])


func _check_glb_sockets() -> void:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(PARTS_GLB, st) != OK:
		_expect(false, "parts.glb loads")
		return
	var root := doc.generate_scene(st)
	var found: Dictionary = {}  # part -> Array of "x,z,face"
	var re := RegEx.new()
	re.compile("^SOCK_(.+)_(px|nx|pz|nz)_(\\d+)$")
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var m := re.search(n.name)
		if m and n is Node3D:
			var p: Vector3 = (n as Node3D).position
			var cell := Vector3i(floori(p.x / _cfg.grid_unit), 0, floori(p.z / _cfg.grid_unit))
			var key := m.get_string(1)
			if not found.has(key):
				found[key] = []
			found[key].append("%d,%d,%s" % [cell.x, cell.z, m.get_string(2)])
	for id in KIT:
		var d := _def(id)
		if d == null:
			continue
		var want: Array = []
		for s in d.sockets:
			want.append("%d,%d,%s" % [s.cell.x, s.cell.z, s.face])
		want.sort()
		var got: Array = found.get(String(id), [])
		got.sort()
		_expect(want == got, "%s sockets match parts.glb (%d)" % [id, want.size()])
	root.free()


# ------------------------------------------------------------------ 2. rules
func _new_layout() -> StationLayout:
	var l := StationLayout.new()
	l.faction = &"independent"
	return l


func _place(l: StationLayout, id: StringName, cell: Vector3i, rot: int = 0) -> StringName:
	return l.place(_def(id), cell, rot, 0, _cfg)


func _build_a() -> StationLayout:
	var l := _new_layout()
	for e: Array in [
		[&"independent_core_hub", Vector3i(0, 0, 0)],
		[&"independent_spine_4", Vector3i(1, 0, -4)],
		[&"independent_hangar_bay", Vector3i(0, 0, -7)],
		[&"independent_hangar_bay", Vector3i(-3, 0, 0)],
		[&"independent_hangar_bay", Vector3i(3, 0, 0)],
		[&"independent_dock_arm", Vector3i(0, 0, 3)],
		[&"independent_reactor", Vector3i(1, 0, 7)],
	]:
		var r := _place(l, e[0], e[1])
		if r != &"ok":
			_expect(false, "sample station A: %s at %s gave %s" % [e[0], e[1], r])
	return l


func _check_rules() -> void:
	var a := _build_a()
	_expect(a.modules.size() == 7, "sample station A has 7 modules")
	_expect(a.links().size() == 6, "sample station A has 6 links (%d)" % a.links().size())
	_expect(a.open_sockets().size() == 9, "sample station A has 9 open sockets (%d)" % a.open_sockets().size())
	_expect(a.connected_to_core().size() == 7, "all 7 modules connect to the core")

	var l := _new_layout()
	_expect(_place(l, &"independent_spine_2", Vector3i(0, 0, 0)) == &"first_must_be_core", "first module must be the core")
	_place(l, &"independent_core_hub", Vector3i(0, 0, 0))
	_expect(_place(l, &"independent_core_hub", Vector3i(10, 0, 0)) == &"core_exists", "a second core is refused")
	_expect(_place(l, &"independent_hangar_bay", Vector3i(0, 0, 1)) == &"overlap", "overlap is refused")
	_expect(_place(l, &"independent_hangar_bay", Vector3i(20, 0, 20)) in [&"no_link", &"too_far"], "a far module is refused")
	_expect(_place(l, &"independent_hangar_bay", Vector3i(3, 0, 0)) == &"ok", "one link is enough to join")
	_expect(_place(l, &"independent_hangar_bay", Vector3i(5, 0, 0)) == &"overlap", "overlap with the new module is refused")
	_expect(_place(l, &"independent_spine_2", Vector3i(0, 0, 3)) == &"no_link", "touching without a socket pair is refused")

	var foreign := StationModuleDefinition.new()
	foreign.id = &"test_foreign"
	foreign.faction = &"pirate"
	foreign.size_cells = Vector3i(1, 1, 1)
	var sk := StationSocket.new()
	sk.cell = Vector3i.ZERO
	sk.face = "px"
	foreign.sockets = [sk]
	_expect(l.can_place(foreign, Vector3i(-1, 0, 1), 0, _cfg) == &"wrong_faction", "another faction's module is refused")

	# berth reservation: dock arm at (0,3), berth cell (0,k) face nx reserves x = -1, -2
	var b := _build_a()
	_expect(b.can_place(_def(&"independent_node_cross"), Vector3i(-1, 0, 4), 0, _cfg) == &"berth_blocked", "a berth approach volume stays free")

	# rotation: spine_2 turned once joins the hub's east socket, its west end carries the link
	var r := _new_layout()
	_place(r, &"independent_core_hub", Vector3i(0, 0, 0))
	var cells := StationLayout.placed_cells(_def(&"independent_spine_2"), Vector3i(3, 0, 1), 1)
	var xs: Array = cells.map(func(c: Vector3i) -> int: return c.x)
	var zs: Array = cells.map(func(c: Vector3i) -> int: return c.z)
	_expect(xs.min() == 3 and xs.max() == 4 and zs.min() == 1 and zs.max() == 1, "rotation 1 turns a 1x2 module into 2x1 at its min corner")
	_expect(_place(r, &"independent_spine_2", Vector3i(3, 0, 1), 1) == &"ok", "rotated spine joins the hub")
	_expect(r.links().size() == 1, "the rotated spine makes one link")
	_expect(StationLayout.rotate_face("nz", 1) == "px" and StationLayout.rotate_face("px", 4 % 4) == "px", "faces turn px -> pz -> nx -> nz")
	var all_ok := true
	for rot in 4:
		var rl := _new_layout()
		_place(rl, &"independent_core_hub", Vector3i(0, 0, 0))
		all_ok = all_ok and rl.can_place(_def(&"independent_end_cap"), Vector3i(1, 0, -1), 0, _cfg) == &"ok"
		all_ok = all_ok and StationLayout.placed_cells(_def(&"independent_hangar_bay"), Vector3i(0, 0, 0), rot).size() == 9
	_expect(all_ok, "end cap caps the hub's north socket; a 3x3 module keeps 9 cells in all 4 turns")

	# capital dock on the hub's north side: cell (1,4) of the dock meets the hub's north socket
	var c := _new_layout()
	_place(c, &"independent_core_hub", Vector3i(0, 0, 0))
	_expect(_place(c, &"independent_dock_capital", Vector3i(0, 0, -5)) == &"ok", "capital dock joins the hub through a back socket")

	# remove
	var rm := _build_a()
	_expect(rm.remove(0, _cfg) == &"is_core", "the core cannot be removed")
	_expect(rm.remove(1, _cfg) == &"disconnects", "removing the spine would cut off the north hangar")
	_expect(rm.modules.size() == 7, "a refused remove changes nothing")
	_expect(rm.remove(4, _cfg) == &"ok" and rm.modules.size() == 6, "removing a leaf module works")

	# rotations 2 and 3 on an asymmetric module (industry block 2x3, socket (0,0,nz))
	var ind := _def(&"independent_industry_block")
	var s2 := StationLayout.placed_sockets(ind, Vector3i.ZERO, 2)
	var s3 := StationLayout.placed_sockets(ind, Vector3i.ZERO, 3)
	_expect(s2[0]["cell"] == Vector3i(1, 0, 2) and s2[0]["face"] == "pz", "rotation 2 moves socket (0,0,nz) to (1,2,pz)")
	_expect(s3[0]["cell"] == Vector3i(0, 0, 1) and s3[0]["face"] == "nx", "rotation 3 moves socket (0,0,nz) to (0,1,nx)")
	var c3 := StationLayout.placed_cells(ind, Vector3i.ZERO, 3)
	_expect(c3.size() == 6 and c3.map(func(c: Vector3i) -> int: return c.x).max() == 2 and c3.map(func(c: Vector3i) -> int: return c.z).max() == 1, "rotation 3 turns 2x3 into 3x2")
	_expect(StationLayout.module_origin(ind, Vector3i(4, 0, 5), 0) == Vector3i(4, 0, 5), "module_origin of rotation 0 equals the cell")
	var sp2 := _def(&"independent_spine_2")
	# spine 1x2 at rotation 1: footprint (0,0),(0,1) -> (-1,0),(-2,0); min corner (-2,0); origin = cell + (2,0,0)
	_expect(StationLayout.module_origin(sp2, Vector3i(3, 0, 1), 1) == Vector3i(5, 0, 1), "module_origin of the rotated 1x2 spine matches its cells")
	_expect(StationLayout.placed_cells(ind, Vector3i.ZERO, 5) == StationLayout.placed_cells(ind, Vector3i.ZERO, 1), "rotation 5 equals rotation 1")
	_expect(StationLayout.placed_cells(ind, Vector3i.ZERO, -1) == StationLayout.placed_cells(ind, Vector3i.ZERO, 3), "rotation -1 equals rotation 3")

	# y must be 0
	var y := _new_layout()
	_place(y, &"independent_core_hub", Vector3i(0, 0, 0))
	_expect(_place(y, &"independent_end_cap", Vector3i(1, 1, -1)) == &"bad_cell", "a cell with y != 0 is refused")

	# berth lanes work both ways
	var bl := _new_layout()
	_place(bl, &"independent_core_hub", Vector3i(0, 0, 0))
	_place(bl, &"independent_hangar_bay", Vector3i(-3, 0, 0))
	_place(bl, &"independent_spine_2", Vector3i(-2, 0, 3))
	_expect(bl.can_place(_def(&"independent_dock_arm"), Vector3i(0, 0, 3), 0, _cfg) == &"berth_blocked", "a new dock is refused when its lane is already filled")
	var lane := _new_layout()
	_place(lane, &"independent_core_hub", Vector3i(0, 0, 0))
	_place(lane, &"independent_dock_arm", Vector3i(0, 0, 3))
	_expect(lane.can_place(_def(&"independent_end_cap"), Vector3i(-2, 0, 5), 0, _cfg) == &"berth_blocked", "an existing dock keeps its lane free")
	var wide := _new_layout()
	_place(wide, &"independent_core_hub", Vector3i(0, 0, 0))
	_place(wide, &"independent_dock_capital", Vector3i(0, 0, -5))
	_expect(wide.can_place(_def(&"independent_node_cross"), Vector3i(7, 0, -6), 0, _cfg) == &"berth_blocked", "the capital bay keeps a lane as wide as its mouth free")

	# limits
	var small: StationConfig = _cfg.duplicate()
	small.max_modules = 2
	var lim := _new_layout()
	_expect(lim.place(_def(&"independent_core_hub"), Vector3i.ZERO, 0, 0, small) == &"ok" and lim.place(_def(&"independent_end_cap"), Vector3i(1, 0, -1), 0, 0, small) == &"ok", "two modules fit under max_modules 2")
	_expect(lim.can_place(_def(&"independent_node_cross"), Vector3i(1, 0, 3), 0, small) == &"too_many_modules", "max_modules is enforced")
	small.max_modules = 50
	small.max_extent_cells = 2
	var ext := _new_layout()
	_place(ext, &"independent_core_hub", Vector3i(0, 0, 0))
	_expect(ext.can_place(_def(&"independent_spine_4"), Vector3i(1, 0, -4), 0, small) == &"too_far", "a module past max_extent_cells is refused (north)")
	_expect(ext.can_place(_def(&"independent_spine_2"), Vector3i(1, 0, -2), 0, small) == &"ok", "the limit counts from the core box, 2 cells past its edge (north)")
	_expect(ext.can_place(_def(&"independent_reactor"), Vector3i(3, 0, 0), 0, small) == &"ok", "the same limit applies on the east side")

	# capacity: a small core (capacity 5) holds cross 2 + spine_4 3, then refuses an end cap (1)
	var tiny: StationModuleDefinition = _def(&"independent_core_hub").duplicate()
	tiny.capacity = 5
	var cap := _new_layout()
	_expect(cap.place(tiny, Vector3i.ZERO, 0, 0, _cfg) == &"ok", "a core with a small capacity places")
	_expect(cap.place(_def(&"independent_end_cap"), Vector3i(1, 0, -1), 0, 0, _cfg) == &"ok", "end cap (load 1) fits")
	_expect(cap.used_capacity() == 1 and cap.capacity() == 5, "used capacity 1 of 5")
	_expect(cap.can_place(_def(&"independent_spine_4"), Vector3i(1, 0, 3), 0, _cfg) == &"ok", "load 3 fits (total 4 of 5)")
	_expect(cap.can_place(_def(&"independent_reactor"), Vector3i(3, 0, 0), 0, _cfg) == &"over_capacity", "a module that does not fit the capacity is refused")
	_expect(a.used_capacity() == 51 and a.capacity() == 60, "sample station A uses 51 of 60")

	# faction of a layout made without one
	var nf := StationLayout.new()
	_expect(nf.place(_def(&"independent_core_hub"), Vector3i.ZERO, 0, 0, _cfg) == &"ok" and nf.faction == &"independent", "the first module sets the layout faction")
	_expect(nf.can_place(foreign, Vector3i(-1, 0, 1), 0, _cfg) == &"wrong_faction", "a layout without a set faction still refuses other factions")

	# open sockets report blocked ones
	var ob := _build_a()
	var blocked := 0
	for o in ob.open_sockets():
		if o["blocked"]:
			blocked += 1
	_expect(blocked == 0, "sample station A has no blocked open sockets")

	# data validation catches bad definitions
	var bad := StationModuleDefinition.new()
	bad.size_cells = Vector3i(1, 1, 1)
	var bs := StationSocket.new()
	bs.cell = Vector3i(5, 0, 5)
	bs.face = "px"
	bad.sockets = [bs, bs]
	_expect(bad.validate().size() == 3, "validate() finds a socket outside the footprint and a duplicate (%s)" % [bad.validate()])
	var explicit := StationModuleDefinition.new()
	explicit.size_cells = Vector3i(2, 1, 2)
	explicit.cells = [Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 0, 1)]
	_expect(explicit.footprint().size() == 3 and explicit.validate().is_empty(), "a module with an explicit footprint list is valid")

	# same seed, same layout (no hidden state)
	_expect(_seeded_layout(42).to_entries() == _seeded_layout(42).to_entries(), "the same seed builds the same layout")
	_expect(_seeded_layout(42).modules.size() > 4, "the seeded layout grows (%d modules)" % _seeded_layout(42).modules.size())

	# save and load
	var sdef := StationDefinition.new()
	sdef.id = &"test_station"
	sdef.faction = &"independent"
	sdef.modules = a.to_entries()
	var back := StationLayout.from_definition(sdef, func(id: StringName) -> StationModuleDefinition: return _def(id), _cfg)
	_expect(back != null and back.to_entries() == a.to_entries(), "save and load round trip keeps the layout")


## Random growth with a fixed seed: tries random modules, rotations and cells near the open sockets.
func _seeded_layout(seed_value: int) -> StationLayout:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var l := _new_layout()
	_place(l, &"independent_core_hub", Vector3i.ZERO)
	var pool: Array[StringName] = [&"independent_node_cross", &"independent_spine_2", &"independent_spine_4",
		&"independent_hangar_bay", &"independent_reactor", &"independent_industry_block", &"independent_end_cap"]
	for i in 200:
		var opens := l.open_sockets()
		if opens.is_empty():
			break
		var o: Dictionary = opens[rng.randi() % opens.size()]
		var target: Vector3i = o["cell"] + StationLayout.face_dir(o["face"])
		var id: StringName = pool[rng.randi() % pool.size()]
		var rot: int = rng.randi() % 4
		var def := _def(id)
		for k in def.footprint().size():
			var fp := StationLayout.placed_cells(def, Vector3i.ZERO, rot)
			var origin: Vector3i = target - fp[k]
			if l.place(def, origin, rot, 0, _cfg) == &"ok":
				break
	return l


func _log(msg: String) -> void:
	print("[StationLayoutCheck] %s" % msg)
