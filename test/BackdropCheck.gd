extends Node

## Star light and background layer rules (system-locations.md §4.5, Q2). Headless, prints
## [BackdropCheck] lines and quits. Builds real LocationInstances for sol_start and the first
## `systems` catalog systems (at least one binary) and checks every location:
## one light per star, elevation 35° (kind override honoured), yaw toward the star, energy
## falloff with the floor, dust everywhere plus debris on belts, no sky layers in the location
## (planets, moons, star and nebula are in the system sky, §4.7). System backdrop: bodies `offset`
## below the Site Plane, radii in range, body sites in the owner band, free sites outside the zones.
## Godot --headless --path . res://test/BackdropCheck.tscn

@export var systems: int = 30

var _problems: PackedStringArray = []


func _ready() -> void:
	var cfg := LocationDirectory.config()
	var binaries := 0
	var checked := 0
	var ids: Array[StringName] = [&"sol_start"]
	for star: SFStarRecord in StarField.get_destinations():
		if ids.size() > systems:
			break
		ids.append(star.system_id)
	for sys in ids:
		for def: LocationDefinition in LocationDirectory.get_system(sys):
			var inst := LocationInstance.create(self, def, cfg)
			var bd := inst.get_node("Backdrop") as LocationBackdrop
			var stars: Array = def.backdrop.get("stars", [])
			if stars.size() == 2:
				binaries += 1
			_check_lights(def, bd, stars, cfg)
			_check_layers(def, bd)
			_check_system_sky(def)
			checked += 1
			inst.viewport.free()
	_check_override(cfg)
	_check_eye_fraction(cfg.system_sky)
	if binaries == 0:
		_fail("no binary system location checked; raise `systems`")
	_log("%d locations in %d systems (%d binary-star locations)" % [checked, ids.size(), binaries])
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


func _check_layers(def: LocationDefinition, bd: LocationBackdrop) -> void:
	var field := 0
	for root: Node in bd.get_children():
		if root.name in [&"Layer_nebula", &"Layer_star_body", &"Layer_bodies"]:
			_fail("%s (%s): location still has %s" % [def.id, def.kind, root.name])
		for n: Node in root.get_children():
			if n is MultiMeshInstance3D:   # asteroid_field roots (duplicate names get renamed)
				field += 1
	if field != (2 if def.kind == &"belt" else 1):   # dust in every kind (2026-11-29) + belt debris
		_fail("%s (%s): %d asteroid fields" % [def.id, def.kind, field])


## System backdrop layout (§4.7): every body top `offset` below the Site Plane, radii in range;
## body sites in their owner's Site Band; free sites outside every Exclusion Zone.
func _check_system_sky(def: LocationDefinition) -> void:
	var sky := LocationDirectory.config().system_sky
	var sys := LocationDirectory.bodies_of(def.system_id)
	var planets: Array = sys.get("planets", [])
	var want := 0
	for p: Dictionary in planets:
		want += 1 + (p.get("moons", []) as Array).size()
	var list := SystemSky.bodies(planets, sky)
	if list.size() != want:
		_fail("%s: %d backdrop bodies, want %d" % [def.id, list.size(), want])
	for b: Dictionary in list:
		var r := float(b.radius)
		var moon := String(b.key).contains("/")
		var lo := sky.moon_radius_min if moon else sky.planet_radius_min
		var hi := sky.moon_radius_max if moon else sky.planet_radius_max
		if r < lo - 0.01 or r > hi + 0.01:
			_fail("%s: body %s radius %.0f out of range" % [def.id, b.key, r])
		if absf(-(b.pos as Vector3).y - r - sky.offset) > 0.01:
			_fail("%s: body %s top not `offset` below the Site Plane" % [def.id, b.key])
	if def.owner_body.is_empty():
		if SystemLayout.inside_any(def.system_position, SystemLayout.zones(sys, sky)):
			_fail("%s (%s): free site inside an Exclusion Zone" % [def.id, def.kind])
		return
	var parts := def.owner_body.split("/")
	var owner: Dictionary = planets[int(parts[0])]
	var opos := SystemLayout.orbit_pos(owner)
	if parts.size() > 1:
		owner = (owner.moons as Array)[int(parts[1])]
		opos += SystemLayout.orbit_pos(owner)
	var d := Vector2(def.system_position.x - opos.x, def.system_position.z - opos.z).length()
	var orr := float(owner.display_radius)
	if d < sky.inner_ratio * orr - 0.5 or d > sky.outer_ratio * orr + 0.5:
		_fail("%s: site %.0f from owner %s, band %.0f..%.0f" % [def.id, d, def.owner_body,
			sky.inner_ratio * orr, sky.outer_ratio * orr])
	if absf(def.owner_distance - d) > 0.5:
		_fail("%s: owner_distance %.0f, real %.0f" % [def.id, def.owner_distance, d])


## Obstacle push-out: a point inside the circle goes to its edge (y kept); one outside stays.
func _check_eye_fraction(_sky: SystemSkyConfig) -> void:
	var obs := [[Vector3(0, -50, 0), 10.0]]
	if absf(SystemLayout.push_out(Vector3(3, 0, 0), obs).length() - 10.0) > 0.001:
		_fail("push_out does not reach the clearance circle")
	if not SystemLayout.push_out(Vector3(20, 0, 0), obs).is_equal_approx(Vector3(20, 0, 0)):
		_fail("push_out moved an outside point")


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
