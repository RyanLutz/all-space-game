extends RefCounted
class_name LocationSpawner

## Runs location spawn tables (system-locations.md §4.4, §7). Static helpers so
## test scenes can populate a field the same way LocationManager does.

const _STATION_SCENE := preload("res://gameplay/world/Station.tscn")


## Spawns every entry of `tables` under `parent`. Stops at the budgets and warns
## once. `factory` is needed only for "ships" entries.
static func run(parent: Node3D, tables: Array, rng: RandomNumberGenerator,
		factory: ShipFactory, max_entities: int, max_ships: int) -> void:
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	var entities := 0
	var ships := 0
	var warned := false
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
				var st := _STATION_SCENE.instantiate() as StationPlacement
				st.name = "Station"
				parent.add_child(st)
				st.position = center
				st.setup(entry)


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
