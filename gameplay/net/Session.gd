extends Node

## Session (autoload, system-netcode.md §3.1, §3.1.1). Single player: peer 1 on an
## OfflineMultiplayerPeer. Hosted (P6): ENet server (peer 1, also a player) or ENet
## client. Owns the PlayerRecords, the client ↔ server transport with the artificial
## lag test setting (§3.2; rpc to remote peers), and the server half of the command
## path (system-command_input.md §3). Children: RequestRouter, SnapshotServer, and the
## client-side SnapshotClient.

enum Mode { OFFLINE, HOST, CLIENT }

## After InputManager (-20) builds this tick's command, before ships and AI (0).
const APPLY_PRIORITY := -10
const _PLAYER_RECORD := preload("res://gameplay/net/PlayerRecord.gd")

var net: NetConfig
var mode: Mode = Mode.OFFLINE
## Dedicated server (`-- --server`, P7): HOST mode with no local player (no peer-1 record).
var dedicated: bool = false
## Shown by the net UI after a session ends (e.g. "Host left the session").
var last_message: String = ""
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

var _connected: Dictionary = {}    # remote peer → true (server view)
var _orchestrator: Dictionary = {}
var _perf: Node


func _ready() -> void:
	process_physics_priority = APPLY_PRIORITY
	_perf = PerformanceMonitor
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	net = world_cfg.net.duplicate()   # command-line overrides stay in this process
	_orchestrator = world_cfg.orchestrator
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	local_peer = multiplayer.get_unique_id()
	dedicated = OS.get_cmdline_user_args().has("--server")
	if not dedicated:
		_add_record(local_peer)

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(func() -> void: leave("Host left the session"))
	multiplayer.connection_failed.connect(func() -> void: leave("Could not connect"))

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
	_parse_args()
	GameEventBus.session_started.emit.call_deferred(multiplayer.is_server())


func _add_record(peer: int) -> PlayerRecord:
	var rec := _PLAYER_RECORD.new() as PlayerRecord
	rec.setup(peer, _orchestrator)
	add_child(rec)
	records[peer] = rec
	_perf.set_count("Net.peer_count", records.size())
	return rec


func _clear_records() -> void:
	for rec: PlayerRecord in records.values():
		rec.queue_free()
	records.clear()
	_latest.clear()
	_last_rx_tick.clear()
	_connected.clear()
	_queue.clear()


func local_record() -> PlayerRecord:
	return records.get(local_peer)


func is_client() -> bool:
	return mode == Mode.CLIENT


## True when `peer_id` is this process's own player (the host or single player).
func is_local(peer_id: int) -> bool:
	return peer_id == local_peer


# ─── Hosting (system-netcode.md §3.1.1) ───────────────────────────────────────

## Command line after "--": --host, --server (dedicated), --join <ip>, --port <n>,
## --sim-latency/-jitter/-loss, --scene <res://….tscn> (run that scene instead of the main
## scene; exported release builds refuse Godot's own scene argument, P7).
func _parse_args() -> void:
	var a := OS.get_cmdline_user_args()
	var port := net.default_port
	var i := 0
	while i < a.size():
		var v: String = a[i + 1] if i + 1 < a.size() else ""
		match a[i]:
			"--port": port = int(v)
			"--sim-latency": net.sim_latency_ms = int(v)
			"--sim-jitter": net.sim_jitter_ms = int(v)
			"--sim-loss": net.sim_loss_pct = float(v)
			"--scene":
				if v.begins_with("res://") and v.ends_with(".tscn") and ResourceLoader.exists(v):
					get_tree().change_scene_to_file.call_deferred(v)
				else:
					push_error("[Session] --scene: no scene at '%s'" % v)
		i += 1
	if a.has("--host") or dedicated:
		host(port)
	elif a.has("--join"):
		var ip: String = a[a.find("--join") + 1] if a.find("--join") + 1 < a.size() else "127.0.0.1"
		_connect(ip, port)


## Open the running single-player game to remote peers. Peer 1 and its record stay.
func host(port: int = -1) -> Error:
	if mode != Mode.OFFLINE:
		return ERR_ALREADY_IN_USE
	var p := ENetMultiplayerPeer.new()
	# max_peers counts players; a listen host is one of them, a dedicated server is not.
	var clients := net.max_peers if dedicated else maxi(net.max_peers - 1, 1)
	var err := p.create_server(net.default_port if port < 0 else port, clients)
	if err != OK:
		last_message = "Could not host (error %d)" % err
		return err
	multiplayer.multiplayer_peer = p
	mode = Mode.HOST
	last_message = ""
	print("[Session] %s on port %d" % ["Dedicated server" if dedicated else "Hosting",
		net.default_port if port < 0 else port])
	return OK


## Join a host: drop the local game and reload the scene as a client.
func join(ip: String, port: int = -1) -> Error:
	var err := _connect(ip, net.default_port if port < 0 else port)
	if err == OK:
		get_tree().reload_current_scene.call_deferred()
	return err


