extends RefCounted
class_name WarpFormUp

## Server forming up before a warp (system-warp_transition.md §2.5), driven by LocationManager
## from the accepted request to the departure. The coming escorts (fixed set) fly to warp slots
## around the lead in the travel-heading frame and face the heading; the lead turns to the
## heading (PlayerRecord.warp_heading → Session neutral command). update() returns true once
## every ship is in slot and aligned, or the timeout has elapsed. The same object drives the
## departure burn (`ahead_sec` > 0: slots pushed ahead of the moving lead) and the arrival brake
## (system-warp_transition.md §2.5, §5); the lead's thrust is PlayerRecord.warp_thrust.

var lead: Ship
var rec: PlayerRecord
var heading: Vector3
var escorts: Array = []   # [[net_id, slot offset: Vector3 or null]] queue order; null = past the slot count
var ahead_sec: float = 0.0   # departure burn: push each slot lead velocity × ahead_sec forward
var burn_left: float = -1.0  # departure burn time left (LocationManager); < 0 = not burning
var formed: bool = false     # forming up done (LocationManager, once)
var _frame: Basis
var _left: float
var _tick_left: float = 0.0
var _tick_sec: float
var _tol: float
var _cos_align: float


static func create(lead_ship: Ship, record: PlayerRecord, ids: Array, dir: Vector3,
		cfg: WarpConfig, tick_sec: float) -> WarpFormUp:
	var pairs: Array = []
	for i in ids.size():
		pairs.append([int(ids[i]), cfg.form_up_slots[i] if i < cfg.form_up_slots.size() else null])
	return create_with(lead_ship, record, pairs, dir, cfg, tick_sec)


## `pairs`: [[net_id, slot offset or null]] (arrival: the transfer record offsets).
static func create_with(lead_ship: Ship, record: PlayerRecord, pairs: Array, dir: Vector3,
		cfg: WarpConfig, tick_sec: float) -> WarpFormUp:
	var f := WarpFormUp.new()
	f.lead = lead_ship
	f.rec = record
	f.heading = dir
	f._frame = Basis(Vector3.UP, atan2(-dir.x, -dir.z))
	f._left = cfg.form_up_timeout_sec
	f._tick_sec = tick_sec
	f._tol = cfg.form_up_slot_tolerance
	f._cos_align = cos(deg_to_rad(cfg.form_up_align_deg))
	f.escorts = pairs
	if record:
		record.warp_heading = dir
	return f


## Slot offset of an escort (lead-local, heading frame), or null.
func slot_of(id: int) -> Variant:
	for e: Array in escorts:
		if e[0] == id:
			return e[1]
	return null


## Push the slots (every formation tick) and check them. True = formed up or timed out.
func update(delta: float) -> bool:
	_left -= delta
	_tick_left -= delta
	var push := _tick_left <= 0.0
	if push:
		_tick_left = _tick_sec
	var reg := EntityRegistry.of(lead)
	var bus := LocationEventBus.of(lead)
	var ok := _aligned(lead)
	for e: Array in escorts:
		var s := reg.get_entity(e[0]) as Ship
		if s == null or e[1] == null:
			continue
		var dest: Vector3 = lead.global_position + _frame * (e[1] as Vector3)
		dest += lead.linear_velocity * ahead_sec
		dest.y = 0.0
		if push:
			bus.request_formation_destination.emit(e[0], dest, heading)
		if ok and (s.global_position.distance_to(dest) > _tol or not _aligned(s)):
			ok = false
	return ok or timed_out()


func timed_out() -> bool:
	return _left <= 0.0


func end() -> void:
	if rec:
		rec.warp_heading = Vector3.ZERO
		rec.warp_thrust = 0.0


func _aligned(s: Ship) -> bool:
	var fwd := -s.global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized().dot(heading) >= _cos_align
