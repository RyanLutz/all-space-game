class_name SolarSystemGenerator
extends RefCounted

## Pure generation logic — no scene manipulation.
## Returns a Dictionary manifest with the system's LocationDefinitions;
## LocationDirectory caches it and LocationInstance builds backdrops from it.
## Deterministic: same system_id + galaxy_seed always produces the same manifest.

## Manifest plus "locations": Array[LocationDefinition] (system-locations.md §5.1).
func generate(system_id: String, galaxy_seed: int, cfg: Dictionary) -> Dictionary:
	var manifest := _generate_manifest(system_id, galaxy_seed, cfg).duplicate(true)
	var loc_cfg := LocationDirectory.config()
	# Backdrop layout (system-locations.md §4.7): spacing from the Exclusion Zones, display radii.
	SystemLayout.apply(manifest, loc_cfg.system_sky)
	manifest["locations"] = _generate_locations(manifest, system_id, galaxy_seed, loc_cfg)
	return manifest


## The archetype config Dictionary the generator reads, built from the resource.
static func load_archetype_config() -> Dictionary:
	var res: SolarSystemArchetype = ResourceLoader.load("res://data/solar_system_archetypes.tres")
	if res == null:
		push_error("SolarSystemGenerator: cannot load solar_system_archetypes.tres")
		return {}
	return {
		"archetypes": res.archetypes,
		"generation": res.generation,
		"visual":     res.visual,
		"belt":       res.belt,
	}


func _generate_manifest(system_id: String, galaxy_seed: int, cfg: Dictionary) -> Dictionary:
	# Hand-authored override takes precedence over procedural generation
	var override_path := "res://content/systems/%s/system.tres" % system_id
	if ResourceLoader.exists(override_path):
		return _load_authored(override_path)

	var system_seed := hash(str(galaxy_seed) + system_id)
	var rng := RandomNumberGenerator.new()
	rng.seed = system_seed

	var archetype := _pick_archetype(rng, cfg)
	var stars    := _generate_stars(rng, archetype, cfg)
	var planets  := _generate_planets(rng, archetype, cfg)
	var belts    := _generate_belts(rng, archetype, planets, cfg)

	# Keys no system reads since the chunk streamer and Star.gd went (C-21): stars
	# star_center_depth / exclusion_radius / light_range, planets planet_depth / orbit_speed /
	# moons, belts density_multiplier / asteroid_type_weights. Kept on purpose: their rng draws
	# fix the sequence, so removing them changes every generated system (LocationKindCheck golden).
	return {
		"system_id": system_id,
		"seed":      system_seed,
		"archetype": archetype,
		"stars":     stars,
		"planets":   planets,
		"belts":     belts,
	}


# ── Archetype selection ──────────────────────────────────────────────────────

func _pick_archetype(rng: RandomNumberGenerator, cfg: Dictionary) -> String:
	var archetypes: Dictionary = cfg.get("archetypes", {})
	return _pick_weighted(rng, _extract_weights(archetypes, "weight"))


# ── Star generation ──────────────────────────────────────────────────────────

func _generate_stars(rng: RandomNumberGenerator, archetype: String,
		cfg: Dictionary) -> Array:
	var arch: Dictionary = cfg.get("archetypes", {}).get(archetype, {})
	var vis:  Dictionary = cfg.get("visual", {})

	var is_binary := rng.randf() < float(arch.get("binary_star_chance", 0.05))

	if is_binary:
		var sep := float(vis.get("binary_star_separation", 5000.0))
		return [
			{
				"star_type":         "binary_primary",
				"position_offset":   [-sep * 0.5, 0.0, 0.0],
				"star_center_depth": float(vis.get("star_center_depth_binary", 1200.0)),
				"visual_radius":     float(vis.get("star_visual_radius_binary", 2200.0)),
				"exclusion_radius":  float(vis.get("star_exclusion_radius_binary", 1800.0)),
				"light_energy":      1.4,
				"light_range":       80000.0,
			},
			{
				"star_type":         "binary_secondary",
				"position_offset":   [sep * 0.5, 0.0, 0.0],
				"star_center_depth": float(vis.get("star_center_depth_binary", 1200.0)),
				"visual_radius":     float(vis.get("star_visual_radius_binary", 2200.0)),
				"exclusion_radius":  float(vis.get("star_exclusion_radius_binary", 1800.0)),
				"light_energy":      1.2,
				"light_range":       80000.0,
			},
		]
	else:
		return [
			{
				"star_type":         "yellow_dwarf",
				"position_offset":   [0.0, 0.0, 0.0],
				"star_center_depth": float(vis.get("star_center_depth_single", 2000.0)),
				"visual_radius":     float(vis.get("star_visual_radius_single", 3500.0)),
				"exclusion_radius":  float(vis.get("star_exclusion_radius_single", 2800.0)),
				"light_energy":      1.2,
				"light_range":       100000.0,
			},
		]


