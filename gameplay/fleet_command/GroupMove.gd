extends RefCounted
class_name GroupMove

## Server: builds the group of a move order (F4, system-fleet_command.md §5.10) after the
## ownership check, for the ships of the order in one instance. Emits request_group_move on
## that instance bus right after request_tactical_move: ship_ids[0] = leader, offsets = slot
## offsets in the leader's path-heading frame, speed = leader speed limit.

const _BALANCE = preload("res://core/resources/default_balance.tres")

static var _next_id: int = 1


static func order(rec: PlayerRecord, bus: LocationEventBus, ids: Array) -> void:
	var reg := bus.registry
	var queue := rec.escort.get_queue()
	var player := rec.controlled_id
	# Leader: the player ship, else the first escort in the order, else the first ship.
	var leader := 0
	if player != 0 and player in ids:
		leader = player
	else:
		for q in queue:
			if q in ids:
				leader = q
				break
	if leader == 0:
		leader = int(ids[0])
	# Followers: escort queue order first, then order order.
	var followers: Array = []
	for q in queue:
		if q != leader and q in ids:
			followers.append(q)
	for id in ids:
		if int(id) != leader and int(id) not in followers:
			followers.append(int(id))
	var ship_ids: Array = [leader]
	var offsets: Array = [Vector3.ZERO]
	var next_free := queue.size() if leader == player else 0
	for f: int in followers:
		var i: int
		if leader == player and f in queue:
			i = queue.find(f)   # same slot FormationController gives it
		else:
			i = next_free
			next_free += 1
		ship_ids.append(f)
		offsets.append(rec.formation.slot_offset(i))
	# Speed: the slowest member, including escorts that follow the player ship by formation.
	var members: Array = ship_ids.duplicate()
	if leader == player:
		for k in mini(queue.size(), rec.formation.slot_count()):
			var e := queue[k]
			if e not in members and not rec.escort.is_away(e):
				members.append(e)
	var slowest := INF
	var count := 0
	for id in members:
		var s := reg.get_entity(int(id)) as Ship
		var p := s.get_node_or_null("AIPilot") as AIPilot if s else null
		if p != null:
			slowest = minf(slowest, p.cruise_speed())
			count += 1
	if count == 0:
		return
	var speed := slowest * (_BALANCE.group_speed_fraction if count > 1 else 1.0)
	var gid := _next_id
	_next_id += 1
	bus.request_group_move.emit(gid, ship_ids, offsets, speed)
