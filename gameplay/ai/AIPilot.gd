extends Node
class_name AIPilot

## Flight intelligence on every simulated ship (system-ai_pilot.md). Reads the ship's
## position, velocity and heading plus one goal, and writes input_forward / input_strafe /
## input_aim_target. Goal priority: EMERGENCY_BRAKE > tactical REACH_POSITION >
## HOLD_FORMATION > behavior goal (set each frame by the sibling AIController). While the
## behavior engages on its own (`engaging`, system-ai_behavior.md §4.1) its goal outranks the
## order and the formation slot, which are kept and resumed after.
## Algorithm: system-ai_pilot.md §6 "As built". Group moves (F4, §4.1): a tactical order can
## be a group leader path (waypoints around obstacles, speed limit) or a follower slot around
## the leader (with local avoidance).

enum Goal { NONE, REACH_POSITION, MAINTAIN_DISTANCE }
## Group leader state as a follower sees it (lead_state).
enum Lead { ACTIVE, ARRIVED, ENDED }

var profile: AIProfile = null
## Set by AIController in PURSUE / ENGAGE (system-ai_pilot.md §5, priority 1b).
var engaging := false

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

# ─── Group move (F4; part of the tactical order) ──────────────────────────
var _gid := 0                         # group of the current order (0 = plain order)
var _path := PackedVector3Array()     # leader: remaining points, last = destination
var _seg_from := Vector3.ZERO         # leader: start of the current segment
var _cap := INF                       # leader: speed limit
var _arrived_gid := 0                 # leader: last group it brought to the destination
var _lead_id := 0                     # follower: leader net_id (0 = leader or plain order)
var _offset := Vector3.ZERO           # follower: slot offset, leader frame
var _heading := Vector3.ZERO          # leader: path heading; follower: last read from the leader
var _fixed := false                   # follower: the slot is fixed in _order_dest
var _dodge := Vector3.INF             # follower: avoidance point (INF = none)
var _check_t := 0.0                   # leader re-plan / follower avoidance timer

# ─── Dock goal (DOCK_APPROACH, system-docking.md §11.1) ───────────────────
var _dock: Dictionary = {}                # goal from request_dock_goal ({} = none)
var _dock_path := PackedVector3Array()    # group path of the current leg (last = its end point)
var _dock_in := false                     # lane mode: past the mouth, driving in to the hold point
var _dock_t := 0.0                        # re-plan timer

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
		_bus.request_group_move.connect(_on_group_move)
		_bus.request_dock_goal.connect(_on_dock_goal)


# ─── Public API ────────────────────────────────────────────────────────────

func is_idle() -> bool:
	return not has_override()


## A Fleet Command goal (priorities 1–3) is active: the behavior state machine pauses.
func has_override() -> bool:
	return _brake or _order or _formation or has_dock_goal()


## A tactical order or a dock goal drives the ship (N-20 cancels both on direct control).
func has_tactical_order() -> bool:
	return _order or has_dock_goal()


func has_dock_goal() -> bool:
	return not _dock.is_empty()


## Cruise speed under autopilot thrust: max_speed, or the speed where drag equals thrust.
func cruise_speed() -> float:
	var top := _ship.max_speed if _ship.max_speed > 0.0 else INF
	if profile != null and _ship.linear_damp > 0.0 and _ship.mass > 0.0:
		top = minf(top, profile.autopilot_thrust_fraction * _ship.thruster_force / _ship.mass / _ship.linear_damp)
	return top


## For followers: is this ship still leading group `gid`?
func lead_state(gid: int) -> Lead:
	if _order and _gid == gid and _lead_id == 0:
		return Lead.ACTIVE
	return Lead.ARRIVED if _arrived_gid == gid else Lead.ENDED


## Direction of the leader's current path segment (ZERO = none yet).
func path_heading() -> Vector3:
	return _heading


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
	elif has_dock_goal():
		_dock_fly(delta)
	elif engaging:
		_behavior()
	elif _order:
		if _lead_id != 0:
			_follow(delta)
		elif not _path.is_empty():
			_lead(delta)
		elif _fly(_order_dest, Vector3.ZERO, profile.autopilot_thrust_fraction, Vector3.ZERO, null,
				profile.arrival_distance):
			_complete()
	elif _formation:
		var pos := _slot
		var vel := _slot_vel
		if _slot_age > _push_interval * 2.0:
			vel = Vector3.ZERO   # pushes stopped (leader in Tactical): hold the slot
		else:
			pos += _slot_vel * _slot_age
		_fly(pos, vel, profile.formation_thrust_fraction, _slot_facing, null, -1.0)
	else:
		_behavior()
	_perf.end("AIController.state_updates")


