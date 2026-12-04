extends Node
class_name AIController

## Behavior node (system-ai_behavior.md; the spec's AIBehavior): state machine, detection,
## aim prediction and fire decisions. It produces one goal per frame on its sibling AIPilot,
## which flies the ship (system-ai_pilot.md). Every simulated ship has both. On the player
## ship this node is attack-only: no detection, no wander, only TACTICAL_ATTACK.
## Stance rules (system-ai_behavior.md §4.1): autonomous engagement (PURSUE / ENGAGE) only on
## the stance's terms; while engaging, the pilot flies this node's goal instead of the move
## order or formation slot, which it keeps and returns to when the engagement ends.

# ─── State Machine ─────────────────────────────────────────────────────────
enum State { IDLE, PURSUE, ENGAGE, FLEE, REGROUP, SEARCH, ORBIT, TACTICAL_ATTACK }

var _current_state: State = State.IDLE

# ─── References ────────────────────────────────────────────────────────────
var profile: AIProfile = null
var _is_player: bool = false
var _pilot: AIPilot = null

# ─── Detection ─────────────────────────────────────────────────────────────
var _contacts: Array[Node3D] = []     # bodies in detection_groups inside DetectionVolume
var _attackers: Dictionary = {}       # Node3D → true: hit this ship (Defensive self-defence)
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
## A ship with no owner (hostile / neutral AI) has no stance and acts as AGGRESSIVE.
enum Stance { HOLD_FIRE, DEFENSIVE, AGGRESSIVE }   # = StanceController.Stance
var _stance: int = Stance.AGGRESSIVE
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
		if not _is_player:
			_event_bus.ship_damaged.connect(_on_ship_damaged)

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
	if _pilot == null:
		return
	if _current_state == State.TACTICAL_ATTACK and _pilot.has_override():
		return   # a Fleet Command goal flies the ship (system-ai_pilot.md §5)
	if _is_player and _current_state != State.TACTICAL_ATTACK:
		return
	if _pilot.has_dock_goal() and (_current_state == State.PURSUE or _current_state == State.ENGAGE):
		_transition_to(State.IDLE)   # a fight must not hold a lane (system-docking.md §11.1)
	_perf.begin("AIController.state_updates")
	match _current_state:
		State.IDLE:             _idle_process(delta)
		State.PURSUE:           _pursue_process(delta)
		State.ENGAGE:           _engage_process(delta)
		State.TACTICAL_ATTACK:  _tactical_attack_process(delta)
	_perf.end("AIController.state_updates")


# ─── State: IDLE ───────────────────────────────────────────────────────────

func _idle_process(delta: float) -> void:
	var t := _pick_target()
	if t != null:
		_target = t
		_transition_to(State.PURSUE)
		return
	if _pilot.has_override():
		return   # move order / formation flies the ship; IDLE only watches for contacts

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
	if not _keeps_target():
		_transition_to(State.IDLE)
		return

	var ship := get_parent() as RigidBody3D
	var dist_to_target := ship.global_position.distance_to(_target.global_position)

	if dist_to_target <= profile.engage_distance:
		_transition_to(State.ENGAGE)
		return

	_pilot.set_reach(_target.global_position, profile.pursue_thrust_fraction, -1.0,
		_velocity_of(_target), _target.global_position)


# ─── State: ENGAGE ──────────────────────────────────────────────────────────

func _engage_process(_delta: float) -> void:
	if not _keeps_target():
		_transition_to(State.IDLE)
		return
	_attack(_target)


# ─── Stance rules (system-ai_behavior.md §4.1) ─────────────────────────────

## May the stance engage this contact on its own?
func _allows(body: Node3D) -> bool:
	match _stance:
		Stance.AGGRESSIVE: return true
		Stance.DEFENSIVE: return _attackers.has(body)
	return false   # HOLD_FIRE


## The nearest contact the stance allows, or null.
func _pick_target() -> Node3D:
	if _stance == Stance.HOLD_FIRE or _contacts.is_empty() or (_pilot != null and _pilot.has_dock_goal()):
		return null
	var p := (get_parent() as Node3D).global_position
	var best: Node3D = null
	var best_d := INF
	for c in _contacts:
		if is_instance_valid(c) and _allows(c):
			var d := p.distance_squared_to(c.global_position)
			if d < best_d:
				best_d = d
				best = c
	return best


