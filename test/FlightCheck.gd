extends Node3D

## Headless check (F3, 2026-11-27): AI flight per system-ai_pilot.md.
## Each case spawns a fresh ship far from the others and drives it only through the public
## contract (request_tactical_move / request_formation_destination on the bus,
## request_emergency_stop on the pilot node). Prints [FlightCheck] lines and quits 0 / 1.
##
## Lateral speed = velocity across the ship's nose (the "sideways slide").

@export var distance: float = 3000.0
@export var sideways_speed: float = 150.0
## Cruise window: path fraction [cruise_from, cruise_to] of the straight-line distance.
@export var cruise_from: float = 0.2
@export var cruise_to: float = 0.8
@export var max_cruise_lateral: float = 10.0     # m/s
@export var max_overshoot: float = 25.0          # m past the destination
@export var max_arrive_sec: float = 40.0
@export var arrive_speed: float = 3.0            # m/s, counts as stopped
@export var corvette_distance: float = 200.0
@export var corvette_arrive_sec: float = 60.0
@export var formation_speed: float = 100.0       # leader speed, m/s
@export var formation_offset: Vector3 = Vector3(60, 0, 60)
@export var formation_sec: float = 14.0
@export var formation_decel: float = 100.0       # leader braking, m/s² (a real ship cannot stop at once)
@export var max_formation_error: float = 30.0    # mean slot error over the last half, m
@export var max_formation_lateral: float = 15.0  # m/s, after the catch-up
@export var max_stop_sec: float = 5.0
@export var stop_start_speed: float = 200.0
@export var turn_sec: float = 0.3
@export var combat_sec: float = 20.0
@export var tick_sec: float = 0.25               # formation push interval (formation_tick_interval)

var _factory: ShipFactory
var _ok := true
var _done_ids: Array = []
var _slot := 0


func _ready() -> void:
	_factory = ShipFactory.new()
	add_child(_factory)
	await get_tree().physics_frame
	LocationEventBus.of(self).navigation_order_completed.connect(func(id: int) -> void: _done_ids.append(id))
	# [class, variant, distance, time limit]: the corvette's terminal speed is ~7 m/s (thrust / damping).
	for c: Array in [["axum-fighter-1", "axum_fighter_interceptor", distance, max_arrive_sec],
			["corvette_patrol", "corvette_patrol_standard", corvette_distance, corvette_arrive_sec]]:
		await _move_case(c, Vector3.ZERO)
		await _move_case(c, Vector3(0, 0, sideways_speed))
	await _formation_case()
	await _stop_case()
	await _combat_case()
	print("[FlightCheck] RESULT %s" % ("PASS" if _ok else "FAIL"))
	get_tree().quit(0 if _ok else 1)


func _spawn(cls: String, variant: String) -> Ship:
	_slot += 1
	var s := _factory.spawn_ship(cls, variant, Vector3(_slot * 20000.0, 0, 0), "independent",
		false, {}, "default", self) as Ship
	return s


func _pilot(s: Ship) -> Node:
	var p := s.get_node_or_null("AIPilot")
	return p if p != null else s.get_node("AIController")


static func _lateral(s: Ship) -> float:
	var v := s.linear_velocity
	v.y = 0.0
	var fwd := -s.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	return (v - fwd * v.dot(fwd)).length()


func _check(name: String, ok: bool, text: String) -> void:
	print("[FlightCheck] %s: %s -> %s" % [name, text, "PASS" if ok else "FAIL"])
	_ok = _ok and ok