## Priority 4 (and 1b while engaging): the behavior goal set by AIController.
func _behavior() -> void:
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


# ─── Dock goal flight (system-docking.md §11.1) ──────────────────────────────

## wait: group path to the wait point, then hold it. lane: group path to the lane mouth, then drive in
## to the hold point inside the speed bands. leave: fly out along the lane. DockingService decides
## every end (dock, clear, cancel); this only writes the ship's input.
func _dock_fly(delta: float) -> void:
	var frac := profile.autopilot_thrust_fraction
	var facing: Vector3 = _dock.get("facing", Vector3.ZERO)
	var cruise := cruise_speed()
	match String(_dock.get("mode", "")):
		"wait":
			_dock_leg(delta, _dock["point"], facing, frac)
		"leave":
			_fly(_dock["point"], Vector3.ZERO, frac, facing, null, -1.0, false, cruise)
		"lane":
			var hold: Vector3 = _dock["hold"]
			if not _dock_in:
				# Phase 1: to the mouth, arriving with the normal braking (no sideways error left).
				_dock_in = _dock_leg(delta, _dock["mouth"], facing, frac, profile.arrival_distance)
			if _dock_in:
				_dock_drive_in(hold, facing, _dock["bands"], frac)


## One step of a group path to `dest`: waypoints at cruise speed, the last leg ends at rest. With
## arrival >= 0 it returns true once the ship has arrived (near and slow); otherwise it holds the point.
func _dock_leg(delta: float, dest: Vector3, facing: Vector3, frac: float, arrival := -1.0) -> bool:
	var p := _pos()
	var m: float = _BALANCE.group_path_clearance
	_dock_t -= delta
	if _dock_path.is_empty() or _dock_t <= 0.0:
		_dock_t = _BALANCE.group_replan_sec
		_perf.begin("AIPilot.path_plan")
		var obs := GroupPath.obstacles(EntityRegistry.of(self), _BALANCE.group_obstacle_min_radius)
		if _dock_path.is_empty() or GroupPath.first_block(p, _dock_path[0], obs, m) >= 0:
			_dock_path = GroupPath.plan(p, dest, obs, m, _BALANCE.group_path_max_depth)
		_perf.end("AIPilot.path_plan")
	while _dock_path.size() > 1 and p.distance_to(_dock_path[0]) <= _BALANCE.group_waypoint_radius:
		_dock_path.remove_at(0)
	var cruise := cruise_speed()
	if _dock_path.size() > 1:
		var wp := _dock_path[0]
		_fly(wp, (wp - p).normalized() * cruise, frac, Vector3.ZERO, null, -1.0, false, cruise)
		return false
	return _fly(_dock_path[0], Vector3.ZERO, frac, facing, null, arrival, false, cruise)


## Lane phase 2: fly to the hold point along the lane axis. The speed stays inside the bands
## (limit_at, and early braking for the next slower band). The aim point leads on the axis so a
## sideways error closes gently (a curve onto the axis). The arrival braking of _fly does the stop; DockingService docks
## the ship when it is inside the tolerance and slow enough.
func _dock_drive_in(hold: Vector3, facing: Vector3, bands: Array, frac: float) -> void:
	var p := _pos()
	var out := -facing
	var rel := p - hold
	var along := rel.dot(out)
	var aim := hold + out * maxf(along - profile.dock_lane_lead, 0.0)
	var d := rel.length()
	var a := _ship.thruster_force / maxf(_ship.mass, 0.001) * frac / maxf(profile.brake_safety_margin, 1.0)
	var cap := BerthDefinition.limit_at(bands, d)
	for b: Dictionary in bands:
		var bd := float(b.get("distance", 0.0))
		if bd < d:
			var ms := float(b.get("max_speed", INF))
			cap = minf(cap, sqrt(ms * ms + 2.0 * a * (d - bd)))
	_fly(aim, Vector3.ZERO, frac, facing, null, -1.0, true, cap)


