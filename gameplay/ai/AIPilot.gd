extends Node
class_name AIPilot

## Flight intelligence on every simulated ship (system-ai_pilot.md). Reads the ship's
## position, velocity and heading plus one goal, and writes input_forward / input_strafe /
## input_aim_target. Goal priority: EMERGENCY_BRAKE > tactical REACH_POSITION >
## HOLD_FORMATION > behavior goal (set each frame by the sibling AIController).
## Algorithm: system-ai_pilot.md §6 "As built".

enum Goal { NONE, REACH_POSITION, MAINTAIN_DISTANCE }

var profile: AIProfile = null

const _BALANCE = preload("res://core/resources/default_balance.tres")

var _ship: Ship
var _bus: Node
var _perf: Node
var _id: int = 0

# ─── Fleet Command goals (priorities 1–3) ─────────────────────────────────
var _brake := false
var _order := false
var _order_dest := Vector3.ZERO
var _formation := false
var _slot := Vector3.ZERO
var _slot_vel := Vector3.ZERO
var _slot_mid := Vector3.INF   # last raw push-to-push velocity (INF = none)
var _slot_facing := Vector3.ZERO
var _slot_age := 0.0        # seconds since the last push
var _push_interval := 0.0   # seconds between the last two pushes

# ─── Behavior goal (priority 4) ───────────────────────────────────────────
var _goal: Goal = Goal.NONE
var _goal_pos := Vector3.ZERO
var _goal_vel := Vector3.ZERO
var _goal_frac := 0.0
var _goal_arrival := 0.0
var _goal_dist := 0.0
var _goal_circle := 0.0
var _goal_aim: Variant = null   # Vector3 = behavior owns the aim
var _goal_arrived := false


func _ready() -> void:
	_ship = get_parent() as Ship
	_perf = PerformanceMonitor
	_bus = LocationEventBus.of(self)
	if _bus:
		_bus.request_tactical_move.connect(_on_tactical_move)
		_bus.request_tactical_stop.connect(_on_tactical_stop)
		_bus.request_tactical_attack.connect(_on_tactical_attack)
		_bus.request_formation_destination.connect(_on_formation_destination)


# ─── Public API ────────────────────────────────────────────────────────────

func is_idle() -> bool:
	return not has_override()


## A Fleet Command goal (priorities 1–3) is active: the behavior state machine pauses.
func has_override() -> bool:
	return _brake or _order or _formation


func has_tactical_order() -> bool:
	return _order


func request_emergency_stop() -> void:
	_brake = true


## Behavior goals. Called by AIController each frame before this node runs.
func set_reach(dest: Vector3, frac: float, arrival: float, target_vel := Vector3.ZERO, aim: Variant = null) -> void:
	if _goal != Goal.REACH_POSITION or not dest.is_equal_approx(_goal_pos):
		_goal_arrived = false
	_goal = Goal.REACH_POSITION
	_goal_pos = Vector3(dest.x, 0.0, dest.z)
	_goal_vel = target_vel
	_goal_frac = frac
	_goal_arrival = arrival
	_goal_aim = aim


func set_maintain(target_pos: Vector3, target_vel: Vector3, distance: float, frac: float,
		circle_dir: float, aim: Vector3) -> void:
	_goal = Goal.MAINTAIN_DISTANCE
	_goal_pos = Vector3(target_pos.x, 0.0, target_pos.z)
	_goal_vel = Vector3(target_vel.x, 0.0, target_vel.z)
	_goal_dist = distance
	_goal_frac = frac
	_goal_circle = circle_dir
	_goal_aim = aim


func clear_goal() -> void:
	_goal = Goal.NONE
	_goal_arrived = false


## True once the current REACH_POSITION behavior goal is reached (near and slow).
func goal_arrived() -> bool:
	return _goal == Goal.REACH_POSITION and _goal_arrived


# ─── Physics Process ───────────────────────────────────────────────────────

