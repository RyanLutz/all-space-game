extends Node

## User decision 2026-11-24 (3): an authored location must not change seeded generation.
## For several systems it builds LocationDirectory's output twice: once with every authored
## location hidden from ContentRegistry ("without") and once normally ("with"). Every
## generated id must be present in both, in the same order, with identical contents. The
## raw generator runs before and after to show that no RNG state is shared. Instance spawns use a per-location seed
## (hash(galaxy_seed + location id), LocationManager._activate), so equal definitions give
## equal spawns. Prints [LocationSeedCheck] lines and quits.
## Headless: Godot --headless --path . res://test/LocationSeedCheck.tscn

@export var extra_systems: int = 5


func _ready() -> void:
	var seed: int = StarField.get_galaxy_seed()
	var systems: Array[StringName] = [&"sol_start"]
	for star: SFStarRecord in StarField.get_destinations():
		if systems.size() > extra_systems:
			break
		if star.system_id != &"sol_start":
			systems.append(star.system_id)
	var cfg := SolarSystemGenerator.load_archetype_config()
	var failures := 0
	for sys in systems:
		var before := _dump(SolarSystemGenerator.new().generate(String(sys), seed, cfg)["locations"])
		var hidden: Dictionary = ContentRegistry.locations.duplicate()
		ContentRegistry.locations.clear()
		LocationDirectory._systems.clear()
		var without := _dump(LocationDirectory.get_system(sys))
		ContentRegistry.locations.merge(hidden)
		LocationDirectory._systems.clear()
		var merged := _dump(LocationDirectory.get_system(sys))
		var after := _dump(SolarSystemGenerator.new().generate(String(sys), seed, cfg)["locations"])
		var authored: Array = []
		for d: LocationDefinition in ContentRegistry.get_locations_for_system(sys):
			authored.append(String(d.id))
		var gen_ids: Array = without.keys()
		var merged_gen_ids: Array = merged.keys().filter(func(id: String) -> bool: return id not in authored)
		var same_ids: bool = gen_ids == merged_gen_ids
		var diff: Array = []
		for id: String in gen_ids:
			if merged.get(id) != without[id] or without[id] != before.get(id):
				diff.append(id)
		var stable: bool = before == after
		var ok: bool = same_ids and diff.is_empty() and stable
		if not ok:
			failures += 1
		_log("%s: generated %d, authored %s | with/without ids+order equal %s | changed contents %s | generator repeat equal %s -> %s" % [
			sys, gen_ids.size(), authored, same_ids, diff, stable, "PASS" if ok else "FAIL"])
	_log("RESULT %s (%d systems, galaxy seed %d)" % ["PASS" if failures == 0 else "FAIL", systems.size(), seed])
	get_tree().quit()


## id → serialized script properties, in order.
func _dump(defs: Array) -> Dictionary:
	var out: Dictionary = {}
	for d: LocationDefinition in defs:
		var parts: PackedStringArray = []
		for p in d.get_property_list():
			if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				parts.append("%s=%s" % [p.name, var_to_str(d.get(p.name))])
		out[String(d.id)] = "|".join(parts)
	return out


func _log(msg: String) -> void:
	print("[LocationSeedCheck] %s" % msg)