## Move 3 km to the ship's right (perpendicular to its nose) from rest or with a sideways
## velocity (along the nose direction's perpendicular, away from the line).
func _move_case(c: Array, v0: Vector3) -> void:
	var s := _spawn(c[0], c[1])
	await get_tree().physics_frame
	var dist: float = c[2]
	var limit: float = c[3]
	var start := s.global_position
	var dest := start + Vector3(dist, 0, 0)
	var u := Vector3.RIGHT
	s.linear_velocity = v0
	var id := EntityRegistry.id_of(s)
	LocationEventBus.of(self).request_tactical_move.emit([id], dest, "replace")
	var t := 0.0
	var lat_max := 0.0
	var lat_all := 0.0
	var overshoot := 0.0
	var done_t := -1.0
	var done_err := -1.0
	var done_speed := -1.0
	var top := 0.0
	while t < limit + 2.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		var p := s.global_position
		var along := (p - start).dot(u)
		overshoot = maxf(overshoot, along - dist)
		top = maxf(top, s.linear_velocity.length())
		if done_t < 0.0:
			lat_all = maxf(lat_all, _lateral(s))
		if along > cruise_from * dist and along < cruise_to * dist:
			lat_max = maxf(lat_max, _lateral(s))
		if done_t < 0.0 and id in _done_ids:
			done_t = t
			done_err = p.distance_to(dest)
			done_speed = s.linear_velocity.length()
		if done_t >= 0.0 and t > done_t + 2.0:
			break   # after the order the behaviour takes over again (wander near spawn)
	var name := "move %s %.0f m %s" % [c[0], dist, "from rest" if v0 == Vector3.ZERO else "sideways %d m/s" % int(v0.length())]
	_check(name, lat_max <= max_cruise_lateral and overshoot <= max_overshoot
			and done_t >= 0.0 and done_t <= limit and done_speed <= arrive_speed,
		"cruise lateral max %.1f m/s (whole flight %.1f), overshoot %.1f m, arrive (order completed) %.1f s, error then %.1f m, speed then %.1f m/s, top speed %.0f m/s"
			% [lat_max, lat_all, overshoot, done_t, done_err, done_speed, top])
	s.queue_free()


## A virtual leader flies straight along -Z; the slot is pushed every tick_sec with the leader's
## heading as facing (as WarpFormUp / FormationController do). Then the leader stops.
func _formation_case() -> void:
	var s := _spawn("axum-fighter-1", "axum_fighter_interceptor")
	await get_tree().physics_frame
	var id := EntityRegistry.id_of(s)
	var bus := LocationEventBus.of(self)
	var leader := s.global_position + Vector3(-formation_offset.x, 0, 300)
	var heading := Vector3.FORWARD
	var t := 0.0
	var push := 0.0
	var err_sum := 0.0
	var err_n := 0
	var lat_max := 0.0
	var head_err_max := 0.0
	var stop_over := 0.0
	var total := formation_sec + 6.0
	var speed := formation_speed
	while t < total:
		var moving := t < formation_sec
		var dt := get_physics_process_delta_time()
		if not moving:
			speed = maxf(speed - formation_decel * dt, 0.0)
		leader += heading * speed * dt
		var slot := leader + formation_offset.z * -heading + Vector3(formation_offset.x, 0, 0)
		push -= dt
		if push <= 0.0:
			push = tick_sec
			bus.request_formation_destination.emit(id, slot, heading)
		await get_tree().physics_frame
		t += dt
		var e := s.global_position.distance_to(slot)
		if moving and t > formation_sec * 0.5:
			err_sum += e
			err_n += 1
			lat_max = maxf(lat_max, _lateral(s))
			var fwd := -s.global_transform.basis.z
			head_err_max = maxf(head_err_max, rad_to_deg(fwd.angle_to(heading)))
		if not moving and speed == 0.0:
			stop_over = maxf(stop_over, (s.global_position - slot).dot(heading))
	var mean := err_sum / maxf(err_n, 1)
	var end_err := s.global_position.distance_to(leader + formation_offset.z * -heading + Vector3(formation_offset.x, 0, 0))
	_check("formation follow", mean <= max_formation_error and lat_max <= max_formation_lateral
			and stop_over <= max_overshoot and end_err <= max_formation_error,
		"mean slot error %.1f m (last half), lateral max %.1f m/s, heading error max %.1f deg, overshoot after leader stop %.1f m, end error %.1f m, end speed %.1f m/s"
			% [mean, lat_max, head_err_max, stop_over, end_err, s.linear_velocity.length()])
	s.queue_free()


