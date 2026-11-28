extends Node

## P4 exit run (system-instance_isolation.md §9). Boots Main.tscn. The player sits in
## location A (the start arrival). Location B is created and kept ACTIVE by hand
## (stands in for a second player before P6) with an AI battle placed at the SAME
## XZ coordinates as the player in A. Checks, printed as [InstanceIsolationTest]:
##   - B's bus carries the battle; A's bus and the client mirror carry none of it;
##   - no projectile from B hits the player in A (hull/shield unchanged);
##   - each instance has its own World3D; the root renders A;
##   - frame cost with B active vs B sleeping vs B freed (sleeping ≈ freed).

@export var location_b: StringName = &"sol_start/planet_1"
@export var fleet_count: int = 3
@export var enemy_count: int = 3
@export var battle_sec: float = 20.0
@export var window_sec: float = 6.0

const _MAIN := preload("res://Main.tscn")

var _counts: Dictionary = {}   # "<bus>.<signal>" → int
var _foreign_mirror: int = 0   # mirrored events whose ship is not in A
var _samples: Array = []
var _sampling := false


func _ready() -> void:
	add_child(_MAIN.instantiate())
	GameEventBus.shown_location_changed.connect(_on_shown, CONNECT_ONE_SHOT)


func _physics_process(_d: float) -> void:
	if _sampling:
		_samples.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			+ Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)


func _on_shown(_id: StringName) -> void:
	await get_tree().create_timer(1.0).timeout
	var lm := get_node("Main/LocationManager") as LocationManager
	var player := PlayerState.get_active_ship() as Ship
	var a := player.get_parent() as LocationInstance
	var b := lm._activate(location_b)
	b.set_state(LocationInstance.State.ACTIVE)
	_log("A=%s B=%s | A world %s, B world %s, root world is A: %s, spaces differ: %s" % [
		a.definition.id, b.definition.id, a.viewport.world_3d, b.viewport.world_3d,
		get_tree().root.world_3d == a.viewport.world_3d,
		a.viewport.world_3d.space != b.viewport.world_3d.space])

	for bus_name in ["A", "B"]:
		var bus: LocationEventBus = a.bus if bus_name == "A" else b.bus
		for sig in [&"weapon_fired", &"projectile_impact", &"shield_hit", &"ship_damaged", &"ship_destroyed",
				&"request_spawn_dumb", &"request_fire_hitscan"]:
			bus.connect(sig, _count.bind("%s.%s" % [bus_name, sig]).unbind(_argc(bus, sig)))
	for sig in [&"weapon_fired", &"ship_damaged", &"projectile_hit"]:
		GameEventBus.connect(sig, _count.bind("mirror.%s" % sig).unbind(_argc(GameEventBus, sig)))
	GameEventBus.weapon_fired.connect(func(s: Node, _w: String, _p: Vector3) -> void: _check_mirror(s, a))
	GameEventBus.ship_damaged.connect(func(v: Node, _at: Node, _x: float) -> void: _check_mirror(v, a))

	# Battle in B on top of the player's A position: fleet ships attack "enemies".
	var factory := lm.get_node("ShipFactory") as ShipFactory
	var c := player.position
	var fleet: Array = []
	for i in fleet_count:
		var s := factory.spawn_ship(player.class_id, player.variant_id,
			c + Vector3(-150.0, 0.0, (i - 1) * 80.0), "axum", false, {}, "fleet_default", b)
		s.add_to_group("player_fleet")
		fleet.append(s)
	for i in enemy_count:
		var e := factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol",
			c + Vector3(150.0, 0.0, (i - 1) * 80.0), "pirate", false, {}, "default", b)
		e.add_to_group("enemies")
	# R1b stances: fleet ships are owned (Defensive by default); Aggressive makes them attack.
	await get_tree().process_frame
	await get_tree().process_frame
	for s: Ship in fleet:
		GameEventBus.request_tactical_set_stance.emit(s.net_id, 2)
	var hull0 := player.hull_hp + player.shield_hp
	_log("battle spawned in B at player A position %s; player hull+shield %.0f" % [c, hull0])

	_sampling = true
	_samples.clear()
	await get_tree().create_timer(battle_sec).timeout
	var cost_active := _window_avg()
	_log("after %.0f s: %s" % [battle_sec, _counts])
	_log("mirror events naming a ship outside A: %d" % _foreign_mirror)
	_log("player hull+shield %.0f (was %.0f) — B projectiles reached A: %s" % [
		player.hull_hp + player.shield_hp, hull0, player.hull_hp + player.shield_hp < hull0])
	_log("ships: A %d, B %d | dumb_active %d guided_active %d" % [
		a.registry.query(&"ship").size(), b.registry.query(&"ship").size(),
		PerformanceMonitor.get_count("ProjectileManager.dumb_active_count"),
		PerformanceMonitor.get_count("ProjectileManager.guided_active_count")])

	b.set_state(LocationInstance.State.SLEEPING)
	var frozen := _counts.duplicate()
	await get_tree().create_timer(2.0).timeout
	_samples.clear()
	await get_tree().create_timer(window_sec).timeout
	var cost_sleep := _window_avg()
	_log("B sleeping: B bus events since sleep %s" % (_counts.get("B.request_spawn_dumb", 0)
		- frozen.get("B.request_spawn_dumb", 0) + _counts.get("B.ship_damaged", 0) - frozen.get("B.ship_damaged", 0)))

	lm._instances.erase(location_b)
	b.viewport.queue_free()
	await get_tree().create_timer(2.0).timeout
	_samples.clear()
	await get_tree().create_timer(window_sec).timeout
	var cost_freed := _window_avg()
	_sampling = false
	_log("frame cost (process+physics, median ms): B active %.3f | B sleeping %.3f | B freed %.3f | sleeping cost %.3f ms" % [
		cost_active, cost_sleep, cost_freed, cost_sleep - cost_freed])
	_log("DONE")


func _count(key: String) -> void:
	_counts[key] = int(_counts.get(key, 0)) + 1


func _argc(obj: Object, sig: StringName) -> int:
	for s in obj.get_signal_list():
		if s["name"] == sig:
			return (s["args"] as Array).size()
	return 0


func _check_mirror(ship: Node, a: LocationInstance) -> void:
	if ship != null and is_instance_valid(ship) and ship.get_parent() != a:
		_foreign_mirror += 1


## Median of the sampled frame cost (the engine monitors hold a per-second max, so a
## single hitch would dominate a mean).
func _window_avg() -> float:
	if _samples.is_empty():
		return 0.0
	_samples.sort()
	return _samples[_samples.size() / 2]


func _log(msg: String) -> void:
	print("[InstanceIsolationTest] %s" % msg)
