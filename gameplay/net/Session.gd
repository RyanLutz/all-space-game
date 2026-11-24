extends Node

## Session (autoload, system-netcode.md §3.1). The integrated server in single player:
## peer 1 on an OfflineMultiplayerPeer. Owns the PlayerRecords, the client ↔ server
## transport with the artificial lag test setting (§3.2), and the server half of the
## command path (system-command_input.md §3). Children: RequestRouter, SnapshotServer,
## and the client-side SnapshotClient.

## After InputManager (-20) builds this tick's command, before ships and AI (0).
const APPLY_PRIORITY := -10
const _PLAYER_RECORD := preload("res://gameplay/net/PlayerRecord.gd")

var net: NetConfig
var local_peer: int = 1
var records: Dictionary = {}     # peer_id → PlayerRecord
var buses: Array = []            # every live LocationEventBus (server view)
var router: RequestRouter
var snapshots: SnapshotServer
var client_snapshots: SnapshotClient

# ─── Transport ────────────────────────────────────────────────────────────────
var _queue: Array = []           # [due_ms, seq, Callable, args]
var _seq: int = 0
var _last_reliable_due: Dictionary = { true: 0, false: 0 }   # upstream? → ms
var _bytes_in: int = 0           # server view: client → server
var _bytes_out: int = 0          # server view: server → client
var _rate_t: float = 0.0
var _ping_t: float = 0.0

# ─── Commands (server half) ───────────────────────────────────────────────────
var _latest: Dictionary = {}       # peer → ShipCommand
var _last_rx_tick: Dictionary = {} # peer → server tick of the last received command
var _server_tick: int = 0

var _perf: Node


func _ready() -> void:
	process_physics_priority = APPLY_PRIORITY
	_perf = PerformanceMonitor
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	net = world_cfg.net
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	local_peer = multiplayer.get_unique_id()

	var rec := _PLAYER_RECORD.new() as PlayerRecord
	rec.setup(local_peer, world_cfg.orchestrator)
	add_child(rec)
	records[local_peer] = rec

	router = RequestRouter.new()
	router.name = "RequestRouter"
	add_child(router)
	snapshots = SnapshotServer.new()
	snapshots.name = "SnapshotServer"
	add_child(snapshots)
	client_snapshots = SnapshotClient.new()
	client_snapshots.name = "SnapshotClient"
	add_child(client_snapshots)

	GameEventBus.instance_bus_ready.connect(_on_bus_ready)
	_perf.set_count("Net.peer_count", records.size())
	GameEventBus.session_started.emit.call_deferred(multiplayer.is_server())


func local_record() -> PlayerRecord:
	return records.get(local_peer)


## The record of the peer that owns `ship_id`, or null (AI ships).
func record_of_ship(ship_id: int) -> PlayerRecord:
	for rec: PlayerRecord in records.values():
		if rec.owns(ship_id):
			return rec
	return null


# ─── Transport (system-netcode.md §3.2) ───────────────────────────────────────

## Client → server. `target` is called with the sender peer id first.
func to_server(target: Callable, args: Array, reliable: bool, size: int) -> void:
	_bytes_in += size
	_send(target, [local_peer] + args, reliable, true)


## Server → client `peer`. Only the local peer exists in P5 (remote peers: P6).
func to_peer(peer_id: int, target: Callable, args: Array, reliable: bool, size: int) -> void:
	if peer_id != local_peer:
		return
	_bytes_out += size
	_send(target, args, reliable, false)


func _send(target: Callable, args: Array, reliable: bool, upstream: bool) -> void:
	if net.sim_latency_ms <= 0 and net.sim_jitter_ms <= 0 and net.sim_loss_pct <= 0.0:
		target.callv(args)
		return
	if not reliable and randf() * 100.0 < net.sim_loss_pct:
		return
	var due := Time.get_ticks_msec() + net.sim_latency_ms + randi_range(0, net.sim_jitter_ms)
	if reliable:
		due = maxi(due, int(_last_reliable_due[upstream]))
		_last_reliable_due[upstream] = due
	_queue.append([due, _seq, target, args])
	_seq += 1


func _pump() -> void:
	if _queue.is_empty():
		return
	var now := Time.get_ticks_msec()
	var due: Array = []
	var rest: Array = []
	for m: Array in _queue:
		(due if int(m[0]) <= now else rest).append(m)
	if due.is_empty():
		return
	_queue = rest
	due.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for m: Array in due:
		var c: Callable = m[2]
		if c.is_valid():
			c.callv(m[3])


