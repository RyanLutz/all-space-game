extends Node

## P3 exit-criteria run (system-locations.md §13, system-warp_transition.md §10).
## Boots Main.tscn with a test-only LocationsConfig (small radius so the boundary
## is reached quickly), adds one escort wingman, then:
##   1. warps through three more locations of the starting system,
##   2. jumps to a reachable system's arrival location,
##   3. flies the player past radius (camera hold + edge arrow) and past
##      radius + lost_margin (ship lost).
## Q4: each in-system warp checks the sqrt travel time (transit start → arrival) and logs the
## flip moment; warp 2 retargets before the flip (to the arrival location), warp 3 retargets
## after the flip back to the location it left (going back).
## Q5: before the jump, a first jump charge is interrupted by damage (glow must stop); after the
## combat lock the jump runs and checks the distance-scaled charge, the fixed flash + dark pause,
## and the escort arriving in formation with the owner.
## F5: the damage interrupts use small hits (`small_hit` each, summed, §3): first an in-system warp
## is interrupted during the forming-up hold (charge full, wingman moved away so it is not in
## slot), then the first jump charge. Each time n - 1 hits keep the charge and hit n interrupts.
## At the end the push stops when the ship is lost, a summary (ok / FAIL counts) and DONE print,
## and the tree quits after `quit_delay_sec` (exit code 1 when a FAIL line printed).
## Pre-merge fixes: every warp logs the forming up (time, escorts in slot, lead aligned) and the
## escort offsets at departure vs after arrival (same warp slots); the camera zoom is checked
## after each cinematic: Pilot height kept (warps 1, jump), Tactical mode + height kept (warp 2).
## Every step prints a [LocationWarpTest] line; screenshots are taken by hand.

@export var test_radius: float = 6000.0
@export var test_lost_margin: float = 1500.0
@export var test_sleep_timeout_sec: float = 20.0
@export var wingman_offset: Vector3 = Vector3(120.0, 0.0, 120.0)
@export var step_delay_sec: float = 3.0
## Q5: fraction of the first jump charge at which the test damages the player (interrupt check).
@export var interrupt_at: float = 0.5
## F5: damage of one test hit (autocannon size) and the wingman offset that keeps it out of slot.
@export var small_hit: float = 8.0
@export var hold_wingman_offset: Vector3 = Vector3(0.0, 0.0, 1500.0)
@export var hold_wait_sec: float = 10.0
@export var fly_out_timeout_sec: float = 120.0
@export var quit_delay_sec: float = 4.0
## > 1: test-only slow motion of the fold visuals (charge and ring) for screenshots; 1 = data.
@export var test_fold_slowdown: float = 1.0
## Q4 retargets: fraction of the first burn at which the destination changes.
@export var retarget_before_flip: float = 0.25
@export var retarget_after_flip: float = 0.75
## > 0: test-only seconds per AU (longer trips for screenshots); 0 = data value.
@export var test_sec_per_au: float = 0.0

const _MAIN := preload("res://Main.tscn")

var _arrivals: int = 0
var _push_ship: Ship = null
var _push_dir := Vector3.ZERO
var _transit: WarpTransit = null      # own in-system transit (from warp_transit_changed)
var _transit_t0: int = 0
var _flipped := false
var _retarget: Array = []             # [fraction of the burn, location id] for the next warp
var _charge_t0: int = 0               # Q5 jump: warp_charge_started time
var _charge_sec: float = 0.0
var _fold_t0: int = 0                 # Q5 jump: warp_transition_started time
var _fold_sec: float = 0.0
var _ok_count: int = 0
var _fail_count: int = 0
var _forming_now := false
var _last_reject: String = ""
var _jump_target: SFStarRecord = null
var _wingman_offset_local := Vector3.ZERO
@export var push_speed: float = 600.0
## Zoom check: test zoom heights set before the warps (pilot, tactical).
@export var test_pilot_height: float = 420.0
@export var test_tactical_height: float = 3000.0
var _form_t0: int = 0
var _form_took: float = 0.0            # last forming up time (the departure waits for it)
var _depart_offsets: Dictionary = {}   # escort net_id → lead-local offset at the end of forming up
var _want_mode: String = ""
var _want_height: float = 0.0


var _last_fwd: float = 0.0   # active ship forward speed, last physics frame (departure burn check)


