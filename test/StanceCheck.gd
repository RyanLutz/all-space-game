extends Node3D

## Headless check (R1b, 2026-11-28): stance rules (system-ai_behavior.md §4.1,
## system-fleet_command.md §4 Stance, §5.8), repeat attack (B-2), contact lost (B-3),
## removed escort (B-4), Hold Fire attack order (R2). Requests go through the real path (GameEventBus → RequestRouter →
## PlayerRecord / instance bus). Targets are "inert" enemies (AI nodes removed) so only the
## escorts decide. Prints [StanceCheck] lines with numbers, quits 0 (PASS) / 1 (FAIL).

@export var watch_sec: float = 4.0         # how long a ship must NOT engage
@export var react_sec: float = 1.0         # how long a ship may take to engage
@export var enemy_range: float = 300.0     # enemy distance from the escort (detection 600)
@export var move_distance: float = 1500.0  # Aggressive move-order case
@export var move_limit_sec: float = 60.0
@export var arrive_error: float = 30.0     # m from the order point at completion
@export var repeat_hits: int = 5
@export var flee_thrust_scale: float = 6.0 # contact-lost case: the enemy outruns the escort
@export var flee_limit_sec: float = 30.0
@export var hold_error: float = 30.0       # removed escort: max drift from where it was removed
@export var hold_sec: float = 5.0

const HOLD_FIRE := 0
const DEFENSIVE := 1
const AGGRESSIVE := 2

var _factory: ShipFactory
var _ok := true
var _base_x := 0.0
var _bus: LocationEventBus
var _states: Array = []   # [ship_id, old, new]
var _done: Array = []


func _ready() -> void:
	_factory = ShipFactory.new()
	add_child(_factory)
	await get_tree().physics_frame
	_bus = LocationEventBus.of(self)
	_bus.ai_state_changed.connect(func(id: int, a: String, b: String) -> void: _states.append([id, a, b]))
	_bus.navigation_order_completed.connect(func(id: int) -> void: _done.append(id))
	Session.local_record().pilot = true   # Pilot mode: formation ticks (no command stream here)
	await _hold_fire_case()
	await _hold_fire_order_case()
	await _defensive_case()
	await _aggressive_move_case()
	await _contact_lost_case()
	await _removed_escort_case()
	print("[StanceCheck] RESULT %s" % ("PASS" if _ok else "FAIL"))
	get_tree().quit(0 if _ok else 1)


func _check(name: String, ok: bool, text: String) -> void:
	print("[StanceCheck] %s: %s -> %s" % [name, text, "PASS" if ok else "FAIL"])
	_ok = _ok and ok


# ─── Setup ────────────────────────────────────────────────────────────────

## Player ship + n escorts in their slots (queue stance `stance`), facing -Z.
func _spawn_fleet(n: int, stance: int) -> Array:
	_base_x += 20000.0
	var base := Vector3(_base_x, 0, 0)
	var rec := Session.local_record()
	var player := _factory.spawn_ship("axum-fighter-1", "axum_fighter_interceptor", base, "independent",
		true, {}, "default", self) as Ship
	player.input_aim_target = base + Vector3(0, 0, -100000)   # default (0,0,0) turns the ship to the origin
	var escorts: Array = []
	for i in n:
		var e := _factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", base + rec.formation.slot_offset(i),
			"independent", false, {}, "fleet_default", self) as Ship
		e.owner_peer = rec.peer_id
		e.add_to_group("player_fleet")
		escorts.append(e)
	await _frames(3)
	for e: Ship in escorts:
		GameEventBus.request_tactical_add_to_escort.emit(e.net_id)
	GameEventBus.request_tactical_set_escort_stance.emit(stance)
	await _frames(3)
	return [player, escorts]


## An enemy with no AI (a target only), very hard to kill.
func _spawn_enemy(pos: Vector3) -> Ship:
	var e := _factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", pos, "pirate",
		false, {}, "default", self) as Ship
	e.add_to_group("enemies")
	for n in [&"AIController", &"AIPilot"]:
		var c := e.get_node_or_null(NodePath(n))
		if c != null:
			c.free()
	await _frames(3)
	e.hull_hp = 1.0e9
	e.hull_max = 1.0e9
	return e


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _cleanup(ships: Array) -> void:
	for s in ships:
		if is_instance_valid(s):
			GameEventBus.request_tactical_remove_from_escort.emit((s as Ship).net_id)
			s.queue_free()
	await _frames(3)


static func _state(s: Ship) -> int:
	return (s.get_node("AIController") as AIController)._current_state


static func _engaged(s: Ship) -> bool:
	var st := _state(s)
	return st == AIController.State.PURSUE or st == AIController.State.ENGAGE


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


