extends RefCounted
class_name StationGenerator

## Role-based station generation (system-stations.md §13.7). Pure logic: no scene tree, no
## autoloads. The caller passes the config, the module and role definitions and the RNG, so
## the server and a client get the same stations from the same seed.


## Weighted role pick. A role at its `max_per_site` is skipped. Null if no role is left.
static func pick_role(rng: RandomNumberGenerator, roles: Array[StationRoleDefinition],
		planet_type: String, used_counts: Dictionary) -> StationRoleDefinition:
	var open: Array[StationRoleDefinition] = []
	var weights: Array[float] = []
	var total: float = 0.0
	for r in roles:
		if int(used_counts.get(r.id, 0)) >= r.max_per_site:
			continue
		var w: float = maxf(r.weight * float(r.planet_type_weights.get(planet_type, 1.0)), 0.0)
		open.append(r)
		weights.append(w)
		total += w
	if open.is_empty():
		return null
	if total <= 0.0:
		return open[rng.randi_range(0, open.size() - 1)]
	var roll: float = rng.randf() * total
	for i in open.size():
		roll -= weights[i]
		if roll <= 0.0:
			return open[i]
	return open[open.size() - 1]


## One station for `role`. Returns {"definition", "unmet", "load", "capacity", "radius_m", "center_cell"}.
static func generate_station(rng: RandomNumberGenerator, role: StationRoleDefinition, faction: StringName,
		config: StationConfig, modules: Array[StationModuleDefinition]) -> Dictionary:
	var sorted_modules: Array[StationModuleDefinition] = modules.duplicate()
	sorted_modules.sort_custom(func(x: StationModuleDefinition, y: StationModuleDefinition) -> bool: return x.id < y.id)
	var unmet: Array[StringName] = []

	# The role needs a core of the station faction. If there is none, the fallback kit is used.
	var kit: StringName = faction
	var core_def: StationModuleDefinition = _pick_core(rng, role, _cores(sorted_modules, kit))
	if core_def == null and config.fallback_faction != faction:
		kit = config.fallback_faction
		core_def = _pick_core(rng, role, _cores(sorted_modules, kit))
	var layout := StationLayout.new()
	layout.faction = kit

	# Only modules of the kit (or shared), never a core, can be added around the core.
	var cands: Array[StationModuleDefinition] = []
	for m in sorted_modules:
		if m.role != "core" and (m.faction == &"" or m.faction == kit):
			cands.append(m)

	if core_def == null or layout.place(core_def, Vector3i.ZERO, 0, 0, config) != &"ok":
		for req in role.required:
			unmet.append(StringName(req.get("function", &"")))
		return _result(layout, role, kit, unmet, config)

	var centre: Vector3 = layout.core_centre_cells()
	var target: int = int(layout.capacity() * rng.randf_range(role.fill_min, role.fill_max))

	# 1. Required functions.
	# Each pick keeps room for the cheapest module of every requirement still to come, so one big
	# module (a capital dock) does not use up the capacity.
	for k in role.required.size():
		var fn := StringName(role.required[k].get("function", &""))
		var want: int = int(role.required[k].get("min", 1))
		var have: int = _count_function(layout, fn)
		while have < want:
			var reserve: int = _min_load(cands, fn) * (want - have - 1)
			for later in range(k + 1, role.required.size()):
				var later_fn := StringName(role.required[later].get("function", &""))
				if _count_function(layout, later_fn) < int(role.required[later].get("min", 1)):
					reserve += _min_load(cands, later_fn)
			if not _place_function(rng, layout, fn, cands, config, centre, reserve):
				unmet.append(fn)
				break
			have += 1

	# 2. Defense modules.
	# The range is the total, so modules placed for `required` count too.
	var defense_target: int = rng.randi_range(role.defense_min, maxi(role.defense_min, role.defense_max))
	while _count_function(layout, &"defense") < defense_target:
		if not _place_function(rng, layout, &"defense", cands, config, centre):
			break

	# 3. Optional modules by weight, until the target load or too many failures in a row.
	var fails: int = 0
	while layout.used_capacity() < target and fails < config.generation_try_limit and not role.optional.is_empty():
		var opt: Dictionary = _pick_weighted(rng, role.optional)
		var options: Array[StationModuleDefinition] = []
		if opt.has("module_id"):
			for m in cands:
				if m.id == StringName(opt["module_id"]):
					options.append(m)
		else:
			options = _with_function(cands, StringName(opt.get("function", &"")))
		if _place_first(rng, layout, _weighted_order(rng, options), config, centre):
			fails = 0
		else:
			fails += 1

	return _result(layout, role, kit, unmet, config)


## Key of the station with running index `index` in a location (the name both sides use).
static func site_key(location_id: StringName, index: int) -> String:
	return "%s#%d" % [location_id, index]


