extends Node3D

## P6 exit run (system-netcode.md §12). Run the SAME scene in both processes:
##   host:   run in the editor (hosts automatically), or `-- --host`
##   client: `-- --join 127.0.0.1 --bot [--sim-latency 150 --sim-jitter 10 --sim-loss 1]
##            [--shots <dir>] [--quit-after-sec N]`
## Timeline (seconds after the first peer joins):
##   0             both players at sol_start/arrival with `enemies` pirates → fight together
##   host_warp_at  the host's bot warps to location B (pirates are added there on arrival);
##                 the host now simulates A (client + pirates) and B (host + pirates)
##   + client_warp_after  the client's bot warps to B and sees the host's battle
## Both bots fly at the nearest enemy and fire. Lines: [HST] (host), [CLI] (client).
## Dedicated server (P7): `--headless res://test/HostedSessionTest.tscn -- --server` hosts
## with no own player; up to max_peers client bots join, each gets `enemies` pirates in A
## and again when it arrives in B.
## Test-only server tweaks: no warp combat lock, warp charge not interrupted by damage,
## player hull x hull_boost, test pirates without shields and with a hull-sized
## collision box, short disconnect grace.

@export var enemies := 3
@export var host_warp_at := 45.0
@export var client_warp_after := 30.0
## Q5: seconds after the client's warp at which the host jumps to the nearest reachable system
## (the client, in the same location, must see the fold charge glow; 0 = no jump).
@export var host_jump_after := 20.0
@export var hull_boost := 20.0
@export var grace_sec := 10.0
@export var report_sec := 2.0
@export var pirate_box := Vector3(14.0, 4.0, 18.0)

var _b_id: StringName
var _t0 := -1.0            # first peer joined (host) / own ship received (client)
var _report_t := 0.0
var _bot: Bot = null
var _shots := ""
var _shot_n := 0
var _quit_after := -1.0
# Host counters
var _last_attacker: Dictionary = {}    # victim id → attacker owner peer
var _kills: Dictionary = {}            # owner peer → kills
var _hits: Dictionary = {}             # owner peer → damage events dealt
var _b_seeded := false
var _seeded: Dictionary = {}   # dedicated: "peer@location" → true
var _impacts: Dictionary = {}   # owner peer → projectile impacts on AI ships
# Client counters
var _ev: Dictionary = {}               # event name → count
var _fire_seen := 0
var _hooked_bus: LocationEventBus = null
var _transits: Dictionary = {}         # Q4: lead net_id → WarpTransit seen on this side


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--shots")
	_shots = args[i + 1] if i >= 0 and i + 1 < args.size() else ""
	i = args.find("--quit-after-sec")
	_quit_after = float(args[i + 1]) if i >= 0 and i + 1 < args.size() else -1.0
	var locs := LocationDirectory.get_system(&"sol_start")
	for d in locs:
		if d.kind != &"arrival":
			_b_id = d.id
			break
	if Session.mode == Session.Mode.OFFLINE:
		Session.host()
	# Q4: every peer sees every in-system transit (system map markers).
	GameEventBus.warp_transit_changed.connect(_on_transit)
	GameEventBus.warp_transit_ended.connect(func(id: int) -> void:
		_transits.erase(id)
		_log("[%s] transit of %d ended" % [_tag(), id]))
	var bot_plan: Array = []
	if Session.is_client():
		for sig in [&"ship_destroyed", &"projectile_hit", &"weapon_fired", &"ship_spawned", &"effect_requested"]:
			GameEventBus.connect(sig, func(..._a: Array) -> void: _ev[sig] = int(_ev.get(sig, 0)) + 1)
		GameEventBus.warp_charge_started.connect(_on_remote_charge)
		if args.has("--bot"):
			bot_plan = [[host_warp_at + client_warp_after, _b_id]]
	else:
		Session.net.disconnect_grace_sec = grace_sec
		GameEventBus.instance_bus_ready.connect(_on_bus)
		GameEventBus.peer_joined.connect(func(p: int) -> void:
			if _t0 < 0.0:
				_t0 = _now()
			_log("[HST] peer %d joined at %.1f s" % [p, _now()]))
		GameEventBus.peer_left.connect(func(p: int) -> void: _log("[HST] peer %d left" % p))
		if not Session.dedicated:
			bot_plan = [[host_warp_at, _b_id]]
			if host_jump_after > 0.0:
				bot_plan.append([host_warp_at + client_warp_after + host_jump_after, &"<jump>"])
		_tweak_server.call_deferred()
	if not bot_plan.is_empty():
		_bot = Bot.new()
		_bot.name = "Bot"
		_bot.plan = bot_plan
		_bot.test = self
		add_child(_bot)
	_log("[%s] location B = %s, args %s" % [_tag(), _b_id, args])


