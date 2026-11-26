extends Node3D

## P7 budget run (system-locations.md §7, system-netcode.md §9). Run the SAME scene in
## every process (RPC node paths must match):
##   server:  `--headless res://test/StressTest.tscn -- --server` (dedicated), or `-- --host`
##   client:  `res://test/StressTest.tscn -- --join 127.0.0.1 --bot [--quit-after-sec N]`
## The server fills location A (the starting arrival) to `ships` AI ships (two sides
## ordered to attack each other) and `entities` physics entities (asteroids), centred on
## the entry point where joining players appear. Test-only: AI hull x hull_boost and
## asteroid hull 1e9 so the counts stay at the budget; dead ships are replaced.
## Every report_sec each side prints one line ([SRV] / [CLI]) with ms per physics frame.

const _HST := preload("res://test/HostedSessionTest.gd")

@export var ships := 250
@export var entities := 1000
@export var battle_radius := 3000.0
@export var field_radius := 8000.0
@export var hull_boost := 50.0
@export var report_sec := 5.0
@export var reengage_sec := 2.0

var _inst: LocationInstance
var _lm: LocationManager
var _sides: Array = [[], []]       # Ship arrays per side
var _t0 := -1.0
var _quit_after := -1.0
var _report_t := 0.0
var _reengage_t := 0.0
var _replaced := 0

# Frame probes (usec timestamps) and per-window sums.
var _p0 := 0
var _p1 := 0
var _step_open := false
var _sum := { "phys_scripts": 0.0, "step": 0.0, "idle_scripts": 0.0 }
var _frames := 0
var _idle_frames := 0
var _i0 := 0
var _totals0: Dictionary = {}
var _win_start := 0

const METRICS := ["AIController.state_updates", "Physics.thruster_allocation", "Weapons.update",
	"ProjectileManager.dumb_update", "ProjectileManager.collision_checks",
	"ProjectileManager.guided_update", "HitDetection.component_resolve", "Net.snapshot_build",
	"Net.apply_commands", "Net.snapshot_apply"]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--quit-after-sec")
	_quit_after = float(args[i + 1]) if i >= 0 and i + 1 < args.size() else -1.0
	for spec in [[-1000000, true, &"p0"], [1000000, true, &"p1"], [-1000000, false, &"i0"], [1000000, false, &"i1"]]:
		var p := Probe.new()
		p.test = self
		p.tag = spec[2]
		p.physics = spec[1]
		if spec[1]:
			p.process_physics_priority = spec[0]
		else:
			p.process_priority = spec[0]
		add_child(p)
	if not Session.is_client() and Session.mode == Session.Mode.OFFLINE:
		Session.host()
	if not Session.is_client():
		_setup_server.call_deferred()
		GameEventBus.peer_joined.connect(func(p: int) -> void: print("[SRV] peer %d joined at %.1f s" % [p, _now()]))
		GameEventBus.peer_left.connect(func(p: int) -> void: print("[SRV] peer %d left" % p))
	if Session.is_client() and args.has("--bot"):
		var bot = _HST.Bot.new()
		bot.name = "Bot"
		bot.test = self
		add_child(bot)
	_win_start = Time.get_ticks_usec()
	print("[%s] stress test, args %s" % [_tag(), args])


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _tag() -> String:
	return "CLI" if Session.is_client() else "SRV"


# ─── Bot interface (HostedSessionTest.Bot) ────────────────────────────────────

func since() -> float:
	return _now() - _t0 if _t0 >= 0.0 else -1.0


func _log(line: String) -> void:
	print(line)


func shot(_label: String) -> void:
	pass


# ─── Server: fill the location ────────────────────────────────────────────────

func _setup_server() -> void:
	_lm = get_node("Main/LocationManager") as LocationManager
	_inst = _lm._activate(LocationDirectory.arrival_of(_lm._start_system))
	_inst.set_state(LocationInstance.State.ACTIVE)   # simulated with or without players
	var center: Vector3 = _inst.definition.entry_points[0]["position"]
	_inst.bus.ship_destroyed.connect(_on_destroyed)
	var t := Time.get_ticks_msec()
	for s: Ship in _inst.registry.query(&"ship"):
		if not s.is_player:
			_adopt(s, 1 if s.is_in_group("enemies") else 0)
	var have := _inst.registry.query(&"ship").size()
	for k in maxi(ships - have, 0):
		_spawn_ai(k % 2, center)
	var n := _inst.registry.query(&"ship").size() + _inst.registry.query(&"asteroid").size()
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	var tiers := ["small", "medium", "large"]
	for k in maxi(entities - n, 0):
		var a := randf() * TAU
		var p := center + Vector3(cos(a), 0.0, sin(a)) * lerpf(battle_radius, field_radius, sqrt(randf()))
		var ast := LocationSpawner.spawn_asteroid(_inst, p, tiers[k % 3], world_cfg)
		ast.hull_hp = 1.0e9
		ast.hull_max = 1.0e9
	print("[SRV] filled %s: ships=%d asteroids=%d in %d ms" % [_inst.definition.id,
		_inst.registry.query(&"ship").size(), _inst.registry.query(&"asteroid").size(), Time.get_ticks_msec() - t])
	_t0 = _now()


