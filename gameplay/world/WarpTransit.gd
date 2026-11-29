extends RefCounted
class_name WarpTransit

## In-system warp transit state (system-warp_transition.md §2.1, §6). Deterministic flip-and-burn
## kinematics on the system map: the server owns it; clients rebuild it from to_dict() (sent on
## start and retarget only) and sample it each frame. Times are seconds since the transit start.
##
## A transit is a list of legs. Each leg starts at `t0` from `p0` with speed `v0` along `dir`,
## accelerates at `a` until `flip`, then decelerates at `a` until `dur` (speed 0 at the end).
##   burn:  v0 = 0, flip = dur / 2      (accelerate half, flip, decelerate half)
##   brake: v0 > 0, flip = 0            (a retarget: decelerate to a stop, then a new burn)

var net_id: int = 0            # lead ship
var owner_peer: int = 0
var system_id: StringName = &""
var from_id: StringName = &""  # location left
var to_id: StringName = &""    # current destination
var ships: Array = []          # [[class_id, variant_id, faction, offset: Vector3], …] lead first
var legs: Array = []           # [{t0, p0, dir, v0, a, flip, dur}, …]
var start_msec: int = 0        # local clock of t = 0


## Travel time for a map distance: sec_per_au × sqrt(d / map_units_per_au), at least min_travel_sec.
static func travel_time(d: float, cfg: WarpConfig) -> float:
	return maxf(cfg.min_travel_sec, cfg.sec_per_au * sqrt(maxf(d, 0.0) / cfg.map_units_per_au))


static func create(from_pos: Vector3, to_pos: Vector3, cfg: WarpConfig) -> WarpTransit:
	var w := WarpTransit.new()
	w.start_msec = Time.get_ticks_msec()
	w.legs.append(_burn(0.0, from_pos, to_pos, cfg))
	return w


static func _burn(t0: float, p0: Vector3, p1: Vector3, cfg: WarpConfig) -> Dictionary:
	var d := p0.distance_to(p1)
	var dur := travel_time(d, cfg)
	var dir := (p1 - p0).normalized() if d > 0.001 else Vector3.FORWARD
	return { "t0": t0, "p0": p0, "dir": dir, "v0": 0.0, "a": 4.0 * d / (dur * dur),
		"flip": dur * 0.5, "dur": dur }


## Seconds since the start on this machine's clock.
func now() -> float:
	return (Time.get_ticks_msec() - start_msec) / 1000.0


func end_time() -> float:
	var l: Dictionary = legs[-1]
	return float(l.t0) + float(l.dur)


func destination() -> Vector3:
	return _leg_state(legs[-1], float(legs[-1].dur)).pos


## Flip point of the final burn (map position).
func flip_point() -> Vector3:
	var l: Dictionary = legs[-1]
	return _leg_state(l, float(l.flip)).pos


## Map position, velocity, leg direction and whether the fleet is decelerating (flipped).
func sample(t: float) -> Dictionary:
	var leg: Dictionary = legs[0]
	for l: Dictionary in legs:
		if t >= float(l.t0):
			leg = l
	return _leg_state(leg, clampf(t - float(leg.t0), 0.0, float(leg.dur)))


static func _leg_state(l: Dictionary, tau: float) -> Dictionary:
	var a := float(l.a)
	var v0 := float(l.v0)
	var flip := float(l.flip)
	var s: float
	var v: float
	if tau <= flip:
		s = v0 * tau + 0.5 * a * tau * tau
		v = v0 + a * tau
	else:
		var vf := v0 + a * flip
		var u := tau - flip
		s = v0 * flip + 0.5 * a * flip * flip + vf * u - 0.5 * a * u * u
		v = vf - a * u
	var dir: Vector3 = l.dir
	return { "pos": (l.p0 as Vector3) + dir * s, "vel": dir * maxf(v, 0.0), "speed": maxf(v, 0.0),
		"dir": dir, "decelerating": tau > flip or (flip <= 0.0 and v0 > 0.0) }


## New destination at time t. A burning fleet first brakes to a stop at the same rate
## (before the flip it turns; after the flip it is already braking); a braking fleet keeps
## braking. Then a new burn from the stop point. Speed and position stay continuous.
func retarget(t: float, new_id: StringName, new_pos: Vector3, cfg: WarpConfig) -> void:
	var i := legs.size() - 1
	while i > 0 and t < float(legs[i].t0):
		i -= 1
	var leg: Dictionary = legs[i]
	legs = legs.slice(0, i + 1)
	var is_brake := float(leg.flip) <= 0.0 and float(leg.v0) > 0.0
	if not is_brake:
		var st := sample(t)
		var a := float(leg.a)
		var v := float(st.speed)
		leg.dur = t - float(leg.t0)   # cut the burn here
		if v > 0.0001 and a > 0.0:
			legs.append({ "t0": t, "p0": st.pos, "dir": st.dir, "v0": v, "a": a,
				"flip": 0.0, "dur": v / a })
	var last: Dictionary = legs[-1]
	var stop_t := float(last.t0) + float(last.dur)
	legs.append(_burn(stop_t, _leg_state(last, float(last.dur)).pos, new_pos, cfg))
	to_id = new_id


func to_dict() -> Dictionary:
	return { "net_id": net_id, "owner_peer": owner_peer, "system_id": system_id,
		"from_id": from_id, "to_id": to_id, "ships": ships, "legs": legs, "elapsed": now() }


static func from_dict(d: Dictionary) -> WarpTransit:
	var w := WarpTransit.new()
	w.net_id = int(d.get("net_id", 0))
	w.owner_peer = int(d.get("owner_peer", 0))
	w.system_id = StringName(d.get("system_id", ""))
	w.from_id = StringName(d.get("from_id", ""))
	w.to_id = StringName(d.get("to_id", ""))
	w.ships = d.get("ships", [])
	w.legs = (d.get("legs", []) as Array).duplicate(true)
	w.start_msec = Time.get_ticks_msec() - int(float(d.get("elapsed", 0.0)) * 1000.0)
	return w
