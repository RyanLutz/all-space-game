extends RefCounted
class_name StationLayout

## Pure station layout logic (system-stations.md §5). No scene, no autoloads.
## Cells are Vector3i with y always 0. Rotation is 0..3 quarter turns.

var faction: StringName = &""
## Entries: {"id": StringName, "def": StationModuleDefinition, "cell": Vector3i,
## "rotation": int, "stage": int}. "cell" is the minimum corner of the rotated footprint.
var modules: Array[Dictionary] = []

const FACES: Array[String] = ["px", "pz", "nx", "nz"]  # one quarter turn = next entry


# ─── Static helpers ─────────────────────────────────────────────────────────

## Raw rotation about the origin. No normalising.
static func rotate_cell(cell: Vector3i, rotation: int) -> Vector3i:
	var x: int = cell.x
	var z: int = cell.z
	match posmod(rotation, 4):
		1: return Vector3i(-z - 1, cell.y, x)
		2: return Vector3i(-x - 1, cell.y, -z - 1)
		3: return Vector3i(z, cell.y, -x - 1)
		_: return cell


static func rotate_face(face: String, rotation: int) -> String:
	return FACES[(FACES.find(face) + posmod(rotation, 4)) % 4]


static func opposite(face: String) -> String:
	return FACES[(FACES.find(face) + 2) % 4]


## One step in plan view (x, z) for a face.
static func face_dir(face: String) -> Vector3i:
	match face:
		"px": return Vector3i(1, 0, 0)
		"nx": return Vector3i(-1, 0, 0)
		"pz": return Vector3i(0, 0, 1)
		_: return Vector3i(0, 0, -1)


## Shift that moves the rotated footprint so its minimum corner sits at `cell`.
static func _shift(def: StationModuleDefinition, cell: Vector3i, rotation: int) -> Vector3i:
	var fp: Array[Vector3i] = def.footprint()
	if fp.is_empty():
		return cell
	var first: Vector3i = rotate_cell(fp[0], rotation)
	var min_x: int = first.x
	var min_z: int = first.z
	for c in fp:
		var r: Vector3i = rotate_cell(c, rotation)
		min_x = mini(min_x, r.x)
		min_z = mini(min_z, r.z)
	return Vector3i(cell.x - min_x, cell.y, cell.z - min_z)


## World cell where the module-space origin lands (used to place the model).
static func module_origin(def: StationModuleDefinition, cell: Vector3i, rotation: int) -> Vector3i:
	return _shift(def, cell, rotation)


static func placed_cells(def: StationModuleDefinition, cell: Vector3i, rotation: int) -> Array[Vector3i]:
	var shift: Vector3i = _shift(def, cell, rotation)
	var out: Array[Vector3i] = []
	for c in def.footprint():
		out.append(rotate_cell(c, rotation) + shift)
	return out


static func placed_sockets(def: StationModuleDefinition, cell: Vector3i, rotation: int) -> Array[Dictionary]:
	var shift: Vector3i = _shift(def, cell, rotation)
	var out: Array[Dictionary] = []
	for s in def.sockets:
		out.append({
			"cell": rotate_cell(s.cell, rotation) + shift,
			"face": rotate_face(s.face, rotation),
		})
	return out


## Cells in front of each berth (world cells): 1..approach_cells steps along the berth face,
## across a lane approach_width_cells wide. Built in module space, then rotated like the footprint.
static func _reserved_cells(def: StationModuleDefinition, cell: Vector3i, rotation: int) -> Array[Vector3i]:
	var shift: Vector3i = _shift(def, cell, rotation)
	var out: Array[Vector3i] = []
	for b in def.berths:
		var dir: Vector3i = face_dir(b.face)
		var lat := Vector3i(absi(dir.z), 0, absi(dir.x))
		var lo: int = -((b.approach_width_cells - 1) / 2)
		for i in range(1, b.approach_cells + 1):
			for j in range(lo, lo + b.approach_width_cells):
				out.append(rotate_cell(b.cell + dir * i + lat * j, rotation) + shift)
	return out


## Public form of `_reserved_cells` (dock lanes), for the builder.
static func reserved_cells(def: StationModuleDefinition, cell: Vector3i, rotation: int) -> Array[Vector3i]:
	return _reserved_cells(def, cell, rotation)


static func _key(cell: Vector3i, face: String) -> String:
	return "%d,%d,%s" % [cell.x, cell.z, face]


