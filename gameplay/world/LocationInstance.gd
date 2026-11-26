extends Node3D
class_name LocationInstance

## One running copy of a location (system-locations.md §3.1, §5.4) and the root of
## its isolated world (system-instance_isolation.md §2): it lives in a SubViewport
## with its own World3D, so its physics space, bus and combat services are its own.
## A sleeping instance's SubViewport is process-disabled and its space inactive.

enum State { ACTIVE, SLEEPING }

const _STAR_SCENE := preload("res://gameplay/world/Star.tscn")
const _PLANET_SCENE := preload("res://gameplay/world/Planet.tscn")
const _PROJECTILE_MANAGER := preload("res://gameplay/weapons/ProjectileManager.cs")

var definition: LocationDefinition = null
var registry: EntityRegistry = null
var bus: LocationEventBus = null
## The SubViewport that owns this instance's World3D.
var viewport: SubViewport = null
var state: State = State.SLEEPING
## Seconds spent asleep; LocationManager frees the instance at sleep_timeout_sec.
var sleep_elapsed: float = 0.0


## A new instance of `def` under `parent`, in its own SubViewport / World3D. Created SLEEPING.
## `replica`: a remote client's copy (system-netcode.md §5.3): no DamageResolver, no boundary.
static func create(parent: Node, def: LocationDefinition, cfg: LocationsConfig,
		replica: bool = false) -> LocationInstance:
	var vp := SubViewport.new()
	vp.name = String(def.id).replace("/", "__")
	vp.world_3d = World3D.new()   # own physics space (PROTOTYPE-VERIFY §2.2)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED   # shown via the root world
	vp.size = Vector2i(2, 2)
	parent.add_child(vp)
	var inst := LocationInstance.new()
	inst.viewport = vp
	vp.add_child(inst)
	inst._setup(def, cfg, replica)
	return inst


func _setup(def: LocationDefinition, cfg: LocationsConfig, replica: bool) -> void:
	definition = def
	name = "Instance"
	registry = EntityRegistry.new()
	registry.name = "EntityRegistry"
	add_child(registry)
	set_meta(EntityRegistry.INSTANCE_META, registry)
	var radius := LocationDirectory.radius_of(def)
	bus = install_services(self, registry, radius + cfg.lost_margin, not replica)

	if not replica:
		var boundary := LocationBoundary.new()
		boundary.name = "LocationBoundary"
		boundary.radius = radius
		boundary.lost_margin = cfg.lost_margin
		boundary.warning_interval = cfg.boundary_warning_interval_sec
		add_child(boundary)

	_build_backdrop(def.backdrop)
	set_state(State.SLEEPING)


## Per-instance bus and combat services on an instance root
## (system-instance_isolation.md §2, §5). `lost_radius` 0 = no projectile despawn.
## `damage` false: no DamageResolver (client replica instance).
static func install_services(root: Node, reg: EntityRegistry, lost_radius: float,
		damage: bool = true) -> LocationEventBus:
	var b := LocationEventBus.new()
	b.name = "LocationEventBus"
	b.registry = reg
	root.set_meta(LocationEventBus.META, b)
	var pm: Node3D = _PROJECTILE_MANAGER.new()
	pm.name = "ProjectileManager"
	pm.set(&"LostRadius", lost_radius)
	var guided := GuidedProjectilePool.new()
	guided.name = "GuidedProjectilePool"
	guided.lost_radius = lost_radius
	var dr := DamageResolver.new()
	dr.name = "DamageResolver"
	# Deferred: the root may be busy setting up its children (scene load).
	var nodes: Array[Node] = [b, pm, guided]
	if damage:
		nodes.append(dr)
	else:
		dr.free()
	for n: Node in nodes:
		root.add_child.call_deferred(n)
	return b


func set_state(s: State) -> void:
	state = s
	sleep_elapsed = 0.0
	var on := s == State.ACTIVE
	viewport.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	PhysicsServer3D.space_set_active(viewport.world_3d.space, on)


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
