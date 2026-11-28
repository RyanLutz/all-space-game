extends Node3D

## Headless check (F4, 2026-11-27): group move as a unit (system-fleet_command.md §5.10,
## system-ai_pilot.md §4.1). Orders go through the real path: GameEventBus request →
## RequestRouter (ownership) → GroupMove → AIPilot. Prints [GroupMoveCheck] lines, quits 0 / 1.
## Each case: player ship + 3 escorts (thrust scaled so top speeds differ), moving 3 km along -Z.

@export var distance: float = 3000.0
@export var time_limit: float = 70.0
@export var thrust_scale: Array[float] = [1.0, 0.8, 0.6, 0.9]   # player, escort 1..3
@export var cruise_from: float = 0.2      # path fraction for the formation window
@export var cruise_to: float = 0.8
@export var max_mean_error: float = 20.0  # m, followers, cruise window
@export var max_end_error: float = 15.0   # m, follower vs its slot at the end
@export var speed_tolerance: float = 3.0  # m/s over the leader limit
@export var big_radius: float = 150.0     # obstacle on the straight line
@export var small_radius: float = 12.0    # obstacle on one slot track only
@export var small_lateral: float = 55.0   # its distance from the leader line (port side)
@export var min_dodge: float = 5.0        # m the blocked follower must leave its slot by
@export var return_error: float = 15.0    # m slot error 500 m after the obstacle

var _factory: ShipFactory
var _ok := true
var _done: Array = []
var _paths: Array = []   # [ship, path] from group_path_changed
var _base_x := 0.0


func _ready() -> void:
	_factory = ShipFactory.new()
	add_child(_factory)
	await get_tree().physics_frame
	var bus := LocationEventBus.of(self)
	bus.navigation_order_completed.connect(func(id: int) -> void: _done.append(id))
	bus.group_path_changed.connect(func(s: Node, p: Array) -> void: _paths.append([s, p]))
	_planner_case()
	await _group_case("group of 4", 0.0, Vector3.INF)
	await _group_case("path around obstacle", big_radius, Vector3(0, 0, -distance * 0.5))
	await _group_case("slot blocked", small_radius, Vector3(-small_lateral, 0, -distance * 0.5))
	await _player_only_case()
	await _stop_case()
	print("[GroupMoveCheck] AIPilot.path_plan peak %.3f ms (one span: a plan or one follower check)" % PerformanceMonitor.get_peak_ms("AIPilot.path_plan"))
	print("[GroupMoveCheck] RESULT %s" % ("PASS" if _ok else "FAIL"))
	get_tree().quit(0 if _ok else 1)


func _check(name: String, ok: bool, text: String) -> void:
	print("[GroupMoveCheck] %s: %s -> %s" % [name, text, "PASS" if ok else "FAIL"])
	_ok = _ok and ok


## Pure planner: a circle on the line gives a waypoint, no segment crosses the circle.
func _planner_case() -> void:
	var obs := [[Vector3(0, 0, -500), 100.0]]
	var path := GroupPath.plan(Vector3.ZERO, Vector3(0, 0, -1000), obs, 40.0, 4)
	var clear := true
	var a := Vector3.ZERO
	for p: Vector3 in path:
		clear = clear and GroupPath.first_block(a, p, obs, 39.0) < 0
		a = p
	_check("planner", path.size() >= 2 and clear, "points %s, all segments clear of r+39 m: %s" % [path, clear])


## Player ship + 3 escorts at their slots, rest, facing -Z. Returns [player, escorts].
func _spawn_fleet() -> Array:
	_base_x += 20000.0
	var base := Vector3(_base_x, 0, 0)
	var rec := Session.local_record()
	var player := _factory.spawn_ship("axum-fighter-1", "axum_fighter_interceptor", base, "independent",
		true, {}, "default", self) as Ship
	var escorts: Array = []
	for i in 3:
		var pos := base + rec.formation.slot_offset(i)
		var e := _factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", pos, "independent",
			false, {}, "fleet_default", self) as Ship
		e.owner_peer = rec.peer_id
		e.add_to_group("player_fleet")
		escorts.append(e)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	for e: Ship in escorts:
		GameEventBus.request_tactical_add_to_escort.emit(e.net_id)
	var all: Array = [player] + escorts
	for i in all.size():
		(all[i] as Ship).thruster_force *= thrust_scale[i]
	return [player, escorts]