## Print and append to user://hosted_session_<tag>.log (the editor's log ring is short).
func _log(line: String) -> void:
	print(line)
	var path := "user://hosted_session_%s.log" % _tag().to_lower()
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line("%d %s" % [Time.get_ticks_msec(), line])


func _on_transit(d: Dictionary) -> void:
	var w := WarpTransit.from_dict(d)
	var mine := w.owner_peer == Session.local_peer
	_transits[w.net_id] = w
	_log("[%s] transit seen: %s fleet (peer %d, %d ships) %s → %s, arrive in %.2f s" % [_tag(),
		"OWN" if mine else "OTHER", w.owner_peer, w.ships.size(), w.from_id, w.to_id, w.end_time() - w.now()])
	if not mine and Session.is_client():
		# Show the marker on this client's system map (screenshot with --shots).
		await get_tree().create_timer(1.5).timeout
		_toggle_map()
		await get_tree().create_timer(0.5).timeout
		shot("host_transit_on_map")
		_toggle_map()


func _toggle_map() -> void:
	var ev := InputEventAction.new()
	ev.action = &"toggle_system_map"
	ev.pressed = true
	Input.parse_input_event(ev)


func _tag() -> String:
	return "CLI" if Session.is_client() else "HST"


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Seconds since the session started for this side (-1 before).
func since() -> float:
	return _now() - _t0 if _t0 >= 0.0 else -1.0


func _tweak_server() -> void:
	var lm := get_node("Main/LocationManager") as LocationManager
	lm._warp_cfg.combat_lock_sec = 0.0
	lm._warp_cfg.interrupt_damage = 1.0e9


# ─── Host: server side ────────────────────────────────────────────────────────

func _on_bus(bus: Node) -> void:
	var b := bus as LocationEventBus
	b.ship_spawned.connect(func(ship: Node) -> void: _on_spawned(b, ship))
	b.projectile_impact.connect(func(_p: Vector3, _w: String, owner_id: int, target: Node) -> void:
		var peer := _peer_of(b.registry.get_entity(owner_id))
		if peer != 0 and target is Ship and not (target as Ship).is_player:
			_impacts[peer] = int(_impacts.get(peer, 0)) + 1)
	b.ship_damaged.connect(func(victim: Node, attacker: Node, _amt: float) -> void:
		var peer := _peer_of(attacker)
		if peer != 0:
			_hits[peer] = int(_hits.get(peer, 0)) + 1
			_last_attacker[EntityRegistry.id_of(victim)] = peer)
	b.ship_destroyed.connect(func(ship: Node, _p: Vector3, _f: String) -> void:
		var peer := int(_last_attacker.get(EntityRegistry.id_of(ship), 0))
		if peer != 0:
			_kills[peer] = int(_kills.get(peer, 0)) + 1
			_log("[HST] peer %d destroyed ship %d" % [peer, EntityRegistry.id_of(ship)]))


func _peer_of(n: Node) -> int:
	if n == null or not is_instance_valid(n) or not (n is Ship):
		return 0
	var s := n as Ship
	return s.owner_peer if s.owner_peer != 0 else (Session.local_peer if s.is_player else 0)