# ── Planet generation ────────────────────────────────────────────────────────

func _generate_planets(rng: RandomNumberGenerator, archetype: String,
		cfg: Dictionary) -> Array:
	var arch: Dictionary = cfg.get("archetypes", {}).get(archetype, {})
	var gen:  Dictionary = cfg.get("generation", {})
	var vis:  Dictionary = cfg.get("visual", {})

	var count_range: Array  = arch.get("planet_count", [2, 6])
	var count: int = rng.randi_range(int(count_range[0]), int(count_range[1]))
	count = mini(count, int(gen.get("planet_count_max_absolute", 20)))

	var type_weights: Dictionary = arch.get("planet_type_weights",
		{"barren": 1.0})
	var station_weights: Dictionary = arch.get("station_count_per_planet_weights",
		{"0": 1.0})
	var station_max: int = int(gen.get("station_count_per_planet_max_absolute", 12))

	var moon_range: Array = gen.get("moon_count_per_planet", [0, 4])
	var moon_r_min_mult := float(gen.get("moon_orbit_radius_min_multiplier", 2.5))
	var moon_r_max_mult := float(gen.get("moon_orbit_radius_max_multiplier", 6.0))
	var moon_spd_min := float(gen.get("orbit_speed_min", 0.002)) * 3.0
	var moon_spd_max := float(gen.get("orbit_speed_max", 0.015)) * 3.0
	var moon_vis_min := float(vis.get("moon_visual_radius_min", 60.0))
	var moon_vis_max := float(vis.get("moon_visual_radius_max", 220.0))
	var moon_dep_min := float(vis.get("moon_center_depth_min", 120.0))
	var moon_dep_max := float(vis.get("moon_center_depth_max", 350.0))

	var orbit_r := float(gen.get("orbit_radius_first_planet", 4000.0))
	var step_min := float(gen.get("orbit_radius_step_min", 2000.0))
	var step_max := float(gen.get("orbit_radius_step_max", 6000.0))
	var spd_min  := float(gen.get("orbit_speed_min", 0.002))
	var spd_max  := float(gen.get("orbit_speed_max", 0.015))

	var dep_min := float(vis.get("planet_center_depth_min", 600.0))
	var dep_max := float(vis.get("planet_center_depth_max", 1800.0))
	var vis_min := float(vis.get("planet_visual_radius_min", 300.0))
	var vis_max := float(vis.get("planet_visual_radius_max", 1400.0))
	var gas_vis_min := float(vis.get("gas_giant_visual_radius_min", 900.0))
	var gas_vis_max := float(vis.get("gas_giant_visual_radius_max", 2000.0))

	var planets: Array = []
	for _i in count:
		var ptype := _pick_weighted(rng, type_weights)
		var depth := rng.randf_range(dep_min, dep_max)
		var vr_min := gas_vis_min if ptype == "gas_giant" else vis_min
		var vr_max := gas_vis_max if ptype == "gas_giant" else vis_max
		# Clamp so sphere never intersects play plane (visual_radius < depth)
		var vr := minf(rng.randf_range(vr_min, vr_max), depth * 0.90)

		# Moons
		var moon_count := rng.randi_range(int(moon_range[0]), int(moon_range[1]))
		var moons: Array = []
		for _j in moon_count:
			var m_dep := rng.randf_range(moon_dep_min, moon_dep_max)
			var m_vr  := minf(rng.randf_range(moon_vis_min, moon_vis_max), m_dep * 0.85)
			# Orbit radius scales with parent planet radius — moons never clip surface.
			# min = planet_r * min_mult guarantees clearance even at max moon size.
			moons.append({
				"orbit_radius": rng.randf_range(vr * moon_r_min_mult, vr * moon_r_max_mult),
				"orbit_angle":  rng.randf() * TAU,
				"orbit_speed":  rng.randf_range(moon_spd_min, moon_spd_max),
				"visual_radius": m_vr,
				"planet_depth": m_dep,
				"planet_type":  "barren",
			})

		# Stations
		var s_count := _pick_station_count(rng, station_weights, station_max)
		var stations: Array = []
		for _k in s_count:
			stations.append({ "station_type": "generic" })

		planets.append({
			"planet_type":   ptype,
			"orbit_radius":  orbit_r,
			"orbit_angle":   rng.randf() * TAU,
			"orbit_speed":   rng.randf_range(spd_min, spd_max),
			"visual_radius": vr,
			"planet_depth":  depth,
			"moons":         moons,
			"stations":      stations,
		})

		orbit_r += rng.randf_range(step_min, step_max)

	return planets