func _connect(ip: String, port: int) -> Error:
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(ip, port)
	if err != OK:
		last_message = "Could not join %s (error %d)" % [ip, err]
		return err
	_clear_records()
	multiplayer.multiplayer_peer = p
	local_peer = multiplayer.get_unique_id()
	mode = Mode.CLIENT
	last_message = ""
	client_snapshots.reset()
	EntityRegistry.use_client_id_range()
	print("[Session] Joining %s:%d as peer %d" % [ip, port, local_peer])
	return OK


## Close the session and start a new single-player game in the current scene.
func leave(reason: String = "") -> void:
	if mode == Mode.OFFLINE:
		return
	print("[Session] Session ended: %s" % reason)
	mode = Mode.OFFLINE
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	last_message = reason
	_clear_records()
	local_peer = multiplayer.get_unique_id()
	_add_record(local_peer)
	client_snapshots.reset()
	GameEventBus.session_ended.emit(reason)
	get_tree().reload_current_scene.call_deferred()


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if records.size() >= net.max_peers:
		print("[Session] Session full: refusing peer %d" % peer_id)
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(peer_id)
		return
	_connected[peer_id] = true
	_add_record(peer_id)
	print("[Session] Peer %d joined" % peer_id)
	GameEventBus.peer_joined.emit(peer_id)


## The peer's ships stay (autopilot, neutral command) for disconnect_grace_sec.
func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server() or not records.has(peer_id):
		return
	_connected.erase(peer_id)
	var rec: PlayerRecord = records[peer_id]
	var ship := rec.controlled_ship()
	if ship != null:
		_latest[peer_id] = ShipCommand.neutral(ship.input_aim_target)
		_last_rx_tick[peer_id] = -1000000   # timed out: neutral every tick
	print("[Session] Peer %d left; ships kept %.0f s" % [peer_id, net.disconnect_grace_sec])
	GameEventBus.peer_left.emit(peer_id)
	get_tree().create_timer(net.disconnect_grace_sec).timeout.connect(func() -> void:
		for b: LocationEventBus in buses:   # stored ships and dock entries of the peer go too
			b.peer_ships_removed.emit(peer_id)
		for id in rec.owned.keys():
			for b: LocationEventBus in buses:
				var n := b.registry.get_entity(int(id))
				if n != null:
					n.queue_free()
		records.erase(peer_id)
		_latest.erase(peer_id)
		_last_rx_tick.erase(peer_id)
		rec.queue_free()
		_perf.set_count("Net.peer_count", records.size())
		print("[Session] Peer %d ships despawned" % peer_id), CONNECT_ONE_SHOT)


## True while `peer_id` is this process's own player or a remote peer with a live connection.
func is_peer_connected(peer_id: int) -> bool:
	return records.has(peer_id) and (is_local(peer_id) or _connected.has(peer_id))


## The record of the peer that owns `ship_id`, or null (AI ships).
func record_of_ship(ship_id: int) -> PlayerRecord:
	for rec: PlayerRecord in records.values():
		if rec.owns(ship_id):
			return rec
	return null


# ─── Transport (system-netcode.md §3.2) ───────────────────────────────────────

## Client → server. `target` (a `server_*` method) is called with the sender peer id first.
func to_server(target: Callable, args: Array, reliable: bool, size: int) -> void:
	_bytes_in += size
	if mode == Mode.CLIENT:
		_send(_rpc_out, [1, target, args, reliable], reliable, true)
	else:
		_send(target, [local_peer] + args, reliable, true)


## Server → client `peer` (a `client_*` method on that peer).
func to_peer(peer_id: int, target: Callable, args: Array, reliable: bool, size: int) -> void:
	if is_local(peer_id):
		_bytes_out += size
		_send(target, args, reliable, false)
	elif _connected.has(peer_id):
		_bytes_out += size
		_send(_rpc_out, [peer_id, target, args, reliable], reliable, false)


## Re-emit a GameEventBus signal on the client (per-player events).
func client_emit(sig: StringName, args: Array) -> void:
	GameEventBus.emit_signal.callv([sig] + args)


## The instance event stream (system-netcode.md §5.1.1).
func client_event(sig: StringName, args: Array, mask: int) -> void:
	InstanceRelay.receive(sig, args, mask)


func _rpc_out(peer_id: int, target: Callable, args: Array, reliable: bool) -> void:
	var p := multiplayer.multiplayer_peer
	if p == null or p.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var path := String((target.get_object() as Node).get_path())
	if reliable:
		_net_r.rpc_id(peer_id, path, target.get_method(), args)
	else:
		_net_u.rpc_id(peer_id, path, target.get_method(), args)


@rpc("any_peer", "call_remote", "reliable")
func _net_r(path: String, method: StringName, args: Array) -> void:
	_net_in(path, method, args, true)


@rpc("any_peer", "call_remote", "unreliable")
func _net_u(path: String, method: StringName, args: Array) -> void:
	_net_in(path, method, args, false)