func _cleanup(ships: Array) -> void:
	for s: Ship in ships:
		if is_instance_valid(s):
			GameEventBus.request_tactical_remove_from_escort.emit(s.net_id)
			s.queue_free()
	await get_tree().physics_frame


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


## Group move of the player ship and the 3 escorts. obstacle_r > 0: an asteroid of that radius
## at `at` (relative to the start).
func _group_case(name: String, obstacle_r: float, at: Vector3) -> void:
	var f := await _spawn_fleet()
	var player: Ship = f[0]
	var escorts: Array = f[1]
	var ships: Array = [player] + escorts
	var start := _flat(player.global_position)
	var dest := start + Vector3(0, 0, -distance)
	var ast: Asteroid = null
	if obstacle_r > 0.0:
		ast = Asteroid.new()
		ast.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		ast.freeze = true
		ast.position = start + at
		add_child(ast)
		ast.setup_mesh(obstacle_r / 5.0)
		await get_tree().physics_frame
	var rec := Session.local_record()
	var slowest := INF
	for s: Ship in ships:
		slowest = minf(slowest, (s.get_node("AIPilot") as AIPilot).cruise_speed())
	var limit := slowest * preload("res://core/resources/default_balance.tres").group_speed_fraction
	var ids: Array = []
	for s: Ship in ships:
		ids.append(s.net_id)
	_done.clear()
	_paths.clear()
	GameEventBus.request_tactical_move.emit(ids, dest, "replace")
	var lp := player.get_node("AIPilot") as AIPilot
	var t := 0.0
	var err_sum := 0.0
	var err_n := 0
	var err_max := 0.0
	var lead_top := 0.0
	var foll_top := 0.0
	var min_clear := INF
	var dodge_max := 0.0
	var ret_err := -1.0
	var blocked_i := 2   # slot 2 (-40, 30) runs past the small obstacle
	while t < time_limit and _done.size() < ships.size():
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		var lpos := _flat(player.global_position)
		var along := (start - lpos).z
		lead_top = maxf(lead_top, player.linear_velocity.length())
		var basis := FormationController.frame(lp.path_heading())
		for i in escorts.size():
			var e: Ship = escorts[i]
			var slot := lpos + basis * rec.formation.slot_offset(rec.escort.slot_index_of(e.net_id))
			var err := _flat(e.global_position).distance_to(slot)
			if along > cruise_from * distance and along < cruise_to * distance and not player.net_id in _done:
				if obstacle_r == 0.0:
					err_sum += err
					err_n += 1
					err_max = maxf(err_max, err)
				foll_top = maxf(foll_top, e.linear_velocity.length())
			if i == blocked_i and ast != null:
				var near := absf(along - distance * 0.5) < 200.0
				if near:
					dodge_max = maxf(dodge_max, err)
				if along > distance * 0.5 + 500.0 and ret_err < 0.0:
					ret_err = err
		if ast != null:
			for s: Ship in ships:
				min_clear = minf(min_clear, _flat(s.global_position).distance_to(_flat(ast.global_position)) - obstacle_r)
	var end_err := 0.0
	var basis := FormationController.frame(lp.path_heading())
	for e: Ship in escorts:
		var slot := _flat(player.global_position) + basis * rec.formation.slot_offset(rec.escort.slot_index_of(e.net_id))
		end_err = maxf(end_err, _flat(e.global_position).distance_to(slot))
	var waypoints := 0
	for p: Array in _paths:
		if p[0] == player:
			waypoints = maxi(waypoints, (p[1] as Array).size())
	var all_done := _done.size() == ships.size()
	var away := 0
	for e: Ship in escorts:
		away += int(rec.escort.is_away(e.net_id))
	var text := "all arrived %s (%d/%d) in %.1f s, leader top %.1f m/s (limit %.1f, slowest cruise %.1f), follower top %.1f, end slot error max %.1f m, escorts still away %d, path points %d" \
		% [all_done, _done.size(), ships.size(), t, lead_top, limit, slowest, foll_top, end_err, away, waypoints]
	var ok := all_done and lead_top <= limit + speed_tolerance and end_err <= max_end_error and away == 0
	if obstacle_r == 0.0:
		var mean := err_sum / maxf(err_n, 1)
		text += ", cruise slot error mean %.1f max %.1f m" % [mean, err_max]
		ok = ok and mean <= max_mean_error
	elif obstacle_r >= small_lateral:   # big circle on the line: the leader goes around
		text += ", closest ship to the obstacle edge %.1f m" % min_clear
		ok = ok and min_clear > 0.0 and waypoints >= 2
	else:   # only one slot track is blocked: the leader goes straight, that follower dodges
		text += ", leader path points %d, closest ship to the obstacle edge %.1f m, blocked follower off its slot by %.1f m near it, slot error 500 m later %.1f m" \
			% [waypoints, min_clear, dodge_max, ret_err]
		ok = ok and waypoints == 1 and min_clear > 0.0 and dodge_max >= min_dodge and ret_err >= 0.0 and ret_err <= return_error
	_check(name, ok, text)
	if ast:
		ast.queue_free()
	await _cleanup(ships)