func _physics_process(_delta: float) -> void:
	var act := PlayerState.get_active_ship()
	if act != null:
		_last_fwd = act.linear_velocity.dot(-act.global_basis.z)
	if _push_ship != null and is_instance_valid(_push_ship):
		var d := Vector3(_push_ship.position.x, 0.0, _push_ship.position.z).length()
		# Slow in the outer zone so the camera hold and edge arrow can be inspected.
		_push_ship.linear_velocity = _push_dir * (push_speed if d < test_radius else push_speed * 0.2)


func _ready() -> void:
	# Test-only override; must run before any definition is generated.
	var cfg: LocationsConfig = LocationDirectory.config().duplicate()
	cfg.default_radius = test_radius
	cfg.lost_margin = test_lost_margin
	cfg.sleep_timeout_sec = test_sleep_timeout_sec
	LocationDirectory._config = cfg
	var warp: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	if test_sec_per_au > 0.0:
		warp.sec_per_au = test_sec_per_au
	if test_fold_slowdown > 1.0:
		warp.jump_charge_min_sec *= test_fold_slowdown
		warp.jump_charge_max_sec *= test_fold_slowdown
		warp.arrival_ring_sec *= test_fold_slowdown
	add_child(_MAIN.instantiate())
	GameEventBus.warp_charge_started.connect(_on_charge_started)
	GameEventBus.warp_interrupted.connect(_on_interrupted)
	GameEventBus.warp_transition_started.connect(func(_to: StringName, t: float) -> void:
		_fold_t0 = Time.get_ticks_msec()
		_fold_sec = t
		_log_burn()
		var took := (_fold_t0 - _charge_t0) / 1000.0
		var wcfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
		_log("%s fold charge took %.2f s (charge %.2f s, forming up %.2f s: the later one, + burn %.2f s); pause %.2f s (flash %.2f + dark %.2f, fixed)" % [
			"ok  " if absf(took - maxf(_charge_sec, _form_took) - wcfg.departure_burn_sec) < 0.3 and is_equal_approx(t, wcfg.jump_flash_sec + wcfg.jump_dark_sec) else "FAIL",
			took, _charge_sec, _form_took, wcfg.departure_burn_sec, t, wcfg.jump_flash_sec, wcfg.jump_dark_sec]))
	GameEventBus.shown_location_changed.connect(_on_shown)
	GameEventBus.warp_forming_changed.connect(_on_forming)
	GameEventBus.cinematic_active_changed.connect(_on_cinematic)
	GameEventBus.warp_transit_changed.connect(_on_transit)
	GameEventBus.warp_request_rejected.connect(func(r: String) -> void:
		_last_reject = r
		_log("REJECTED %s" % r))
	GameEventBus.ship_destroyed.connect(func(s: Node, _p: Vector3, _f: String) -> void:
		_log("ship_destroyed %s cause=%s" % [s.get("display_name"), s.get_meta(&"death_cause", "weapon")]))


func _on_transit(d: Dictionary) -> void:
	var w := WarpTransit.from_dict(d)
	var first := _transit == null
	if first:
		_log_burn()
	_transit = w
	var cfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	var legs := ""
	for l: Dictionary in w.legs:
		legs += " [t0 %.2f dur %.2f %s v0 %.0f]" % [l.t0, l.dur, "brake" if float(l.flip) <= 0.0 else "burn", l.v0]
	_log("TRANSIT %s → %s, %d ships, arrive at %.2f s, legs%s" % [w.from_id, w.to_id, w.ships.size(), w.end_time(), legs])
	if first:
		_transit_t0 = Time.get_ticks_msec()
		_flipped = false
		var l0: Dictionary = w.legs[0]
		var d0 := (l0.p0 as Vector3).distance_to(w.destination())
		var want := WarpTransit.travel_time(d0, cfg)
		_log("%s sqrt time: d %.0f map units → %.2f s (5 s × sqrt(d/10000) = %.2f s, min %.1f)" % [
			"ok  " if absf(w.end_time() - want) < 0.01 else "FAIL", d0, w.end_time(),
			cfg.sec_per_au * sqrt(d0 / cfg.map_units_per_au), cfg.min_travel_sec])
		if not _retarget.is_empty():
			var r: Array = _retarget
			_retarget = []
			await get_tree().create_timer(w.end_time() * float(r[0])).timeout
			_log("retarget at %.2f s (%s flip) → %s" % [_transit.now(), "before" if r[0] < 0.5 else "after", r[1]])
			GameEventBus.request_warp_retarget.emit(r[1])


