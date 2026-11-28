extends Node
class_name AIController

## Behavior node (system-ai_behavior.md; the spec's AIBehavior): state machine, detection,
## aim prediction and fire decisions. It produces one goal per frame on its sibling AIPilot,
## which flies the ship (system-ai_pilot.md). Every simulated ship has both. On the player
## ship this node is attack-only: no detection, no wander, only TACTICAL_ATTACK.
## The state machine pauses while the pilot runs a Fleet Command goal (move, formation, brake).

# ─── State Machine ─────────────────────────────────────────────────────────
enum State { IDLE, PURSUE, ENGAGE, FLEE, REGROUP, SEARCH, ORBIT, TACTICAL_ATTACK }

var _current_state: State = State.IDLE

# ─── References ────────────────────────────────────────────────────────────
var profile: AIProfile = null
var _is_player: bool = false
var _pilot: AIPilot = null

# ─── Detection ─────────────────────────────────────────────────────────────
var _target_detected: bool = false
var _target: Node3D = null

# ─── Tactical ─────────────────────────────────────────────────────────────
var _tactical_target: Node3D = null

# ─── Patrol ────────────────────────────────────────────────────────────────
var _spawn_position: Vector3 = Vector3.ZERO
var _wander_target: Vector3 = Vector3.ZERO
var _wander_pause_timer: float = 0.0

# ─── Engage ────────────────────────────────────────────────────────────────
var _circle_direction: float = 1.0
var _primary_muzzle_speed: float = 0.0

# ─── Cached services ──────────────────────────────────────────────────────
var _perf: Node
var _event_bus: Node
## Effective stance pushed by the owner's StanceController (ship_stance_changed).
## 1 = DEFENSIVE (StanceController.DEFAULT_STANCE) for ships with no owner.
var _stance: int = 1
const _BALANCE = preload("res://core/resources/default_balance.tres")

## Physics layer 9 ("player_ships" in project.godot): player ships are on it as well as
## layer 1, and AI detection volumes look only at it (system-ai_behavior.md §9, P7).
const PLAYER_DETECT_LAYER := 1 << 8

## Live non-player AI controllers. Feeds the canonical AIController.active_count metric.
static var _active_ai_count: int = 0


func _exit_tree() -> void:
	if _perf and not _is_player:
		_active_ai_count -= 1
		_perf.set_count("AIController.active_count", _active_ai_count)


func _ready() -> void:
	_perf = PerformanceMonitor
	_event_bus = LocationEventBus.of(self)
	_primary_muzzle_speed = _BALANCE.default_ai_primary_muzzle_speed

	var ship := get_parent() as Ship
	_pilot = ship.get_node_or_null("AIPilot") as AIPilot if ship != null else null
	_is_player = ship.is_player if ship != null else false
	if not _is_player:
		_active_ai_count += 1
		_perf.set_count("AIController.active_count", _active_ai_count)
	_spawn_position = ship.global_position if ship != null else Vector3.ZERO
	_spawn_position.y = 0.0

	if _event_bus:
		_event_bus.request_tactical_attack.connect(_on_request_tactical_attack)
		_event_bus.request_tactical_stop.connect(_on_request_tactical_stop)
		_event_bus.request_tactical_move.connect(_on_request_tactical_move)
		_event_bus.navigation_order_completed.connect(_on_order_completed)
		_event_bus.ship_stance_changed.connect(func(id: int, stance: int) -> void:
			if id == EntityRegistry.id_of(get_parent()):
				_stance = stance)

	if ship != null:
		_cache_primary_muzzle_speed(ship)

	# Combat-only init: detection, wander target.
	if not _is_player:
		var detection := ship.get_node_or_null("DetectionVolume")
		if detection:
			detection.body_entered.connect(_on_detection_volume_body_entered)
			detection.body_exited.connect(_on_detection_volume_body_exited)
			# Groups are set after spawn_ship returns: fleet ships hunt enemies (any body).
			(func() -> void:
				if is_instance_valid(detection) and ship.is_in_group("player_fleet"):
					detection.collision_mask = 1).call_deferred()
		_pick_new_wander_target()
		_current_state = State.IDLE


# ─── Public API ────────────────────────────────────────────────────────────

## True while a tactical move (pilot) or a tactical attack (this node) drives the ship;
## the command applier cancels it on direct pilot control (N-20).
func has_tactical_order() -> bool:
	return (_pilot != null and _pilot.has_tactical_order()) or _current_state == State.TACTICAL_ATTACK


# ─── Physics Process ───────────────────────────────────────────────────────