## Trust rule (§3.2): the server runs only server_* methods, with the real sender id
## first; a client runs only client_* methods, and only from peer 1.
func _net_in(path: String, method: StringName, args: Array, reliable: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var m := String(method)
	if multiplayer.is_server():
		if not m.begins_with("server_") or not _connected.has(sender):
			return
		args = [sender] + args
	elif sender != 1 or not m.begins_with("client_"):
		return
	var node := get_node_or_null(path)
	if node == null or not node.has_method(method):
		return
	var c := Callable(node, method)
	if mode != Mode.CLIENT:
		c.callv(args)
		return
	# Client: its test settings also delay what it receives (so one client process can
	# test lag on the real link), and everything but snapshots and pongs waits
	# interp_delay_ms to line up with the replicas (system-netcode.md §3.2).
	if not reliable and net.sim_loss_pct > 0.0 and randf() * 100.0 < net.sim_loss_pct:
		return
	var delay := net.sim_latency_ms + randi_range(0, net.sim_jitter_ms)
	if m != "client_snapshot" and m != "client_pong":
		delay += net.interp_delay_ms
	if delay <= 0:
		c.callv(args)
		return
	var due := Time.get_ticks_msec() + delay
	if reliable and m != "client_pong":   # pongs do not wait behind delayed events
		due = maxi(due, int(_last_reliable_due[false]))
		_last_reliable_due[false] = due
	_queue.append([due, _seq, c, args])
	_seq += 1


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
		var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		if enet != null and enet.host != null:
			# Real wire bytes of this process (system-netcode.md §3.2).
			_bytes_out = int(enet.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA))
			_bytes_in = int(enet.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))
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
	if mode == Mode.CLIENT:
		return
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
		if rec.warp_heading != Vector3.ZERO:   # forming up: hold and turn to the heading (§2.5)
			cmd = ShipCommand.neutral(ship.global_position + rec.warp_heading)
			cmd.thrust = rec.warp_thrust   # departure burn / arrival brake
		rec.pilot = cmd.pilot
		if cmd.pilot and cmd.thrust == 0.0 and cmd.strafe == 0.0 and _has_dock_goal(ship):
			continue   # autopilot dock flies the ship; aim and fire are not copied (system-docking.md §11.3)
		if not cmd.pilot and rec.warp_heading == Vector3.ZERO and _has_order(ship):
			continue   # F4 fix: Ship applies forces before its AIPilot child writes, so the neutral
			           # Tactical command would replace the order's inputs every frame
		ship.input_forward = cmd.thrust
		ship.input_strafe = cmd.strafe
		ship.input_aim_target = cmd.aim_point
		for i in ship.input_fire.size():
			ship.input_fire[i] = cmd.is_firing(i)
		if cmd.pilot:
			_cancel_own_order(ship)
	_perf.end("Net.apply_commands")


func _has_dock_goal(ship: Ship) -> bool:
	var pilot := ship.get_node_or_null("AIPilot") as AIPilot
	return pilot != null and pilot.has_dock_goal()


func _has_order(ship: Ship) -> bool:
	var ai := ship.get_node_or_null("AIController") as AIController
	return ai != null and ai.has_tactical_order()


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
	if mode == Mode.CLIENT:
		return   # a client's replica instance is not simulated here
	var b := bus as LocationEventBus
	buses.append(b)
	b.tree_exiting.connect(func() -> void: buses.erase(b), CONNECT_ONE_SHOT)
	snapshots.add_bus(b)   # first: replica spawns go out before the ownership messages
	b.ship_spawned.connect(_on_ship_spawned.bind(b))
	b.ship_destroyed.connect(_on_ship_destroyed)
	b.ship_damaged.connect(_on_ship_damaged)
	b.navigation_order_completed.connect(_on_order_completed)
	var rec := local_record()
	# Boot only: a player in warp transit has no bus either (system-warp_transition.md §2).
	if rec != null and rec.controlled_id == 0 and (rec.bus == null or not is_instance_valid(rec.bus)):
		_place(rec, b)


func _place(rec: PlayerRecord, bus: LocationEventBus) -> void:
	if rec.bus == bus:
		return
	rec.bus = bus
	snapshots.on_peer_moved(rec)


## Ownership (system-netcode.md §3.1.1): Ship.owner_peer names the owner; with no owner,
## the player ship and player_fleet ships belong to the server's own peer.
func _on_ship_spawned(ship: Node, bus: LocationEventBus) -> void:
	var id := EntityRegistry.id_of(ship)
	if id == 0:
		return
	var peer := int(ship.get(&"owner_peer")) if ship.get(&"owner_peer") != null else 0
	if peer == 0 and (ship.get(&"is_player") == true or ship.is_in_group("player_fleet")):
		peer = local_peer
	var rec: PlayerRecord = records.get(peer)
	if rec == null:
		return
	rec.owned[id] = true
	if ship.get(&"is_player") == true:
		rec.set_controlled(ship as Ship)
		_place(rec, bus)
		to_peer(rec.peer_id, PlayerState.client_set_controlled, [id], true, 4)
	rec.on_ship_spawned(ship)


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
