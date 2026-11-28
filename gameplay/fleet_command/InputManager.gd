extends Node
class_name InputManager

## Client producer of ShipCommands (system-command_input.md).
##
## Each physics tick it builds one ShipCommand for the controlled ship and sends
## it through CommandSender. In Pilot mode the command carries WASD thrust, the
## cursor aim point and the fire buttons. In every other mode, during a cinematic and
## while the system map is open (B-11), it sends a neutral command (no thrust, no fire, aim held). It never writes
## into a ship. The game mode is owned by PlayerState; this node only listens.
##
## Needs a reference to the GameCamera for cursor-to-world conversion.

## Runs before the server half (Session, -10) so this tick's command applies this tick.
const BUILD_PRIORITY := -20

var _current_mode: String = "pilot"
var _player_ship: Node = null
var _camera = null
var _cinematic_active: bool = false
var _system_map_open: bool = false
var _fire_mask: int = 0
var _last_aim: Vector3 = Vector3.ZERO
var _tick: int = 0
var _sender: CommandSender = null

var _event_bus: Node
var _player_state: Node


func _ready() -> void:
	process_physics_priority = BUILD_PRIORITY
	_event_bus = GameEventBus
	_player_state = PlayerState

	_sender = CommandSender.new()
	_sender.name = "CommandSender"
	add_child(_sender)

	if _event_bus:
		_event_bus.player_ship_changed.connect(_on_player_ship_changed)
		_event_bus.cinematic_active_changed.connect(_on_cinematic_active_changed)
		_event_bus.game_mode_changed.connect(_on_game_mode_changed)
		_event_bus.system_map_toggled.connect(func(open: bool) -> void:
			_system_map_open = open
			_fire_mask = 0)

	if _player_state:
		_current_mode = _player_state.game_mode
		if _player_state.active_ship:
			_on_player_ship_changed(_player_state.active_ship)


func set_camera(camera) -> void:
	_camera = camera


func current_mode() -> String:
	return _current_mode


func _physics_process(_delta: float) -> void:
	_tick += 1
	if _player_ship == null or not is_instance_valid(_player_ship):
		return

	var cmd: ShipCommand
	if _pilot_input():
		cmd = ShipCommand.new()
		cmd.thrust = Input.get_axis("move_backward", "move_forward")
		cmd.strafe = Input.get_axis("move_left", "move_right")
		if _camera and _camera.has_method("get_cursor_world_position"):
			_last_aim = _camera.get_cursor_world_position()
		cmd.aim_point = _last_aim
		cmd.fire_mask = _fire_mask
		cmd.pilot = true
	else:
		cmd = ShipCommand.neutral(_last_aim)
	cmd.tick = _tick
	_sender.send(cmd)


func _unhandled_input(event: InputEvent) -> void:
	if not _pilot_input():
		return
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		var bit := -1
		if e.button_index == MOUSE_BUTTON_LEFT:
			bit = 0
		elif e.button_index == MOUSE_BUTTON_RIGHT:
			bit = 1
		if bit >= 0:
			_fire_mask = (_fire_mask | (1 << bit)) if e.pressed else (_fire_mask & ~(1 << bit))


## The player drives the ship directly: Pilot mode, no cinematic, no system map.
func _pilot_input() -> bool:
	return _current_mode == "pilot" and not _cinematic_active and not _system_map_open


func _on_player_ship_changed(ship: Node) -> void:
	_player_ship = ship
	_fire_mask = 0
	if ship is Node3D and ship.is_inside_tree():
		_last_aim = (ship as Node3D).global_position - (ship as Node3D).global_transform.basis.z * 100.0
		_last_aim.y = 0.0


func _on_game_mode_changed(_old_mode: String, new_mode: String) -> void:
	_current_mode = new_mode
	_fire_mask = 0


func _on_cinematic_active_changed(active: bool) -> void:
	_cinematic_active = active
	_fire_mask = 0
