extends Node
class_name SnapshotClient

## Client side of the snapshot stream (system-netcode.md §5.1, §5.1.2). Decodes each
## snapshot into a per-entity history and offers sample(net_id): the interpolated pose
## at render time = server time - interp_delay_ms. P5 single player draws the shared
## instance world (risk R8), so the samples feed the metrics and the lag test; P6
## drives remote replicas with them.

const KEEP := 12   # samples per entity

var _pending: Array = []            # received, not yet applied
var _hist: Dictionary = {}          # net_id → Array of [server_ms, Vector3, yaw, hull, shield, power]
var _last_t: int = -1
var _offsets: Array = []            # recent (server_ms - local receive ms)
var _offset: float = 0.0
var _perf: Node


func _ready() -> void:
	_perf = PerformanceMonitor
	GameEventBus.shown_location_changed.connect(func(_id: StringName) -> void: _hist.clear())


func receive(bytes: PackedByteArray) -> void:
	_pending.append([bytes, Time.get_ticks_msec()])


func _process(_delta: float) -> void:
	if _pending.is_empty():
		return
	_perf.begin("Net.snapshot_apply")
	for p: Array in _pending:
		_apply(p[0], p[1])
	_pending.clear()
	_perf.end("Net.snapshot_apply")


func _apply(b: PackedByteArray, local_ms: int) -> void:
	if b.size() < SnapshotServer.HEADER:
		return
	var t := b.decode_u32(0)
	if t <= _last_t:
		return   # late or duplicate (unreliable channel)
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
		h.append([t, Vector3(b.decode_float(o + 4), 0.0, b.decode_float(o + 8)),
			b.decode_u16(o + 12) / 65536.0 * TAU,
			b.decode_u8(o + 20) / 255.0, b.decode_u8(o + 21) / 255.0, b.decode_u8(o + 22) / 255.0])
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
	return [] if h.is_empty() else (h[h.size() - 1] as Array).slice(3)
