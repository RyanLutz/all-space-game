extends Control

## Manual test of the station builder. Optional flags (after --), for screenshots only:
## --sample  load station A;  --ghost  show a ghost next to the hub;  --select  select the hub (after --sample).

const WEST_OF_HUB := Vector3(-75.0, 0.0, 75.0)
const HUB_CENTRE := Vector3(75.0, 0.0, 75.0)


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var ui: StationBuilder = $StationBuilder
	await get_tree().process_frame
	await get_tree().process_frame
	if "--sample" in args:
		ui.load_reference()
	if "--ghost" in args:
		ui.model.set_module(&"independent_hangar_bay")
		ui._mouse_in = true
		ui.update_ghost(WEST_OF_HUB)
	if "--select" in args:
		ui.model.set_tool(&"select")
		ui.select_at_world(HUB_CENTRE)
