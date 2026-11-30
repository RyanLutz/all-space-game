extends Node

## Star light and background layer rules (system-locations.md §4.5, Q2). Headless, prints
## [BackdropCheck] lines and quits. Builds real LocationInstances for sol_start and the first
## `systems` catalog systems (at least one binary) and checks every location:
## one light per star, elevation 35° (kind override honoured), yaw toward the star, energy
## falloff with the floor, star body only inside the first planet orbit, sky bodies from
## geometry (a planet orbit sees its planet), dust everywhere plus debris on belts, one nebula
## per system shared by its locations.
## Godot --headless --path . res://test/BackdropCheck.tscn

@export var systems: int = 30

var _problems: PackedStringArray = []


func _ready() -> void:
	var cfg := LocationDirectory.config()
	var binaries := 0
	var checked := 0
	var nebula_colors := {}
	var ids: Array[StringName] = [&"sol_start"]
	for star: SFStarRecord in StarField.get_destinations():
		if ids.size() > systems:
			break
		ids.append(star.system_id)
	for sys in ids:
		var sys_nebula: Variant = null
		for def: LocationDefinition in LocationDirectory.get_system(sys):
			var inst := LocationInstance.create(self, def, cfg)
			var bd := inst.get_node("Backdrop") as LocationBackdrop
			var stars: Array = def.backdrop.get("stars", [])
			if stars.size() == 2:
				binaries += 1
			_check_lights(def, bd, stars, cfg)
			var neb: Variant = _check_layers(def, bd)
			if sys_nebula == null:
				sys_nebula = neb
			elif neb != sys_nebula:
				_fail("%s nebula %s differs from system nebula %s" % [def.id, neb, sys_nebula])
			checked += 1
			inst.viewport.free()
		nebula_colors[sys_nebula] = true
	_check_override(cfg)
	if binaries == 0:
		_fail("no binary system location checked; raise `systems`")
	_log("%d locations in %d systems (%d binary-star locations), %d distinct nebulae" % [
		checked, ids.size(), binaries, nebula_colors.size()])
	for p in _problems.slice(0, 10):
		_log("PROBLEM " + p)
	_log("RESULT %s" % ("PASS" if _problems.is_empty() else "FAIL (%d)" % _problems.size()))
	get_tree().quit()


func _check_lights(def: LocationDefinition, bd: LocationBackdrop, stars: Array, cfg: LocationsConfig) -> void:
	var lights: Array = bd.get_children().filter(func(n: Node) -> bool: return n is DirectionalLight3D)
	if lights.size() != stars.size():
		_fail("%s: %d lights for %d stars" % [def.id, lights.size(), stars.size()])
		return
	var c: Array = def.backdrop.get("center", [0.0, 0.0])
	for i in stars.size():
		var l := lights[i] as DirectionalLight3D
		var travel := -l.global_basis.z
		var elev := rad_to_deg(asin(-travel.y))
		if absf(elev - cfg.light_min_elevation_deg) > 0.01:
			_fail("%s light %d elevation %.2f" % [def.id, i, elev])
		var off: Array = stars[i].get("position_offset", [0, 0, 0])
		var to_star := Vector3(float(c[0]) + float(off[0]), 0.0, float(c[1]) + float(off[2]))
		var from := Vector3(-travel.x, 0.0, -travel.z).normalized()
		if from.dot(to_star.normalized()) < 0.9999:
			_fail("%s light %d yaw is not toward its star" % [def.id, i])
		var full := float(stars[i].get("light_energy", 1.0)) * cfg.light_energy_scale
		var want := full * clampf(pow(cfg.light_reference_distance / to_star.length(), 2.0), cfg.light_floor, 1.0)
		if absf(l.light_energy - want) > 0.0001 or l.light_energy < full * cfg.light_floor - 0.0001:
			_fail("%s light %d energy %.4f want %.4f" % [def.id, i, l.light_energy, want])
	if stars.size() == 2 and (lights[0] as DirectionalLight3D).light_color.is_equal_approx(
			(lights[1] as DirectionalLight3D).light_color):
		_fail("%s binary lights have the same colour" % def.id)


## Returns the nebula colour (or "none").
func _check_layers(def: LocationDefinition, bd: LocationBackdrop) -> Variant:
	var neb: Variant = "none"
	var star_body := 0
	var planet := 0
	var field := 0
	for root: Node in bd.get_children():
		for n: Node in root.get_children():
			if root.name == "Layer_nebula":
				neb = ((n as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("nebula_color")
			elif root.name == "Layer_star_body":
				star_body += 1
			elif root.name == "Layer_bodies" and n is PlanetBody:
				planet += 1
			elif n is MultiMeshInstance3D:   # asteroid_field roots (duplicate names get renamed)
				field += 1
	var bdd := def.backdrop
	var c: Array = bdd.get("center", [0.0, 0.0])
	var first := INF
	for p: Dictionary in bdd.get("planets", []):
		first = minf(first, float(p.get("orbit_radius", INF)))
	var inside := Vector2(float(c[0]), float(c[1])).length() < first
	var want_star: int = (bdd.get("stars", []) as Array).size() if inside else 0
	if star_body != want_star:
		_fail("%s (%s): %d star bodies, want %d" % [def.id, def.kind, star_body, want_star])
	var want_bodies := LocationBackdrop.visible_bodies(bdd, LocationDirectory.config()).size()
	if planet != want_bodies:
		_fail("%s (%s): %d sky bodies, want %d" % [def.id, def.kind, planet, want_bodies])
	if def.kind == &"planet_orbit" and planet == 0:
		_fail("%s: a planet orbit sees no planet" % def.id)
	if field != (2 if def.kind == &"belt" else 1):   # dust in every kind (2026-11-29) + belt debris
		_fail("%s (%s): %d asteroid fields" % [def.id, def.kind, field])
	return neb


## A kind with override_light_elevation uses its own elevation (0 = along the plane).
func _check_override(cfg: LocationsConfig) -> void:
	var kind := LocationKind.new()
	kind.override_light_elevation = true
	kind.light_min_elevation_deg = 0.0
	var bd := { "center": [10000.0, 0.0], "stars": [{ "position_offset": [0, 0, 0], "light_energy": 1.0 }] }
	var l: Dictionary = LocationBackdrop.star_lights(bd, kind, cfg, &"none")[0]
	var dir: Vector3 = l.direction
	if absf(dir.y) > 0.0001 or dir.dot(Vector3(-1, 0, 0)) < 0.9999:
		_fail("override kind: direction %s, want (-1, 0, 0)" % dir)
	# Far star: energy at the floor.
	bd.center = [cfg.light_reference_distance * 100.0, 0.0]
	var far: Dictionary = LocationBackdrop.star_lights(bd, null, cfg, &"none")[0]
	if absf(far.energy - cfg.light_floor * cfg.light_energy_scale) > 0.0001:
		_fail("far star energy %.4f, want floor" % far.energy)


func _fail(msg: String) -> void:
	_problems.append(msg)


func _log(msg: String) -> void:
	print("[BackdropCheck] " + msg)