func _physics_process(delta: float) -> void:
	if _ship == null or profile == null:
		return
	_perf.begin("AIController.state_updates")
	_slot_age += delta
	if _brake:
		_brake_update()
	elif _order:
		if _fly(_order_dest, Vector3.ZERO, profile.autopilot_thrust_fraction, Vector3.ZERO, null,
				profile.arrival_distance):
			_order = false
			_hold()
			_bus.navigation_order_completed.emit(EntityRegistry.id_of(_ship))
	elif _formation:
		var pos := _slot
		var vel := _slot_vel
		if _slot_age > _push_interval * 2.0:
			vel = Vector3.ZERO   # pushes stopped (leader in Tactical): hold the slot
		else:
			pos += _slot_vel * _slot_age
		_fly(pos, vel, profile.formation_thrust_fraction, _slot_facing, null, -1.0)
	else:
		match _goal:
			Goal.REACH_POSITION:
				if _goal_arrived or _fly(_goal_pos, _goal_vel, _goal_frac, Vector3.ZERO, _goal_aim, _goal_arrival):
					_goal_arrived = true
					_hold()
			Goal.MAINTAIN_DISTANCE:
				_maintain()
			Goal.NONE:
				if not _ship.is_player:   # player ship: its own command drives it
					_ship.input_forward = 0.0
					_ship.input_strafe = 0.0
	_perf.end("AIController.state_updates")


# ─── Flight ────────────────────────────────────────────────────────────────

## One step toward target (moving at target_vel). facing: nose direction near the target
## (ZERO = hold heading). aim: Vector3 = behavior aim point (pilot does not choose the nose).
## arrival >= 0: returns true when within arrival of the target and slower than arrival_speed
## relative to it. free_strafe: full projection of the acceleration (station keeping, orbit).
func _fly(target: Vector3, target_vel: Vector3, frac: float, facing: Vector3, aim: Variant,
		arrival: float, free_strafe := false) -> bool:
	var p := _ship.global_position
	p.y = 0.0
	var v := _ship.linear_velocity
	v.y = 0.0
	var to := target - p
	to.y = 0.0
	var d := to.length()
	var w := v - target_vel   # motion relative to the target
	if arrival >= 0.0 and d <= arrival and w.length() < profile.arrival_speed:
		return true

	var tau := maxf(profile.velocity_response_sec, 0.01)
	var a_full := _ship.thruster_force / maxf(_ship.mass, 0.001)
	var a := a_full * frac
	var u := to / d if d > 0.001 else Vector3.ZERO
	var closing := minf(sqrt(2.0 * a * d / maxf(profile.brake_safety_margin, 1.0)), d / (4.0 * tau))
	var want := (target_vel + u * closing).limit_length(_ship.max_speed if _ship.max_speed > 0.0 else INF)
	# + v · linear_damp: thrust that cancels the drag the ship will feel (no steady lag behind a
	# moving slot); while braking it lets the drag do part of the work.
	var acc := ((want - v) / tau + v * _ship.linear_damp).limit_length(a)

	# Nose: toward the target, tilted toward the drift to cancel; near the target the facing.
	var fwd := -_ship.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var near := profile.station_keep_distance
	var nose: Vector3
	if aim is Vector3:
		_ship.input_aim_target = aim
		nose = fwd
	else:
		var a_par := acc.dot(u)
		var chase := u * (maxf(a_par, 0.0) + a) + (acc - u * a_par)
		if chase.length_squared() < 0.0001:
			chase = fwd
		var station := facing.normalized() if facing != Vector3.ZERO else fwd
		# 0 (facing) within near, 1 (chase) from 2× near on; strafe is free inside 2× near (below),
		# so the blend never leaves the ship facing away from where it may thrust.
		var k := clampf((d - near) / maxf(near, 0.001), 0.0, 1.0)
		nose = station.lerp(chase.normalized(), k)
		if nose.length_squared() < 0.0001:
			nose = fwd
		_ship.input_aim_target = p + nose.normalized() * 1000.0

	# Thrust: main thrust always; reverse / strafe only to cancel relative motion.
	var right := _ship.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var f := acc.dot(fwd)
	var r := acc.dot(right)
	if not free_strafe and d > near * 2.0:
		var wf := w.dot(fwd)
		var wr := w.dot(right)
		f = maxf(f, -maxf(wf, 0.0) / tau)
		r = clampf(r, -maxf(wr, 0.0) / tau, maxf(-wr, 0.0) / tau)
	_ship.input_forward = clampf(f / a_full, -1.0, 1.0)
	_ship.input_strafe = clampf(r / a_full, -1.0, 1.0)
	return false