# ─── Flight ────────────────────────────────────────────────────────────────

## One step toward target (moving at target_vel). facing: nose direction near the target
## (ZERO = hold heading). aim: Vector3 = behavior aim point (pilot does not choose the nose).
## arrival >= 0: returns true when within arrival of the target and slower than arrival_speed
## relative to it. free_strafe: full projection of the acceleration (station keeping, orbit).
func _fly(target: Vector3, target_vel: Vector3, frac: float, facing: Vector3, aim: Variant,
		arrival: float, free_strafe := false, cap := INF) -> bool:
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
	var want := (target_vel + u * closing).limit_length(minf(_ship.max_speed if _ship.max_speed > 0.0 else INF, cap))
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


# ─── Tactical order end and group move (F4, system-ai_pilot.md §4.1) ─────────

func _complete() -> void:
	if _gid != 0 and _lead_id == 0:
		_arrived_gid = _gid
	_end_order()
	_hold()
	_bus.navigation_order_completed.emit(EntityRegistry.id_of(_ship))


## Clears the tactical order and its group state; a leader's path display ends.
func _end_order() -> void:
	if _order and _gid != 0 and _lead_id == 0:
		_bus.group_path_changed.emit(_ship, [])
	_order = false
	_gid = 0
	_path = PackedVector3Array()
	_cap = INF
	_lead_id = 0
	_fixed = false
	_dodge = Vector3.INF


func _pos() -> Vector3:
	var p := _ship.global_position
	return Vector3(p.x, 0.0, p.z)


## Leader: (re)plan from p to the destination around the large obstacles.
func _plan(p: Vector3, obs: Variant = null) -> void:
	_perf.begin("AIPilot.path_plan")
	if obs == null:
		obs = GroupPath.obstacles(EntityRegistry.of(self), _BALANCE.group_obstacle_min_radius)
	_path = GroupPath.plan(p, _order_dest, obs, _BALANCE.group_path_clearance, _BALANCE.group_path_max_depth)
	_perf.end("AIPilot.path_plan")
	_seg_from = p
	_next_segment()


func _next_segment() -> void:
	var h := _path[0] - _seg_from
	h.y = 0.0
	if h.length_squared() > 1.0:
		_heading = h.normalized()
	elif _heading == Vector3.ZERO:
		_heading = (-_ship.global_transform.basis.z * Vector3(1, 0, 1)).normalized()
	_bus.group_path_changed.emit(_ship, Array(_path))


func _lead(delta: float) -> void:
	var p := _pos()
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = _BALANCE.group_replan_sec
		_perf.begin("AIPilot.path_plan")
		var obs := GroupPath.obstacles(EntityRegistry.of(self), _BALANCE.group_obstacle_min_radius)
		var blocked := GroupPath.first_block(p, _path[0], obs, _BALANCE.group_path_clearance) >= 0
		_perf.end("AIPilot.path_plan")
		if blocked:
			_plan(p, obs)
	var frac := profile.autopilot_thrust_fraction
	if _path.size() > 1:
		var wp := _path[0]
		if p.distance_to(wp) <= _BALANCE.group_waypoint_radius:
			_seg_from = wp
			_path.remove_at(0)
			_next_segment()
			wp = _path[0]
		if _path.size() > 1:
			# Through an intermediate waypoint at the speed limit (no braking).
			var u := (wp - p).normalized()
			_fly(wp, u * (_cap if is_finite(_cap) else 0.0), frac, Vector3.ZERO, null, -1.0, false, _cap)
			return
	if _fly(_path[0], Vector3.ZERO, frac, Vector3.ZERO, null, profile.arrival_distance, false, _cap):
		_complete()


