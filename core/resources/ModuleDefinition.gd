extends Resource
class_name ModuleDefinition

## Typed resource for module data. Replaces raw JSON module definitions.

@export var display_name: String = ""
@export var type: String = ""
@export var size: String = ""
@export var stats: Dictionary = {}
@export var assets: Dictionary = {}

# ─── Internal (set by ContentRegistry at load time) ───────────────────────────
var _id: String = ""
var _base_path: String = ""

func get_id() -> String:
	return _id

func get_base_path() -> String:
	return _base_path
