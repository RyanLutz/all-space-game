extends RefCounted
class_name LocationSpawner

## Runs location spawn tables (system-locations.md §4.4, §7). Static helpers so
## test scenes can populate a field the same way LocationManager does.

## Spawns every entry of `tables` under `parent`. Stops at the budgets and warns
## once. `factory` is needed only for "ships" entries.
static func run(parent: Node3D, tables: Array, rng: RandomNumberGenerator,
		factory: ShipFactory, max_entities: int, max_ships: int) -> void:
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	var entities := 0
	var ships := 0
	var warned := false
	var stations := 0   # index of the next station of this site (its key is "<location id>#<n>")
	for entry: Dictionary in tables:
		var center := _xz(entry.get("center", [0.0, 0.0]))
		match String(entry.get("type", "")):
			"asteroids":
				var area := float(entry.get("area_radius", 1000.0))
				var weights: Dictionary = entry.get("size_weights", {})
				for _i in int(entry.get("count", 0)):
					if entities >= max_entities:
						warned = _warn_once(warned, parent)
						break
					var ang := rng.randf() * TAU
					var dist := sqrt(rng.randf()) * area
					var pos := center + Vector3(cos(ang), 0.0, sin(ang)) * dist
					spawn_asteroid(parent, pos, _pick(rng, weights), world_cfg)
					entities += 1
			"ships":
				if factory == null:
					continue
				var radius := float(entry.get("radius", 500.0))
				for _i in int(entry.get("count", 0)):
					if entities >= max_entities or ships >= max_ships:
						warned = _warn_once(warned, parent)
						break
					var ang := rng.randf() * TAU
					var pos := center + Vector3(cos(ang), 0.0, sin(ang)) * rng.randf() * radius
					var ship := factory.spawn_ship(
						String(entry.get("ship_class", "axum-fighter-1")),
						String(entry.get("variant", "axum_fighter_patrol")),
						pos, String(entry.get("faction", "pirate")), false, {},
						String(entry.get("ai_profile", "default")), parent)
					if ship:
						ship.add_to_group("enemies")
						entities += 1
						ships += 1
			"station":
				# `station_type` is the old stub key. It is ignored.
				var loc_id: StringName = _location_id(parent)
				if entry.has("station_id"):
					# Authored station: one station, as before.
					var sdef: StationDefinition = ContentRegistry.get_station(StringName(entry["station_id"]))
					if sdef == null:
						push_warning("[LocationSpawner] Unknown station '%s'; skipped." % entry["station_id"])
						continue
					_build_station(parent, sdef, center, stations, &"", StationGenerator.site_key(loc_id, stations))
					stations += 1
				else:
					for planned in _plan_stations(parent, entry, stations):
						_build_station(parent, planned["definition"], center + (planned["center"] as Vector3),
								stations, planned["role"], planned["key"])
						stations += 1

## `net_id` > 0: a client replica with the server's id (system-netcode.md §5.3), frozen.
static func spawn_asteroid(parent: Node3D, pos: Vector3, tier: String, world_cfg: WorldConfig,
		net_id: int = 0) -> Asteroid:
	var asteroid := Asteroid.new()
	asteroid.net_id = net_id
	if net_id != 0:
		asteroid.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		asteroid.freeze = true
	asteroid.position = Vector3(pos.x, 0.0, pos.z)
	var hp: float = float(world_cfg.asteroid_hp.get(tier, 100.0))
	asteroid.hull_hp = hp
	asteroid.hull_max = hp
	asteroid.size_tier = tier
	var d: Dictionary = world_cfg.debris
	asteroid._debris_count_min = int(d.get("count_min", 2))
	asteroid._debris_count_max = int(d.get("count_max", 5))
	asteroid._debris_speed_min = float(d.get("speed_min", 40.0))
	asteroid._debris_speed_max = float(d.get("speed_max", 160.0))
	asteroid._debris_lifetime = float(d.get("lifetime", 3.5))
	parent.add_child(asteroid)
	asteroid.setup_mesh(float(world_cfg.asteroid_scale.get(tier, 1.0)))
	return asteroid


static func _pick(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for v in weights.values():
		total += float(v)
	if total <= 0.0:
		return "medium"
	var roll := rng.randf() * total
	for k in weights:
		roll -= float(weights[k])
		if roll <= 0.0:
			return String(k)
	return String(weights.keys()[-1])


static func _xz(a: Array) -> Vector3:
	return Vector3(float(a[0]), 0.0, float(a[1])) if a.size() >= 2 else Vector3.ZERO


static func _warn_once(warned: bool, parent: Node) -> bool:
	if not warned:
		push_warning("[LocationSpawner] Entity budget reached in %s; spawn table stopped." % parent.name)
	return true


## Builds one station named Station_<n> with its key. Both server and client run this.
static func _build_station(parent: Node3D, sdef: StationDefinition, at: Vector3, index: int,
		role: StringName, key: String) -> void:
	var st := Station.build(parent, sdef, at, "Station_%d" % index)
	if st == null:
		return
	st.station_key = key
	st.role = role


static func _location_id(parent: Node) -> StringName:
	return (parent as LocationInstance).definition.id if parent is LocationInstance else &"default"


## Generated stations of a site, from the entry (system-stations.md §13.7). Same result on the
## server and on a client: the plan uses its own RNG, seeded from the galaxy seed and location id.
static func _plan_stations(parent: Node, entry: Dictionary, first_index: int) -> Array[Dictionary]:
	var def: LocationDefinition = (parent as LocationInstance).definition if parent is LocationInstance else null
	var galaxy_seed: int = StarField.get_galaxy_seed() if StarField != null else 0
	var roles: Array[StationRoleDefinition] = []
	for r in ContentRegistry.station_roles.values():
		roles.append(r)
	var modules: Array[StationModuleDefinition] = []
	for m in ContentRegistry.station_modules.values():
		modules.append(m)
	# A faction with no core of its own is built from the fallback kit inside the generator.
	var faction: StringName = def.faction if def != null else &""
	return StationGenerator.plan_site(_location_id(parent), galaxy_seed, _planet_type(def), entry,
			faction, ContentRegistry.get_station_config(), roles, modules, first_index)


## Type of the planet the station site orbits. The definition keeps only the planet index
## (`owner_body`); the type is in the backdrop's planet list. "" if unknown.
static func _planet_type(def: LocationDefinition) -> String:
	if def == null or not def.owner_body.is_valid_int():
		return ""
	var planets: Array = def.backdrop.get("planets", [])
	var i := int(def.owner_body)
	return String((planets[i] as Dictionary).get("planet_type", "")) if i >= 0 and i < planets.size() else ""