func _process(_delta: float) -> void:
	if _transit == null:
		return
	var st := _transit.sample(_transit.now())
	if st.decelerating and not _flipped:
		_flipped = true
		var l: Dictionary = _transit.legs[0]
		_log("FLIP at %.2f s (first burn T/2 = %.2f s) speed %.0f map u/s" % [
			_transit.now(), float(l.flip), st.speed])


## Forming up (system-warp_transition.md §2.5): time, escorts in slot, lead aligned.
func _on_forming(ship: Node, forming: bool) -> void:
	if ship != PlayerState.get_active_ship():
		return
	var cfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	_forming_now = forming
	if forming:
		_form_t0 = Time.get_ticks_msec()
		_log("FORMING UP started (%d escorts, camera %s %.0f)" % [_escorts().size(),
			PlayerState.game_mode, _cam_height()])
		return
	var lead := ship as Ship
	var took := (Time.get_ticks_msec() - _form_t0) / 1000.0
	if lead.warp_state != "CHARGING":
		_log("forming up ended by an interrupt after %.2f s" % took)
		return
	_form_took = took
	var in_slot := 0
	_depart_offsets.clear()
	for e: Ship in _escorts():
		var off := lead.basis.inverse() * (e.position - lead.position)
		var best := INF
		var slot := off
		for s: Vector3 in cfg.form_up_slots:
			if off.distance_to(s) < best:
				best = off.distance_to(s)
				slot = s
		if best <= cfg.form_up_slot_tolerance:
			in_slot += 1
			_depart_offsets[e.net_id] = slot   # the arrival places it at its slot (a timeout leaves others out)
	var w := _wingman()
	if w:
		_wingman_offset_local = lead.basis.inverse() * (w.position - lead.position)   # jump check baseline
	_log("%s FORMED UP after %.2f s (timeout %.1f): %d/%d escorts within %.0f m of a slot" % [
		"ok  " if in_slot == _escorts().size() or took >= cfg.form_up_timeout_sec - 0.1 else "FAIL",
		took, cfg.form_up_timeout_sec, in_slot, _escorts().size(), cfg.form_up_slot_tolerance])


## After a warp cinematic the zoom (and Tactical) the player had is back.
func _on_cinematic(active: bool) -> void:
	if active or _want_mode == "":
		return
	await get_tree().create_timer(0.1).timeout
	var h := _cam_height()
	_log("%s camera after warp: mode %s target height %.0f (want %s %.0f)" % [
		"ok  " if PlayerState.game_mode == _want_mode and absf(h - _want_height) < 1.0 else "FAIL",
		PlayerState.game_mode, h, _want_mode, _want_height])
	_want_mode = ""


func _cam_height() -> float:
	return float(get_viewport().get_camera_3d().get("_target_height"))


## Test zoom: set the mode and the target height as the scroll wheel would.
func _set_view(mode: String, height: float) -> void:
	PlayerState.request_mode(mode)
	await get_tree().create_timer(0.2).timeout
	get_viewport().get_camera_3d().set("_target_height", height)
	_want_mode = mode
	_want_height = height
	_log("camera before warp: mode %s target height %.0f" % [mode, height])


func _escorts() -> Array:
	var out: Array = []
	for s in EntityRegistry.of(self).query(&"ship"):
		if s.is_in_group("player_fleet") and not s.is_player:
			out.append(s)
	return out


## The escorts arrived at the offsets they had at departure (the warp slots).
func _check_slots() -> void:
	var p := PlayerState.get_active_ship() as Ship
	if p == null or _depart_offsets.is_empty():
		return
	var worst := 0.0
	var n := 0
	for e: Ship in _escorts():
		if _depart_offsets.has(e.net_id):
			n += 1
			worst = maxf(worst, (p.basis.inverse() * (e.position - p.position)).distance_to(_depart_offsets[e.net_id]))
	_log("%s arrival formation: %d escorts, worst offset change %.0f m (departure slots → arrival)" % [
		"ok  " if n == _depart_offsets.size() and worst < 60.0 else "FAIL", n, worst])
	_depart_offsets.clear()


