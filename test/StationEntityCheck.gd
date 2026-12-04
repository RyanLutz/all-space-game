extends Node

## Station entity (system-stations.md §13.4, S2). Headless, prints [StationEntityCheck] lines
## and quits. Builds a station through the spawn table and checks: registry kind, number of
## collision shapes, shape boxes inside the module cells (proves rotation and translation),
## core centre on the spawn centre, nav radius, replica (same shapes and visuals), rotations 1 to 3,
## spin (swept box, process rule), registry id and release, GroupPath obstacle, faction material.
## Godot --headless --path . res://test/StationEntityCheck.tscn

const CENTER := Vector3(1234.0, 0.0, -567.0)
const TOLERANCE := 0.5

var _fail: int = 0


func _ready() -> void:
	var cfg := LocationDirectory.config()
	var def: LocationDefinition = LocationDirectory.get_definition(&"sol_start/planet_1")
	var inst := LocationInstance.create(self, def, cfg)
	var entry := {"type": "station", "station_id": "independent_station_a", "center": [CENTER.x, CENTER.z]}
	LocationSpawner.run(inst, [entry], RandomNumberGenerator.new(), null, 100, 100)
	var found: Array = inst.registry.query(&"station")
	_expect(found.size() == 1, "one station is registered as kind station")
	if found.size() == 1:
		var st := found[0] as Station
		_check_station(st)
		_check_replica(def, cfg, st)
		_check_rotations(inst)
		_check_spin(inst, st)
		_check_registry(inst)
	inst.viewport.free()
	_log("RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	_log("%s: %s" % ["ok  " if ok else "FAIL", what])


func _check_station(st: Station) -> void:
	var cfg := ContentRegistry.get_station_config()
	var unit := cfg.grid_unit
	# Expected shape count from the parts file.
	var expected := 0
	for m in st.layout.modules:
		expected += _hitbox_shapes(m["def"].model, m["def"].part)
	var shapes := _shapes_by_module(st)
	var total := 0
	for i in shapes:
		total += (shapes[i] as Array).size()
	_expect(total == expected and total > 0, "collision shapes: %d (expected %d from the parts file)" % [total, expected])
	_expect(st.get_children().filter(func(n: Node) -> bool: return n is CollisionShape3D).size() == total, "every shape is a direct child of the body")
	_expect(st.position.y == 0.0 and st.rotation == Vector3.ZERO, "body at y = 0, yaw 0")

	_expect(_shapes_inside(st, unit), "every shape lies inside its module's cell box (+%.1f m)" % TOLERANCE)
	_expect(st.net_id > 0, "net_id %d" % st.net_id)
	var obs: Array = GroupPath.obstacles(st.get_parent().registry, 0.0)
	_expect(obs.size() == 1 and (obs[0][0] as Vector3).is_equal_approx(st.nav_center()) and is_equal_approx(obs[0][1], st.nav_radius),
			"GroupPath returns the station as an obstacle")
	var mat := _first_material(st)
	_expect(mat is ShaderMaterial, "visuals carry a ShaderMaterial")
	_expect(not _all_materials(st).any(func(m: Material) -> bool: return m != mat), "all visuals of the station share one material")
	_expect(Station.faction_material(&"independent") == mat, "the material is the cached material of the faction")
	_expect(not st.is_processing(), "station A has no spin, so no _process")

	var core_world: Vector3 = st.position + st.core_centre()
	_expect(core_world.distance_to(CENTER) < 0.01, "core centre %s is on the spawn centre" % core_world)
	_expect(st.nav_radius > 0.0, "nav_radius %.1f" % st.nav_radius)
	_expect(st.nav_center().y == 0.0, "nav_center on the play plane: %s" % st.nav_center())


func _check_replica(def: LocationDefinition, cfg: LocationsConfig, st: Station) -> void:
	var inst := LocationInstance.create(self, def, cfg, true)
	LocationSpawner.run(inst, [{"type": "station", "station_id": "independent_station_a", "center": [CENTER.x, CENTER.z]}],
			RandomNumberGenerator.new(), null, 100, 100)
	var rep := inst.registry.query(&"station")[0] as Station
	_expect(_count_shapes(rep) == _count_shapes(st) and _count_shapes(rep) > 0, "replica has the same shape count (%d)" % _count_shapes(rep))
	_expect(_count_meshes(rep) == _count_meshes(st) and _count_meshes(rep) > 0, "replica has the same visuals (%d meshes)" % _count_meshes(rep))
	_expect(rep.position == st.position, "replica sits at the same place")
	inst.viewport.free()


func _check_rotations(inst: LocationInstance) -> void:
	var cfg := ContentRegistry.get_station_config()
	var layout := StationLayout.new()
	var lookup := func(id: StringName) -> StationModuleDefinition: return ContentRegistry.get_station_module(id)
	layout.place(lookup.call(&"independent_core_hub"), Vector3i.ZERO, 0, 0, cfg)
	layout.place(lookup.call(&"independent_spine_2"), Vector3i(3, 0, 1), 1, 0, cfg)
	# Hangars turned 2 and 3 times: take the first free cell that joins the layout.
	for rot in [2, 3]:
		var done := false
		for z in range(-8, 9):
			for x in range(-8, 9):
				if not done and layout.place(lookup.call(&"independent_hangar_bay"), Vector3i(x, 0, z), rot, 0, cfg) == &"ok":
					done = true
		_expect(done, "a hangar at rotation %d joins the layout" % rot)
	var sdef := StationDefinition.new()
	sdef.id = &"rotation_test"
	sdef.faction = &"independent"
	sdef.modules.assign(layout.to_entries())
	var st := Station.build(inst, sdef, Vector3.ZERO)
	_expect(st != null, "rotated station builds (%d modules)" % layout.modules.size())
	if st == null:
		return
	var rots: Array = layout.modules.map(func(m: Dictionary) -> int: return m["rotation"])
	_expect(rots.has(1) and rots.has(2) and rots.has(3), "rotations 1, 2 and 3 are all present")
	_expect(_shapes_inside(st, cfg.grid_unit), "rotated modules: every shape lies inside its cell box")
	st.free()


func _check_spin(inst: LocationInstance, station_a: Station) -> void:
	var sdef := StationDefinition.new()
	sdef.id = &"spin_test"
	sdef.faction = &"independent"
	sdef.modules = [
		{"module_id": &"independent_core_hub", "cell": Vector3i(0, 0, 0), "rotation": 0, "stage": 0},
		{"module_id": &"independent_habitat_drum", "cell": Vector3i(0, 0, 3), "rotation": 0, "stage": 0},
	]
	var st := Station.build(inst, sdef, Vector3.ZERO)
	_expect(st != null, "spin test station builds")
	if st == null:
		return
	var drum := st.module_node(1).find_child("independent_habitat_drum-spin", true, false) as MeshInstance3D
	_expect(drum != null, "the drum's spin node exists")
	if drum == null:
		return
	_expect(st.is_processing() == Station.spin_wanted(true, DisplayServer.get_name()), "drum station _process follows the rule (display %s)" % DisplayServer.get_name())
	_expect(Station.spin_wanted(true, "x") and not Station.spin_wanted(true, "headless") and not Station.spin_wanted(false, "x"), "spin rule: spin entry and a display")
	_expect(_first_material(st) == _first_material(station_a), "two stations of one faction share the material")
	var unit := ContentRegistry.get_station_config().grid_unit
	var box: Dictionary = Station._box_of(StationLayout.placed_cells(st.layout.modules[1]["def"], Vector3i(0, 0, 3), 0), unit)
	var lo: Vector3 = (box["min"] as Vector3) - Vector3(TOLERANCE, 0.0, TOLERANCE)
	var hi: Vector3 = (box["max"] as Vector3) + Vector3(TOLERANCE, 0.0, TOLERANCE)
	var rate: float = st.layout.modules[1]["def"].spin[0]["rate_deg_sec"]
	var pivot := drum.position
	var swept_ok := true
	for angle in [0.0, 90.0, 180.0, 270.0]:
		st.spin_to(angle / rate)
		var aabb: AABB = (st.global_transform.affine_inverse() * drum.global_transform) * drum.mesh.get_aabb()
		if aabb.position.x < lo.x or aabb.position.z < lo.z or aabb.end.x > hi.x or aabb.end.z > hi.z:
			swept_ok = false
			_log("  drum at %d deg: box %s outside %s..%s" % [angle, aabb, lo, hi])
	_expect(swept_ok, "the drum mesh stays inside its cells at 0, 90, 180 and 270 degrees")
	_expect(drum.position == pivot, "spin turns the basis only")
	var shapes_before := _shape_transforms(st)
	st.spin_to(1.0)
	st.spin_to(2.0)
	_expect(shapes_before == _shape_transforms(st), "spin does not move any collision shape")
	var b0 := drum.basis
	st.spin_to(3.0)
	_expect(not b0.is_equal_approx(drum.basis), "the drum's spin node rotates")
	st.free()


func _check_registry(inst: LocationInstance) -> void:
	var sdef := ContentRegistry.get_station(&"independent_station_a")
	var st := Station.build(inst, sdef, Vector3.ZERO)
	var id := st.net_id
	_expect(id > 0 and inst.registry.get_entity(id) == st, "net_id %d is in the registry" % id)
	st.free()
	_expect(inst.registry.get_entity(id) == null, "the station leaves the registry when freed")


func _shapes_inside(st: Station, unit: float) -> bool:
	var inside := true
	var shapes := _shapes_by_module(st)
	for i in st.layout.modules.size():
		var m: Dictionary = st.layout.modules[i]
		var cells: Array[Vector3i] = StationLayout.placed_cells(m["def"], m["cell"], m["rotation"])
		var box: Dictionary = Station._box_of(cells, unit)
		var lo: Vector3 = (box["min"] as Vector3) - Vector3(TOLERANCE, 0.0, TOLERANCE)
		var hi: Vector3 = (box["max"] as Vector3) + Vector3(TOLERANCE, 0.0, TOLERANCE)
		if not shapes.has(i):
			inside = false
			_log("  module %d (%s) has no shapes" % [i, m["id"]])
		for cs: CollisionShape3D in shapes.get(i, []):
			var aabb: AABB = cs.transform * cs.shape.get_debug_mesh().get_aabb()
			if aabb.position.x < lo.x or aabb.position.z < lo.z or aabb.end.x > hi.x or aabb.end.z > hi.z:
				inside = false
				_log("  module %d (%s, rot %d) shape %s outside its cells" % [i, m["id"], m["rotation"], aabb])
	return inside


func _count_shapes(st: Station) -> int:
	return st.get_children().filter(func(n: Node) -> bool: return n is CollisionShape3D).size()


func _shape_transforms(st: Station) -> Array:
	return st.get_children().filter(func(n: Node) -> bool: return n is CollisionShape3D).map(
			func(n: Node) -> Transform3D: return (n as Node3D).transform)


func _all_materials(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append((n as MeshInstance3D).material_override)
	for c in n.get_children():
		out.append_array(_all_materials(c))
	return out


func _first_material(n: Node) -> Material:
	var all := _all_materials(n)
	return all[0] if not all.is_empty() else null


## Shapes of the body by module index (a Module_<i> node comes before the shapes of module i).
func _shapes_by_module(st: Station) -> Dictionary:
	var out: Dictionary = {}
	var cur := -1
	for c in st.get_children():
		if String(c.name).begins_with("Module_"):
			cur += 1
		elif c is CollisionShape3D:
			if not out.has(cur):
				out[cur] = []
			out[cur].append(c)
	return out


func _hitbox_shapes(model_path: String, part: String) -> int:
	var root: Node = (load(model_path) as PackedScene).instantiate()
	var n := 0
	for c in root.get_children():
		if String(c.name).begins_with(part + "-hitbox"):
			n += c.get_children().filter(func(x: Node) -> bool: return x is CollisionShape3D).size()
	root.free()
	return n


func _count_meshes(n: Node) -> int:
	var count := 1 if n is MeshInstance3D else 0
	for c in n.get_children():
		count += _count_meshes(c)
	return count


func _log(msg: String) -> void:
	print("[StationEntityCheck] ", msg)
