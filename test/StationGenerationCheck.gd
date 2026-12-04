extends Node

## Role-based station generation (system-stations.md §13.7). Headless, prints
## [StationGenerationCheck] lines and quits.
## Godot --headless --path . res://test/StationGenerationCheck.tscn

const SEEDS_PER_ROLE: int = 200
## Functions that no module of the first kit has (system-stations.md §6.1.1).
const MISSING_IN_KIT: Array[StringName] = []   # second wave (spec §6.1.2) filled the gaps; any unmet function is now a failure

var _fail: int = 0
var _cfg: StationConfig
var _roles: Array[StationRoleDefinition] = []
var _modules: Array[StationModuleDefinition] = []


func _ready() -> void:
	_cfg = ContentRegistry.get_station_config()
	for r in ContentRegistry.station_roles.values():
		_roles.append(r)
	for m in ContentRegistry.station_modules.values():
		_modules.append(m)
	_roles.sort_custom(func(a: StationRoleDefinition, b: StationRoleDefinition) -> bool: return a.id < b.id)
	_expect(_roles.size() >= 6, "%d roles loaded" % _roles.size())
	_check_roles()
	_check_reachable_landing()
	_check_pick_role()
	_check_plan_site()
	_check_order_and_entries()
	_check_ring()
	_check_spawner()
	_log("RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
	_log("%s: %s" % ["ok  " if ok else "FAIL", what])


func _lookup(id: StringName) -> StationModuleDefinition:
	return ContentRegistry.get_station_module(id)


func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _signature(sdef: StationDefinition) -> String:
	return str(sdef.modules) + "|" + String(sdef.role)


func _check_roles() -> void:
	for role in _roles:
		var bad_layout: int = 0
		var over_capacity: int = 0
		var req_missing: int = 0
		var no_landing: int = 0
		var unmet_counts: Dictionary = {}
		var signatures: Dictionary = {}
		var not_repeatable: int = 0
		var wants_landing: bool = role.required.any(func(r: Dictionary) -> bool: return r.get("function") == &"landing")
		for s in SEEDS_PER_ROLE:
			var gen: Dictionary = StationGenerator.generate_station(_rng(s), role, &"independent", _cfg, _modules)
			var sdef: StationDefinition = gen["definition"]
			var layout := StationLayout.from_definition(sdef, _lookup, _cfg)
			if layout == null:
				bad_layout += 1
				continue
			if layout.used_capacity() > layout.capacity() or gen["load"] != layout.used_capacity():
				over_capacity += 1
			var unmet: Array = gen["unmet"]
			for req in role.required:
				var fn: StringName = req["function"]
				var have: int = 0
				for m in layout.modules:
					if (m["def"] as StationModuleDefinition).has_function(fn):
						have += 1
				if have < int(req["min"]) and not unmet.has(fn):
					req_missing += 1
			for u: StringName in unmet:
				unmet_counts[u] = int(unmet_counts.get(u, 0)) + 1
			var has_landing: bool = false
			for m in layout.modules:
				if (m["def"] as StationModuleDefinition).has_function(&"landing") and m["def"].role in ["dock", "hangar"]:
					has_landing = true
			if wants_landing and not has_landing:
				no_landing += 1
			signatures[_signature(sdef)] = true
			if s < 20:
				var again: Dictionary = StationGenerator.generate_station(_rng(s), role, &"independent", _cfg, _modules)
				if _signature(again["definition"]) != _signature(sdef) or again["unmet"] != gen["unmet"] \
						or again["radius_m"] != gen["radius_m"]:
					not_repeatable += 1
		_expect(bad_layout == 0, "%s: all %d layouts load with StationLayout rules" % [role.id, SEEDS_PER_ROLE])
		_expect(over_capacity == 0, "%s: load stays within capacity" % role.id)
		_expect(req_missing == 0, "%s: every required function is present or unmet" % role.id)
		var only_missing := true
		for u: StringName in unmet_counts:
			if not MISSING_IN_KIT.has(u):
				only_missing = false
		_expect(only_missing, "%s: unmet counts %s (only functions the kit lacks)" % [role.id, unmet_counts])
		_expect(no_landing == 0, "%s: a landing module in every layout where required" % role.id)
		_expect(not_repeatable == 0, "%s: the same seed gives the same entries" % role.id)
		_expect(signatures.size() >= 10, "%s: %d different layouts in %d seeds" % [role.id, signatures.size(), SEEDS_PER_ROLE])


## Docking (system-docking.md §4.3, R2): how many generated stations of each role have at least one
## landing berth whose lane to the mouth crosses no module. Fails only for a role that requires
## `landing` when fewer than 90% of the seeds have one.
func _check_reachable_landing() -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.add_child(EntityRegistry.new())
	holder.set_meta(EntityRegistry.INSTANCE_META, holder.get_child(0))
	for role in _roles:
		var wants_landing: bool = role.required.any(func(r: Dictionary) -> bool: return r.get("function") == &"landing")
		var with_reachable: int = 0
		var with_any: int = 0
		var berths_total: int = 0
		var berths_reachable: int = 0
		for s in SEEDS_PER_ROLE:
			var gen: Dictionary = StationGenerator.generate_station(_rng(s), role, &"independent", _cfg, _modules)
			var st := Station.build(holder, gen["definition"], Vector3.ZERO, "S")
			if st == null:
				continue
			var berths := st.landing_berths()
			var ok: bool = false
			for b in berths:
				berths_total += 1
				if b["reachable"]:
					ok = true
					berths_reachable += 1
			with_any += 1 if not berths.is_empty() else 0
			with_reachable += 1 if ok else 0
			st.free()
		var share: float = 100.0 * with_reachable / SEEDS_PER_ROLE
		_log("%s: %d of %d stations have a reachable landing berth (%.1f%%); %d have any landing berth; %d of %d landing berths reachable%s" % [
				role.id, with_reachable, SEEDS_PER_ROLE, share, with_any, berths_reachable, berths_total,
				"" if wants_landing else " (role does not require landing)"])
		if wants_landing:
			_expect(with_reachable * 10 >= SEEDS_PER_ROLE * 9, "%s: >= 90%% of %d seeds have a reachable landing berth (%.1f%%)" % [role.id, SEEDS_PER_ROLE, share])
	holder.free()


func _check_pick_role() -> void:
	var rng := _rng(7)
	var seen: Dictionary = {}
	for _i in 500:
		seen[StationGenerator.pick_role(rng, _roles, "", {}).id] = true
	_expect(seen.size() == _roles.size(), "pick_role returns every role (%d of %d)" % [seen.size(), _roles.size()])
	var used: Dictionary = {}
	var ok := true
	for _i in 500:
		var r := StationGenerator.pick_role(rng, _roles, "", used)
		if r == null:
			break
		used[r.id] = int(used.get(r.id, 0)) + 1
		if used[r.id] > r.max_per_site:
			ok = false
	_expect(ok, "pick_role respects max_per_site")
	var all_full: Dictionary = {}
	for r in _roles:
		all_full[r.id] = r.max_per_site
	_expect(StationGenerator.pick_role(rng, _roles, "", all_full) == null, "pick_role returns null when every role is full")


func _check_plan_site() -> void:
	var sites: int = 1200
	var relaxed: int = 0
	var bad_count := 0
	var bad_pos := 0
	var bad_gap := 0
	var bad_key := 0
	var bad_repeat := 0
	var total_stations := 0
	for s in sites:
		var id := StringName("sys_%d/station_1" % s)
		var entry := {"type": "station", "count_min": 1, "count_max": 3}
		var plan := StationGenerator.plan_site(id, 12345 + s, "", entry, &"independent", _cfg, _roles, _modules)
		var again := StationGenerator.plan_site(id, 12345 + s, "", entry, &"independent", _cfg, _roles, _modules)
		if plan.size() < 1 or plan.size() > 3:
			bad_count += 1
		if plan.size() != again.size():
			bad_repeat += 1
		var site_relaxed := false
		for i in plan.size():
			var p: Dictionary = plan[i]
			total_stations += 1
			if p["key"] != "%s#%d" % [id, i]:
				bad_key += 1
			var c: Vector3 = p["center"]
			if c.y != 0.0 or c.length() > _cfg.site_cluster_radius_m + 0.01:
				bad_pos += 1
			if i < again.size() and (_signature(p["definition"]) != _signature(again[i]["definition"]) or c != again[i]["center"] or p["role"] != again[i]["role"]):
				bad_repeat += 1
			if p["relaxed"]:
				site_relaxed = true
			for j in i:
				var radius_i: float = _radius(p["definition"])
				var radius_j: float = _radius(plan[j]["definition"])
				var need: float = radius_i + radius_j + (0.0 if p["relaxed"] else _cfg.site_gap_m)
				if c.distance_to(plan[j]["center"]) < need - 0.01:
					bad_gap += 1
				if not p["relaxed"] and c.distance_to(plan[j]["center"]) - radius_i - radius_j < _cfg.site_gap_m - 0.01:
					bad_gap += 1
		if site_relaxed:
			relaxed += 1
	_expect(bad_count == 0, "plan_site: count between min and max")
	_expect(bad_pos == 0, "plan_site: every centre inside the cluster radius")
	_expect(bad_gap == 0, "plan_site: centre distance >= r_i + r_j + site_gap_m (unless relaxed)")
	_expect(bad_key == 0, "plan_site: keys are <id>#<n>")
	_expect(bad_repeat == 0, "plan_site: the same inputs give the same plan")
	_log("relaxation: %d of %d sites (%.2f%%), %d stations" % [relaxed, sites, 100.0 * relaxed / sites, total_stations])
	_expect(relaxed * 50 <= sites, "relaxation is rare (<= 2% of sites)")
	var forced := StationGenerator.plan_site(&"x/y", 1, "", {"count_min": 2, "count_max": 2, "role": "outpost"},
			&"independent", _cfg, _roles, _modules)
	_expect(forced.size() == 2 and forced[0]["role"] == &"outpost" and forced[1]["role"] == &"outpost", "plan_site: an entry role is used for every station")
	var one := StationGenerator.plan_site(&"x/y", 1, "", {}, &"independent", _cfg, _roles, _modules)
	_expect(one.size() == 1 and one[0]["center"] == Vector3.ZERO, "plan_site: one station sits at the site centre")


## Same measure as the generator and Station.nav_radius: core centre to the farthest corner.
func _radius(sdef: StationDefinition) -> float:
	return StationLayout.from_definition(sdef, _lookup, _cfg).radius_m(_cfg.grid_unit)


func _check_order_and_entries() -> void:
	var entry := {"type": "station", "count_min": 2, "count_max": 3}
	var a := StationGenerator.plan_site(&"sys/loc", 99, "", entry, &"independent", _cfg, _roles, _modules, 0)
	var rev_roles: Array[StationRoleDefinition] = _roles.duplicate()
	rev_roles.reverse()
	var rev_modules: Array[StationModuleDefinition] = _modules.duplicate()
	rev_modules.reverse()
	var b := StationGenerator.plan_site(&"sys/loc", 99, "", entry, &"independent", _cfg, rev_roles, rev_modules, 0)
	_expect(_plan_text(a) == _plan_text(b) and a.size() >= 2, "reversed role and module lists give the same plan")
	# Two entries in one location: the second starts at the running index.
	var first := StationGenerator.plan_site(&"sys/loc", 99, "", entry, &"independent", _cfg, _roles, _modules, 0)
	var second := StationGenerator.plan_site(&"sys/loc", 99, "", entry, &"independent", _cfg, _roles, _modules, first.size())
	_expect(second[0]["key"] == "sys/loc#%d" % first.size() and _plan_text(first) != _plan_text(second),
			"second entry: keys continue (%s) and the plan differs" % second[0]["key"])
	# Defense range is a total: where no requirement or optional entry names defense, count <= defense_max.
	var defense_ok := true
	var tested := 0
	for role in _roles:
		var named: bool = role.required.any(func(r: Dictionary) -> bool: return r.get("function") == &"defense") \
				or role.optional.any(func(r: Dictionary) -> bool: return r.get("function") == &"defense")
		if named:
			continue
		tested += 1
		for s in 100:
			var gen := StationGenerator.generate_station(_rng(s), role, &"independent", _cfg, _modules)
			var layout := StationLayout.from_definition(gen["definition"], _lookup, _cfg)
			var n: int = 0
			for m in layout.modules:
				if (m["def"] as StationModuleDefinition).has_function(&"defense"):
					n += 1
			if n > role.defense_max:
				defense_ok = false
	_expect(defense_ok and tested > 0, "defense count never above defense_max (%d roles tested)" % tested)
	# A faction without a core uses the fallback kit.
	var fb := StationGenerator.generate_station(_rng(1), _roles[0], &"nofaction", _cfg, _modules)
	_expect(fb["definition"].faction == _cfg.fallback_faction and fb["definition"].modules.size() > 1, "unknown faction builds with the fallback kit")


func _plan_text(plan: Array[Dictionary]) -> String:
	var out: String = ""
	for p in plan:
		out += "%s|%s|%s|%s;" % [p["key"], p["role"], p["center"], _signature(p["definition"])]
	return out


## The entry ring of station locations must lie outside the farthest station corner.
func _check_ring() -> void:
	var ring: float = ContentRegistry.get_location_kind(&"station").entry_ring_m
	var entry := {"type": "station", "count_min": 1, "count_max": 3}
	var extent: float = 0.0
	var biggest: float = 0.0
	for s in 1200:
		for p in StationGenerator.plan_site(StringName("ring/%d" % s), 777, "", entry, &"independent", _cfg, _roles, _modules, 0):
			var r: float = _radius(p["definition"])
			biggest = maxf(biggest, r)
			extent = maxf(extent, (p["center"] as Vector3).length() + r)
	_log("largest station radius %.0f m, largest site extent %.0f m, entry ring %.0f m" % [biggest, extent, ring])
	_expect(extent < ring - 1500.0, "site extent stays below entry_ring_m - 1500")


func _check_spawner() -> void:
	var cfg := LocationDirectory.config()
	var def: LocationDefinition = LocationDirectory.get_definition(&"sol_start/planet_1")
	var entries := [{"type": "station", "count_min": 2, "count_max": 2}, {"type": "station", "count_min": 2, "count_max": 2}]
	var dumps: Array = []
	for round in 2:
		var inst := LocationInstance.create(self, def, cfg, round == 1)
		LocationSpawner.run(inst, entries, RandomNumberGenerator.new(), null, 100, 100)
		var found: Array = inst.registry.query(&"station")
		_expect(found.size() == 4, "spawner round %d: 4 Station nodes from two entries" % round)
		var names: Dictionary = {}
		var keys: Dictionary = {}
		var dump: String = ""
		for st: Station in found:
			names[st.name] = true
			keys[st.station_key] = true
			dump += "%s|%s|%s|%s|%s;" % [st.name, st.station_key, st.position, st.role, str(st.definition.modules)]
			_expect(Station.find_by_key(inst, st.station_key) == st and st.role != &"" and st.definition.role == st.role,
					"%s: key %s, role %s, find_by_key" % [st.name, st.station_key, st.role])
			_expect(st.nav_radius == st.layout.radius_m(_cfg.grid_unit), "%s: nav_radius is the core-centre radius" % st.name)
		_expect(names.size() == 4 and keys.size() == 4, "spawner round %d: four different names and keys" % round)
		_expect(Station.find_by_key(inst, "nope") == null, "find_by_key: unknown key gives null")
		dumps.append(dump)
		inst.viewport.free()
	_expect(dumps[0] == dumps[1] and dumps[0] != "", "two builds give the same names, keys, positions, roles and module entries")
	# The plan key is the spawner key.
	var plan := StationGenerator.plan_site(def.id, StarField.get_galaxy_seed(), LocationSpawner._planet_type(def), entries[0],
			_cfg.fallback_faction, _cfg, _roles, _modules, 0)
	_expect(dumps[0].contains("|%s|" % plan[0]["key"]), "plan key %s is the spawner key" % plan[0]["key"])


func _log(msg: String) -> void:
	print("[StationGenerationCheck] ", msg)
