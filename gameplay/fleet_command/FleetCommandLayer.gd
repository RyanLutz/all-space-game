extends Node
class_name FleetCommandLayer

## UI / fleet subsystem container. Replaces the programmatically-built
## fleet-command layer in GameOrchestrator with a maintainable scene.

func _ready() -> void:
	$TacticalInputHandler.set_selection_state($SelectionState)
	$FormationController.set_escort_queue($EscortQueue)
	$TacticalUI/ContextMenu.set_escort_queue($EscortQueue)
