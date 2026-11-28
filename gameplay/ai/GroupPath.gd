extends RefCounted
class_name GroupPath

## Obstacle geometry for group moves (F4, system-ai_pilot.md §4.1). Static helpers, XZ plane.
## An obstacle is [centre: Vector3 (Y = 0), radius: float]. Clearance is added by the caller
## (`margin`). No navmesh: a straight-line check against circles, then a waypoint around the
## first blocking circle, both halves checked again.

## Detour waypoints are built for a circle this much larger, so the new segments (tangent to it)
## are not read as blocked by the circle itself (numerical tolerance, not a tuning value).
const TANGENT_SLACK := 1.02


## Asteroids (radius >= min_radius) and stations of one instance.
static func obstacles(reg: EntityRegistry, min_radius: float) -> Array:
	var out: Array = []
	if reg == null:
		return out
	for a in reg.query(&"asteroid"):
		var r: float = a.nav_radius
		if r >= min_radius and r > 0.0:
			var c: Vector3 = a.global_position
			out.append([Vector3(c.x, 0.0, c.z), r])
	for s in reg.query(&"station"):
		if s.nav_radius >= min_radius:
			out.append([s.nav_center(), s.nav_radius])
	return out


## Index of the first obstacle (along a → b) whose inflated circle the segment crosses, or -1.
## Circles that contain a or b are skipped (the ship is in them, or the goal is).
static func first_block(a: Vector3, b: Vector3, obs: Array, margin: float) -> int:
	var d := b - a
	var len2 := d.x * d.x + d.z * d.z
	var best := -1
	var best_t := INF
	for i in obs.size():
		var c: Vector3 = obs[i][0]
		var r: float = obs[i][1] + margin
		var r2 := r * r
		if _d2(a, c) < r2 or _d2(b, c) < r2:
			continue
		var t := 0.0 if len2 < 0.0001 else clampf(((c.x - a.x) * d.x + (c.z - a.z) * d.z) / len2, 0.0, 1.0)
		if _d2(a + d * t, c) < r2 and t < best_t:
			best_t = t
			best = i
	return best


## p moved to the edge of any inflated circle that contains it.
static func push_out(p: Vector3, obs: Array, margin: float) -> Vector3:
	for o: Array in obs:
		var c: Vector3 = o[0]
		var r: float = o[1] + margin
		var v := Vector3(p.x - c.x, 0.0, p.z - c.z)
		if v.length_squared() < r * r:
			p = c + (v.normalized() if v.length_squared() > 0.0001 else Vector3.RIGHT) * r
	return p


## Waypoint around obstacle `o` for the segment a → b: the crossing of the tangent lines from
## a and b, on the side with the shorter path that is not inside another circle.
static func detour(a: Vector3, b: Vector3, o: Array, obs: Array, margin: float) -> Vector3:
	var c: Vector3 = o[0]
	var r: float = (float(o[1]) + margin) * TANGENT_SLACK
	var best := Vector3.INF
	var best_len := INF
	var best_free := false
	for s: float in [1.0, -1.0]:
		var w := _tangent_cross(a, b, c, r, s)
		var free := true
		for k: Array in obs:
			if k != o and _d2(w, k[0]) < pow(float(k[1]) + margin, 2.0):
				free = false
				break
		var l := a.distance_to(w) + w.distance_to(b)
		if (free and not best_free) or (free == best_free and l < best_len):
			best = w
			best_len = l
			best_free = free
	return best


## Path a → b around the obstacles: waypoints after a, last = b.
static func plan(a: Vector3, b: Vector3, obs: Array, margin: float, depth: int) -> PackedVector3Array:
	var i := first_block(a, b, obs, margin)
	if i < 0 or depth <= 0:
		return PackedVector3Array([b])
	var w := detour(a, b, obs[i], obs, margin)
	var out := plan(a, w, obs, margin, depth - 1)
	out.append_array(plan(w, b, obs, margin, depth - 1))
	return out


static func _tangent_cross(a: Vector3, b: Vector3, c: Vector3, r: float, s: float) -> Vector3:
	var ua := c - a
	var ub := c - b
	var da := ua.length()
	var db := ub.length()
	var fwd := (b - a).normalized()
	var side := Vector3(-fwd.z, 0.0, fwd.x) * s   # perpendicular of a → b on side s
	# Tangent from a turns away from c by asin(r / d) toward side s; from b the mirror turn.
	# (rotated(UP, +θ) turns a direction toward -side for s = +1.)
	var ta := ua.normalized().rotated(Vector3.UP, -s * asin(clampf(r / da, -1.0, 1.0)))
	var tb := ub.normalized().rotated(Vector3.UP, s * asin(clampf(r / db, -1.0, 1.0)))
	var den := ta.x * tb.z - ta.z * tb.x
	if absf(den) > 0.0001:
		var e := b - a
		var la := (e.x * tb.z - e.z * tb.x) / den
		var lb := (e.x * ta.z - e.z * ta.x) / den
		if la > 0.0 and lb > 0.0:
			return a + ta * la
	return c + side * r * sqrt(2.0)   # tangents do not cross in front of both ends


static func _d2(p: Vector3, q: Vector3) -> float:
	return (p.x - q.x) * (p.x - q.x) + (p.z - q.z) * (p.z - q.z)