func _process(delta: float) -> void:
	_rate_t += delta
	if _rate_t >= 1.0:
		_perf.set_count("Net.bytes_out_per_sec", int(_bytes_out / _rate_t))
		_perf.set_count("Net.bytes_in_per_sec", int(_bytes_in / _rate_t))
		_bytes_out = 0
		_bytes_in = 0
		_rate_t = 0.0
	# Client: ping through the same path for Net.rtt_ms.
	_ping_t += delta
	if _ping_t >= 1.0:
		_ping_t = 0.0
		to_server(server_ping, [Time.get_ticks_msec()], true, 8)


func server_ping(peer_id: int, t: int) -> void:
	to_peer(peer_id, client_pong, [t], true, 8)


func client_pong(t: int) -> void:
	_perf.set_count("Net.rtt_ms", Time.get_ticks_msec() - t)


# ─── Commands: server half (system-command_input.md §3) ───────────────────────

func server_receive_command(peer_id: int, bytes: PackedByteArray) -> void:
	var cmd := ShipCommand.decode(bytes)
	if cmd == null:
		return
	var prev: ShipCommand = _latest.get(peer_id)
	if prev != null and cmd.tick < prev.tick:
		return   # stale
	_latest[peer_id] = cmd
	_last_rx_tick[peer_id] = _server_tick


func _physics_process(_delta: float) -> void:
	_server_tick += 1
	_pump()
	if _latest.is_empty():
		return
	_perf.begin("Net.apply_commands")
	for peer in _latest.keys():
		var rec: PlayerRecord = records.get(peer)
		var ship := rec.controlled_ship() if rec else null
		if ship == null:
			continue
		var cmd: ShipCommand = _latest[peer]
		if _server_tick - int(_last_rx_tick[peer]) > net.command_timeout_ticks:
			cmd = ShipCommand.neutral(cmd.aim_point)
		rec.pilot = cmd.pilot
		ship.input_forward = cmd.thrust
		ship.input_strafe = cmd.strafe
		ship.input_aim_target = cmd.aim_point
		for i in ship.input_fire.size():
			ship.input_fire[i] = cmd.is_firing(i)
		if cmd.pilot:
			_cancel_own_order(ship)
	_perf.end("Net.apply_commands")


## N-20: direct control in Pilot mode cancels the ship's own pending tactical order
## (system-command_input.md §3 step 6).
func _cancel_own_order(ship: Ship) -> void:
	var ai := ship.get_node_or_null("AIController") as AIController
	if ai == null or not ai.has_tactical_order():
		return
	print("[Session] N-20: pilot control cancels the pending order of ship %d" % ship.net_id)
	router.emit_server(&"request_tactical_stop", [ship.net_id], [])


# ─── Instance buses (server view) ─────────────────────────────────────────────

func _on_bus_ready(bus: Node) -> void:
	var b := bus as LocationEventBus
	buses.append(b)
	b.tree_exiting.connect(func() -> void: buses.erase(b), CONNECT_ONE_SHOT)
	b.ship_spawned.connect(_on_ship_spawned.bind(b))
	b.ship_destroyed.connect(_on_ship_destroyed)
	b.ship_damaged.connect(_on_ship_damaged)
	b.navigation_order_completed.connect(_on_order_completed)
	snapshots.add_bus(b)
	var rec := local_record()
	if rec.bus == null:
		_place(rec, b)


func _place(rec: PlayerRecord, bus: LocationEventBus) -> void:
	if rec.bus == bus:
		return
	rec.bus = bus
	snapshots.on_peer_moved(rec)


## P5 ownership (system-netcode.md §3.1): the player ship and player_fleet ships
## belong to the local peer. P6 spawn requests carry the owner instead.
func _on_ship_spawned(ship: Node, bus: LocationEventBus) -> void:
	var id := EntityRegistry.id_of(ship)
	if id == 0:
		return
	var rec := local_record()
	if ship.get(&"is_player") == true:
		rec.owned[id] = true
		rec.set_controlled(ship as Ship)
		_place(rec, bus)
		to_peer(rec.peer_id, PlayerState.client_set_controlled, [id], true, 4)
	elif ship.is_in_group("player_fleet"):
		rec.owned[id] = true
	var owner := record_of_ship(id)
	if owner != null:
		owner.on_ship_spawned(id)


func _on_ship_destroyed(ship: Node, _pos: Vector3, _faction: String) -> void:
	var id := EntityRegistry.id_of(ship)
	for rec: PlayerRecord in records.values():
		rec.on_ship_destroyed(id)


func _on_ship_damaged(victim: Node, attacker: Node, _amount: float) -> void:
	for rec: PlayerRecord in records.values():
		rec.on_ship_damaged(victim, attacker)


func _on_order_completed(ship_id: int) -> void:
	for rec: PlayerRecord in records.values():
		rec.on_order_completed(ship_id)