func _on_spawned(bus: LocationEventBus, ship: Node) -> void:
	var s := ship as Ship
	if s == null or not s.is_player:
		return
	s.hull_max *= hull_boost
	s.hull_hp = s.hull_max
	var inst := bus.get_parent() as LocationInstance
	if inst == null:
		return
	var here := inst.definition.id
	if Session.dedicated:
		var key := "%d@%s" % [s.owner_peer, here]
		if not _seeded.has(key):
			_seeded[key] = true
			_spawn_pirates(inst, s.position)
		return
	if s.owner_peer == Session.local_peer and (here != _b_id or not _b_seeded):
		if here == _b_id:
			_b_seeded = true
		_spawn_pirates(inst, s.position)


func _spawn_pirates(inst: LocationInstance, near: Vector3) -> void:
	var lm := get_node("Main/LocationManager") as LocationManager
	for k in enemies:
		var a := TAU * float(k) / float(enemies)
		var p := near + Vector3(cos(a), 0.0, sin(a)) * 1500.0
		var e := lm._factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", p, "pirate",
			false, {}, "default", inst)
		if e:
			e.add_to_group("enemies")
			(e as Ship).shield_max = 0.0   # test: no shields, so kills happen in the run
			(e as Ship).shield_hp = 0.0
			# The axum craft has only the Ship.tscn placeholder box (2 x 1 x 4 m) as its
			# collider (no -colonly mesh): give test pirates a hull-sized box so fixed guns hit.
			var col := e.get_node_or_null("CollisionShape3D") as CollisionShape3D
			if col and col.shape is BoxShape3D:
				col.shape = col.shape.duplicate()
				(col.shape as BoxShape3D).size = pirate_box
	_log("[HST] %d pirates spawned in %s" % [enemies, inst.definition.id])


func _report_host() -> void:
	var lm := get_node("Main/LocationManager") as LocationManager
	var parts: Array = []
	for id in lm._instances:
		var inst: LocationInstance = lm._instances[id]
		var ships: Array = []
		for s: Ship in inst.registry.query(&"ship"):
			ships.append("%d%s@(%.0f,%.0f)hp%.0f%%" % [s.net_id,
				"P%d" % _peer_of(s) if _peer_of(s) != 0 else "", s.position.x, s.position.z,
				100.0 * s.hull_hp / maxf(s.hull_max, 1.0)])
		parts.append("%s[%s] %s" % [id, "ACTIVE" if inst.state == LocationInstance.State.ACTIVE else "SLEEP",
			" ".join(ships)])
	var pm := PerformanceMonitor
	_log("[HST] t=%.1f peers=%d shown=%s | %s" % [since(), pm.get_count("Net.peer_count"),
		lm._shown.definition.id if lm._shown else "-", " || ".join(parts)])
	_log("[HST] net out=%d B/s in=%d B/s snapshot=%d B active=%d sleeping=%d impacts_on_ai=%s hull_hits=%s kills=%s" % [
		pm.get_count("Net.bytes_out_per_sec"), pm.get_count("Net.bytes_in_per_sec"),
		pm.get_count("Net.snapshot_bytes"), pm.get_count("LocationManager.active_instances"),
		pm.get_count("LocationManager.sleeping_instances"), _impacts, _hits, _kills])
	# Q7: the client's ship as the server sees it (compare with the client's [CLI] replica line).
	for rec: PlayerRecord in Session.records.values():
		var cs := rec.controlled_ship() as Ship
		if cs != null and not Session.is_local(rec.peer_id):
			var heat: Array = []
			var yaws: Array = []
			for hp: HardpointComponent in cs.get_hardpoints():
				heat.append("%.0f%%" % (100.0 * hp.heat_current / maxf(hp.heat_capacity, 0.001)))
				if hp.turns():
					yaws.append("%.0f" % rad_to_deg(hp.aim_yaw))
			_log("[HST] peer %d ship %d speed=%.1f m/s heat=%s turret_yaw_deg=%s" % [rec.peer_id,
				cs.net_id, cs.linear_velocity.length(), heat, yaws])


# ─── Client ───────────────────────────────────────────────────────────────────

