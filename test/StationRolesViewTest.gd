extends Node3D

## Look at one generated station of every role from above (movie mode screenshot).
## Run: Godot --path . res://test/StationRolesViewTest.tscn
## Not a check: it only builds the stations and frames them.

const ROLES: Array[StringName] = [&"outpost", &"mining", &"manufacturing", &"shipyard", &"trade_hub", &"garrison"]
const SPACING_M := 1900.0
const COLUMNS := 3


func _ready() -> void:
	var entries: Array = []
	for i in ROLES.size():
		entries.append({
			"type": "station", "role": String(ROLES[i]), "count_min": 1, "count_max": 1,
			"center": [(i % COLUMNS) * SPACING_M, (i / COLUMNS) * SPACING_M],
		})
	LocationSpawner.run(self, entries, RandomNumberGenerator.new(), null, 1000, 100)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = SPACING_M * 2.0 + 700.0
	cam.position = Vector3(SPACING_M * (COLUMNS - 1) * 0.5, 4000.0, SPACING_M * 0.5)
	cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	cam.far = 9000.0
	add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-80.0, 0.0, 0.0)
	sun.shadow_enabled = false
	sun.light_energy = 1.1
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.02, 0.03, 0.05)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.75, 0.8)
	env.environment.ambient_light_energy = 0.6
	add_child(env)
	for st in get_children():
		if st is Station:
			print("[StationRolesView] %s role %s modules %d" % [st.name, st.role, st.get_child_count()])
