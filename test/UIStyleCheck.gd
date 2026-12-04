extends Node

## UI design system guard (system-ui_design.md, Rules for new UI). Scans UI scripts for color
## literals, own StyleBoxFlat boxes and number font sizes, and fails when a file has more of them
## than its reviewed count in ALLOWED (also when a file is not listed). ui/UITokens.gd is the one
## place that defines them. Prints [UIStyleCheck] lines and quits (exit code 1 on FAIL).
## Headless: Godot --headless --path . res://test/UIStyleCheck.tscn
## Source scan with DirAccess: editor / headless only (exports remap files).

const ROOT := "res://ui"
const EXTRA: Array[String] = ["res://gameplay/effects/WarpEffect.gd"]  # builds UI outside ui/
const TOKENS := "res://ui/UITokens.gd"

## Reviewed counts per file.
const ALLOWED: Dictionary = {
	"res://ui/components/HeatBar.gd": 2,                  # Bar atom: track and fill
	"res://ui/components/RosterRow.gd": 3,                # row boxes: transparent idle (2), selected
	"res://ui/components/StatBar.gd": 2,                  # Bar atom: track and fill
	"res://ui/galactic_map/GalaxyBillboardField.gd": 1,   # empty instance data for the star shader
	"res://ui/galactic_map/GalaxyStar.gd": 1,             # white = no tint on the label
	"res://ui/pilot/ShipPips.gd": 1,                      # transparent = no ring
	"res://ui/StationBuilder.gd": 3,                      # tip box, key cap box, dim tint of a module row
	"res://gameplay/effects/WarpEffect.gd": 1,            # fade of the jump flash to black
}

const PATTERN := "\\bColor8?\\(\\s*[0-9.\"]|\\bColor\\.[A-Z_]{3,}|StyleBoxFlat\\.new\\(|font_size\"\\s*,\\s*[0-9]|apply_font_\\w+\\([^,]+,\\s*[0-9]"


func _ready() -> void:
	var re := RegEx.create_from_string(PATTERN)
	var counts: Dictionary = {}
	_scan(ROOT, re, counts)
	for path in EXTRA:
		_check(path, re, counts)
	var fails := 0
	for path: String in counts:
		var allowed := int(ALLOWED.get(path, 0))
		var n: int = (counts[path] as Array).size()
		if n > allowed:
			fails += 1
			print("[UIStyleCheck] FAIL %s: %d own styles, %d reviewed" % [path, n, allowed])
			for l: String in counts[path]:
				print("[UIStyleCheck]        %s" % l)
		elif n < allowed:
			print("[UIStyleCheck] note %s: %d own styles, %d reviewed (lower the count)" % [path, n, allowed])
	print("[UIStyleCheck] %s (%d files with own styles, %d over)" % [
		"PASS" if fails == 0 else "FAIL", counts.size(), fails])
	get_tree().quit(1 if fails > 0 else 0)


func _scan(dir_path: String, re: RegEx, counts: Dictionary) -> void:
	for d in DirAccess.get_directories_at(dir_path):
		_scan(dir_path.path_join(d), re, counts)
	for f in DirAccess.get_files_at(dir_path):
		if f.ends_with(".gd") and dir_path.path_join(f) != TOKENS:
			_check(dir_path.path_join(f), re, counts)


func _check(path: String, re: RegEx, counts: Dictionary) -> void:
	var lines := FileAccess.get_file_as_string(path).split("\n")
	for i in lines.size():
		var code := lines[i].split("#")[0]
		for _m in re.search_all(code):
			if not counts.has(path):
				counts[path] = []
			(counts[path] as Array).append("%d: %s" % [i + 1, code.strip_edges()])
