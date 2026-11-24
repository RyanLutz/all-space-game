extends Node3D
class_name LocationInstance

## One running copy of a location (system-locations.md §3.1, §5.4). P3: shares
## the main World3D; a sleeping instance is process-disabled and hidden, so its
## bodies leave the physics space (CollisionObject3D.disable_mode REMOVE).

enum State { ACTIVE, SLEEPING }

const _STAR_SCENE := preload("res://gameplay/world/Star.tscn")
const _PLANET_SCENE := preload("res://gameplay/world/Planet.tscn")

var definition: LocationDefinition = null
var registry: EntityRegistry = null
var state: State = State.SLEEPING
## Seconds spent asleep; LocationManager frees the instance at sleep_timeout_sec.
var sleep_elapsed: float = 0.0


func setup(def: LocationDefinition, cfg: LocationsConfig) -> void:
	definition = def
	name = String(def.id).replace("/", "__")
	registry = EntityRegistry.new()
	registry.name = "EntityRegistry"
	add_child(registry)
	set_meta(EntityRegistry.INSTANCE_META, registry)

	var boundary := LocationBoundary.new()
	boundary.name = "LocationBoundary"
	boundary.radius = LocationDirectory.radius_of(def)
	boundary.lost_margin = cfg.lost_margin
	boundary.warning_interval = cfg.boundary_warning_interval_sec
	add_child(boundary)

	_build_backdrop(def.backdrop)
	set_state(State.SLEEPING)


func set_state(s: State) -> void:
	state = s
	sleep_elapsed = 0.0
	var on := s == State.ACTIVE
	process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	visible = on


## Visual star and planets (system-locations.md §4.5). Visual only.
func _build_backdrop(bd: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Backdrop"
	var c: Array = bd.get("center", [0.0, 0.0])
	root.position = Vector3(float(c[0]), 0.0, float(c[1]))
	add_child(root)
	registry.register(root, &"backdrop")

	for data: Dictionary in bd.get("stars", []):
		var star := _STAR_SCENE.instantiate() as StarBody
		root.add_child(star)
		var off: Array = data.get("position_offset", [0.0, 0.0, 0.0])
		star.position = Vector3(float(off[0]), 0.0, float(off[2]))
		star.setup(data)

	for data: Dictionary in bd.get("planets", []):
		var planet := _PLANET_SCENE.instantiate() as PlanetBody
		root.add_child(planet)
		planet.setup(data, false)
		for moon_data: Dictionary in data.get("moons", []):
			var moon := _PLANET_SCENE.instantiate() as PlanetBody
			planet.add_child(moon)
			moon.setup(moon_data, true)
