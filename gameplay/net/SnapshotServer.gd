extends Node
class_name SnapshotServer

## Server → client state (system-netcode.md §5). Child of Session.
## Events: forwards the I+M signals of every instance bus to the peers in that
## instance (owner-only signals to the owner). Snapshots: at snapshot_hz, one
## quantized snapshot per peer of the ships and asteroids in its instance (§5.1).
## Remote peers (P6, §5.3) also get the view switch, spawn / despawn of ships and
## asteroids, and fire events.

const FIRE: Array[StringName] = [&"request_spawn_dumb", &"request_spawn_guided", &"hitscan_resolved"]

const HEADER := 6        # u32 server time ms, u16 count
const ENTRY := 23        # see _write_entry
## Entries per packet: a snapshot goes out in parts that fit one ENet MTU (1392 B, with the rpc overhead), so a
## lost fragment costs one part, not the whole snapshot (P7). All parts share the header time.
const PART_ENTRIES := 52
## Weapon-state message (§5.1.3): a new part starts above this many bytes.
const WEAPON_PART_BYTES := 1200

var _acc: float = 0.0
var _count: int = 0
var _asleep_sent: Dictionary = {}   # peer → { net_id: true } bodies sent once while asleep
var _weapons_sent: Dictionary = {}  # peer → { net_id: PackedByteArray } last weapon payload sent
var _perf: Node


func _ready() -> void:
	_perf = PerformanceMonitor


# ─── Events (§5.1.1) ──────────────────────────────────────────────────────────

func add_bus(bus: LocationEventBus) -> void:
	bus.ship_spawned.connect(func(ship: Node) -> void: _on_ship_spawned(bus, ship))
	for sig in InstanceRelay.MIRRORED:
		bus.connect(sig, func(...args: Array) -> void: _on_event(bus, sig, args))
	for sig in FIRE:
		bus.connect(sig, func(...args: Array) -> void: _on_fire(bus, sig, args))


## Remote peers in `bus`, connected or not (to_peer drops the gone ones).
func _remotes(bus: LocationEventBus) -> Array:
	var out: Array = []
	for rec: PlayerRecord in Session.records.values():
		if rec.bus == bus and not Session.is_local(rec.peer_id):
			out.append(rec)
	return out


func _on_fire(bus: LocationEventBus, sig: StringName, args: Array) -> void:
	var recs := _remotes(bus)
	var lm := _manager_of(bus)
	if recs.is_empty() or lm == null:
		return
	var hp := -1 if sig == &"hitscan_resolved" else _firing_hardpoint(bus, args[0], args[4])
	var msg := [sig, args, Time.get_ticks_msec(), hp]
	for rec: PlayerRecord in recs:
		Session.to_peer(rec.peer_id, lm.client_fire, msg, false, var_to_bytes(args).size() + 14)


## Index in Ship.get_hardpoints() of the hardpoint whose muzzle is nearest `muzzle` (the
## spawn position, same frame: exact), or -1 (system-netcode.md §5.3, Q7).
func _firing_hardpoint(bus: LocationEventBus, muzzle: Vector3, owner_id: int) -> int:
	var ship := bus.registry.get_entity(owner_id) as Ship
	if ship == null:
		return -1
	var best := -1
	var best_d := INF
	var hps := ship.get_hardpoints()
	for i in hps.size():
		var p: Vector3 = (hps[i] as HardpointComponent).get_weapon().get_muzzle_pos()
		var d := Vector3(p.x - muzzle.x, 0.0, p.z - muzzle.z).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return best


func _on_ship_spawned(bus: LocationEventBus, ship: Node) -> void:
	for rec: PlayerRecord in _remotes(bus):
		_send_spawn(rec, ship, &"ship")


## LocationManager of the instance that owns `bus` (null in single-scene tests).
func _manager_of(bus: LocationEventBus) -> LocationManager:
	var inst := bus.get_parent() as LocationInstance
	return inst.viewport.get_parent() as LocationManager if inst and inst.viewport else null