func _follow(delta: float) -> void:
	var lead := EntityRegistry.of(self).get_entity(_lead_id) as Ship
	var lp := lead.get_node_or_null("AIPilot") as AIPilot if lead != null else null
	if not _fixed:
		if lp == null:   # leader destroyed: own slot at the destination
			_fix(_order_dest)
		else:
			match lp.lead_state(_gid):
				Lead.ENDED:
					_complete()   # the leader's order ended early: so does the group's
					return
				Lead.ARRIVED:
					_heading = lp.path_heading() if lp.path_heading() != Vector3.ZERO else _heading
					_fix(Vector3(lead.global_position.x, 0.0, lead.global_position.z))
				_:
					if lp.path_heading() != Vector3.ZERO:
						_heading = lp.path_heading()
	var slot := _order_dest
	var vel := Vector3.ZERO
	if not _fixed:
		var lpos := lead.global_position
		slot = Vector3(lpos.x, 0.0, lpos.z) + FormationController.frame(_heading) * _offset
		vel = lead.linear_velocity
		vel.y = 0.0
	var p := _pos()
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = _BALANCE.group_avoid_check_sec
		_avoid(p, slot, vel)
	var frac := profile.formation_thrust_fraction
	if _dodge != Vector3.INF:
		_fly(_dodge, vel, frac, Vector3.ZERO, null, -1.0)
	elif _fly(slot, vel, frac, _heading, null, profile.arrival_distance if _fixed else -1.0):
		_complete()


## Follower: the slot becomes fixed around the leader point (moved out of any obstacle).
func _fix(leader_pos: Vector3) -> void:
	_fixed = true
	var slot := leader_pos + FormationController.frame(_heading) * _offset
	var obs := GroupPath.obstacles(EntityRegistry.of(self), 0.0)
	_order_dest = GroupPath.push_out(slot, obs, _BALANCE.group_avoid_clearance)


## Follower local avoidance: only this ship, only for its own slot.
func _avoid(p: Vector3, slot: Vector3, vel: Vector3) -> void:
	_perf.begin("AIPilot.path_plan")
	var m := _BALANCE.group_avoid_clearance
	var obs := GroupPath.obstacles(EntityRegistry.of(self), 0.0)
	var target := GroupPath.push_out(slot, obs, m)
	var ahead := GroupPath.push_out(slot + vel * _BALANCE.group_avoid_lookahead_sec, obs, m)
	var i := GroupPath.first_block(p, ahead, obs, m)
	if i >= 0:
		_dodge = GroupPath.detour(p, ahead, obs[i], obs, m)
	elif not target.is_equal_approx(slot):
		_dodge = target   # the slot point is in an obstacle: wait at its edge
	else:
		_dodge = Vector3.INF
	_perf.end("AIPilot.path_plan")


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
	_end_order()
	_clear_dock()
	_order_dest = Vector3(destination.x, 0.0, destination.z)
	_order = true
	_formation = false   # F4: no stale slot after the order; formation returns with the next push


## Stop ends the order and the formation goal (B-4: an escort removed from the queue gets a
## stop and no more pushes; a queue member gets its slot back with the next push).
func _on_tactical_stop(ship_ids: Array) -> void:
	if not _mine(ship_ids) or not (_order or _formation or has_dock_goal()):
		return
	_end_order()
	_clear_dock()
	_formation = false
	if not engaging:
		_hold()


func _on_tactical_attack(ship_ids: Array, _target_id: int, _queue_mode: String) -> void:
	if _mine(ship_ids):
		_end_order()
		_clear_dock()
		_formation = false   # the behavior flies the attack; formation returns with the next push


func _on_formation_destination(ship_id: int, destination: Vector3, facing: Vector3) -> void:
	if not _mine([ship_id]) or _brake or _order or has_dock_goal():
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


## F4: the tactical order of this ship belongs to a group (system-ai_pilot.md §4.1).
func _on_group_move(gid: int, ship_ids: Array, offsets: Array, speed: float) -> void:
	if not _mine(ship_ids) or not _order:
		return
	var k := ship_ids.find(_id)
	_gid = gid
	_check_t = 0.0
	if k == 0:
		_cap = speed
		_check_t = _BALANCE.group_replan_sec
		_plan(_pos())
	else:
		_lead_id = int(ship_ids[0])
		_offset = offsets[k]


func _clear_dock() -> void:
	_dock = {}
	_dock_path = PackedVector3Array()
	_dock_in = false


## DockingService pushes the goal (system-docking.md §11.1); {} ends it. A new goal replaces the
## tactical order and the formation slot.
func _on_dock_goal(ship_id: int, goal: Dictionary) -> void:
	if not _mine([ship_id]):
		return
	var had := has_dock_goal()
	_clear_dock()
	if goal.is_empty():
		if had and not engaging:
			_hold()
		return
	_end_order()
	_formation = false
	_dock = goal
	_dock_t = 0.0
