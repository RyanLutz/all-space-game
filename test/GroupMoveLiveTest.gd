extends Node

## Live test (F4): Main.tscn, warp to belt_1 of the start system, then Tactical, a group move of
## the player ship and the starting escorts across the belt, aimed past a large asteroid so the
## leader path needs a waypoint. The camera follows the leader (Tactical is free-pan) for
## screenshots. Logs [GroupMoveLive] lines: order, path points, formation error, arrivals.

const _MAIN := preload("res://Main.tscn")

@export var tactical_height: float = 1400.0
@export var travel: float = 3000.0
@export var log_sec: float = 2.0
## false: order in the start location (no warp first).
@export var warp_first: bool = true

var _leader: Ship
var _ids: Array = []
var _done: Array = []
var _t := 0.0
var _ordered := false
var _arrivals := 0


func _ready() -> void:
	add_child(_MAIN.instantiate())
	GameEventBus.shown_location_changed.connect(_on_shown)
	GameEventBus.group_path_changed.connect(func(s: Node, p: Array) -> void:
		print("[GroupMoveLive] path of %s: %d points %s" % [s.get("display_name"), p.size(), p]))


func _on_shown(id: StringName) -> void:
	_arrivals += 1
	print("[GroupMoveLive] shown %s" % id)
	await get_tree().create_timer(2.0).timeout
	if _arrivals == 1 and not warp_first:
		_order()
	elif _arrivals == 1:
		GameEventBus.request_warp.emit(StringName("%s/belt_1" % LocationDirectory.system_of(id)))
	elif _arrivals == 2:
		_order()


func _order() -> void:
	_leader = PlayerState.get_active_ship() as Ship
	var reg := EntityRegistry.of(_leader)
	LocationEventBus.of(_leader).navigation_order_completed.connect(func(i: int) -> void:
		_done.append(i)
		print("[GroupMoveLive] completed %d (%d/%d) at %.1f s" % [i, _done.size(), _ids.size(), _t]))
	_ids = [_leader.net_id]
	var sel: Array[int] = [_leader.net_id]
	for s in reg.query(&"ship"):
		if s.is_in_group("player_fleet") and s != _leader:
			_ids.append(s.net_id)
			sel.append(s.net_id)
	# Aim past the largest asteroid in front of the player (on the line to the belt centre).
	var p := Vector3(_leader.global_position.x, 0, _leader.global_position.z)
	var toward := (-p).normalized()
	var best: Asteroid = null
	for a: Asteroid in reg.query(&"asteroid"):
		var d := a.global_position - p
		if d.dot(toward) > 300.0 and d.dot(toward) < travel - 300.0 and (best == null or a.nav_radius > best.nav_radius
				or (a.nav_radius == best.nav_radius and (a.global_position - p).length() < (best.global_position - p).length())):
			best = a
	var dir := toward
	if best != null:
		dir = (Vector3(best.global_position.x, 0, best.global_position.z) - p).normalized()
		print("[GroupMoveLive] target asteroid r %.1f at %.0f m" % [best.nav_radius, p.distance_to(best.global_position)])
	PlayerState.request_mode("tactical")
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_camera_3d().set("_target_height", tactical_height)
	GameEventBus.tactical_selection_changed.emit(sel)   # pip rings for the screenshot
	for i in _ids:
		var sh := reg.get_entity(i) as Ship
		var pl := sh.get_node_or_null("AIPilot") as AIPilot
		print("[GroupMoveLive] ship %d cruise %.1f thrust %.0f mass %.0f damp %.2f max %.0f" % [i,
			pl.cruise_speed() if pl else -1.0, sh.thruster_force, sh.mass, sh.linear_damp, sh.max_speed])
	print("[GroupMoveLive] order: %d ships, %.0f m" % [_ids.size(), travel])
	GameEventBus.request_tactical_move.emit(_ids, p + dir * travel, "replace")
	_ordered = true


func _process(delta: float) -> void:
	if not _ordered or not is_instance_valid(_leader):
		return
	var cam := get_viewport().get_camera_3d()
	cam.global_position.x = _leader.global_position.x
	cam.global_position.z = _leader.global_position.z
	_t += delta
	if fmod(_t, log_sec) < delta:
		var lp := _leader.get_node_or_null("AIPilot") as AIPilot
		var basis := FormationController.frame(lp.path_heading()) if lp else Basis()
		var rec := Session.local_record()
		var worst := 0.0
		for e in EntityRegistry.of(_leader).query(&"ship"):
			if e.is_in_group("player_fleet") and e != _leader and e.net_id in _ids:
				var slot: Vector3 = _leader.global_position + basis * rec.formation.slot_offset(rec.escort.slot_index_of(e.net_id))
				worst = maxf(worst, Vector3(e.global_position.x - slot.x, 0, e.global_position.z - slot.z).length())
		print("[GroupMoveLive] t %.1f s speed %.1f m/s worst slot error %.1f m done %d/%d" % [
			_t, _leader.linear_velocity.length(), worst, _done.size(), _ids.size()])
