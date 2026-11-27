extends Node
class_name SnapshotClient

## Client side of the snapshot stream (system-netcode.md §5.1, §5.1.2). Decodes each
## snapshot into a per-entity history and offers sample(net_id): the interpolated pose
## at render time = server time - interp_delay_ms. P5 single player draws the shared
## instance world (risk R8), so the samples feed the metrics and the lag test. On a
## remote client (P6, §5.3) it drives the replicas of the shown instance with them.

const KEEP := 12   # samples per entity

var _pending: Array = []            # received, not yet applied
var _hist: Dictionary = {}          # net_id → Array of [server_ms, Vector3, yaw, hull, shield, power, velocity]
var _wlast := -1                    # newest weapon-state time (§5.1.3)
var _last_t: int = -1
var _offsets: Array = []            # recent (server_ms - local receive ms)
var _offset: float = 0.0
## Replicas already set to their newest sample after render time passed it (P7): skipped
## until a new sample arrives (sleeping asteroids, held ships).
var _held: Dictionary = {}
var _perf: Node


func _ready() -> void:
	_perf = PerformanceMonitor
	GameEventBus.shown_location_changed.connect(func(_id: StringName) -> void: _hist.clear())


func client_snapshot(bytes: PackedByteArray) -> void:
	_pending.append([bytes, Time.get_ticks_msec()])


## New session: forget the stream (the server clock restarts).
func reset() -> void:
	_pending.clear()
	_hist.clear()
	_held.clear()
	_offsets.clear()
	_last_t = -1
	_wlast = -1


func forget(net_id: int) -> void:
	_hist.erase(net_id)
	_held.erase(net_id)


func _process(_delta: float) -> void:
	var drive := Session.is_client()
	if _pending.is_empty() and not drive:
		return
	_perf.begin("Net.snapshot_apply")
	for p: Array in _pending:
		_apply(p[0], p[1])
	_pending.clear()
	if drive:
		_drive_replicas()
	_perf.end("Net.snapshot_apply")


## Remote client: every replica of the shown instance takes its interpolated pose and
## newest hull / shield (power: the controlled ship only).
func _drive_replicas() -> void:
	var scene := get_tree().current_scene
	if scene == null or not scene.has_meta(EntityRegistry.INSTANCE_META):
		return
	var reg: EntityRegistry = scene.get_meta(EntityRegistry.INSTANCE_META)
	var mine := PlayerState.get_active_ship()
	var rt := render_time()
	for id: int in _hist:
		if _held.has(id):
			continue
		var e := reg.get_entity(id) as Node3D
		if e == null or not e.is_inside_tree():
			continue
		e.global_transform = sample(id)
		var st: Array = (_hist[id] as Array).back()
		if rt >= float(st[0]):
			_held[id] = true
		if &"hull_max" in e:
			e.set(&"hull_hp", float(st[3]) * float(e.get(&"hull_max")))
		if e is Ship:
			var ship := e as Ship
			ship.shield_hp = float(st[4]) * ship.shield_max
			ship.replica_velocity = st[6]
			if ship == mine:
				ship.power_current = float(st[5]) * ship.power_capacity


func _apply(b: PackedByteArray, local_ms: int) -> void:
	if b.size() < SnapshotServer.HEADER:
		return
	var t := b.decode_u32(0)
	if t < _last_t:
		return   # late (unreliable channel); equal t = another part of the same snapshot
	_last_t = t
	# Clock offset: the smallest delay seen recently (max of server - local).
	_offsets.append(t - local_ms)
	if _offsets.size() > 40:
		_offsets.pop_front()
	_offset = _offsets.max()
	var n := b.decode_u16(4)
	for i in n:
		var o := SnapshotServer.HEADER + SnapshotServer.ENTRY * i
		var id := b.decode_u32(o)
		var h: Array = _hist.get_or_add(id, [])
		_held.erase(id)
		h.append([t, Vector3(b.decode_float(o + 4), 0.0, b.decode_float(o + 8)),
			b.decode_u16(o + 12) / 65536.0 * TAU,
			b.decode_u8(o + 20) / 255.0, b.decode_u8(o + 21) / 255.0, b.decode_u8(o + 22) / 255.0,
			Vector3(b.decode_half(o + 14), 0.0, b.decode_half(o + 16))])
		if h.size() > KEEP:
			h.pop_front()


## Server time the client renders now.
func render_time() -> float:
	return Time.get_ticks_msec() + _offset - Session.net.interp_delay_ms


## Interpolated pose of `net_id` at render time, or null if unknown. Holds the
## newest sample when render time passes it (no extrapolation).
func sample(net_id: int) -> Variant:
	var h: Array = _hist.get(net_id, [])
	if h.is_empty():
		return null
	var rt := render_time()
	if rt <= float(h[0][0]):
		return Transform3D(Basis(Vector3.UP, h[0][2]), h[0][1])
	for i in range(h.size() - 1, 0, -1):
		var a: Array = h[i - 1]
		var c: Array = h[i]
		if rt >= float(a[0]) and rt <= float(c[0]):
			var k := (rt - float(a[0])) / maxf(float(c[0]) - float(a[0]), 1.0)
			return Transform3D(Basis(Vector3.UP, lerp_angle(a[2], c[2], k)),
				(a[1] as Vector3).lerp(c[1], k))
	var last: Array = h[h.size() - 1]
	return Transform3D(Basis(Vector3.UP, last[2]), last[1])


## Newest [hull, shield, power] fractions of `net_id`, or [] if unknown.
func state_of(net_id: int) -> Array:
	var h: Array = _hist.get(net_id, [])
	return [] if h.is_empty() else (h[h.size() - 1] as Array).slice(3, 6)


## Weapon state (system-netcode.md §5.1.3): turret yaw of every listed replica, heat of the
## own ship's weapons. Applied on receipt.
func client_weapons(b: PackedByteArray) -> void:
	if b.size() < 4 or not Session.is_client():
		return
	var t := b.decode_u32(0)
	if t < _wlast:
		return
	_wlast = t
	var scene := get_tree().current_scene
	if scene == null or not scene.has_meta(EntityRegistry.INSTANCE_META):
		return
	var reg: EntityRegistry = scene.get_meta(EntityRegistry.INSTANCE_META)
	var o := 4
	while o + 5 <= b.size():
		var ship := reg.get_entity(b.decode_u32(o)) as Ship
		var n := b.decode_u8(o + 4)
		o += 5
		if ship != null:
			var k := o
			var hps := ship.get_hardpoints()
			for hp: HardpointComponent in hps:
				if hp.turns() and k < o + n:
					hp.set_aim_yaw(b.decode_s8(k) / 127.0 * PI)
					k += 1
			for hp: HardpointComponent in hps:
				if k < o + n:
					hp.heat_current = b.decode_u8(k) / 255.0 * hp.heat_capacity
					k += 1
		o += n