## PURSUE / ENGAGE go on while the target lives, is in contact (B-3), the stance allows it,
## and the ship is inside its leash.
func _keeps_target() -> bool:
	if not is_instance_valid(_target) or _target not in _contacts or not _allows(_target):
		return false
	var ship := get_parent() as Node3D
	return ship.global_position.distance_to(_spawn_position) <= profile.leash_range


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

	# An explicit attack order overrides Hold Fire (user 2026-11-28, system-ai_behavior.md §4.1):
	# Hold Fire only stops the ship from starting a fight on its own.
	if _should_hold_fire() and _current_state != State.TACTICAL_ATTACK:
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
	var ship := get_parent() as Node3D
	if EntityRegistry.id_of(ship) not in ship_ids:
		return
	# A stopped fleet ship (also an escort removed from the queue, B-4) holds where it is.
	if ship.is_in_group("player_fleet"):
		_spawn_position = Vector3(ship.global_position.x, 0.0, ship.global_position.z)
		if _current_state == State.IDLE:
			_pick_new_wander_target()
	_end_tactical_attack()


func _end_tactical_attack() -> void:
	if _current_state == State.TACTICAL_ATTACK:
		_tactical_target = null
		_transition_to(State.IDLE)


## A move order replaces an attack order (system-ai_pilot.md §5 as built).
func _on_request_tactical_move(ship_ids: Array, _destination: Vector3, _queue_mode: String) -> void:
	if EntityRegistry.id_of(get_parent()) in ship_ids:
		_end_tactical_attack()


## A dock goal ends an attack order (the pilot clears move orders itself).
func _on_dock_goal(ship_id: int, goal: Dictionary) -> void:
	if not goal.is_empty() and ship_id == EntityRegistry.id_of(get_parent()):
		_end_tactical_attack()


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
	if _current_state == State.TACTICAL_ATTACK and target_node == _tactical_target:
		return   # B-2: repeat order (Defensive fan-out on every hit): keep state and circle
	_tactical_target = target_node as Node3D
	_transition_to(State.TACTICAL_ATTACK)


## Defensive self-defence: remember who hit this ship (system-ai_behavior.md §4.1).
func _on_ship_damaged(victim: Node, attacker: Node, _amount: float) -> void:
	if victim == get_parent() and attacker is Node3D and _in_groups(attacker):
		_attackers[attacker] = true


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

func _in_groups(body: Node) -> bool:
	for g in profile.detection_groups:
		if body.is_in_group(g):
			return true
	return false


func _on_detection_volume_body_entered(body: Node3D) -> void:
	if body != get_parent() and body not in _contacts and _in_groups(body):
		_contacts.append(body)


func _on_detection_volume_body_exited(body: Node3D) -> void:
	_contacts.erase(body)   # contact lost: PURSUE / ENGAGE end next frame (B-3)
	if not is_instance_valid(body) or body.is_queued_for_deletion():
		_attackers.erase(body)


# ─── State Transitions ─────────────────────────────────────────────────────

func _transition_to(new_state: State) -> void:
	var old_state := _current_state
	_on_exit_state(_current_state)
	_current_state = new_state
	_on_enter_state(new_state)
	if new_state == State.IDLE and (old_state == State.PURSUE or old_state == State.ENGAGE):
		_event_bus.ai_target_lost.emit(EntityRegistry.id_of(get_parent()))
	_event_bus.ai_state_changed.emit(
		EntityRegistry.id_of(get_parent()),
		State.keys()[old_state],
		State.keys()[new_state])


func _on_enter_state(state: State) -> void:
	# Engagement outranks the move order / formation slot, which the pilot keeps (§4.1).
	if _pilot != null:
		_pilot.engaging = state == State.PURSUE or state == State.ENGAGE
	match state:
		State.IDLE:
			_pick_new_wander_target()
		State.PURSUE:
			_event_bus.ai_target_acquired.emit(EntityRegistry.id_of(get_parent()), EntityRegistry.id_of(_target))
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
