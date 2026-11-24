extends Node
class_name SnapshotServer

## Server → client state (system-netcode.md §5). Child of Session.
## Events: forwards the I+M signals of every instance bus to the peers in that
## instance (owner-only signals to the owner). Snapshots: at snapshot_hz, one
## quantized snapshot per peer of the ships and asteroids in its instance (§5.1).

const HEADER := 6        # u32 server time ms, u16 count
const ENTRY := 23        # see _write_entry

var _acc: float = 0.0
var _count: int = 0
var _asleep_sent: Dictionary = {}   # peer → { net_id: true } bodies sent once while asleep
var _perf: Node


func _ready() -> void:
	_perf = PerformanceMonitor


# ─── Events (§5.1.1) ──────────────────────────────────────────────────────────

func add_bus(bus: LocationEventBus) -> void:
	for sig in InstanceRelay.MIRRORED:
		bus.connect(sig, func(...args: Array) -> void: _on_event(bus, sig, args))


func _on_event(bus: LocationEventBus, sig: StringName, args: Array) -> void:
	for rec: PlayerRecord in Session.records.values():
		if rec.bus == bus:
			_send_event(rec, sig, args)


func _send_event(rec: PlayerRecord, sig: StringName, args: Array) -> void:
	if sig in InstanceRelay.OWNER_ONLY and not rec.owns(EntityRegistry.id_of(args[0])):
		return
	var enc := InstanceRelay.encode(args)
	Session.to_peer(rec.peer_id, InstanceRelay.receive, [sig, enc[0], enc[1]], true,
		var_to_bytes(enc[0]).size() + 4)


## The peer entered `rec.bus`: announce the ships already there (spawn events).
func on_peer_moved(rec: PlayerRecord) -> void:
	_asleep_sent[rec.peer_id] = {}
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
		Session.to_peer(rec.peer_id, Session.client_snapshots.receive, [bytes], false, bytes.size())
	_perf.end("Net.snapshot_build")


func _build(rec: PlayerRecord) -> PackedByteArray:
	var reg := rec.bus.registry
	var ents: Array = reg.query(&"ship")
	ents.append_array(reg.query(&"asteroid"))
	var me := rec.controlled_ship()
	var far2 := Session.net.snapshot_far_distance * Session.net.snapshot_far_distance
	var far_turn := _count % maxi(Session.net.snapshot_far_divisor, 1) == 0
	var sent: Dictionary = _asleep_sent.get_or_add(rec.peer_id, {})
	var b := PackedByteArray()
	b.resize(HEADER + ENTRY * ents.size())
	var n := 0
	for e: Node3D in ents:
		var id := EntityRegistry.id_of(e)
		if id == 0:
			continue
		var body := e as RigidBody3D
		if body != null and body.sleeping:
			if sent.has(id):
				continue
			sent[id] = true
		else:
			sent.erase(id)
		if me != null and not far_turn and e != me \
				and e.global_position.distance_squared_to(me.global_position) > far2:
			continue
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