# ── Belt generation ──────────────────────────────────────────────────────────

func _generate_belts(rng: RandomNumberGenerator, archetype: String,
		planets: Array, cfg: Dictionary) -> Array:
	var arch: Dictionary = cfg.get("archetypes", {}).get(archetype, {})
	var belt: Dictionary = cfg.get("belt", {})

	var count_range: Array = arch.get("belt_count", [0, 2])
	var count: int = rng.randi_range(int(count_range[0]), int(count_range[1]))
	if count == 0:
		return []

	var w_min := float(belt.get("width_min", 3000.0))
	var w_max := float(belt.get("width_max", 8000.0))
	var d_min := float(belt.get("density_multiplier_min", 1.5))
	var d_max := float(belt.get("density_multiplier_max", 4.0))

	# Build candidate center radii: midpoints between planets + beyond last planet
	var candidates: Array[float] = []
	for i in range(1, planets.size()):
		candidates.append((float(planets[i - 1].orbit_radius)
			+ float(planets[i].orbit_radius)) * 0.5)
	var last_r: float = float(planets[-1].orbit_radius) if not planets.is_empty() \
		else 4000.0
	candidates.append(last_r + 3500.0)
	candidates.append(last_r + 9000.0)

	# RNG shuffle via keyed sort
	var keyed: Array = []
	for r in candidates:
		keyed.append({ "r": r, "k": rng.randf() })
	keyed.sort_custom(func(a, b): return a.k < b.k)

	var belts: Array = []
	for i in mini(count, keyed.size()):
		var center_r: float = float(keyed[i].r)
		var width := rng.randf_range(w_min, w_max)
		belts.append({
			"inner_radius":          maxf(0.0, center_r - width * 0.5),
			"outer_radius":          center_r + width * 0.5,
			"density_multiplier":    rng.randf_range(d_min, d_max),
			"asteroid_type_weights": { "small": 0.50, "medium": 0.35, "large": 0.15 },
		})

	return belts


# ── Location generation (system-locations.md §5.1) ───────────────────────────

