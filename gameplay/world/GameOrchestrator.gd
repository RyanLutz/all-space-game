extends Node
class_name GameOrchestrator

## Main-scene coordinator. Wires the client fleet-command layer. The player identity
## (new game) is created by Session from world_config.tres. Location loading, spawning and warp transfers
## belong to LocationManager (system-locations.md §3).

func _ready() -> void:
	_setup_fleet_command()


func _setup_fleet_command() -> void:
	const FCL := preload("res://gameplay/fleet_command/FleetCommandLayer.tscn")
	var fcl := FCL.instantiate()
	add_child(fcl)
	var camera := get_parent().get_node_or_null("GameCamera")
	if camera:
		fcl.get_node("InputManager").set_camera(camera)
