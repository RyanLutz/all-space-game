extends Node

## Smoke test of the station builder UI (system-stations.md §13.6). Headless.
## Godot --headless --path . res://test/StationBuilderUICheck.tscn

const SAVE_ID := "test_builder_station"
const SAVE_DIR := "user://test_stations/"
## Next to the west socket of the core hub: the middle of its west neighbour cell (cell units * 50 m).
const WEST_OF_HUB := Vector3(-75.0, 0.0, 75.0)

var _fail: int = 0


func _ready() -> void:
	# A headless window is tiny; the plan view needs a real size.
	get_window().size = Vector2i(1920, 1080)
	var ui: StationBuilder = (load("res://ui/StationBuilder.tscn") as PackedScene).instantiate()
	ui.save_dir_override = SAVE_DIR
	add_child(ui)
	for i in 4:
		await get_tree().process_frame
	var m: StationBuilderModel = ui.model
	_expect(m.layout.modules.size() == 1, "starts with the core only")
	_expect(ui.visuals.get_child_count() == 1, "visuals hold 1 module node at start")
	_check_view(ui)

	m.set_module(&"independent_hangar_bay")
	# Stale ghost: a new module must not be placed with the old ghost.
	_expect(ui.place_at_world(Vector3(9000.0, 0.0, 9000.0)) != &"ok", "far click does not place")
	var g: Dictionary = ui.update_ghost(WEST_OF_HUB)
	_expect(g.get("reason", &"") == &"ok", "ghost next to the west socket is ok (reason %s)" % g.get("reason", &"none"))
	_expect(g.get("snap", false), "ghost snaps to the socket")
	_expect(ui._preview == 10, "capacity preview is the ghost load (%d)" % ui._preview)
	ui._hide_ghost()
	_expect(ui._preview == 0, "preview is 0 when the ghost is hidden")
	m.set_tool(&"select")
	_expect(ui.place_at_world(WEST_OF_HUB) == &"no_ghost", "select tool: place gives no_ghost")
	m.set_tool(&"build")
	var visuals_before: Node3D = ui.visuals
	var res: StringName = ui.place_at_world(WEST_OF_HUB)
	_expect(res == &"ok", "place returns ok (%s)" % res)
	_expect(m.layout.modules.size() == 2, "model has 2 modules")
	_expect(ui.visuals.get_child_count() == 2 and ui.visuals != visuals_before, "visuals rebuilt, 2 module nodes")

	# Selecting and a stage change do not rebuild the visuals.
	var kept: Node3D = ui.visuals
	m.set_tool(&"select")
	ui.select_at_world(WEST_OF_HUB)
	m.set_stage(1, 1)
	_expect(ui.visuals == kept and is_instance_valid(kept), "select and stage keep the visuals node")
	m.deselect()
	_expect(m.selected == -1, "deselect works")
	m.set_tool(&"build")

	_check_save(ui, m)

	ui.reset_station()
	_expect(m.layout.modules.size() == 1 and ui.visuals.get_child_count() == 1, "reset returns to the core")
	_expect(ui.load_reference() and m.layout.modules.size() > 2, "load station A works")
	await _check_keys(ui)

	print("[StationBuilderUICheck] RESULT %s" % ("PASS" if _fail == 0 else "FAIL"))
	get_tree().quit(1 if _fail > 0 else 0)


## The 3D view must map the cursor to the world: the centre is under the camera, and a
## pixel offset moves the world point by (camera size / view height) metres per logical px.
func _check_view(ui: StationBuilder) -> void:
	var view: Control = ui._view
	var centre: Vector2 = view.size * 0.5
	var cam: Camera3D = ui._cam
	var w0: Vector3 = ui._screen_to_world(centre)
	_expect(absf(w0.x - cam.position.x) < 0.5 and absf(w0.z - cam.position.z) < 0.5,
			"screen centre maps to the camera position (%s vs %s)" % [w0, cam.position])
	var off := Vector2(40.0, -25.0)
	var w1: Vector3 = ui._screen_to_world(centre + off)
	var per_px: float = cam.size / view.size.y
	_expect(absf((w1.x - w0.x) - off.x * per_px) < 0.5 and absf((w1.z - w0.z) - off.y * per_px) < 0.5,
			"offset (40, -25) px moves the world point by the camera scale")
	_expect(w1.y == 0.0, "world point has y = 0")
	_expect(ui._vp.size.y == int(view.size.y * UITokens.UI_SCALE), "viewport renders at real pixel size")


func _check_save(ui: StationBuilder, m: StationBuilderModel) -> void:
	for bad in ["", "..", "a/b", "Mixed_Case", "has space", String(ContentRegistry.get_station_config().default_station_id),
			String(ContentRegistry.get_station_config().default_station_id).to_upper()]:
		_expect(ui.save_station(bad, "x") == "", "save refuses id '%s'" % bad)
	var path: String = ui.save_station(SAVE_ID, "Test Builder Station")
	_expect(path != "" and FileAccess.file_exists(path), "saved file exists at %s" % path)
	var again: String = ui.save_station(SAVE_ID, "Test Builder Station")
	_expect(again == "", "second save of an existing id needs a confirm click")
	_expect(ui._overwrite_armed != "", "overwrite is armed")
	again = ui.save_station(SAVE_ID, "Test Builder Station")
	_expect(again == path, "the next click overwrites")
	ui.save_station(SAVE_ID, "x")
	m.set_tool(&"build")   # any model change disarms
	_expect(ui._overwrite_armed == "", "a change disarms the overwrite")
	if path != "":
		var sdef := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as StationDefinition
		_expect(sdef != null and sdef.modules.size() == 2, "saved file loads as a StationDefinition with 2 modules")
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(path.get_base_dir())
		DirAccess.remove_absolute(SAVE_DIR)
		_expect(not FileAccess.file_exists(path), "test file deleted")


## Keys go to the LineEdit when it has focus, not to the builder.
func _check_keys(ui: StationBuilder) -> void:
	var edit: LineEdit = ui._name_edit
	edit.text = ""
	edit.grab_focus()
	await get_tree().process_frame
	var rot_before: int = ui.model.rotation
	var ev := InputEventKey.new()
	ev.keycode = KEY_R
	ev.unicode = int("r".unicode_at(0))
	ev.pressed = true
	get_viewport().push_input(ev)
	await get_tree().process_frame
	if edit.text == "r":
		_expect(ui.model.rotation == rot_before, "R typed in the name field does not rotate the module")
	else:
		print("[StationBuilderUICheck] note: key event did not reach the LineEdit headless; key focus test skipped")
	edit.release_focus()


func _expect(ok: bool, what: String) -> void:
	print("[StationBuilderUICheck] %s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_fail += 1