## Plans all stations of one entry. `first_index` is the running station index in the location
## (earlier entries came first). Each result: {"definition", "center" (Vector3, y = 0, relative
## to the site centre), "role", "unmet", "key", "relaxed"}.
static func plan_site(location_id: StringName, galaxy_seed: int, planet_type: String, entry: Dictionary,
		faction: StringName, config: StationConfig, roles: Array[StationRoleDefinition],
		modules: Array[StationModuleDefinition], first_index: int = 0) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(galaxy_seed) + String(location_id) + "stations" + str(first_index))
	# Sorted by id: the folder order must not change the result.
	var sorted_roles: Array[StationRoleDefinition] = roles.duplicate()
	sorted_roles.sort_custom(func(x: StationRoleDefinition, y: StationRoleDefinition) -> bool: return x.id < y.id)
	var sorted_modules: Array[StationModuleDefinition] = modules.duplicate()
	sorted_modules.sort_custom(func(x: StationModuleDefinition, y: StationModuleDefinition) -> bool: return x.id < y.id)
	var count: int = rng.randi_range(int(entry.get("count_min", 1)), maxi(int(entry.get("count_min", 1)), int(entry.get("count_max", 1))))
	var forced: StationRoleDefinition = null
	if entry.has("role"):
		for r in sorted_roles:
			if r.id == StringName(entry["role"]):
				forced = r
		if forced == null:
			push_warning("[StationGenerator] Unknown role '%s' in a station entry; a role is drawn instead." % entry["role"])
	var used: Dictionary = {}
	var out: Array[Dictionary] = []
	var radii: Array[float] = []
	for i in count:
		var role: StationRoleDefinition = forced if forced != null else pick_role(rng, sorted_roles, planet_type, used)
		if role == null:
			break
		used[role.id] = int(used.get(role.id, 0)) + 1
		var gen: Dictionary = generate_station(rng, role, faction, config, sorted_modules)
		var radius: float = gen["radius_m"]
		var spot: Dictionary = {"pos": Vector3.ZERO, "relaxed": false}
		if count > 1:
			spot = _find_spot(rng, out, radii, radius, config)
		var key: String = site_key(location_id, first_index + i)
		(gen["definition"] as StationDefinition).id = StringName(key)
		out.append({
			"definition": gen["definition"],
			"center": spot["pos"],
			"role": role.id,
			"unmet": gen["unmet"],
			"key": key,
			"relaxed": spot["relaxed"],
		})
		radii.append(radius)
	return out


# --- placement helpers ---------------------------------------------------------------------

## Random point in the cluster that keeps the gap to the stations already placed.
## After the try limit the gap shrinks to 0 once, then the point goes on the cluster edge.
static func _find_spot(rng: RandomNumberGenerator, placed: Array[Dictionary], radii: Array[float],
		radius: float, config: StationConfig) -> Dictionary:
	var big: float = config.site_cluster_radius_m
	for gap in [config.site_gap_m, 0.0]:
		for _t in config.generation_try_limit:
			var p: Vector3 = _random_point(rng, big)
			var ok: bool = true
			for j in placed.size():
				if p.distance_to(placed[j]["center"]) < radius + radii[j] + gap:
					ok = false
					break
			if ok:
				return {"pos": p, "relaxed": gap == 0.0 and config.site_gap_m > 0.0}
	var a: float = rng.randf() * TAU
	return {"pos": Vector3(cos(a), 0.0, sin(a)) * big, "relaxed": true}


static func _random_point(rng: RandomNumberGenerator, max_dist: float) -> Vector3:
	var a: float = rng.randf() * TAU
	var d: float = sqrt(rng.randf()) * max_dist
	return Vector3(cos(a), 0.0, sin(a)) * d


static func _cores(modules: Array[StationModuleDefinition], kit: StringName) -> Dictionary:
	var out: Dictionary = {}
	for m in modules:
		if m.role == "core" and (m.faction == &"" or m.faction == kit):
			out[m.id] = m
	return out


static func _pick_core(rng: RandomNumberGenerator, role: StationRoleDefinition, cores: Dictionary) -> StationModuleDefinition:
	var opts: Array[Dictionary] = []
	for c in role.core_choices:
		if cores.has(StringName(c.get("module_id", &""))):
			opts.append(c)
	if opts.is_empty():
		return null
	return cores[StringName(_pick_weighted(rng, opts)["module_id"])]


## One entry of `entries` by its "weight" key.
static func _pick_weighted(rng: RandomNumberGenerator, entries: Array[Dictionary]) -> Dictionary:
	var total: float = 0.0
	for e in entries:
		total += maxf(float(e.get("weight", 1.0)), 0.0)
	var roll: float = rng.randf() * total
	for e in entries:
		roll -= maxf(float(e.get("weight", 1.0)), 0.0)
		if roll <= 0.0:
			return e
	return entries[entries.size() - 1]


static func _with_function(cands: Array[StationModuleDefinition], fn: StringName) -> Array[StationModuleDefinition]:
	var out: Array[StationModuleDefinition] = []
	for m in cands:
		if m.has_function(fn):
			out.append(m)
	return out


