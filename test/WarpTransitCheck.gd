extends Node

## Q4 check (system-warp_transition.md §6, §10): WarpTransit flip-and-burn kinematics.
## sqrt travel time, flip at T/2, retarget before and after the flip, going back, speed
## continuity at every retarget, dict round trip. Prints [WarpTransitCheck] lines and quits.
## Headless: Godot --headless --path . res://test/WarpTransitCheck.tscn

var _fail := 0


func _ready() -> void:
	var cfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	var au := cfg.map_units_per_au
	_eq("T(1 AU)", WarpTransit.travel_time(au, cfg), cfg.sec_per_au)
	_eq("T(4 AU)", WarpTransit.travel_time(4.0 * au, cfg), 2.0 * cfg.sec_per_au)
	_eq("T(0.01 AU) = min", WarpTransit.travel_time(0.01 * au, cfg), cfg.min_travel_sec)

	var a := Vector3.ZERO
	var b := Vector3(au, 0.0, 0.0)
	var c := Vector3(0.0, 0.0, au)
	var w := WarpTransit.create(a, b, cfg)
	var T := w.end_time()
	_eq("burn T", T, cfg.sec_per_au)
	_eq("flip point = midpoint", w.flip_point().x, au * 0.5)
	_check("not flipped just before T/2", not w.sample(T * 0.5 - 0.01).decelerating)
	_check("flipped just after T/2", w.sample(T * 0.5 + 0.01).decelerating)
	_eq("peak speed at flip = 2d/T", w.sample(T * 0.5).speed, 2.0 * au / T)
	_eq("arrive at destination", w.sample(T).pos.distance_to(b), 0.0)
	_eq("speed 0 at arrival", w.sample(T).speed, 0.0)

	# Retarget before the flip (T/4): brake d/8 more, stop at d/4, then burn to c.
	var r := WarpTransit.create(a, b, cfg)
	_continuity("before flip", r, T * 0.25, &"c", c, cfg)
	_eq("pre-flip stop point x = d/4", (r.legs[1].p0 as Vector3).x + _stop_dist(r.legs[1]), au * 0.25)
	_check("pre-flip brake decelerates", r.sample(T * 0.25 + 0.01).decelerating)
	_eq("pre-flip brake time T/4", float(r.legs[1].dur), T * 0.25)
	_eq("pre-flip arrives at c", r.sample(r.end_time()).pos.distance_to(c), 0.0)
	_eq("pre-flip new burn time", float(r.legs[2].dur),
		WarpTransit.travel_time(Vector3(au * 0.25, 0, 0).distance_to(c), cfg))

	# Retarget after the flip (3T/4): keeps braking, stops at b at T, then burns to c.
	var q := WarpTransit.create(a, b, cfg)
	_continuity("after flip", q, T * 0.75, &"c", c, cfg)
	_eq("post-flip stop at b", q.legs[2].p0.distance_to(b), 0.0)
	_eq("post-flip stop time = T", float(q.legs[2].t0), T)

	# Going back: retarget to the origin.
	var g := WarpTransit.create(a, b, cfg)
	_continuity("going back", g, T * 0.4, &"a", a, cfg)
	_eq("going back arrives at origin", g.sample(g.end_time()).pos.distance_to(a), 0.0)
	# Second retarget while braking keeps the brake.
	_continuity("retarget while braking", g, T * 0.45, &"c", c, cfg)
	_eq("brake kept", float(g.legs[1].dur) > 0.0 and g.legs.size() == 3, 1.0)
	_eq("then arrives at c", g.sample(g.end_time()).pos.distance_to(c), 0.0)

	var rt := WarpTransit.from_dict(r.to_dict())
	_eq("dict round trip end", rt.end_time(), r.end_time())
	_eq("dict round trip pos", rt.sample(3.0).pos.distance_to(r.sample(3.0).pos), 0.0)

	print("[WarpTransitCheck] %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _stop_dist(l: Dictionary) -> float:
	return float(l.v0) * float(l.v0) / (2.0 * float(l.a))


## Retarget at t and check that position and speed do not jump.
func _continuity(label: String, w: WarpTransit, t: float, id: StringName, to: Vector3, cfg: WarpConfig) -> void:
	var before := w.sample(t - 0.001)
	w.retarget(t, id, to, cfg)
	var after := w.sample(t + 0.001)
	var tol := float(w.legs[-2].a) * 0.002 + 0.5   # normal change in 2 ms; legs[-2] holds t
	_eq(label + " pos continuous", (before.pos + before.vel * 0.002).distance_to(after.pos), 0.0, 0.5)
	_eq(label + " speed continuous", absf(float(before.speed) - float(after.speed)), 0.0, tol)
	_eq(label + " velocity direction kept", (before.vel as Vector3).distance_to(after.vel), 0.0, tol)


func _check(label: String, ok: bool) -> void:
	_eq(label, 1.0 if ok else 0.0, 1.0)


func _eq(label: String, got: float, want: float, tol: float = 0.01) -> void:
	var ok := absf(got - want) <= tol
	if not ok:
		_fail += 1
	print("[WarpTransitCheck] %s %s: %.3f (want %.3f)" % ["ok  " if ok else "FAIL", label, got, want])