## Centre of the core footprint in layout cells (x, z; y = 0). The core centre is the station centre.
func core_centre_cells() -> Vector3:
	var core: int = _core_index()
	if core < 0:
		return Vector3.ZERO
	var cells: Array[Vector3i] = placed_cells(modules[core]["def"], modules[core]["cell"], modules[core]["rotation"])
	var lo: Vector3i = cells[0]
	var hi: Vector3i = cells[0]
	for c in cells:
		lo = Vector3i(mini(lo.x, c.x), 0, mini(lo.z, c.z))
		hi = Vector3i(maxi(hi.x, c.x), 0, maxi(hi.z, c.z))
	return Vector3(lo.x + hi.x + 1, 0.0, lo.z + hi.z + 1) * 0.5


## Radius (m) of the circle around the core centre that contains every module: the distance to
## the farthest cell corner. Used for site spacing and for the navigation circle.
func radius_m(unit: float) -> float:
	var centre: Vector3 = core_centre_cells()
	var best: float = 0.0
	for m in modules:
		for c in placed_cells(m["def"], m["cell"], m["rotation"]):
			for dx in 2:
				for dz in 2:
					var ox: float = c.x + dx - centre.x
					var oz: float = c.z + dz - centre.z
					best = maxf(best, ox * ox + oz * oz)
	return sqrt(best) * unit


# ─── Queries ────────────────────────────────────────────────────────────────

func _core_index() -> int:
	for i in modules.size():
		if modules[i]["def"].role == "core":
			return i
	return -1


## Reasons, in the order they are checked (system-stations.md §5.1):
## bad_cell, first_must_be_core, core_exists, wrong_faction, too_many_modules, over_capacity,
## too_far, overlap, berth_blocked, no_link. Cheap checks come first.
## Total capacity: the core's capacity, or 0 when there is no core.
func capacity() -> int:
	var core: int = _core_index()
	return 0 if core < 0 else modules[core]["def"].capacity


## Sum of the loads of all placed modules.
func used_capacity() -> int:
	var total: int = 0
	for m in modules:
		total += m["def"].load_cost
	return total


func can_place(def: StationModuleDefinition, cell: Vector3i, rotation: int, config: StationConfig) -> StringName:
	if cell.y != 0:
		return &"bad_cell"
	var empty: bool = modules.is_empty()
	if empty and def.role != "core":
		return &"first_must_be_core"
	if def.role == "core" and _core_index() >= 0:
		return &"core_exists"
	if def.faction != &"" and faction != &"" and def.faction != faction:
		return &"wrong_faction"
	if modules.size() >= config.max_modules:
		return &"too_many_modules"
	if not empty and used_capacity() + def.load_cost > capacity():
		return &"over_capacity"

	var new_cells: Array[Vector3i] = placed_cells(def, cell, rotation)
	if not empty:
		# Limit: max_extent_cells beyond the core's footprint box, on every side.
		var core: Dictionary = modules[_core_index()]
		var core_cells: Array[Vector3i] = placed_cells(core["def"], core["cell"], core["rotation"])
		var lo: Vector3i = core_cells[0]
		var hi: Vector3i = core_cells[0]
		for c in core_cells:
			lo = Vector3i(mini(lo.x, c.x), 0, mini(lo.z, c.z))
			hi = Vector3i(maxi(hi.x, c.x), 0, maxi(hi.z, c.z))
		for c in new_cells:
			if c.x < lo.x - config.max_extent_cells or c.x > hi.x + config.max_extent_cells \
					or c.z < lo.z - config.max_extent_cells or c.z > hi.z + config.max_extent_cells:
				return &"too_far"

	var occupied: Dictionary = {}
	var reserved: Dictionary = {}
	for m in modules:
		for c in placed_cells(m["def"], m["cell"], m["rotation"]):
			occupied[c] = true
		for c in _reserved_cells(m["def"], m["cell"], m["rotation"]):
			reserved[c] = true
	for c in new_cells:
		if occupied.has(c):
			return &"overlap"
	for c in new_cells:
		if reserved.has(c):
			return &"berth_blocked"
	# The new module's own berth lanes must stay free as well.
	for c in _reserved_cells(def, cell, rotation):
		if occupied.has(c):
			return &"berth_blocked"

	if not empty:
		var open: Dictionary = {}
		for m in modules:
			for s in placed_sockets(m["def"], m["cell"], m["rotation"]):
				open[_key(s["cell"], s["face"])] = true
		var linked: bool = false
		for s in placed_sockets(def, cell, rotation):
			if open.has(_key(s["cell"] + face_dir(s["face"]), opposite(s["face"]))):
				linked = true
				break
		if not linked:
			return &"no_link"
	return &"ok"