func _physics_process(delta: float) -> void:
	if _pilot == null or _pilot.has_override():
		return   # a Fleet Command goal flies the ship (system-ai_pilot.md §5)
	if _is_player and _current_state != State.TACTICAL_ATTACK:
		return
	_perf.begin("AIController.state_updates")
	match _current_state:
		State.IDLE:             _idle_process(delta)
		State.PURSUE:           _pursue_process(delta)
		State.ENGAGE:           _engage_process(delta)
		State.TACTICAL_ATTACK:  _tactical_attack_process(delta)
	_perf.end("AIController.state_updates")


# ─── State: IDLE ───────────────────────────────────────────────────────────

func _idle_process(delta: float) -> void:
	if _target_detected:
		_transition_to(State.PURSUE)
		return

	if _wander_pause_timer > 0.0 and _pilot.goal_arrived():
		_wander_pause_timer -= delta
		if _wander_pause_timer <= 0.0:
			_pick_new_wander_target()
		return
	_pilot.set_reach(_wander_target, profile.wander_thrust_fraction, profile.wander_arrival_distance)


func _pick_new_wander_target() -> void:
	var angle := randf() * TAU
	var dist: float = randf() * float(profile.wander_radius)
	_wander_target = _spawn_position + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
	_wander_pause_timer = randf_range(
		profile.wander_pause_min,
		profile.wander_pause_max
	)


# ─── State: PURSUE ─────────────────────────────────────────────────────────

func _pursue_process(_delta: float) -> void:
	if not is_instance_valid(_target):
		_transition_to(State.IDLE)
		return

	var ship := get_parent() as RigidBody3D
	var dist_from_home := ship.global_position.distance_to(_spawn_position)
	var dist_to_target := ship.global_position.distance_to(_target.global_position)

	if dist_from_home > profile.leash_range:
		_target_detected = false
		_transition_to(State.IDLE)
		return

	if dist_to_target <= profile.engage_distance:
		_transition_to(State.ENGAGE)
		return

	_pilot.set_reach(_target.global_position, profile.pursue_thrust_fraction, -1.0,
		_velocity_of(_target), _target.global_position)


# ─── State: ENGAGE ──────────────────────────────────────────────────────────

func _engage_process(_delta: float) -> void:
	var ship := get_parent() as RigidBody3D

	if not is_instance_valid(_target):
		_transition_to(State.IDLE)
		return

	if ship.global_position.distance_to(_spawn_position) > profile.leash_range:
		_transition_to(State.IDLE)
		return

	_attack(_target)


# ─── State: TACTICAL_ATTACK ───────────────────────────────────────────────

func _tactical_attack_process(_delta: float) -> void:
	if not is_instance_valid(_tactical_target):
		_tactical_target = null
		_transition_to(State.IDLE)
		if _event_bus:
			_event_bus.navigation_order_completed.emit(EntityRegistry.id_of(get_parent()))
		return
	_attack(_tactical_target)


## ENGAGE / TACTICAL_ATTACK: MAINTAIN_DISTANCE goal around the target, aim with lead, fire.
func _attack(target: Node3D) -> void:
	var ship := get_parent() as Ship
	var predicted_pos := _predict_aim_position(target)
	_pilot.set_maintain(target.global_position, _velocity_of(target),
		float(profile.preferred_engage_distance), float(profile.engage_thrust_fraction),
		_circle_direction, predicted_pos)

	if _should_hold_fire():
		ship.input_fire[0] = false
		return
	var to_predicted := predicted_pos - ship.global_position
	to_predicted.y = 0.0
	var ship_forward := -ship.transform.basis.z
	ship.input_fire[0] = to_predicted.length() > 0.001 \
		and ship_forward.angle_to(to_predicted.normalized()) <= deg_to_rad(profile.fire_angle_threshold)


static func _velocity_of(n: Node3D) -> Vector3:
	var v: Vector3 = n.linear_velocity if n is RigidBody3D else Vector3.ZERO
	v.y = 0.0
	return v


# ─── Signal Handlers ──────────────────────────────────────────────────────

func _on_request_tactical_stop(ship_ids: Array) -> void:
	if EntityRegistry.id_of(get_parent()) in ship_ids and _current_state == State.TACTICAL_ATTACK:
		_tactical_target = null
		_transition_to(State.IDLE)


## A move order replaces an attack order (system-ai_pilot.md §5 as built).
func _on_request_tactical_move(ship_ids: Array, _destination: Vector3, _queue_mode: String) -> void:
	_on_request_tactical_stop(ship_ids)