func _report_client() -> void:
	var reg := EntityRegistry.of(self)
	var ships: Array = []
	for s: Ship in reg.query(&"ship"):
		ships.append("%d%s@(%.0f,%.0f)hp%.0f%%" % [s.net_id, "P%d" % s.owner_peer if s.owner_peer else "",
			s.position.x, s.position.z, 100.0 * s.hull_hp / maxf(s.hull_max, 1.0)])
	var me := PlayerState.get_active_ship()
	var pm := PerformanceMonitor
	var lm := get_node("Main/LocationManager") as LocationManager
	_log("[CLI] t=%.1f shown=%s own=%d ships=%d asteroids=%d | %s" % [since(),
		lm._shown.definition.id if lm._shown else "-", EntityRegistry.id_of(me),
		ships.size(), reg.query(&"asteroid").size(), " ".join(ships)])
	_log("[CLI] net rtt=%d ms in=%d B/s out=%d B/s apply=%.2f ms fire_events=%d events=%s" % [
		pm.get_count("Net.rtt_ms"), pm.get_count("Net.bytes_in_per_sec"),
		pm.get_count("Net.bytes_out_per_sec"), pm.get_avg_ms("Net.snapshot_apply"),
		_fire_seen, _ev])
	# Q7: replica speed, own heat, turret yaw (all replicas), muzzle flashes played here.
	if me is Ship:
		var heat: Array = []
		for hp: HardpointComponent in me.get_hardpoints():
			heat.append("%.0f%%" % (100.0 * hp.heat_current / maxf(hp.heat_capacity, 0.001)))
		var yaws: Array = []
		for s: Ship in reg.query(&"ship"):
			for hp: HardpointComponent in s.get_hardpoints():
				if hp.turns() and absf(hp.aim_yaw) > 0.001:
					yaws.append("%d:%.0f" % [s.net_id, rad_to_deg(hp.aim_yaw)])
		_log("[CLI] replica speed=%.1f m/s heat=%s turret_yaw_deg=%s flashes=%d" % [
			me.get_display_velocity().length(), heat, yaws.slice(0, 8), MuzzleFlashPlayer.plays])


func _hook_client_bus() -> void:
	var scene := get_tree().current_scene
	var b: LocationEventBus = scene.get_meta(LocationEventBus.META) if scene.has_meta(LocationEventBus.META) else null
	if b == _hooked_bus or b == null:
		return
	_hooked_bus = b
	for sig in SnapshotServer.FIRE:
		b.connect(sig, func(..._a: Array) -> void: _fire_seen += 1)


func shot(label: String) -> void:
	if _shots == "" or DisplayServer.get_name() == "headless":
		return
	_shot_n += 1
	var img := get_viewport().get_texture().get_image()
	var path := "%s/client_%02d_%s.png" % [_shots, _shot_n, label]
	img.save_png(path)
	_log("[CLI] screenshot %s" % path)


func _process(delta: float) -> void:
	if Session.is_client():
		_hook_client_bus()
		if _t0 < 0.0 and PlayerState.get_active_ship() != null:
			_t0 = _now()
			_log("[CLI] own ship %d received" % PlayerState.get_active_ship().net_id)
	if _quit_after > 0.0 and since() > _quit_after:
		_log("[%s] quit after %.0f s" % [_tag(), _quit_after])
		get_tree().quit()
		_quit_after = -1.0
	_report_t += delta
	if _report_t < report_sec:
		return
	_report_t = 0.0
	for w: WarpTransit in _transits.values():
		var st := w.sample(w.now())
		_log("[%s] transit %d (peer %d) at map (%.0f, %.0f) speed %.0f %s, eta %.1f s" % [_tag(), w.net_id,
			w.owner_peer, st.pos.x, st.pos.z, st.speed, "braking" if st.decelerating else "accelerating",
			maxf(0.0, w.end_time() - w.now())])
	if Session.is_client():
		_report_client()
	elif Session.mode == Session.Mode.HOST:
		_report_host()


## Q5 (client): another player's fold charge in this location shows the glow here too.
func _on_remote_charge(ship: Node, charge_time: float, jump: bool) -> void:
	if ship == PlayerState.get_active_ship() or not jump:
		return
	_log("[CLI] fold charge seen on ship %d (owner peer %d), %.2f s" % [EntityRegistry.id_of(ship), ship.get("owner_peer"), charge_time])
	await get_tree().create_timer(charge_time * 0.8).timeout
	var parts := 0
	var glowing := 0
	for s in EntityRegistry.of(self).query(&"ship"):
		var n := 0
		for c in s.get_children():
			if c is OmniLight3D:
				n += 1
		parts += n
		glowing += 1 if n > 0 else 0
	_log("[CLI] %s fold glow on %d ships here (lights %d)" % ["ok  " if glowing > 0 else "FAIL", glowing, parts])
	shot("fold_charge")