# ─── Cases ────────────────────────────────────────────────────────────────

## Hold Fire: an enemy in detection range is never engaged; the escort stays in formation.
func _hold_fire_case() -> void:
	var f := await _spawn_fleet(1, HOLD_FIRE)
	var player: Ship = f[0]
	var esc: Ship = f[1][0]
	var enemy := await _spawn_enemy(esc.global_position + Vector3(enemy_range, 0, 0))
	var engaged_frames := 0
	var fire_frames := 0
	var t := 0.0
	var max_slot_err := 0.0
	while t < watch_sec:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if _engaged(esc):
			engaged_frames += 1
		if esc.input_fire[0]:
			fire_frames += 1
		var slot := _flat(player.global_position) + FormationController.frame(-player.global_transform.basis.z) * Session.local_record().formation.slot_offset(0)
		max_slot_err = maxf(max_slot_err, _flat(esc.global_position).distance_to(slot))
	var contact := enemy in (esc.get_node("AIController") as AIController)._contacts
	_check("hold fire", contact and engaged_frames == 0 and fire_frames == 0 and max_slot_err < 15.0,
		"enemy in contact %s at %.0f m, engaged frames %d, fire frames %d, max slot error %.1f m over %.1f s"
		% [contact, enemy_range, engaged_frames, fire_frames, max_slot_err, watch_sec])
	await _cleanup([player, esc, enemy])


## Hold Fire + explicit attack order (user 2026-11-28): the order overrides Hold Fire, the
## escort attacks AND fires. Order sent through the client path (RequestRouter).
func _hold_fire_order_case() -> void:
	var f := await _spawn_fleet(1, HOLD_FIRE)
	var player: Ship = f[0]
	var esc: Ship = f[1][0]
	var enemy := await _spawn_enemy(esc.global_position + Vector3(enemy_range, 0, 0))
	GameEventBus.request_tactical_attack.emit([esc.net_id], enemy.net_id, "replace")
	var attack_frames := 0
	var fire_frames := 0
	var t := 0.0
	while t < watch_sec:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if _state(esc) == AIController.State.TACTICAL_ATTACK:
			attack_frames += 1
		if esc.input_fire[0]:
			fire_frames += 1
	_check("hold fire attack order", attack_frames > 0 and fire_frames > 0,
		"attack frames %d, fire frames %d over %.1f s" % [attack_frames, fire_frames, watch_sec])
	await _cleanup([player, esc, enemy])


## Defensive: an enemy only in range is ignored; an enemy that hits the player ship is attacked
## by every escort (fan-out). Repeat hits (B-2) keep the state and circle direction.
func _defensive_case() -> void:
	var f := await _spawn_fleet(2, DEFENSIVE)
	var player: Ship = f[0]
	var escorts: Array = f[1]
	var bystander := await _spawn_enemy(player.global_position + Vector3(-enemy_range, 0, 0))
	var shooter := await _spawn_enemy(player.global_position + Vector3(enemy_range, 0, -100))
	var t := 0.0
	var engaged_frames := 0
	while t < watch_sec:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		for e: Ship in escorts:
			if _engaged(e) or _state(e) == AIController.State.TACTICAL_ATTACK:
				engaged_frames += 1
	_check("defensive, enemy only in range", engaged_frames == 0,
		"2 escorts, enemy at %.0f m for %.1f s: engaged frames %d" % [enemy_range, watch_sec, engaged_frames])

	_states.clear()
	_bus.ship_damaged.emit(player, shooter, 5.0)   # the shooter hits the player ship
	await _frames(2)
	var on_shooter := 0
	var circles: Array = []
	for e: Ship in escorts:
		var ai := e.get_node("AIController") as AIController
		if ai._current_state == AIController.State.TACTICAL_ATTACK and ai._tactical_target == shooter:
			on_shooter += 1
		circles.append(ai._circle_direction)
	_check("defensive, attacker of the player ship", on_shooter == escorts.size(),
		"escorts attacking the shooter %d / %d (bystander ignored)" % [on_shooter, escorts.size()])

	var enters_before := _count_enters(escorts, "TACTICAL_ATTACK")
	for i in repeat_hits:
		_bus.ship_damaged.emit(player, shooter, 5.0)
		await _frames(10)
	var same_circle := true
	for i in escorts.size():
		same_circle = same_circle and (escorts[i].get_node("AIController") as AIController)._circle_direction == circles[i]
	var extra := _count_enters(escorts, "TACTICAL_ATTACK") - enters_before
	_check("repeat attack, same target", extra == 0 and same_circle,
		"%d repeat hits: extra TACTICAL_ATTACK entries %d, circle direction held %s" % [repeat_hits, extra, same_circle])
	await _cleanup([player, bystander, shooter] + escorts)


