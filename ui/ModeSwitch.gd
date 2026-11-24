extends Control
class_name ModeSwitch

## Always-visible mode indicator. Listens to GameEventBus.game_mode_changed.
## The mode owner is PlayerState (audit N-13); set_mode() asks it for a change.
##
## ModeSwitch never holds references to PilotHUD or TacticalHUD.
## Those scenes listen for game_mode_changed and show/hide themselves.
##
## Mode strings: "pilot" | "tactical"

const MODE_PILOT    := "pilot"
const MODE_TACTICAL := "tactical"

var _current_mode: String = MODE_PILOT
var _event_bus: Node


func _ready() -> void:
	_event_bus = GameEventBus
	if _event_bus:
		_event_bus.game_mode_changed.connect(_on_game_mode_changed)
	_current_mode = PlayerState.game_mode

	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _on_game_mode_changed(_old_mode: String, new_mode: String) -> void:
	_current_mode = new_mode


## Ask the mode owner for a specific mode.
func set_mode(mode: String) -> void:
	PlayerState.request_mode(mode)


func get_current_mode() -> String:
	return _current_mode
