extends Node

## P3 exit-criteria run (system-locations.md §13, system-warp_transition.md §10).
## Boots Main.tscn with a test-only LocationsConfig (small radius so the boundary
## is reached quickly), adds one escort wingman, then:
##   1. warps through three more locations of the starting system,
##   2. jumps to a reachable system's arrival location,
##   3. flies the player past radius (camera hold + edge arrow) and past
##      radius + lost_margin (ship lost).
## Every step prints a [LocationWarpTest] line; screenshots are taken by hand.

@export var test_radius: float = 6000.0
@export var test_lost_margin: float = 1500.0
@export var test_sleep_timeout_sec: float = 20.0
@export var wingman_offset: Vector3 = Vector3(120.0, 0.0, 120.0)
@export var step_delay_sec: float = 3.0
## Test-only travel caps so the run finishes quickly (real values: data/warp_config.tres).
@export var test_max_travel_sec: float = 6.0

const _MAIN := preload("res://Main.tscn")

var _arrivals: int = 0
var _push_ship: Ship = null
var _push_dir := Vector3.ZERO
@export var push_speed: float = 600.0


func _physics_process(_delta: float) -> void:
	if _push_ship != null and is_instance_valid(_push_ship):
		var d := Vector3(_push_ship.position.x, 0.0, _push_ship.position.z).length()
		# Slow in the outer zone so the camera hold and edge arrow can be inspected.
		_push_ship.linear_velocity = _push_dir * (push_speed if d < test_radius else push_speed * 0.2)


func _ready() -> void:
	# Test-only override; must run before any definition is generated.
	var cfg: LocationsConfig = LocationDirectory.config().duplicate()
	cfg.default_radius = test_radius
	cfg.lost_margin = test_lost_margin
	cfg.sleep_timeout_sec = test_sleep_timeout_sec
	LocationDirectory._config = cfg
	var warp: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	warp.max_travel_sec = test_max_travel_sec
	warp.min_travel_sec = minf(warp.min_travel_sec, test_max_travel_sec)
	warp.jump_min_sec = minf(warp.jump_min_sec, test_max_travel_sec)
	warp.jump_max_sec = test_max_travel_sec
	add_child(_MAIN.instantiate())
	GameEventBus.shown_location_changed.connect(_on_shown)
	GameEventBus.warp_request_rejected.connect(func(r: String) -> void: _log("REJECTED %s" % r))
	GameEventBus.ship_destroyed.connect(func(s: Node, _p: Vector3, _f: String) -> void:
		_log("ship_destroyed %s cause=%s" % [s.get("display_name"), s.get_meta(&"death_cause", "weapon")]))


func _on_shown(id: StringName) -> void:
	_arrivals += 1
	await get_tree().create_timer(1.0).timeout
	_report(id)
	await get_tree().create_timer(step_delay_sec).timeout
	var sys := LocationDirectory.system_of(id)
	match _arrivals:
		1:
			_spawn_wingman()
			await get_tree().create_timer(1.0).timeout
			_warp(StringName("%s/planet_1" % sys))
		2:
			_warp(StringName("%s/belt_1" % sys))
		3:
			_warp(StringName("%s/station_1" % sys))
		4:
			_jump()
		5:
			_fly_out()


func _warp(id: StringName) -> void:
	_log("request_warp %s" % id)
	GameEventBus.request_warp.emit(id)


func _jump() -> void:
	var here: SFStarRecord = StarField.current_system
	var best: SFStarRecord = null
	for s: SFStarRecord in StarField.get_destinations():
		var d := here.galaxy_position.distance_to(s.galaxy_position)
		if s.system_id != here.system_id and d <= s.warp_range \
				and (best == null or d < here.galaxy_position.distance_to(best.galaxy_position)):
			best = s
	if best == null:
		_log("FAIL no reachable system")
		return
	_log("jump target %s" % best.system_id)
	GameEventBus.warp_destination_selected.emit(best.system_id)   # SystemMap → request_warp(arrival)


func _fly_out() -> void:
	var ship := PlayerState.get_active_ship() as Ship
	var dir := Vector3(ship.position.x, 0.0, ship.position.z).normalized()
	_log("flying out along %s" % dir)
	# Test-only: push the ship straight out (gameplay code never writes velocity).
	_push_dir = dir
	_push_ship = ship
	for _i in 120:
		await get_tree().create_timer(1.0).timeout
		if not is_instance_valid(ship):
			_log("player ship gone")
			return
		var d := Vector3(ship.position.x, 0.0, ship.position.z).length()
		var cam := get_viewport().get_camera_3d()
		_log("player at %.0f m (radius %.0f, lost %.0f) camera xz %.0f m from origin" % [
			d, test_radius, test_radius + test_lost_margin,
			Vector3(cam.global_position.x, 0.0, cam.global_position.z).length()])


func _spawn_wingman() -> void:
	var player := PlayerState.get_active_ship() as Ship
	# Ship → LocationInstance → SubViewport → LocationManager.
	var factory := player.get_parent().get_parent().get_parent().get_node("ShipFactory") as ShipFactory
	var w := factory.spawn_ship(player.class_id, player.variant_id, player.position + wingman_offset,
		player.faction, false, {}, "fleet_default", player.get_parent())
	w.add_to_group("player_fleet")
	await get_tree().process_frame
	await get_tree().process_frame
	GameEventBus.request_tactical_add_to_escort.emit(w.net_id)
	_log("wingman %s net_id %d added to escort" % [w.display_name, w.net_id])


func _report(id: StringName) -> void:
	var ship := PlayerState.get_active_ship() as Ship
	var reg := EntityRegistry.of(self)
	var fleet := 0
	for s in reg.query(&"ship"):
		if s.is_in_group("player_fleet") and not s.is_player:
			fleet += 1
	_log("ARRIVED %s | system %s | player net_id %d hull %.0f/%.0f shield %.0f power %.0f | escorts here %d | ships %d asteroids %d | instances active %d sleeping %d" % [
		id, StarField.current_system.system_id,
		ship.net_id if ship else 0, ship.hull_hp if ship else 0.0, ship.hull_max if ship else 0.0,
		ship.shield_hp if ship else 0.0, ship.power_current if ship else 0.0,
		fleet, reg.query(&"ship").size(), reg.query(&"asteroid").size(),
		PerformanceMonitor.get_count("LocationManager.active_instances"),
		PerformanceMonitor.get_count("LocationManager.sleeping_instances")])


func _log(msg: String) -> void:
	print("[LocationWarpTest] %s" % msg)
