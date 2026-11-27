extends Node

## P3 exit-criteria run (system-locations.md §13, system-warp_transition.md §10).
## Boots Main.tscn with a test-only LocationsConfig (small radius so the boundary
## is reached quickly), adds one escort wingman, then:
##   1. warps through three more locations of the starting system,
##   2. jumps to a reachable system's arrival location,
##   3. flies the player past radius (camera hold + edge arrow) and past
##      radius + lost_margin (ship lost).
## Q4: each in-system warp checks the sqrt travel time (transit start → arrival) and logs the
## flip moment; warp 2 retargets before the flip (to the arrival location), warp 3 retargets
## after the flip back to the location it left (going back).
## Every step prints a [LocationWarpTest] line; screenshots are taken by hand.

@export var test_radius: float = 6000.0
@export var test_lost_margin: float = 1500.0
@export var test_sleep_timeout_sec: float = 20.0
@export var wingman_offset: Vector3 = Vector3(120.0, 0.0, 120.0)
@export var step_delay_sec: float = 3.0
## Test-only jump cap so the run finishes quickly (real values: data/warp_config.tres).
@export var test_max_travel_sec: float = 6.0
## Q4 retargets: fraction of the first burn at which the destination changes.
@export var retarget_before_flip: float = 0.25
@export var retarget_after_flip: float = 0.75
## > 0: test-only seconds per AU (longer trips for screenshots); 0 = data value.
@export var test_sec_per_au: float = 0.0

const _MAIN := preload("res://Main.tscn")

var _arrivals: int = 0
var _push_ship: Ship = null
var _push_dir := Vector3.ZERO
var _transit: WarpTransit = null      # own in-system transit (from warp_transit_changed)
var _transit_t0: int = 0
var _flipped := false
var _retarget: Array = []             # [fraction of the burn, location id] for the next warp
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
	if test_sec_per_au > 0.0:
		warp.sec_per_au = test_sec_per_au
	warp.jump_min_sec = minf(warp.jump_min_sec, test_max_travel_sec)
	warp.jump_max_sec = test_max_travel_sec
	add_child(_MAIN.instantiate())
	GameEventBus.shown_location_changed.connect(_on_shown)
	GameEventBus.warp_transit_changed.connect(_on_transit)
	GameEventBus.warp_request_rejected.connect(func(r: String) -> void: _log("REJECTED %s" % r))
	GameEventBus.ship_destroyed.connect(func(s: Node, _p: Vector3, _f: String) -> void:
		_log("ship_destroyed %s cause=%s" % [s.get("display_name"), s.get_meta(&"death_cause", "weapon")]))


func _on_transit(d: Dictionary) -> void:
	var w := WarpTransit.from_dict(d)
	var first := _transit == null
	_transit = w
	var cfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	var legs := ""
	for l: Dictionary in w.legs:
		legs += " [t0 %.2f dur %.2f %s v0 %.0f]" % [l.t0, l.dur, "brake" if float(l.flip) <= 0.0 else "burn", l.v0]
	_log("TRANSIT %s → %s, %d ships, arrive at %.2f s, legs%s" % [w.from_id, w.to_id, w.ships.size(), w.end_time(), legs])
	if first:
		_transit_t0 = Time.get_ticks_msec()
		_flipped = false
		var l0: Dictionary = w.legs[0]
		var d0 := (l0.p0 as Vector3).distance_to(w.destination())
		var want := WarpTransit.travel_time(d0, cfg)
		_log("%s sqrt time: d %.0f map units → %.2f s (5 s × sqrt(d/10000) = %.2f s, min %.1f)" % [
			"ok  " if absf(w.end_time() - want) < 0.01 else "FAIL", d0, w.end_time(),
			cfg.sec_per_au * sqrt(d0 / cfg.map_units_per_au), cfg.min_travel_sec])
		if not _retarget.is_empty():
			var r: Array = _retarget
			_retarget = []
			await get_tree().create_timer(w.end_time() * float(r[0])).timeout
			_log("retarget at %.2f s (%s flip) → %s" % [_transit.now(), "before" if r[0] < 0.5 else "after", r[1]])
			GameEventBus.request_warp_retarget.emit(r[1])


func _process(_delta: float) -> void:
	if _transit == null:
		return
	var st := _transit.sample(_transit.now())
	if st.decelerating and not _flipped:
		_flipped = true
		var l: Dictionary = _transit.legs[0]
		_log("FLIP at %.2f s (first burn T/2 = %.2f s) speed %.0f map u/s" % [
			_transit.now(), float(l.flip), st.speed])


func _on_shown(id: StringName) -> void:
	if _transit != null:
		var took := (Time.get_ticks_msec() - _transit_t0) / 1000.0
		_log("%s arrival %s after %.2f s (transit end %.2f s + delivery)" % [
			"ok  " if id == _transit.to_id and took >= _transit.end_time() - 0.1 and took < _transit.end_time() + 1.0 else "FAIL",
			id, took, _transit.end_time()])
		_transit = null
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
			_retarget = [retarget_before_flip, LocationDirectory.arrival_of(sys)]
			_warp(StringName("%s/belt_1" % sys))
		3:
			_retarget = [retarget_after_flip, id]   # going back to the location just left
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