## Random order, big modules later (weight 1 / load), so a capital dock does not eat the capacity.
static func _weighted_order(rng: RandomNumberGenerator, defs: Array[StationModuleDefinition]) -> Array[StationModuleDefinition]:
	var keyed: Array[Dictionary] = []
	for m in defs:
		var w: float = 1.0 / maxf(float(m.load_cost), 1.0)
		keyed.append({"def": m, "key": pow(maxf(rng.randf(), 0.000001), 1.0 / w)})
	keyed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["key"] > b["key"])
	var out: Array[StationModuleDefinition] = []
	for k in keyed:
		out.append(k["def"])
	return out


static func _min_load(cands: Array[StationModuleDefinition], fn: StringName) -> int:
	var best: int = 0
	var found: bool = false
	for m in cands:
		if m.has_function(fn) and (not found or m.load_cost < best):
			best = m.load_cost
			found = true
	return best


static func _count_function(layout: StationLayout, fn: StringName) -> int:
	var n: int = 0
	for m in layout.modules:
		if (m["def"] as StationModuleDefinition).has_function(fn):
			n += 1
	return n


## Places one module with function `fn`. If no open socket works, a `structure` module opens
## more sockets first and the try repeats (§13.7 step 4a).
static func _place_function(rng: RandomNumberGenerator, layout: StationLayout, fn: StringName,
		cands: Array[StationModuleDefinition], config: StationConfig, centre: Vector3, reserve: int = 0) -> bool:
	var options: Array[StationModuleDefinition] = _with_function(cands, fn)
	if options.is_empty():
		return false
	var free: int = layout.capacity() - layout.used_capacity()
	var fits: bool = false
	for m in options:
		fits = fits or m.load_cost <= free
	if not fits:
		return false
	# Prefer modules that leave `reserve` load free. If none fits that way, use all.
	var room: int = layout.capacity() - layout.used_capacity() - reserve
	var cheap: Array[StationModuleDefinition] = options.filter(
			func(m: StationModuleDefinition) -> bool: return m.load_cost <= room)
	if not cheap.is_empty():
		options = cheap
	var structure: Array[StationModuleDefinition] = _with_function(cands, &"structure")
	for _t in config.generation_try_limit:
		if _place_first(rng, layout, _weighted_order(rng, options), config, centre):
			return true
		# A structure module only helps if the wanted module still fits afterwards.
		var left: int = layout.capacity() - layout.used_capacity() - _min_load(structure, &"structure")
		if not options.any(func(m: StationModuleDefinition) -> bool: return m.load_cost <= left):
			return false
		if structure.is_empty() or not _place_first(rng, layout, _weighted_order(rng, structure), config, centre):
			return false
	return false


## Tries the open sockets nearest to the core first (ties by RNG), then all rotations and every
## socket of the module that faces the open one. Places the first module of `defs` that fits.
static func _place_first(rng: RandomNumberGenerator, layout: StationLayout, defs: Array[StationModuleDefinition],
		config: StationConfig, centre: Vector3) -> bool:
	var room: int = layout.capacity() - layout.used_capacity()
	var fitting: Array[StationModuleDefinition] = []
	for d in defs:
		if d.load_cost <= room:
			fitting.append(d)
	if fitting.is_empty():
		return false
	var opens: Array[Dictionary] = []
	for o in layout.open_sockets():
		if o["blocked"]:
			continue
		var mid: Vector3 = Vector3(o["cell"]) + Vector3(0.5, 0.0, 0.5)
		opens.append({"o": o, "d": mid.distance_to(centre), "tie": rng.randi()})
	opens.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["d"] < b["d"] if a["d"] != b["d"] else a["tie"] < b["tie"])
	var tries: int = 0
	for item in opens:
		if tries >= config.generation_try_limit:
			break
		tries += 1
		var o: Dictionary = item["o"]
		var target: Vector3i = o["cell"] + StationLayout.face_dir(o["face"])
		var want: String = StationLayout.opposite(o["face"])
		for d in fitting:
			for r in 4:
				for ps in StationLayout.placed_sockets(d, Vector3i.ZERO, r):
					if ps["face"] != want:
						continue
					if layout.place(d, target - (ps["cell"] as Vector3i), r, 0, config) == &"ok":
						return true
	return false


# --- result --------------------------------------------------------------------------------

static func _result(layout: StationLayout, role: StationRoleDefinition, faction: StringName,
		unmet: Array[StringName], config: StationConfig) -> Dictionary:
	var def := StationDefinition.new()
	def.id = &"gen"
	def.display_name = role.display_name
	def.faction = faction
	def.role = role.id
	def.modules = layout.to_entries()
	def.stage_max = 0
	var unique: Array[StringName] = []
	for u in unmet:
		if not unique.has(u):
			unique.append(u)
	var radius: float = layout.radius_m(config.grid_unit)
	var centre_cell := Vector3i.ZERO
	if not layout.modules.is_empty():
		var cc: Vector3 = layout.core_centre_cells()
		centre_cell = Vector3i(floori(cc.x), 0, floori(cc.z))
	return {
		"definition": def,
		"unmet": unique,
		"load": layout.used_capacity(),
		"capacity": layout.capacity(),
		"radius_m": radius,
		"center_cell": centre_cell,
	}
