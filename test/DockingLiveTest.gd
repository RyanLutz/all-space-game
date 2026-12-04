extends Node

## Live test (D3): Main.tscn at the start location. With `--dock` it presses the dock key logic after
## a few seconds (request_dock for the nearest station) and logs the dock states. With
## `--undock-after <sec>` it sends request_undock that many seconds after the ship is docked.
## Use with movie mode for screenshots. Flags after `--`.

const _MAIN := preload("res://Main.tscn")

var _dock := false
var _undock_after := -1.0
var _docked_t := -1.0
var _t := 0.0
var _sent := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_dock = "--dock" in args
	var i := args.find("--undock-after")
	if i >= 0 and i + 1 < args.size():
		_undock_after = float(args[i + 1])
	add_child(_MAIN.instantiate())
	GameEventBus.dock_state_changed.connect(func(id: int, state: StringName, info: Dictionary) -> void:
		print("[DockingLive] t %.1f %d %s %s" % [_t, id, state, info.get("reason", info.get("ahead", ""))])
		if state == &"docked" and info.get("controlled", false):
			_docked_t = _t)


func _process(delta: float) -> void:
	_t += delta
	if _dock and not _sent and _t > 3.0:
		var ship := PlayerState.get_active_ship()
		if ship != null:
			_sent = true
			var key := DockPanel.nearest_station_key(ship.global_position, EntityRegistry.of(ship).query(&"station"))
			print("[DockingLive] dock request: '%s' ship at %s" % [key, ship.global_position])
			GameEventBus.request_dock.emit(key)
	if _docked_t >= 0.0 and _undock_after >= 0.0 and _t - _docked_t >= _undock_after:
		_undock_after = -1.0
		GameEventBus.request_undock.emit([])
	var ship2 := PlayerState.get_active_ship()
	if ship2 != null and fmod(_t, 5.0) < delta:
		print("[DockingLive] t %.1f pos %s speed %.1f" % [_t, ship2.global_position, ship2.linear_velocity.length()])