func _send_spawn(rec: PlayerRecord, e: Node, kind: StringName) -> void:
	var lm := _manager_of(rec.bus)
	var id := EntityRegistry.id_of(e)
	if lm == null or id == 0 or not is_instance_valid(e):
		return
	if not e.has_meta(&"_net_tracked"):
		e.set_meta(&"_net_tracked", true)
		var bus := rec.bus
		e.tree_exiting.connect(func() -> void:
			for r: PlayerRecord in _remotes(bus):
				Session.to_peer(r.peer_id, lm.client_despawn, [id], true, 8), CONNECT_ONE_SHOT)
	var n := e as Node3D
	var d := { "x": n.global_position.x, "z": n.global_position.z, "yaw": n.global_rotation.y }
	if kind == &"ship":
		var s := e as Ship
		var owner := Session.record_of_ship(id)
		d.merge({ "class": s.class_id, "variant": s.variant_id, "faction": s.faction,
			"player": s.is_player, "owner": s.owner_peer,
			"loadout": owner.loadout if owner and s.is_player else {},
			"enemy": s.is_in_group("enemies"), "fleet": s.is_in_group("player_fleet") })
	else:
		d["tier"] = (e as Asteroid).size_tier
	Session.to_peer(rec.peer_id, lm.client_spawn, [kind, id, d], true, var_to_bytes(d).size() + 8)


func _on_event(bus: LocationEventBus, sig: StringName, args: Array) -> void:
	for rec: PlayerRecord in Session.records.values():
		if rec.bus == bus:
			_send_event(rec, sig, args)


func _send_event(rec: PlayerRecord, sig: StringName, args: Array) -> void:
	if sig in InstanceRelay.OWNER_ONLY and not rec.owns(EntityRegistry.id_of(args[0])):
		return
	var enc := InstanceRelay.encode(args)
	Session.to_peer(rec.peer_id, Session.client_event, [sig, enc[0], enc[1]], true,
		var_to_bytes(enc[0]).size() + 4)


## The peer entered `rec.bus`: switch its view, replicate the entities there (remote
## peers), and announce the ships already there (spawn events).
func on_peer_moved(rec: PlayerRecord) -> void:
	_asleep_sent[rec.peer_id] = {}
	_weapons_sent[rec.peer_id] = {}
	var lm := _manager_of(rec.bus)
	if lm != null:
		var inst := rec.bus.get_parent() as LocationInstance
		Session.to_peer(rec.peer_id, lm.client_enter, [inst.definition.id], true, 24)
		if not Session.is_local(rec.peer_id):
			for kind: StringName in [&"ship", &"asteroid"]:
				for e in rec.bus.registry.query(kind):
					_send_spawn(rec, e, kind)
	for ship in rec.bus.registry.query(&"ship"):
		_send_event(rec, &"ship_spawned", [ship])


# ─── Snapshots (§5.1) ─────────────────────────────────────────────────────────

func _physics_process(delta: float) -> void:
	_acc += delta
	var interval := 1.0 / float(Session.net.snapshot_hz)
	if _acc < interval:
		return
	_acc = fmod(_acc, interval)
	_count += 1
	_perf.begin("Net.snapshot_build")
	for rec: PlayerRecord in Session.records.values():
		if rec.bus == null or not is_instance_valid(rec.bus):
			continue
		var bytes := _build(rec)
		_perf.set_count("Net.snapshot_bytes", bytes.size())
		var n := bytes.decode_u16(4)
		var at := 0
		while true:
			var k := mini(PART_ENTRIES, n - at)
			var part := bytes.slice(0, HEADER)
			part.encode_u16(4, k)
			part.append_array(bytes.slice(HEADER + ENTRY * at, HEADER + ENTRY * (at + k)))
			Session.to_peer(rec.peer_id, Session.client_snapshots.client_snapshot, [part], false, part.size())
			at += k
			if at >= n:
				break
		if not Session.is_local(rec.peer_id):
			_send_weapons(rec, bytes.decode_u32(0))
	_perf.end("Net.snapshot_build")


