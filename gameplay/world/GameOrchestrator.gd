extends Node
class_name GameOrchestrator

## Main-scene coordinator. Loads the player identity from world_config.tres and
## wires the fleet-command layer. Location loading, spawning and warp transfers
## belong to LocationManager (system-locations.md §3).

func _ready() -> void:
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	if world_cfg == null:
		push_error("[GameOrchestrator] Cannot load world_config.tres")
		return
	# No save file yet — future: load_save() instead.
	PlayerState.new_game(world_cfg.orchestrator)
	_setup_fleet_command()


func _setup_fleet_command() -> void:
	const FCL := preload("res://gameplay/fleet_command/FleetCommandLayer.tscn")
	var fcl := FCL.instantiate()
	add_child(fcl)
	var camera := get_parent().get_node_or_null("GameCamera")
	if camera:
		fcl.get_node("InputManager").set_camera(camera)
