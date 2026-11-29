extends "res://test/PilotLoopTest.gd"

## P5 exit run (system-netcode.md §12, system-command_input.md §8). The PilotLoopTest
## battle (player, 2 fleet ships, 1 enemy, asteroids) through the integrated server with
## artificial lag. Prints [NetLagTest] lines:
##   1. command delay: time from a held key to the server applying it to the ship;
##   2. remote-ship smoothness: SnapshotClient.sample() of AI ships per frame (pops,
##      render delay) and the Net.* metrics;
##   3. silent client: the ship coasts with a neutral command after the timeout;
##   4. RequestRouter: an order for a ship the player does not own is rejected;
##   5. escort + stance through the server PlayerRecord (client sees escort_queue_changed,
##      the AI gets ship_stance_changed);
##   6. N-20: a move order given in Tactical mode is cancelled by Pilot-mode control.

@export var test_latency_ms: int = 150
@export var test_jitter_ms: int = 10
@export var test_loss_pct: float = 1.0
@export var smooth_sec: float = 10.0

var _sampling := false
var _prev: Dictionary = {}       # id → Vector3 last sampled position
var _frames := 0
var _pops := 0
var _max_step_ratio := 0.0
var _delay_sum := 0.0
var _delay_n := 0
var _escort_seen: Array = []


func _ready() -> void:
	var net: NetConfig = Session.net
	net.sim_latency_ms = test_latency_ms
	net.sim_jitter_ms = test_jitter_ms
	net.sim_loss_pct = test_loss_pct
	super._ready()
	GameEventBus.escort_queue_changed.connect(func(ids: Array) -> void: _escort_seen = ids.duplicate())
	_run.call_deferred()


func _physics_process(delta: float) -> void:
	if not _sampling:
		return
	_frames += 1
	var sc := Session.client_snapshots
	for ship: Ship in EntityRegistry.of(self).query(&"ship"):
		if ship == _player_ship:
			continue
		var t = sc.sample(ship.net_id)
		if t == null:
			continue
		var p: Vector3 = (t as Transform3D).origin
		if _prev.has(ship.net_id):
			var step := p.distance_to(_prev[ship.net_id])
			var expect := maxf(ship.linear_velocity.length() * delta, 0.5)
			_max_step_ratio = maxf(_max_step_ratio, step / expect)
			if step > expect * 4.0 and step > 5.0:
				_pops += 1
		_prev[ship.net_id] = p
		var speed := ship.linear_velocity.length()
		if speed > 20.0:
			_delay_sum += p.distance_to(ship.global_position) / speed
			_delay_n += 1


func _run() -> void:
	await get_tree().create_timer(2.0).timeout
	_log("lag %d ms ±%d, loss %.1f %% | peer %d is_server %s | peer type %s" % [
		test_latency_ms, test_jitter_ms, test_loss_pct, multiplayer.get_unique_id(),
		multiplayer.is_server(), multiplayer.multiplayer_peer.get_class()])

	# 1. Command delay.
	var t0 := Time.get_ticks_msec()
	Input.action_press("move_forward")
	while _player_ship.input_forward <= 0.0 and Time.get_ticks_msec() - t0 < 2000:
		await get_tree().physics_frame
	_log("command delay: key held → ship input %d ms" % (Time.get_ticks_msec() - t0))

	# 3. Silent client: stop sending; the server applies a neutral command after the timeout.
	_input_manager.set_physics_process(false)
	await get_tree().create_timer(0.6).timeout
	_log("silent client 0.6 s (key still held): ship input_forward %.2f (neutral = 0)" % _player_ship.input_forward)
	_input_manager.set_physics_process(true)
	Input.action_release("move_forward")

	# 2. Smoothness of remote ships.
	_sampling = true
	await get_tree().create_timer(smooth_sec).timeout
	_sampling = false
	_log("remote ships %.0f s: %d frames, pops %d, max step/expected %.2f, mean render delay %.0f ms (interp %d + latency %d)" % [
		smooth_sec, _frames, _pops, _max_step_ratio, 1000.0 * _delay_sum / maxf(_delay_n, 1),
		Session.net.interp_delay_ms, test_latency_ms])
	var pm := PerformanceMonitor
	_log("Net: rtt %d ms | snapshot %d B | out %d B/s | in %d B/s | peers %d | build %.3f ms | apply %.3f ms | apply_commands %.3f ms" % [
		pm.get_count("Net.rtt_ms"), pm.get_count("Net.snapshot_bytes"), pm.get_count("Net.bytes_out_per_sec"),
		pm.get_count("Net.bytes_in_per_sec"), pm.get_count("Net.peer_count"), pm.get_avg_ms("Net.snapshot_build"),
		pm.get_avg_ms("Net.snapshot_apply"), pm.get_avg_ms("Net.apply_commands")])

	# 4. Ownership check.
	var enemy: Ship = null
	var fleet: Array = []
	for s: Ship in EntityRegistry.of(self).query(&"ship"):
		if s.is_in_group("player_fleet") and not s.is_player:
			fleet.append(s)
		elif not s.is_player:
			enemy = s
	if enemy:
		GameEventBus.request_tactical_move.emit([enemy.net_id], enemy.position + Vector3(500, 0, 0), "replace")
		_log("sent move order for enemy ship %d (not owned)" % enemy.net_id)
	await get_tree().create_timer(0.5).timeout

	# 5. Escort + stance through the server.
	if not fleet.is_empty():
		var f: Ship = fleet[0]
		GameEventBus.request_tactical_add_to_escort.emit(f.net_id)
		GameEventBus.request_tactical_set_escort_stance.emit(0)   # HOLD_FIRE
		await get_tree().create_timer(0.6).timeout
		var ai := f.get_node("AIController") as AIController
		_log("escort: client escort_queue_changed %s | fleet ship %d AI stance %d (0 = hold fire)" % [
			_escort_seen, f.net_id, ai._stance])

	# 6. N-20.
	PlayerState.request_mode("tactical")
	await get_tree().create_timer(0.5).timeout
	GameEventBus.request_tactical_move.emit([_player_ship.net_id], _player_ship.position + Vector3(0, 0, -3000), "replace")
	await get_tree().create_timer(1.0).timeout
	var pai := _player_ship.get_node("AIController") as AIController
	_log("N-20: tactical move order active in Tactical mode: %s" % pai.has_tactical_order())
	PlayerState.request_mode("pilot")
	await get_tree().create_timer(1.0).timeout
	_log("N-20: after Pilot control, order active: %s" % pai.has_tactical_order())
	_log("DONE")
	get_tree().quit(0)   # R2: the run ends by itself


func _log(msg: String) -> void:
	print("[NetLagTest] %s" % msg)