func place(def: StationModuleDefinition, cell: Vector3i, rotation: int, stage: int, config: StationConfig) -> StringName:
	var result: StringName = can_place(def, cell, rotation, config)
	if result != &"ok":
		return result
	if modules.is_empty() and faction == &"":
		faction = def.faction
	modules.append({"id": def.id, "def": def, "cell": cell, "rotation": posmod(rotation, 4), "stage": stage})
	return &"ok"


func remove(index: int, config: StationConfig) -> StringName:
	if index < 0 or index >= modules.size():
		return &"bad_index"
	if modules[index]["def"].role == "core":
		return &"is_core"
	var entry: Dictionary = modules[index]
	modules.remove_at(index)
	if connected_to_core().size() != modules.size():
		modules.insert(index, entry)
		return &"disconnects"
	return &"ok"


## One entry per touching socket pair, a < b. "cell"/"face" belong to module a.
func links() -> Array[Dictionary]:
	var owner_of: Dictionary = {}  # socket key -> module index
	for i in modules.size():
		var m: Dictionary = modules[i]
		for s in placed_sockets(m["def"], m["cell"], m["rotation"]):
			owner_of[_key(s["cell"], s["face"])] = i
	var out: Array[Dictionary] = []
	for a in modules.size():
		var m: Dictionary = modules[a]
		for s in placed_sockets(m["def"], m["cell"], m["rotation"]):
			var k: String = _key(s["cell"] + face_dir(s["face"]), opposite(s["face"]))
			if owner_of.has(k) and owner_of[k] > a:
				out.append({"a": a, "b": owner_of[k], "cell": s["cell"], "face": s["face"]})
	return out


## Sockets without a partner. "blocked" = the cell in front is filled by another module,
## so nothing can join there (the generator should skip those).
func open_sockets() -> Array[Dictionary]:
	var present: Dictionary = {}
	var occupied: Dictionary = {}
	for i in modules.size():
		var m: Dictionary = modules[i]
		for s in placed_sockets(m["def"], m["cell"], m["rotation"]):
			present[_key(s["cell"], s["face"])] = true
		for c in placed_cells(m["def"], m["cell"], m["rotation"]):
			occupied[c] = true
	var out: Array[Dictionary] = []
	for i in modules.size():
		var m: Dictionary = modules[i]
		for s in placed_sockets(m["def"], m["cell"], m["rotation"]):
			var front: Vector3i = s["cell"] + face_dir(s["face"])
			if not present.has(_key(front, opposite(s["face"]))):
				out.append({"module": i, "cell": s["cell"], "face": s["face"], "blocked": occupied.has(front)})
	return out


func connected_to_core() -> Array[int]:
	var out: Array[int] = []
	var core: int = _core_index()
	if core < 0:
		return out
	var adj: Dictionary = {}
	for l in links():
		if not adj.has(l["a"]):
			adj[l["a"]] = []
		if not adj.has(l["b"]):
			adj[l["b"]] = []
		adj[l["a"]].append(l["b"])
		adj[l["b"]].append(l["a"])
	var seen: Dictionary = {core: true}
	var queue: Array[int] = [core]
	while not queue.is_empty():
		var cur: int = queue.pop_back()
		out.append(cur)
		for n: int in adj.get(cur, []):
			if not seen.has(n):
				seen[n] = true
				queue.append(n)
	out.sort()
	return out


# ─── Load and save ──────────────────────────────────────────────────────────

## lookup(module_id) -> StationModuleDefinition. Entries must be in place order (each module
## joins one that is already placed). Returns null if an entry is incomplete or fails to place.
static func from_definition(sdef: StationDefinition, lookup: Callable, config: StationConfig) -> StationLayout:
	var layout := StationLayout.new()
	layout.faction = sdef.faction
	for e in sdef.modules:
		if not (e.has("module_id") and e.has("cell") and e.has("rotation")):
			return null
		var def: StationModuleDefinition = lookup.call(e["module_id"])
		if def == null:
			return null
		if layout.place(def, e["cell"], e["rotation"], e.get("stage", 0), config) != &"ok":
			return null
	return layout


func to_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m in modules:
		out.append({"module_id": m["id"], "cell": m["cell"], "rotation": m["rotation"], "stage": m["stage"]})
	return out