## Player ship alone gets the order; the escorts follow it by formation (Tactical).
func _player_only_case() -> void:
	var f := await _spawn_fleet()
	var player: Ship = f[0]
	var escorts: Array = f[1]
	var rec := Session.local_record()
	var start := _flat(player.global_position)
	var slowest := INF
	for s: Ship in [player] + escorts:
		slowest = minf(slowest, (s.get_node("AIPilot") as AIPilot).cruise_speed())
	var limit := slowest * preload("res://core/resources/default_balance.tres").group_speed_fraction
	_done.clear()
	GameEventBus.request_tactical_move.emit([player.net_id], start + Vector3(0, 0, -distance), "replace")
	var t := 0.0
	var err_sum := 0.0
	var err_n := 0
	var lead_top := 0.0
	var away := 0
	while t < time_limit and not player.net_id in _done:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		lead_top = maxf(lead_top, player.linear_velocity.length())
		var lpos := _flat(player.global_position)
		var along := (start - lpos).z
		var fwd := _flat(-player.global_transform.basis.z).normalized()
		for e: Ship in escorts:
			away += int(rec.escort.is_away(e.net_id))
			if along > cruise_from * distance and along < cruise_to * distance:
				var slot := lpos + FormationController.frame(fwd) * rec.formation.slot_offset(rec.escort.slot_index_of(e.net_id))
				err_sum += _flat(e.global_position).distance_to(slot)
				err_n += 1
	for _i in 180:   # escorts settle on the stopped player ship
		await get_tree().physics_frame
	var end_err := 0.0
	var fwd := _flat(-player.global_transform.basis.z).normalized()
	for e: Ship in escorts:
		var slot := _flat(player.global_position) + FormationController.frame(fwd) * rec.formation.slot_offset(rec.escort.slot_index_of(e.net_id))
		end_err = maxf(end_err, _flat(e.global_position).distance_to(slot))
	var mean := err_sum / maxf(err_n, 1)
	var done := player.net_id in _done
	_check("player-only order, escorts follow", done and mean <= max_mean_error and end_err <= max_end_error
			and away == 0 and lead_top <= limit + speed_tolerance,
		"player arrived %s in %.1f s, top %.1f m/s (limit %.1f), escort slot error mean %.1f m in cruise, end max %.1f m, away frames %d"
			% [done, t, lead_top, limit, mean, end_err, away])
	await _cleanup([player] + escorts)


## Stop on the leader mid-way: the followers end at once and the escorts are not away.
func _stop_case() -> void:
	var f := await _spawn_fleet()
	var player: Ship = f[0]
	var escorts: Array = f[1]
	var rec := Session.local_record()
	var ids: Array = [player.net_id]
	for e: Ship in escorts:
		ids.append(e.net_id)
	_done.clear()
	_paths.clear()
	GameEventBus.request_tactical_move.emit(ids, _flat(player.global_position) + Vector3(0, 0, -distance), "replace")
	for _i in 300:
		await get_tree().physics_frame
	GameEventBus.request_tactical_stop.emit([player.net_id])
	await get_tree().physics_frame
	await get_tree().physics_frame
	var away := 0
	for e: Ship in escorts:
		away += int(rec.escort.is_away(e.net_id))
	var cleared: bool = not _paths.is_empty() and (_paths[-1][1] as Array).is_empty()
	_check("stop leader", away == 0 and _done.size() == escorts.size() and cleared,
		"followers completed %d/%d, escorts away %d, path display cleared %s" % [_done.size(), escorts.size(), away, cleared])
	await _cleanup([player] + escorts)
