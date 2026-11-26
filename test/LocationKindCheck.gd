extends Node

## Location kinds as data (system-locations.md §5.1, Q1). Headless, prints [LocationKindCheck]
## lines and quits:
## 1. Golden: generated locations of sol_start + `systems` destinations (every script property,
##    backdrop as md5) equal test/location_golden.txt. `-- --write-golden` rewrites the file
##    after an intended generation change.
## 2. Random placement: a throwaway kind (not shipped content) added to ContentRegistry with the
##    "random" placement and a chance gives locations within its distance range, with its spawn
##    table, deterministic, and every other location still equals the golden file.
## Godot --headless --path . res://test/LocationKindCheck.tscn

@export var systems: int = 20

const GOLDEN := "res://test/location_golden.txt"


func _ready() -> void:
	var ok := _golden()
	ok = _random_kind() and ok
	_log("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit()


func _system_ids() -> Array[StringName]:
	var out: Array[StringName] = [&"sol_start"]
	for star: SFStarRecord in StarField.get_destinations():
		if out.size() > systems:
			break
		if star.system_id != &"sol_start":
			out.append(star.system_id)
	return out


func _generate(sys: StringName) -> Array:
	return SolarSystemGenerator.new().generate(String(sys), StarField.get_galaxy_seed(),
		SolarSystemGenerator.load_archetype_config())["locations"]


func _golden() -> bool:
	var lines: PackedStringArray = []
	for sys in _system_ids():
		for d: LocationDefinition in _generate(sys):
			lines.append(_line(d))
	var text := "\n".join(lines) + "\n"
	if "--write-golden" in OS.get_cmdline_user_args():
		var f := FileAccess.open(GOLDEN, FileAccess.WRITE)
		f.store_string(text)
		_log("golden written: %d locations" % lines.size())
		return true
	var expected := FileAccess.get_file_as_string(GOLDEN).split("\n", false)
	var diff := 0
	for i in maxi(expected.size(), lines.size()):
		var a: String = expected[i] if i < expected.size() else "<none>"
		var b: String = lines[i] if i < lines.size() else "<none>"
		if a != b:
			diff += 1
			if diff <= 5:
				_log("DIFF line %d\n  golden: %s\n  now:    %s" % [i + 1, a, b])
	_log("golden: %d locations now, %d in file, %d lines differ" % [lines.size(), expected.size(), diff])
	return diff == 0


func _random_kind() -> bool:
	var k := LocationKind.new()
	k.order = -5   # before every kind: random placement must still shift nothing
	k.placement = "random"
	k.id_format = "derelict_{n}"
	k.name_format = "Derelict {n}"
	k.count_min = 1
	k.count_max = 4
	k.chance = 0.7
	k.distance = 20000.0
	k.distance_max = 40000.0
	k.spawn_tables = [{ "type": "asteroids", "count": 5, "area_radius": 800.0, "center": [0.0, 0.0] }]
	ContentRegistry.location_kinds["zz_test_derelict"] = k
	var others: PackedStringArray = []
	var found := 0
	var bad: Array = []
	for sys in _system_ids():
		var defs := _generate(sys)
		var again := _generate(sys)
		var n := 0
		var m := defs.filter(func(d: LocationDefinition) -> bool: return d.kind == &"zz_test_derelict").size()
		for i in defs.size():
			var d: LocationDefinition = defs[i]
			if _line(d) != _line(again[i]):
				bad.append("%s not deterministic" % d.id)
			if d.kind != &"zz_test_derelict":
				others.append(_line(d))
				continue
			n += 1
			found += 1
			var r := d.system_position.length()
			if String(d.id) != "%s/derelict_%d" % [sys, n] or r < 20000.0 or r > 40000.0 \
					or d.spawn_tables != k.spawn_tables or i < defs.size() - m:   # random kinds come last on the map
				bad.append("%s r=%.0f" % [d.id, r])
	ContentRegistry.location_kinds.erase("zz_test_derelict")
	var golden := FileAccess.get_file_as_string(GOLDEN)
	var others_equal := "\n".join(others) + "\n" == golden
	_log("random kind: %d locations in %d systems, problems %s, other locations equal golden %s" % [
		found, _system_ids().size(), bad, others_equal])
	return found > 0 and bad.is_empty() and others_equal


## One location: every script property, backdrop as md5 (it is the system manifest).
func _line(d: LocationDefinition) -> String:
	var parts: PackedStringArray = []
	for p in d.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v: String = var_to_str(d.get(p.name)).replace("\n", "")
			parts.append("%s=%s" % [p.name, v.md5_text() if p.name == "backdrop" else v])
	return "|".join(parts)


func _log(msg: String) -> void:
	print("[LocationKindCheck] %s" % msg)
