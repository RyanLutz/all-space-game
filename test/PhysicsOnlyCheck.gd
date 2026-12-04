extends Node

## Physics-only motion guard (system-physics_and_movement.md §2.1). Scans gameplay/, core/, ui/
## for writes to position / rotation / basis / transform / linear or angular velocity and impulse
## calls, and fails when a file has more of them than its reviewed count in ALLOWED (also when a
## file is not listed). A new write must be checked against the §2.1 exception table (ships move
## only by thrust and torque) before its count goes up here. Prints [PhysicsOnlyCheck] lines and
## quits (exit code 1 on FAIL).
## Headless: Godot --headless --path . res://test/PhysicsOnlyCheck.tscn
## Source scan with DirAccess: editor / headless only (exports remap files).

const ROOTS: Array[String] = ["res://gameplay", "res://core", "res://ui"]

## Reviewed write counts per file. Ship motion: only the §2.1 exceptions.
const ALLOWED: Dictionary = {
	# Ship motion exceptions (§2.1)
	"res://gameplay/entities/ShipFactory.gd": 5,      # spawn state: position, y, yaw, initial velocity; EngineEmpty marker placement on its part
	"res://gameplay/physics/SpaceBody.gd": 3,         # Y = 0 backstop; apply_impulse_at (no caller)
	"res://gameplay/net/SnapshotClient.gd": 1,        # replicas copy the server state
	"res://gameplay/world/LocationManager.gd": 1,     # client asteroid replica yaw (spawn)
	# Not ships: visuals, cameras, UI, projectiles, asteroids, debris, map data
	"res://core/starfield/StarField.gd": 3,
	"res://gameplay/ai/AIController.gd": 4,           # its own _spawn_position field, not the ship
	"res://gameplay/camera/GameCamera.gd": 13,
	"res://gameplay/effects/BeamRenderer.gd": 2,
	"res://gameplay/effects/EffectsUtils.gd": 1,
	"res://gameplay/effects/FoldCharge.gd": 4,
	"res://gameplay/effects/LightAtomNode.gd": 1,
	"res://gameplay/effects/MeshAtomNode.gd": 7,
	"res://gameplay/effects/ParticleAtomNode.gd": 2,
	"res://gameplay/effects/WarpEffect.gd": 1,
	"res://gameplay/effects/WarpStreakView.gd": 10,   # stand-ins, camera (+ cut match pose 2026-11-30), lights, nebula, sky bodies: visual nodes in the streak view's own world
	"res://gameplay/weapons/GuidedProjectilePool.gd": 5,
	"res://gameplay/weapons/HardpointComponent.gd": 1,
	"res://gameplay/world/Asteroid.gd": 2,
	"res://gameplay/world/Debris.gd": 1,
	"res://gameplay/world/LocationBackdrop.gd": 5,
	"res://gameplay/world/LocationSpawner.gd": 1,        # asteroid spawn position (the station stub position write moved to Station.gd)
	"res://gameplay/world/Planet.gd": 3,
	"res://gameplay/world/SolarSystemGenerator.gd": 1,
	"res://gameplay/world/StationBuilderModel.gd": 2, # the builder's own quarter-turn counter `rotation` (an int, not a body)
	"res://gameplay/world/LocationDirectory.gd": 1,     # system map position of a location definition (data)
	"res://gameplay/world/SystemSky.gd": 6,             # sky stars, bodies, camera and nebula in the sky viewport world
	"res://gameplay/world/Station.gd": 4,             # static body placed once before it enters the tree (1); module node and collision shape transforms set at build (2); spin turns a visual node basis (1)
	"res://ui/StationBuilder.gd": 10,                  # builder view: camera, grid, module and ghost nodes in its own SubViewport world, and UI panel positions; no ship or body
	"res://ui/debug/PerformanceOverlay.gd": 1,
	"res://ui/galactic_map/GalaxyContainer.gd": 9,
	"res://ui/galactic_map/GalaxyStar.gd": 3,
	"res://ui/tactical/ContextMenu.gd": 1,
}

const PATTERN := "(global_position|position|rotation|global_rotation|basis|transform|global_transform|linear_velocity|angular_velocity)(\\.[xyz])?\\s*(=|\\+=|-=|\\*=)[^=]|apply_(central_)?impulse|apply_torque_impulse|look_at\\(|set_axis_velocity"


func _ready() -> void:
	var re := RegEx.create_from_string(PATTERN)
	var counts: Dictionary = {}
	for root in ROOTS:
		_scan(root, re, counts)
	var fails := 0
	for path: String in counts:
		var allowed := int(ALLOWED.get(path, 0))
		var n: int = (counts[path] as Array).size()
		if n > allowed:
			fails += 1
			print("[PhysicsOnlyCheck] FAIL %s: %d motion writes, %d reviewed" % [path, n, allowed])
			for l: String in counts[path]:
				print("[PhysicsOnlyCheck]        %s" % l)
		elif n < allowed:
			print("[PhysicsOnlyCheck] note %s: %d writes, %d reviewed (lower the count)" % [path, n, allowed])
	print("[PhysicsOnlyCheck] %s (%d files with writes, %d over)" % [
		"PASS" if fails == 0 else "FAIL", counts.size(), fails])
	get_tree().quit(1 if fails > 0 else 0)


func _scan(dir_path: String, re: RegEx, counts: Dictionary) -> void:
	for d in DirAccess.get_directories_at(dir_path):
		_scan(dir_path.path_join(d), re, counts)
	for f in DirAccess.get_files_at(dir_path):
		if not f.ends_with(".gd"):
			continue
		var path := dir_path.path_join(f)
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var code := lines[i].split("#")[0]
			if code.strip_edges().begins_with("var ") or re.search(code) == null:
				continue
			if not counts.has(path):
				counts[path] = []
			(counts[path] as Array).append("%d: %s" % [i + 1, code.strip_edges()])
