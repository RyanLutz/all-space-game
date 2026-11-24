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
var _cinematic_active: bool = false
var _registry: EntityRegistry = null
var _perf: Node


func _ready() -> void:
	process_physics_priority = APPLY_PRIORITY
	_perf = PerformanceMonitor
	var cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	if cfg and cfg.net:
		_timeout_ticks = cfg.net.command_timeout_ticks
	GameEventBus.cinematic_active_changed.connect(func(a: bool): _cinematic_active = a)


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
	if _registry == null:
		_registry = EntityRegistry.of(self)
	_perf.begin("Net.apply_commands")
	for id in _latest.keys():
		var ship := _registry.get_entity(id) as Ship
		if ship == null:
			_latest.erase(id)
			_last_rx_tick.erase(id)
			continue
		# ponytail: the P2 warp cinematic (GameOrchestrator) writes inputs itself;
		# commands pause while it runs. Deleted with that cinematic in P3.
		if _cinematic_active:
			continue
		var cmd: ShipCommand = _latest[id]
		if _server_tick - int(_last_rx_tick[id]) > _timeout_ticks:
			cmd = ShipCommand.neutral(cmd.aim_point)
		ship.input_forward = cmd.thrust
		ship.input_strafe = cmd.strafe
		ship.input_aim_target = cmd.aim_point
		for i in ship.input_fire.size():
			ship.input_fire[i] = cmd.is_firing(i)
		var warp := ship.get_node_or_null("WarpDrive") as WarpDrive
		if warp:
			warp.set_warp_key(cmd.warp_held)
	_perf.end("Net.apply_commands")