func _build(rec: PlayerRecord) -> PackedByteArray:
	var reg := rec.bus.registry
	var ents: Array = reg.query(&"ship")
	ents.append_array(reg.query(&"asteroid"))
	var me := rec.controlled_ship()
	if me != null and not me.is_inside_tree():
		me = null   # registered on spawn, added to the tree a frame later (deferred add)
	var far2 := Session.net.snapshot_far_distance * Session.net.snapshot_far_distance
	var far_turn := _count % maxi(Session.net.snapshot_far_divisor, 1) == 0
	var sent: Dictionary = _asleep_sent.get_or_add(rec.peer_id, {})
	var b := PackedByteArray()
	b.resize(HEADER + ENTRY * ents.size())
	var n := 0
	for e: Node3D in ents:
		var id := EntityRegistry.id_of(e)
		if id == 0 or not e.is_inside_tree():
			continue   # not in the tree yet (deferred add) or leaving it: no global pose
		var body := e as RigidBody3D
		var asleep := body != null and body.sleeping
		if asleep and sent.has(id):
			continue
		if not asleep:
			sent.erase(id)
		if me != null and not far_turn and e != me \
				and e.global_position.distance_squared_to(me.global_position) > far2:
			continue
		# Mark sent only when it is written: a far body skipped this turn still goes once (C-19).
		if asleep:
			sent[id] = true
		_write_entry(b, HEADER + ENTRY * n, id, e, body, e == me)
		n += 1
	b.resize(HEADER + ENTRY * n)
	b.encode_u32(0, Time.get_ticks_msec())
	b.encode_u16(4, n)
	return b


## net_id u32 | x f32 | z f32 | yaw u16 | vx f16 | vz f16 | wy f16 | hull u8 | shield u8 | power u8
func _write_entry(b: PackedByteArray, o: int, id: int, e: Node3D, body: RigidBody3D, mine: bool) -> void:
	var p := e.global_position
	var v := body.linear_velocity if body else Vector3.ZERO
	var w := body.angular_velocity.y if body else 0.0
	b.encode_u32(o, id)
	b.encode_float(o + 4, p.x)
	b.encode_float(o + 8, p.z)
	b.encode_u16(o + 12, int(fposmod(e.global_rotation.y, TAU) / TAU * 65536.0) & 0xFFFF)
	b.encode_half(o + 14, v.x)
	b.encode_half(o + 16, v.z)
	b.encode_half(o + 18, w)
	b.encode_u8(o + 20, _frac(e, &"hull_hp", &"hull_max"))
	b.encode_u8(o + 21, _frac(e, &"shield_hp", &"shield_max"))
	b.encode_u8(o + 22, _frac(e, &"power_current", &"power_capacity") if mine else 0)


func _frac(e: Node, value: StringName, maximum: StringName) -> int:
	var v = e.get(value)
	var m = e.get(maximum)
	if v == null or m == null or float(m) <= 0.0:
		return 255
	return clampi(int(round(float(v) / float(m) * 255.0)), 0, 255)


## Weapon state (§5.1.3): per ship turret yaw (s8 each turning hardpoint) and, for the
## peer's controlled ship, heat (u8 each weapon). Unchanged payloads are skipped except on
## the 1 s refresh tick; far ships follow the snapshot's far rule.
func _send_weapons(rec: PlayerRecord, t: int) -> void:
	var me := rec.controlled_ship()
	var last: Dictionary = _weapons_sent.get_or_add(rec.peer_id, {})
	var refresh := _count % Session.net.snapshot_hz == 0
	var far2 := Session.net.snapshot_far_distance * Session.net.snapshot_far_distance
	var far_turn := _count % maxi(Session.net.snapshot_far_divisor, 1) == 0
	var b := PackedByteArray()
	for s: Ship in rec.bus.registry.query(&"ship"):
		if me != null and not far_turn and s != me \
				and s.global_position.distance_squared_to(me.global_position) > far2:
			continue
		var p := PackedByteArray()
		for hp: HardpointComponent in s.get_hardpoints():
			if hp.turns():
				p.append(clampi(roundi(hp.aim_yaw / PI * 127.0), -127, 127) & 0xFF)
		if s == me:
			for hp: HardpointComponent in s.get_hardpoints():
				p.append(clampi(roundi(hp.heat_current / maxf(hp.heat_capacity, 0.001) * 255.0), 0, 255))
		if p.is_empty() or (not refresh and last.get(s.net_id) == p):
			continue
		last[s.net_id] = p
		if b.is_empty():
			b.resize(4)
			b.encode_u32(0, t)
		var o := b.size()
		b.resize(o + 5)
		b.encode_u32(o, s.net_id)
		b.encode_u8(o + 4, p.size())
		b.append_array(p)
		if b.size() >= WEAPON_PART_BYTES:
			Session.to_peer(rec.peer_id, Session.client_snapshots.client_weapons, [b], false, b.size())
			b = PackedByteArray()
	if not b.is_empty():
		Session.to_peer(rec.peer_id, Session.client_snapshots.client_weapons, [b], false, b.size())