## MAINTAIN_DISTANCE: hold the preferred distance on the line from the threat, circling it.
func _maintain() -> void:
	var p := _ship.global_position
	p.y = 0.0
	var from := p - _goal_pos
	if from.length_squared() < 0.01:
		from = _ship.global_transform.basis.z
	from.y = 0.0
	from = from.normalized()
	var a_full := _ship.thruster_force / maxf(_ship.mass, 0.001)
	var circle_speed := sqrt(profile.strafe_thrust_fraction * a_full * _goal_dist)
	var tangent := Vector3.UP.cross(from) * _goal_circle
	var frac := maxf(_goal_frac, profile.strafe_thrust_fraction)
	_fly(_goal_pos + from * _goal_dist, _goal_vel + tangent * circle_speed, frac, Vector3.ZERO,
		_goal_aim, -1.0, true)


func _brake_update() -> void:
	var v := _ship.linear_velocity
	v.y = 0.0
	if v.length() < _BALANCE.default_ai_emergency_stop_speed:
		_brake = false
		_hold()
		return
	var fwd := -_ship.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var line := v.normalized()
	if line.dot(fwd) < 0.0:
		line = -line   # the end of the velocity line that needs the smaller turn
	_ship.input_aim_target = _ship.global_position + line * 1000.0
	# Full thrust against the velocity, limited to what stops the ship in this frame.
	var a_full := _ship.thruster_force / maxf(_ship.mass, 0.001)
	var acc := (-v / get_physics_process_delta_time() + v * _ship.linear_damp).limit_length(a_full)
	var right := _ship.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	_ship.input_forward = clampf(acc.dot(fwd) / a_full, -1.0, 1.0)
	_ship.input_strafe = clampf(acc.dot(right) / a_full, -1.0, 1.0)


## Zero thrust and keep the current heading.
func _hold() -> void:
	_ship.input_forward = 0.0
	_ship.input_strafe = 0.0
	var fwd := -_ship.global_transform.basis.z
	fwd.y = 0.0
	_ship.input_aim_target = _ship.global_position + fwd.normalized() * 1000.0


# ─── Signal Handlers ──────────────────────────────────────────────────────

func _mine(ids: Array) -> bool:
	if _id == 0:
		_id = EntityRegistry.id_of(_ship)
	return _id in ids


func _on_tactical_move(ship_ids: Array, destination: Vector3, _queue_mode: String) -> void:
	if not _mine(ship_ids):
		return
	_order_dest = Vector3(destination.x, 0.0, destination.z)
	_order = true


func _on_tactical_stop(ship_ids: Array) -> void:
	if not _mine(ship_ids) or not _order:
		return
	_order = false
	_hold()


func _on_tactical_attack(ship_ids: Array, _target_id: int, _queue_mode: String) -> void:
	if _mine(ship_ids):
		_order = false
		_formation = false   # the behavior flies the attack; formation returns with the next push


func _on_formation_destination(ship_id: int, destination: Vector3, facing: Vector3) -> void:
	if not _mine([ship_id]) or _brake or _order:
		return
	var dest := Vector3(destination.x, 0.0, destination.z)
	# Slot velocity from two pushes in a row (not across a gap in the pushes).
	# (dest - last) / age is the velocity half a push ago; step it forward by the change since
	# the push before (a braking leader is otherwise followed 1/2 push late).
	if _formation and _slot_age > 0.0 and (_push_interval == 0.0 or _slot_age <= _push_interval * 2.0):
		var mid := (dest - _slot) / _slot_age
		_slot_vel = mid + (mid - _slot_mid) * 0.5 if _slot_mid != Vector3.INF else mid
		_slot_mid = mid
	else:
		_slot_vel = Vector3.ZERO
		_slot_mid = Vector3.INF
	_push_interval = _slot_age if _formation else 0.0
	_slot = dest
	_slot_facing = Vector3(facing.x, 0.0, facing.z)
	_slot_age = 0.0
	_formation = true
