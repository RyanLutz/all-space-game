extends RefCounted
class_name LocationDirectory

## Read-only location definitions, shared by server and client (content layer,
## system-locations.md §3.1). Runs the generator once per system and merges
## hand-authored content/locations/<folder>/location.tres overrides (§5.2).

static var _systems: Dictionary = {}   # StringName system_id → { StringName id → LocationDefinition }
static var _config: LocationsConfig = null
static var _bodies: Dictionary = {}    # StringName system_id → { stars, planets, belts } (manifest)


static func config() -> LocationsConfig:
	if _config == null:
		_config = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).locations
	return _config


## All locations of a system, in generation order (authored additions last).
static func get_system(system_id: StringName) -> Array[LocationDefinition]:
	var out: Array[LocationDefinition] = []
	out.assign(_load_system(system_id).values())
	return out


## Stars, planets and belts of a system (generator manifest or authored SystemData), for the
## system map. Cached with the locations.
static func bodies_of(system_id: StringName) -> Dictionary:
	_load_system(system_id)
	return _bodies.get(system_id, {})


static func get_definition(location_id: StringName) -> LocationDefinition:
	var sys := system_of(location_id)
	if sys == &"":
		return null
	return _load_system(sys).get(location_id)


static func system_of(location_id: StringName) -> StringName:
	var s := String(location_id)
	var slash := s.find("/")
	return StringName(s.substr(0, slash)) if slash > 0 else &""


static func arrival_of(system_id: StringName) -> StringName:
	return StringName("%s/arrival" % system_id)


## Playable radius of a definition (0 → default, clamped to max_radius).
static func radius_of(def: LocationDefinition) -> float:
	var cfg := config()
	var r := def.radius if def != null and def.radius > 0.0 else cfg.default_radius
	return minf(r, cfg.max_radius)


static func _load_system(system_id: StringName) -> Dictionary:
	if _systems.has(system_id):
		return _systems[system_id]
	var by_id: Dictionary = {}
	var galaxy_seed: int = StarField.get_galaxy_seed() if StarField else \
		(ResourceLoader.load("res://data/world_config.tres") as WorldConfig).galaxy_data.galaxy_seed
	var manifest := SolarSystemGenerator.new().generate(
		String(system_id), galaxy_seed, SolarSystemGenerator.load_archetype_config())
	_bodies[system_id] = {
		"stars": manifest.get("stars", []),
		"planets": manifest.get("planets", []),
		"belts": manifest.get("belts", []),
	}
	for d: LocationDefinition in manifest.get("locations", []):
		by_id[d.id] = d
	var sky := config().system_sky
	var zones := SystemLayout.zones(manifest, sky)
	for d: LocationDefinition in ContentRegistry.get_locations_for_system(system_id):
		# Authored sites follow the backdrop layout (system-locations.md §4.7, §5.2): a free site
		# leaves the Exclusion Zones; the backdrop is rebuilt from the laid-out manifest.
		if d.owner_body.is_empty() and SystemLayout.inside_any(d.system_position, zones):
			d = d.duplicate()
			d.system_position = SystemLayout.push_out(d.system_position, zones)
			push_warning("[LocationDirectory] %s moved out of an Exclusion Zone" % d.id)
		d.backdrop = {
			"center": [-d.system_position.x, -d.system_position.z],
			"stars": manifest.get("stars", []),
			"planets": manifest.get("planets", []),
		}
		if d.entry_points.is_empty():
			d.entry_points = SolarSystemGenerator.make_entry_points(
				radius_of(d) * config().entry_ring_fraction)
		by_id[d.id] = d
	_systems[system_id] = by_id
	return by_id