func _spawn_ai(side: int, center: Vector3) -> void:
	var a := randf() * TAU
	var off := Vector3(cos(a), 0.0, sin(a)) * battle_radius * sqrt(randf())
	off.x += battle_radius * (0.5 if side == 0 else -0.5)
	var s := _lm._factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", center + off,
		"militia" if side == 0 else "pirate", false, {}, "default", _inst) as Ship
	if s != null:
		_adopt(s, side)


func _adopt(s: Ship, side: int) -> void:
	if side == 1:
		s.add_to_group("enemies")
	s.hull_max *= hull_boost   # stats are set before the (deferred) add_child; _ready keeps them
	s.hull_hp = s.hull_max
	_sides[side].append(s)


func _on_destroyed(ship: Node, _p: Vector3, _f: String) -> void:
	for side in 2:
		if ship in _sides[side]:
			_sides[side].erase(ship)
			_replaced += 1
			_spawn_ai.call_deferred(side, _inst.definition.entry_points[0]["position"])


## Idle AI ships get an attack order on a random ship of the other side, batched per
## target (every AIController filters the id list, so one emit per target).
func _reengage() -> void:
	var by_target: Dictionary = {}
	for side in 2:
		var foes: Array = _sides[1 - side].filter(func(x: Ship) -> bool: return is_instance_valid(x))
		if foes.is_empty():
			continue
		for s: Ship in _sides[side]:
			if not is_instance_valid(s):
				continue
			var ai := s.get_node_or_null("AIController") as AIController
			if ai == null or ai._current_state == AIController.State.TACTICAL_ATTACK:
				continue
			var f: Ship = foes[(s.net_id * 7) % foes.size()]
			by_target.get_or_add(f.net_id, []).append(s.net_id)
	for tid in by_target:
		_inst.bus.request_tactical_attack.emit(by_target[tid], tid, "replace")


# ─── Probes and report ────────────────────────────────────────────────────────

func probe(tag: StringName) -> void:
	var now := Time.get_ticks_usec()
	match tag:
		&"p0":
			if _step_open:
				_sum["step"] += (now - _p1) / 1000.0
			_p0 = now
		&"p1":
			_p1 = now
			_sum["phys_scripts"] += (now - _p0) / 1000.0
			_frames += 1
			_step_open = true
		&"i0":
			if _step_open:
				_sum["step"] += (now - _p1) / 1000.0
				_step_open = false
			_i0 = now
		&"i1":
			_sum["idle_scripts"] += (now - _i0) / 1000.0
			_idle_frames += 1


func _process(delta: float) -> void:
	if Session.is_client() and _t0 < 0.0 and PlayerState.get_active_ship() != null:
		_t0 = _now()
		print("[CLI] own ship %d received" % PlayerState.get_active_ship().net_id)
	if _quit_after > 0.0 and since() > _quit_after:
		print("[%s] quit after %.0f s" % [_tag(), _quit_after])
		get_tree().quit()
		_quit_after = -1.0
	if _inst != null:
		_reengage_t += delta
		if _reengage_t >= reengage_sec:
			_reengage_t = 0.0
			_reengage()
	_report_t += delta
	if _report_t >= report_sec:
		_report_t = 0.0
		_report()


func _report() -> void:
	var pm := PerformanceMonitor
	var secs := (Time.get_ticks_usec() - _win_start) / 1.0e6
	var f := maxi(_frames, 1)
	var parts: Array = []
	for m in METRICS:
		var tot := pm.get_total_ms(m)
		var d := tot - float(_totals0.get(m, 0.0))
		_totals0[m] = tot
		if d > 0.0:
			parts.append("%s=%.2f" % [m.get_slice(".", 1) if m.begins_with("Net") or m.begins_with("Proj") else m.get_slice(".", 0), d / f])
	var phys: float = _sum["phys_scripts"] / f
	var step: float = _sum["step"] / f
	var reg := EntityRegistry.of(self) if Session.is_client() else (_inst.registry if _inst else null)
	var nships := reg.query(&"ship").size() if reg else 0
	var nast := reg.query(&"asteroid").size() if reg else 0
	print("[%s] t=%.0f ships=%d asteroids=%d peers=%d | physics_hz=%.1f fps=%.0f | frame_ms=%.2f (scripts=%.2f step=%.2f) idle_ms=%.2f | per-frame: %s" % [
		_tag(), since(), nships, nast, pm.get_count("Net.peer_count"), _frames / secs,
		Engine.get_frames_per_second(), phys + step, phys, step,
		_sum["idle_scripts"] / maxi(_idle_frames, 1), " ".join(parts)])
	print("[%s] net out=%d B/s in=%d B/s snapshot=%d B rtt=%d ms dumb=%d guided=%d replaced=%d" % [
		_tag(), pm.get_count("Net.bytes_out_per_sec"), pm.get_count("Net.bytes_in_per_sec"),
		pm.get_count("Net.snapshot_bytes"), pm.get_count("Net.rtt_ms"),
		pm.get_count("ProjectileManager.dumb_active_count"),
		pm.get_count("ProjectileManager.guided_active_count"), _replaced])
	for k in _sum:
		_sum[k] = 0.0
	_frames = 0
	_idle_frames = 0
	_win_start = Time.get_ticks_usec()


class Probe extends Node:
	var test: Node
	var tag: StringName
	var physics: bool

	func _ready() -> void:   # after NOTIFICATION_READY turned both callbacks on
		set_process(not physics)
		set_physics_process(physics)

	func _physics_process(_d: float) -> void:
		test.probe(tag)

	func _process(_d: float) -> void:
		test.probe(tag)
