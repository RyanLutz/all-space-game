extends Node
class_name FleetCommandLayer

## Client fleet-command container: input, selection, Tactical UI. The per-player
## EscortQueue / StanceController / FormationController are server-side in the
## PlayerRecord (system-fleet_command.md, P5).

func _ready() -> void:
	$TacticalInputHandler.set_selection_state($SelectionState)
