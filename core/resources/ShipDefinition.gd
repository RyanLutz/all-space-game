extends Resource
class_name ShipDefinition

## Typed resource for ship data. Replaces raw JSON ship definitions.

# ─── Identity ─────────────────────────────────────────────────────────────────
@export var ship_class: String = ""
@export var display_name: String = ""
@export var class_type: String = ""   # "fighter", "corvette", etc.
## Size class for docking (system-docking.md §3.1). One of StationConfig.ship_size_order.
@export var size_class: StringName = &""
@export var description: String = ""

# ─── Stats & Configuration ────────────────────────────────────────────────────
@export var base_stats: Dictionary = {}
@export var variants: Dictionary = {}
@export var part_stats: Dictionary = {}
@export var hardpoint_types: Dictionary = {}
@export var module_slots: Array = []
@export var default_loadout: Dictionary = {}
@export var color_scheme: Dictionary = {}
## Default fleet stance (system-fleet_command.md §3): 0 Hold Fire, 1 Defensive, 2 Aggressive.
@export_enum("Hold Fire", "Defensive", "Aggressive") var default_stance: int = 1

# ─── Assets & Effects ─────────────────────────────────────────────────────────
@export var assets: Dictionary = {}
@export var effects: Dictionary = {}

# ─── Internal (set by ContentRegistry at load time) ───────────────────────────
var _id: String = ""
var _base_path: String = ""

func get_id() -> String:
	return _id

func get_base_path() -> String:
	return _base_path