func _generate_locations(manifest: Dictionary, system_id: String, galaxy_seed: int,
		cfg: LocationsConfig) -> Array[LocationDefinition]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(galaxy_seed) + system_id + "/locations")
	var planets: Array = manifest.get("planets", [])
	var sky := cfg.system_sky
	var zones := SystemLayout.zones(manifest, sky)
	# Free site (§4.7): reroll (seeded) while inside an Exclusion Zone, then push out.
	var free_pos := func(roll: Callable) -> Vector3:
		var p: Vector3 = roll.call()
		for _t in sky.free_site_tries:
			if not SystemLayout.inside_any(p, zones):
				return p
			p = roll.call()
		return SystemLayout.push_out(p, zones)

	# Kinds in ascending order, then id: shared RNG draws follow this order (§5.1).
	var kind_ids: Array = ContentRegistry.location_kinds.keys()
	kind_ids.sort_custom(func(a: String, b: String) -> bool:
		var oa: int = ContentRegistry.location_kinds[a].order
		var ob: int = ContentRegistry.location_kinds[b].order
		return oa < ob if oa != ob else a < b)

	# Body RNG streams (§5.1 Bodies and sites): sites anchored to a body roll on it, in kind order.
	var body_rngs: Dictionary = {}
	var body_rng := func(key: String) -> RandomNumberGenerator:
		if not body_rngs.has(key):
			var r := RandomNumberGenerator.new()
			r.seed = hash(str(galaxy_seed) + system_id + "/body/" + key)
			body_rngs[key] = r
		return body_rngs[key]

	# Each entry: { "key": [phase, anchor, order, seq], "loc": LocationDefinition }.
	var placed: Array = []
	for kind_id: String in kind_ids:
		var kind: LocationKind = ContentRegistry.location_kinds[kind_id]
		var kind_rng := RandomNumberGenerator.new()
		kind_rng.seed = hash(str(galaxy_seed) + system_id + "/kind/" + kind_id)
		var n := 0
		# `roll`: the RNG for `chance` (a body's stream for body sites, else the kind's own).
		var add := func(phase: int, anchor: int, num: int, pos: Vector3, vars: Dictionary,
				roll: RandomNumberGenerator) -> LocationDefinition:
			if kind.chance < 1.0 and roll.randf() >= kind.chance:
				return null
			vars["n"] = num
			var loc := _make_location(system_id, kind.id_format.format(vars), StringName(kind_id),
				kind.name_format.format(vars), pos)
			placed.append({ "key": [phase, anchor, kind.order, placed.size()], "loc": loc })
			return loc
		match kind.placement:
			"near_star":
				for _j in _roll_count(rng, kind):
					var pos: Vector3 = free_pos.call(func() -> Vector3:
						var a := rng.randf() * TAU
						return Vector3(cos(a), 0.0, sin(a)) * kind.distance)
					if add.call(0, 0, n + 1, pos, {}, kind_rng) != null:
						n += 1
			"at_planet", "at_station", "at_moon":
				for i in planets.size():
					var p: Dictionary = planets[i]
					var ppos := _planet_map_pos(p)
					var dir := _site_dir(galaxy_seed, system_id, kind_id, str(i))
					var vars := { "planet_type": String(p.get("planet_type", "planet")).capitalize() }
					var prng: RandomNumberGenerator = body_rng.call(str(i))
					var pr := float(p.get("display_radius", 0.0))
					var band_key := str(galaxy_seed) + system_id + "/site_band/" + kind_id + "/"
					if kind.placement == "at_planet":
						var loc0: LocationDefinition = add.call(1, i, i + 1,
							_band_pos(ppos, dir, pr, SystemLayout.hash01(band_key + str(i)), sky), vars, prng)
						_set_owner(loc0, str(i), ppos)
						continue
					if kind.placement == "at_moon":
						var moons: Array = p.get("moons", [])
						for j in moons.size():
							var mpos := ppos + _planet_map_pos(moons[j])
							var mkey := "%d/%d" % [i, j]
							var mdir := _site_dir(galaxy_seed, system_id, kind_id, mkey)
							var mloc: LocationDefinition = add.call(1, i, n + 1,
								_band_pos(mpos, mdir, float(moons[j].get("display_radius", 0.0)),
									SystemLayout.hash01(band_key + mkey), sky),
								vars.duplicate(), body_rng.call(mkey))
							if mloc != null:
								_set_owner(mloc, mkey, mpos)
								n += 1
						continue
					var stations: Array = p.get("stations", [])
					for k in stations.size():
						var sdir := dir.rotated(Vector3.UP, kind.spread_angle * float(k + 1))
						var loc: LocationDefinition = add.call(1, i, n + 1,
							_band_pos(ppos, sdir, pr, SystemLayout.hash01(band_key + "%d#%d" % [i, k]), sky),
							vars.duplicate(), prng)
						_set_owner(loc, str(i), ppos)
						if loc != null:
							n += 1
							loc.faction = StringName(stations[k].get("faction", ""))
			"along_belt":
				var belts: Array = manifest.get("belts", [])
				for b in belts.size():
					var belt: Dictionary = belts[b]
					var r := (float(belt.get("inner_radius", 0.0)) + float(belt.get("outer_radius", 0.0))) * 0.5
					for _j in _roll_count(rng, kind):
						var bpos: Vector3 = free_pos.call(func() -> Vector3:
							var ba := rng.randf() * TAU
							return Vector3(cos(ba), 0.0, sin(ba)) * r)
						var loc: LocationDefinition = add.call(2, b, n + 1, bpos, {}, kind_rng)
						if loc != null:
							n += 1
							loc.set_meta(&"density", float(belt.get("density_multiplier", 1.0)))
			"random":
				# Own RNG only: a random-placement kind never shifts other kinds.
				for _j in _roll_count(kind_rng, kind):
					var rpos: Vector3 = free_pos.call(func() -> Vector3:
						var a := kind_rng.randf() * TAU
						var d := kind_rng.randf_range(kind.distance, maxf(kind.distance, kind.distance_max))
						return Vector3(cos(a), 0.0, sin(a)) * d)
					if add.call(3, 0, n + 1, rpos, {}, kind_rng) != null:
						n += 1

	# Map order: system-level, then per planet (orbit before its stations), belts, random.
	placed.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.key < y.key)
	var out: Array[LocationDefinition] = []
	for e: Dictionary in placed:
		out.append(e.loc)

	# Per-kind default tables, scaled by belt density where it applies.
	for loc in out:
		var kind: LocationKind = ContentRegistry.location_kinds[String(loc.kind)]
		for entry: Dictionary in kind.spawn_tables:
			var e := entry.duplicate(true)
			if loc.has_meta(&"density") and e.has("count") and e.get("type") == "asteroids":
				e["count"] = int(round(float(e["count"]) * float(loc.get_meta(&"density"))))
			loc.spawn_tables.append(e)
		if loc.has_meta(&"density"):
			loc.remove_meta(&"density")

	# Authored spawn zones attach to the location named by `location` (local id), else the nearest.
	for zone: Dictionary in manifest.get("spawn_zones", []):
		var zp: Array = zone.get("position", [0, 0, 0])
		var zpos := Vector3(float(zp[0]), 0.0, float(zp[2]))
		var want := "%s/%s" % [system_id, String(zone.get("location", ""))]
		var nearest: LocationDefinition = null
		for loc in out:
			if String(loc.id) == want:
				nearest = loc
				break
			if nearest == null or loc.system_position.distance_to(zpos) < nearest.system_position.distance_to(zpos):
				nearest = loc
		var local := (zpos - nearest.system_position).limit_length(cfg.spawn_zone_max_offset)
		var e := zone.duplicate(true)
		e["type"] = "ships"
		e["count"] = int(zone.get("ship_count", 1))
		e["center"] = [local.x, local.z]
		nearest.spawn_tables.append(e)

	# Backdrop + entry points + radius.
	for loc in out:
		loc.backdrop = {
			"center": [-loc.system_position.x, -loc.system_position.z],
			"stars": manifest.get("stars", []),
			"planets": _strip_stations(planets),
		}
		loc.radius = minf(cfg.default_radius, cfg.max_radius)
		var ring_kind: LocationKind = ContentRegistry.location_kinds.get(String(loc.kind))
		var ring: float = ring_kind.entry_ring_m if ring_kind != null and ring_kind.entry_ring_m > 0.0 \
				else loc.radius * cfg.entry_ring_fraction
		loc.entry_points = make_entry_points(ring)
		_place_at_entry(loc)
	return out


