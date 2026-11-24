extends Node
class_name CommandSender

## Delivers ShipCommands from the client to the server (system-command_input.md §3).
##
## P2–P4 (single player): send() is a direct call. The server half lives in this
## node too: it stores the latest command per controlled ship and copies it into
## Ship.input_* once per physics tick, before ships and AI run. In P5 send()
## becomes an unreliable-ordered RPC and the server half moves to the session.

## Server half runs before InputManager-free nodes (0) but after the client
## builder (InputManager, -20), so the command of this tick applies this tick.
const APPLY_PRIORITY := -10

var _latest: Dictionary = {}        # net_id → ShipCommand
var _last_rx_tick: Dictionary = {}  # net_id → server tick of the last received command
var _server_tick: int = 0
var _timeout_ticks: int = 10
var _perf: Node


func _ready() -> void:
	process_physics_priority = APPLY_PRIORITY
	_perf = PerformanceMonitor
	var cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	if cfg and cfg.net:
		_timeout_ticks = cfg.net.command_timeout_ticks


# ─── Client API ───────────────────────────────────────────────────────────────

func send(ship_net_id: int, cmd: ShipCommand) -> void:
	_receive(ship_net_id, cmd)


# ─── Server half ──────────────────────────────────────────────────────────────

func _receive(ship_net_id: int, cmd: ShipCommand) -> void:
	var prev: ShipCommand = _latest.get(ship_net_id)
	if prev != null and cmd.tick < prev.tick:
		return   # stale
	_latest[ship_net_id] = cmd
	_last_rx_tick[ship_net_id] = _server_tick


func _physics_process(_delta: float) -> void:
	_server_tick += 1
	if _latest.is_empty():
		return
	# Resolved each tick: the shown instance changes on warp (system-locations.md §3.1).
	var registry := EntityRegistry.of(self)
	_perf.begin("Net.apply_commands")
	for id in _latest.keys():
		var ship := registry.get_entity(id) as Ship
		if ship == null:
			_latest.erase(id)
			_last_rx_tick.erase(id)
			continue
		var cmd: ShipCommand = _latest[id]
		if _server_tick - int(_last_rx_tick[id]) > _timeout_ticks:
			cmd = ShipCommand.neutral(cmd.aim_point)
		ship.input_forward = cmd.thrust
		ship.input_strafe = cmd.strafe
		ship.input_aim_target = cmd.aim_point
		for i in ship.input_fire.size():
			ship.input_fire[i] = cmd.is_firing(i)
		if cmd.pilot:
			_cancel_own_order(ship, id)
	_perf.end("Net.apply_commands")


## N-20: direct control in Pilot mode cancels the ship's own pending tactical order
## (system-command_input.md §3 step 6).
func _cancel_own_order(ship: Ship, id: int) -> void:
	var ai := ship.get_node_or_null("AIController") as AIController
	if ai == null or not ai.has_tactical_order():
		return
	print("[CommandSender] N-20: pilot control cancels the pending order of ship %d" % id)
	LocationEventBus.of(ship).request_tactical_stop.emit([id])