func _on_charge_started(ship: Node, charge_time: float, jump: bool) -> void:
	if ship != PlayerState.get_active_ship() or not jump:
		return
	_charge_t0 = Time.get_ticks_msec()
	_charge_sec = charge_time
	var cfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	var here: SFStarRecord = StarField.current_system
	var k := clampf(here.galaxy_position.distance_to(_jump_target.galaxy_position) / maxf(_jump_target.warp_range, 1.0), 0.0, 1.0)
	var want := lerpf(cfg.jump_charge_min_sec, cfg.jump_charge_max_sec, k)
	_log("%s jump charge %.2f s for distance %.0f / range %.0f (lerp %.1f..%.1f → %.2f s)" % [
		"ok  " if absf(charge_time - want) < 0.01 else "FAIL", charge_time,
		here.galaxy_position.distance_to(_jump_target.galaxy_position), _jump_target.warp_range,
		cfg.jump_charge_min_sec, cfg.jump_charge_max_sec, want])
	var w := _wingman()
	if w:
		var p := ship as Ship
		_wingman_offset_local = p.basis.inverse() * (w.position - p.position)


func _on_interrupted(ship: Node, reason: String) -> void:
	_log("warp_interrupted %s reason %s" % [ship.get("display_name"), reason])


## F5: small hits (test-only emit, as DamageResolver would) until the summed damage interrupts.
## n - 1 hits must keep the charge, hit n must end it.
func _small_hits(ship: Ship, phase: String) -> void:
	var cfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	var n := ceili(cfg.interrupt_damage / small_hit)
	var bus := LocationEventBus.of(ship)
	for i in n:
		bus.ship_damaged.emit(ship, null, small_hit)
		await get_tree().physics_frame
		var charging := ship.warp_state == "CHARGING"
		var want := i < n - 1
		_log("%s %s: hit %d (%.0f damage, sum %.0f, threshold %.0f) → %s (want %s)" % [
			"ok  " if charging == want else "FAIL", phase, i + 1, small_hit, small_hit * (i + 1),
			cfg.interrupt_damage, ship.warp_state, "CHARGING" if want else "IDLE"])


## F5 + Q5 step: interrupt during the forming-up hold, then during a jump charge; then the jump.
func _interrupt_steps(sys: StringName) -> void:
	var cfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	var p := PlayerState.get_active_ship() as Ship
	# 1. Forming-up hold: move the wingman out of its slot so the hold outlasts the charge.
	_warp(StringName("%s/planet_1" % sys))
	await get_tree().physics_frame
	var w := _wingman()
	if w:
		w.global_position = p.global_position + p.basis * hold_wingman_offset   # test-only teleport
		w.set_meta("test_teleport", true)   # PhysicsMotionCheck skips this one frame
	var t0 := Time.get_ticks_msec()
	while not (p.warp_state == "CHARGING" and p.warp_charge >= 1.0 and _forming_now):
		await get_tree().physics_frame
		if Time.get_ticks_msec() - t0 > int(hold_wait_sec * 1000.0) or p.warp_state != "CHARGING":
			break
	var held := p.warp_state == "CHARGING" and p.warp_charge >= 1.0 and _forming_now
	_log("%s forming-up hold: charge %.0f%%, forming %s after %.2f s" % ["ok  " if held else "FAIL",
		p.warp_charge * 100.0, _forming_now, (Time.get_ticks_msec() - t0) / 1000.0])
	if held:
		await _small_hits(p, "forming-up hold")
	# Combat lock: a request right after the hits is rejected "combat" (HUD: WARP REJECTED: IN COMBAT).
	_last_reject = ""
	_warp(StringName("%s/planet_1" % sys))
	await get_tree().create_timer(0.3).timeout
	_log("%s request during the combat lock rejected: %s (want combat)" % [
		"ok  " if _last_reject == "combat" else "FAIL", _last_reject])
	_log("waiting out the combat lock (%.1f s)" % cfg.combat_lock_sec)
	await get_tree().create_timer(cfg.combat_lock_sec + 1.0).timeout
	# 2. Jump charge (Q5): small hits half-way, the glow must stop.
	var before := _charge_t0
	_jump()   # the charge can start inside this call: wait for _on_charge_started instead of the signal
	while _charge_t0 == before:
		await get_tree().physics_frame
	await get_tree().create_timer(_charge_sec * interrupt_at).timeout
	_log("glow parts on player before hits: %d" % _glow_parts(p))
	await _small_hits(p, "jump charge")
	await get_tree().create_timer(cfg.fold_pop_sec + 0.2).timeout
	var left := _glow_parts(p)
	_log("%s glow after interrupt: %d parts on the player ship (want 0)" % ["ok  " if left == 0 else "FAIL", left])
	_log("waiting out the combat lock (%.1f s), then the real jump" % cfg.combat_lock_sec)
	await get_tree().create_timer(cfg.combat_lock_sec + 1.0).timeout
	_want_mode = "pilot"
	_want_height = test_pilot_height
	_jump()