func _count_enters(ships: Array, state: String) -> int:
	var ids := ships.map(func(s: Ship) -> int: return s.net_id)
	return _states.filter(func(r: Array) -> bool: return r[0] in ids and r[2] == state).size()


## Aggressive: an escort on a move order engages an enemy in range, then resumes and completes
## the order after the enemy is gone.
func _aggressive_move_case() -> void:
	var f := await _spawn_fleet(1, AGGRESSIVE)
	var player: Ship = f[0]
	var esc: Ship = f[1][0]
	var dest := _flat(esc.global_position) + Vector3(0, 0, -move_distance)
	_done.clear()
	GameEventBus.request_tactical_move.emit([esc.net_id], dest, "replace")
	await _frames(30)
	var enemy := await _spawn_enemy(esc.global_position + Vector3(enemy_range, 0, -enemy_range))
	var t := 0.0
	var engaged_at := -1.0
	var order_kept := true
	while t < move_limit_sec and esc.net_id not in _done:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if engaged_at < 0.0 and _engaged(esc):
			engaged_at = t
		if _engaged(esc):
			order_kept = order_kept and (esc.get_node("AIPilot") as AIPilot).has_tactical_order()
			if t - engaged_at > 3.0 and is_instance_valid(enemy):
				enemy.queue_free()   # the target is gone: the escort goes back to its order
	var done := esc.net_id in _done
	var err := _flat(esc.global_position).distance_to(dest)
	_check("aggressive en route", engaged_at >= 0.0 and engaged_at < react_sec and order_kept and done and err < arrive_error,
		"engaged after %.2f s, order kept while engaged %s, order completed %s at %.1f s, %.1f m from the point"
		% [engaged_at, order_kept, done, t, err])
	await _cleanup([player, esc, enemy])


## Contact lost (B-3): an engaged escort goes back to IDLE when the target leaves detection range.
func _contact_lost_case() -> void:
	var f := await _spawn_fleet(1, AGGRESSIVE)
	var player: Ship = f[0]
	var esc: Ship = f[1][0]
	var enemy := await _spawn_enemy(esc.global_position + Vector3(enemy_range, 0, 0))
	enemy.thruster_force *= flee_thrust_scale
	enemy.max_speed *= flee_thrust_scale
	var t := 0.0
	var was_engaged := false
	var lost_d := -1.0
	var range_m: float = (esc.get_node("AIController") as AIController).profile.detection_range
	while t < flee_limit_sec:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if t > 1.0:   # flee along +X through the input interface (physics only)
			enemy.input_aim_target = enemy.global_position + Vector3(10000, 0, 0)
			enemy.input_forward = 1.0
		if _engaged(esc):
			was_engaged = true
		elif was_engaged:
			lost_d = _flat(esc.global_position).distance_to(_flat(enemy.global_position))
			break
	_check("contact lost ends engage", was_engaged and lost_d >= range_m * 0.9,
		"engaged %s, back to %s at %.0f m (detection range %.0f m) after %.1f s"
		% [was_engaged, AIController.State.keys()[_state(esc)], lost_d, range_m, t])
	await _cleanup([player, esc, enemy])


## B-4: an escort removed from the queue no longer holds formation; it holds where it was.
func _removed_escort_case() -> void:
	var f := await _spawn_fleet(1, HOLD_FIRE)
	var player: Ship = f[0]
	var esc: Ship = f[1][0]
	var t := 0.0
	while t < 1.0:   # the player ship flies forward (input interface), the escort follows
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		player.input_forward = 0.6
	var follow_v := _flat(esc.linear_velocity).length()
	GameEventBus.request_tactical_remove_from_escort.emit(esc.net_id)
	await _frames(2)
	var removed_at := _flat(esc.global_position)
	var p0 := _flat(player.global_position)
	t = 0.0
	var max_drift := 0.0
	while t < hold_sec:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		player.input_forward = 0.6
	var pilot := esc.get_node("AIPilot") as AIPilot
	var drift := _flat(esc.global_position).distance_to(removed_at)
	var player_moved := _flat(player.global_position).distance_to(p0)
	_check("removed escort", not pilot._formation and drift < hold_error + follow_v * 2.0 and player_moved > 100.0,
		"formation goal %s, speed at removal %.0f m/s, %.0f m from the removal point after %.1f s (player moved %.0f m)"
		% [pilot._formation, follow_v, drift, hold_sec, player_moved])
	await _cleanup([player, esc])