## Q5: the nearest reachable system's arrival location.
static func jump_target() -> StringName:
	var here: SFStarRecord = StarField.current_system
	var best: SFStarRecord = null
	for st: SFStarRecord in StarField.get_destinations():
		var d := here.galaxy_position.distance_to(st.galaxy_position)
		if st.system_id != here.system_id and d <= st.warp_range \
				and (best == null or d < here.galaxy_position.distance_to(best.galaxy_position)):
			best = st
	return LocationDirectory.arrival_of(best.system_id) if best else &""


# ─── Scripted pilot (client side; also drives the host's own ship) ─────────────

class Bot extends Node:
	var plan: Array = []        # [[seconds since start, location id]]
	var test: Node = null
	var _sender: CommandSender
	var _tick := 0
	var _shot_fight := false
	var _prev: Dictionary = {}   # net_id → [position, msec] for a lead estimate

	func _ready() -> void:
		process_physics_priority = -20
		_sender = CommandSender.new()
		add_child(_sender)
		for im in get_tree().root.find_children("*", "InputManager", true, false):
			im.set_physics_process(false)   # the bot builds the commands

	func _physics_process(_delta: float) -> void:
		var ship := PlayerState.get_active_ship() as Node3D
		var t: float = test.since()
		if ship == null or t < 0.0:
			return
		if not plan.is_empty() and t >= float(plan[0][0]):
			var to: StringName = plan[0][1]
			plan.pop_front()
			if to == &"<jump>":
				to = test.jump_target()
			test._log("[%s] bot requests warp to %s" % [test._tag(), to])
			test.shot("before_warp")
			_shot_fight = false
			GameEventBus.request_warp.emit(to)
		var target: Node3D = null
		var best := 8000.0
		for s: Node3D in EntityRegistry.of(self).query(&"ship"):
			var d := s.global_position.distance_to(ship.global_position)
			if s.is_in_group("enemies") and d < best:
				best = d
				target = s
		var cmd := ShipCommand.new()
		_tick += 1
		cmd.tick = _tick
		cmd.pilot = true
		if target == null:
			cmd.aim_point = ship.global_position - ship.global_transform.basis.z * 100.0
		else:
			cmd.aim_point = target.global_position + _velocity(target) * best / _muzzle_speed(ship)
			cmd.thrust = 1.0 if best > 250.0 else (-0.5 if best < 120.0 else 0.0)
			# Circle the target on opposite sides so the two players do not stack.
			cmd.strafe = 0.4 if Session.is_client() else -0.4
			var fwd := -ship.global_transform.basis.z
			var to := (cmd.aim_point - ship.global_position).normalized()
			cmd.fire_mask = 3 if best < 450.0 and fwd.dot(to) > 0.99 else 0
			if cmd.fire_mask != 0 and not _shot_fight:
				_shot_fight = true
				test.shot.call_deferred("fight")
		cmd.aim_point.y = 0.0
		_sender.send(cmd)

	## From position changes, so it also works on replicas (frozen bodies).
	func _velocity(n: Node3D) -> Vector3:
		var id := EntityRegistry.id_of(n)
		var now := Time.get_ticks_msec()
		var v := Vector3.ZERO
		var p: Array = _prev.get(id, [])
		if not p.is_empty() and now > int(p[1]):
			v = (n.global_position - (p[0] as Vector3)) / ((now - int(p[1])) / 1000.0)
		if p.is_empty() or now - int(p[1]) > 100:
			_prev[id] = [n.global_position, now]
		return v

	func _muzzle_speed(ship: Node) -> float:
		for w in ship.find_children("*", "WeaponComponent", true, false):
			if float(w.muzzle_speed) > 0.0:
				return float(w.muzzle_speed)
		return 1000.0