## F4: a fleet ship stays where its order ended (system-ai_behavior.md §5): the wander
## anchor moves there.
func _on_order_completed(ship_id: int) -> void:
	var ship := get_parent() as Node3D
	if ship_id != EntityRegistry.id_of(ship) or not ship.is_in_group("player_fleet"):
		return
	_spawn_position = Vector3(ship.global_position.x, 0.0, ship.global_position.z)
	if _current_state == State.IDLE:
		_pick_new_wander_target()


func _on_request_tactical_attack(ship_ids: Array, target_id: int, _queue_mode: String) -> void:
	var my_id := EntityRegistry.id_of(get_parent())
	if my_id not in ship_ids:
		return
	var target_node := EntityRegistry.of(self).get_entity(target_id)
	if target_node == null:
		return
	_tactical_target = target_node as Node3D
	_transition_to(State.TACTICAL_ATTACK)


# ─── Stance ───────────────────────────────────────────────────────────────

func _should_hold_fire() -> bool:
	# StanceController.Stance.HOLD_FIRE == 0
	return _stance == 0


# ─── Aim Prediction ────────────────────────────────────────────────────────

func _predict_aim_position(target: Node3D) -> Vector3:
	var ship := get_parent() as RigidBody3D
	var to_target := target.global_position - ship.global_position
	to_target.y = 0.0
	var distance := to_target.length()

	if _primary_muzzle_speed <= 0.0:
		return target.global_position

	var travel_time := distance / _primary_muzzle_speed
	var target_vel: Vector3 = target.linear_velocity if target is RigidBody3D else Vector3.ZERO
	var predicted: Vector3 = target.global_position + target_vel * travel_time * float(profile.aim_accuracy)
	predicted.y = 0.0
	return predicted


# ─── Detection ─────────────────────────────────────────────────────────────

func _on_detection_volume_body_entered(body: Node3D) -> void:
	var ship := get_parent()

	# Fleet ships only target enemies, not the player or other fleet members
	if ship.is_in_group("player_fleet"):
		if body.is_in_group("enemies"):
			_target_detected = true
			_target = body
			_event_bus.ai_target_acquired.emit(
				EntityRegistry.id_of(ship),
				EntityRegistry.id_of(body))
		return

	# Non-fleet (enemy) AI targets the player
	if body.is_in_group("player"):
		_target_detected = true
		_target = body
		_event_bus.ai_target_acquired.emit(
			EntityRegistry.id_of(ship),
			EntityRegistry.id_of(body))


func _on_detection_volume_body_exited(body: Node3D) -> void:
	if body == _target:
		_target_detected = false
		_event_bus.ai_target_lost.emit(EntityRegistry.id_of(get_parent()))


# ─── State Transitions ─────────────────────────────────────────────────────

func _transition_to(new_state: State) -> void:
	var old_state := _current_state
	_on_exit_state(_current_state)
	_current_state = new_state
	_on_enter_state(new_state)
	_event_bus.ai_state_changed.emit(
		EntityRegistry.id_of(get_parent()),
		State.keys()[old_state],
		State.keys()[new_state])


func _on_enter_state(state: State) -> void:
	match state:
		State.IDLE:
			_pick_new_wander_target()
		State.ENGAGE:
			_circle_direction = 1.0 if randf() > 0.5 else -1.0
		State.TACTICAL_ATTACK:
			_circle_direction = 1.0 if randf() > 0.5 else -1.0


func _on_exit_state(_state: State) -> void:
	# Clear fire inputs and the pilot goal on leaving any state
	var ship := get_parent() as Ship
	if ship != null:
		ship.input_fire[0] = false
	if _pilot != null:
		_pilot.clear_goal()


# ─── Helpers ───────────────────────────────────────────────────────────────

func _cache_primary_muzzle_speed(ship: Node) -> void:
	# Find the first HardpointComponent in fire group 0 that has a weapon
	var hardpoints := _find_hardpoints_recursive(ship, [])
	for hp in hardpoints:
		if hp is HardpointComponent and 0 in hp.fire_groups:
			if hp._weapon_component != null:
				_primary_muzzle_speed = hp._weapon_component.muzzle_speed
				return
	# Fallback — use balance default
	_primary_muzzle_speed = _BALANCE.default_ai_primary_muzzle_speed


func _find_hardpoints_recursive(node: Node, result: Array) -> Array:
	if node is HardpointComponent:
		result.append(node)
	for child in node.get_children():
		_find_hardpoints_recursive(child, result)
	return result