## Fold visual nodes (halo / light / distortion) under a ship.
func _glow_parts(ship: Node) -> int:
	var n := 0
	for c in ship.get_children():
		if c is OmniLight3D or (c is MeshInstance3D and (c as MeshInstance3D).material_override is ShaderMaterial):
			n += 1
	return n


func _wingman() -> Ship:
	for s in EntityRegistry.of(self).query(&"ship"):
		if s.is_in_group("player_fleet") and not s.is_player:
			return s
	return null


## Departure burn (system-warp_transition.md §2.5): the lead left moving forward.
func _log_burn() -> void:
	_log("%s departure burn: forward speed %.0f m/s at departure" % ["ok  " if _last_fwd > 10.0 else "FAIL", _last_fwd])


func _on_shown(id: StringName) -> void:
	if _fold_t0 != 0:
		var took := (Time.get_ticks_msec() - _fold_t0) / 1000.0
		_log("%s jump arrival %s %.2f s after departure (pause %.2f s + delivery)" % [
			"ok  " if took >= _fold_sec - 0.1 and took < _fold_sec + 1.0 else "FAIL", id, took, _fold_sec])
		_fold_t0 = 0
		_check_formation.call_deferred()
	if _transit != null:
		var took := (Time.get_ticks_msec() - _transit_t0) / 1000.0
		_log("%s arrival %s after %.2f s (transit end %.2f s + delivery)" % [
			"ok  " if id == _transit.to_id and took >= _transit.end_time() - 0.1 and took < _transit.end_time() + 1.0 else "FAIL",
			id, took, _transit.end_time()])
		_transit = null
	_arrivals += 1
	await get_tree().physics_frame
	var a := PlayerState.get_active_ship() as Ship
	if a != null and _arrivals > 1:   # flown arrival (not the new-game spawn) (system-warp_transition.md §5): enters moving forward, then brakes
		var fwd_v := a.linear_velocity.dot(-a.global_basis.z)
		_log("%s flown arrival: forward speed %.0f m/s at the cut" % ["ok  " if fwd_v > 10.0 else "FAIL", fwd_v])
	await get_tree().create_timer(0.3).timeout
	_check_slots()
	await get_tree().create_timer(0.7).timeout
	a = PlayerState.get_active_ship() as Ship
	if a != null:
		_log("%s arrival brake: %.1f m/s after 1 s" % ["ok  " if a.linear_velocity.length() < 5.0 else "FAIL",
			a.linear_velocity.length()])
	_report(id)
	await get_tree().create_timer(step_delay_sec).timeout
	var sys := LocationDirectory.system_of(id)
	match _arrivals:
		1:
			_spawn_wingman()
			await get_tree().create_timer(1.0).timeout
			await _set_view("pilot", test_pilot_height)
			_warp(StringName("%s/planet_1" % sys))
		2:
			await _set_view("tactical", test_tactical_height)
			_retarget = [retarget_before_flip, LocationDirectory.arrival_of(sys)]
			_warp(StringName("%s/belt_1" % sys))
		3:
			await _set_view("pilot", test_pilot_height)
			_retarget = [retarget_after_flip, id]   # going back to the location just left
			_warp(StringName("%s/station_1" % sys))
		4:
			_interrupt_steps(sys)
		5:
			_fly_out()


func _warp(id: StringName) -> void:
	_log("request_warp %s" % id)
	GameEventBus.request_warp.emit(id)


func _jump() -> void:
	var here: SFStarRecord = StarField.current_system
	var best: SFStarRecord = null
	for s: SFStarRecord in StarField.get_destinations():
		var d := here.galaxy_position.distance_to(s.galaxy_position)
		if s.system_id != here.system_id and d <= s.warp_range \
				and (best == null or d < here.galaxy_position.distance_to(best.galaxy_position)):
			best = s
	if best == null:
		_log("FAIL no reachable system")
		return
	_jump_target = best
	_log("jump target %s" % best.system_id)
	GameEventBus.warp_destination_selected.emit(best.system_id)   # SystemMap → request_warp(arrival)