## Ship coasting at speed at 60 deg to its nose; emergency stop.
func _stop_case() -> void:
	var s := _spawn("axum-fighter-1", "axum_fighter_interceptor")
	await get_tree().physics_frame
	var fwd := -s.global_transform.basis.z
	s.linear_velocity = fwd.rotated(Vector3.UP, deg_to_rad(60.0)) * stop_start_speed
	var p0 := s.global_position
	_pilot(s).request_emergency_stop()
	var t := 0.0
	var stop_t := -1.0
	var lat_max := 0.0
	while t < max_stop_sec + 5.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if t > turn_sec:
			lat_max = maxf(lat_max, _lateral(s))   # after the nose turned to the velocity line
		if s.linear_velocity.length() < 1.0:
			stop_t = t
			await get_tree().physics_frame   # the pilot clears the goal on its next frame
			break
	_check("emergency stop", stop_t >= 0.0 and stop_t <= max_stop_sec,
		"from %d m/s at 60 deg to the nose: stop %.2f s, distance %.0f m, lateral max after %.1f s %.1f m/s, idle after %s"
			% [int(stop_start_speed), stop_t, s.global_position.distance_to(p0), turn_sec, lat_max, str(_pilot(s).is_idle())])
	s.queue_free()


## An enemy AI (default profile) meets a player ship 700 m away. After 4 s the player ship gets an
## attack order on the enemy (system-fleet_command.md §5.9). Checks: the enemy reaches ENGAGE, both
## ships fire, both hold a distance near preferred_engage_distance, the enemy faces its aim point.
func _combat_case() -> void:
	_slot += 1
	var base := Vector3(_slot * 20000.0, 0, 0)
	var player := _factory.spawn_ship("axum-fighter-1", "axum_fighter_interceptor", base, "independent",
		true, {}, "default", self) as Ship
	var enemy := _factory.spawn_ship("axum-fighter-1", "axum_fighter_interceptor", base + Vector3(0, 0, -700),
		"pirate", false, {}, "default", self) as Ship
	enemy.add_to_group("enemies")
	await get_tree().physics_frame
	var bus := LocationEventBus.of(self)
	var states: Array = []
	bus.ai_state_changed.connect(func(id: int, _a: String, b: String) -> void:
		if id == EntityRegistry.id_of(enemy):
			states.append(b))
	var t := 0.0
	var ordered := false
	var fired_e := 0
	var fired_p := 0
	var dist_sum := 0.0
	var aim_err_sum := 0.0
	var n := 0
	while t < combat_sec and is_instance_valid(enemy) and is_instance_valid(player):
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if not ordered and t > 4.0:
			ordered = true
			bus.request_tactical_attack.emit([EntityRegistry.id_of(player)], EntityRegistry.id_of(enemy), "replace")
		if not is_instance_valid(enemy) or not is_instance_valid(player):
			break
		fired_e += int(enemy.input_fire[0])
		fired_p += int(player.input_fire[0])
		if t > 8.0:
			dist_sum += enemy.global_position.distance_to(player.global_position)
			var fwd := -enemy.global_transform.basis.z
			var to := enemy.input_aim_target - enemy.global_position
			to.y = 0.0
			aim_err_sum += rad_to_deg(fwd.angle_to(to))
			n += 1
	var pref: float = ContentRegistry.get_ai_profile("default").preferred_engage_distance
	var mean_d := dist_sum / maxf(n, 1)
	var both := is_instance_valid(enemy) and is_instance_valid(player)
	_check("combat", "ENGAGE" in states and fired_e > 0 and fired_p > 0
			and (not both or absf(mean_d - pref) < pref * 0.5),
		"enemy states %s, enemy fire frames %d, player (attack order) fire frames %d, mean distance %.0f m (preferred %.0f), enemy mean nose-to-aim %.1f deg, both alive %s"
			% [states, fired_e, fired_p, mean_d, pref, aim_err_sum / maxf(n, 1), both])
	for x in [player, enemy]:
		if is_instance_valid(x):
			x.queue_free()
