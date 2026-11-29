extends "res://test/PilotLoopTest.gd"

## PilotLoopTest with the game's Pilot HUD (ui/PilotHUD.tscn) on top (D-25: the old
## ui/pilot/PilotHUD.gd is deleted). The HUD binds to PlayerState.active_ship on ready.

const PilotHUDScene := preload("res://ui/PilotHUD.tscn")


func _ready() -> void:
	super()
	var pilot_layer := CanvasLayer.new()
	pilot_layer.name = "PilotHUDLayer"
	pilot_layer.layer = 20
	add_child(pilot_layer)
	var hud := PilotHUDScene.instantiate()
	hud.name = "PilotHUD"
	pilot_layer.add_child(hud)