## Entries with `entry_inset` sit that many metres inside a random entry point, and
## only appear with probability `chance` (system-locations.md §4.4). Own RNG per
## location so the system's generation sequence does not change.
static func _place_at_entry(loc: LocationDefinition) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(loc.id))
	var kept: Array[Dictionary] = []
	for e: Dictionary in loc.spawn_tables:
		if e.has("entry_inset") and not loc.entry_points.is_empty():
			if rng.randf() >= float(e.get("chance", 1.0)):
				continue
			var ep: Vector3 = loc.entry_points[rng.randi() % loc.entry_points.size()]["position"]
			var c := ep.move_toward(Vector3.ZERO, float(e["entry_inset"]))
			e["center"] = [c.x, c.z]
		kept.append(e)
	loc.spawn_tables = kept


## Four entry points on a ring, each facing the origin (system-locations.md §5.2).
static func make_entry_points(ring: float) -> Array[Dictionary]:
	var pts: Array[Dictionary] = []
	for i in 4:
		var ang := TAU * float(i) / 4.0
		var pos := Vector3(cos(ang), 0.0, sin(ang)) * ring
		# Ship forward is -Z; heading_deg is the yaw that points it at the origin.
		pts.append({ "position": pos, "heading_deg": rad_to_deg(atan2(pos.x, pos.z)) })
	return pts