## Q5: the escort arrived with the owner, at its pre-jump offset (rotated to the arrival heading).
func _check_formation() -> void:
	await get_tree().create_timer(0.5).timeout
	var p := PlayerState.get_active_ship() as Ship
	var w := _wingman()
	if p == null or w == null:
		_log("FAIL escort after jump: player %s wingman %s" % [p != null, w != null])
		return
	var off := p.basis.inverse() * (w.position - p.position)
	_log("%s escort arrived with the owner: offset now %s, before %s (%.0f m apart)" % [
		"ok  " if off.distance_to(_wingman_offset_local) < 60.0 else "FAIL", off.round(), _wingman_offset_local.round(),
		off.distance_to(_wingman_offset_local)])


func _fly_out() -> void:
	var ship := PlayerState.get_active_ship() as Ship
	var dir := Vector3(ship.position.x, 0.0, ship.position.z).normalized()
	_log("flying out along %s" % dir)
	# Test-only: push the ship straight out (gameplay code never writes velocity).
	_push_dir = dir
	_push_ship = ship
	ship.set_meta("test_driven", true)   # PhysicsMotionCheck leaves it out
	var radius := LocationDirectory.radius_of((ship.get_parent() as LocationInstance).definition)
	var t0 := Time.get_ticks_msec()
	while true:
		await get_tree().create_timer(1.0).timeout
		if not is_instance_valid(ship) or ship.is_queued_for_deletion():
			_log("ok   player ship lost after %.0f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
			break
		if Time.get_ticks_msec() - t0 > int(fly_out_timeout_sec * 1000.0):
			_log("FAIL player ship not lost after %.0f s" % fly_out_timeout_sec)
			break
		var d := Vector3(ship.position.x, 0.0, ship.position.z).length()
		var cam := get_viewport().get_camera_3d()
		_log("player at %.0f m (radius %.0f, lost %.0f) camera xz %.0f m from origin" % [
			d, radius, radius + test_lost_margin,
			Vector3(cam.global_position.x, 0.0, cam.global_position.z).length()])
	_push_ship = null
	_finish()


func _finish() -> void:
	_log("SUMMARY %d ok, %d FAIL" % [_ok_count, _fail_count])
	_log("DONE")
	await get_tree().create_timer(quit_delay_sec).timeout
	get_tree().quit(0 if _fail_count == 0 else 1)


func _spawn_wingman() -> void:
	var player := PlayerState.get_active_ship() as Ship
	# Ship → LocationInstance → SubViewport → LocationManager.
	var factory := player.get_parent().get_parent().get_parent().get_node("ShipFactory") as ShipFactory
	var w := factory.spawn_ship(player.class_id, player.variant_id, player.position + wingman_offset,
		player.faction, false, {}, "fleet_default", player.get_parent())
	w.add_to_group("player_fleet")
	await get_tree().process_frame
	await get_tree().process_frame
	GameEventBus.request_tactical_add_to_escort.emit(w.net_id)
	_log("wingman %s net_id %d added to escort" % [w.display_name, w.net_id])


func _report(id: StringName) -> void:
	var ship := PlayerState.get_active_ship() as Ship
	var reg := EntityRegistry.of(self)
	var fleet := 0
	for s in reg.query(&"ship"):
		if s.is_in_group("player_fleet") and not s.is_player:
			fleet += 1
	_log("ARRIVED %s | system %s | player net_id %d hull %.0f/%.0f shield %.0f power %.0f | escorts here %d | ships %d asteroids %d | instances active %d sleeping %d" % [
		id, StarField.current_system.system_id,
		ship.net_id if ship else 0, ship.hull_hp if ship else 0.0, ship.hull_max if ship else 0.0,
		ship.shield_hp if ship else 0.0, ship.power_current if ship else 0.0,
		fleet, reg.query(&"ship").size(), reg.query(&"asteroid").size(),
		PerformanceMonitor.get_count("LocationManager.active_instances"),
		PerformanceMonitor.get_count("LocationManager.sleeping_instances")])


func _log(msg: String) -> void:
	if msg.begins_with("ok "):
		_ok_count += 1
	elif msg.begins_with("FAIL"):
		_fail_count += 1
	print("[LocationWarpTest] %s" % msg)