func _make_location(system_id: String, local_id: String, kind: StringName,
		display_name: String, map_pos: Vector3) -> LocationDefinition:
	var d := LocationDefinition.new()
	d.id = StringName("%s/%s" % [system_id, local_id])
	d.system_id = StringName(system_id)
	d.kind = kind
	d.display_name = display_name
	d.system_position = Vector3(map_pos.x, 0.0, map_pos.z)
	return d


func _planet_map_pos(p: Dictionary) -> Vector3:
	var r := float(p.get("orbit_radius", 0.0))
	var a := float(p.get("orbit_angle", 0.0))
	return Vector3(cos(a) * r, 0.0, sin(a) * r)


func _strip_stations(planets: Array) -> Array:
	var out: Array = []
	for p: Dictionary in planets:
		var c := p.duplicate(true)
		c["stations"] = []
		out.append(c)
	return out


## count_min..count_max; no draw when they are equal.
static func _roll_count(rng: RandomNumberGenerator, kind: LocationKind) -> int:
	if kind.count_min >= kind.count_max:
		return maxi(kind.count_min, 0)
	return rng.randi_range(kind.count_min, kind.count_max)


# ── Shared helpers ───────────────────────────────────────────────────────────

func _load_authored(path: String) -> Dictionary:
	var res: SystemData = ResourceLoader.load(path)
	if res == null:
		push_error("SolarSystemGenerator: cannot load %s" % path)
		return {}
	var data := {}
	for prop in res.get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			data[prop.name] = res.get(prop.name)
	return data


## Returns the key with probability proportional to its float value.
func _pick_weighted(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for v in weights.values():
		total += float(v)
	if total <= 0.0:
		return weights.keys()[0] if not weights.is_empty() else ""
	var roll := rng.randf() * total
	var accum := 0.0
	for key in weights:
		accum += float(weights[key])
		if roll <= accum:
			return key
	return weights.keys()[-1]


## Extracts a sub-dictionary of {key: float(data[key][field])} for weighted picking.
func _extract_weights(data: Dictionary, field: String) -> Dictionary:
	var out: Dictionary = {}
	for key in data:
		if data[key] is Dictionary and data[key].has(field):
			out[key] = float(data[key][field])
	return out


func _pick_station_count(rng: RandomNumberGenerator, weights: Dictionary,
		max_abs: int) -> int:
	var total := 0.0
	for v in weights.values():
		total += float(v)
	if total <= 0.0:
		return 0
	var roll := rng.randf() * total
	var accum := 0.0
	for key in weights:
		accum += float(weights[key])
		if roll <= accum:
			if "+" in key:
				var base := int(key.replace("+", ""))
				return rng.randi_range(base, mini(base + 4, max_abs))
			return mini(int(key), max_abs)
	return 0


## Seeded site direction around a body (system-locations.md §5.1, site angle): a hash, not an
## RNG draw, so no other generation changes.
static func _site_dir(galaxy_seed: int, system_id: String, kind_id: String, body_key: String) -> Vector3:
	var h := hash(str(galaxy_seed) + system_id + "/site_angle/" + kind_id + "/" + body_key)
	var a := float(h & 0xffffff) / float(0x1000000) * TAU
	return Vector3(cos(a), 0.0, sin(a))


## Site in its owner's Site Band (§4.7): `t` (0..1, seeded) picks the band distance.
static func _band_pos(owner_pos: Vector3, dir: Vector3, owner_r: float, t: float, sky: SystemSkyConfig) -> Vector3:
	return owner_pos + dir * lerpf(sky.inner_ratio, sky.outer_ratio, t) * owner_r


## Stores the owner and the site's position relative to it (moving orbits later, §4.7).
static func _set_owner(loc: LocationDefinition, key: String, owner_pos: Vector3) -> void:
	if loc == null:
		return
	var d := loc.system_position - owner_pos
	loc.owner_body = key
	loc.owner_angle = atan2(d.z, d.x)
	loc.owner_distance = Vector2(d.x, d.z).length()
