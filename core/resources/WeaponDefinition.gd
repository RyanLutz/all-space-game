extends Resource
class_name WeaponDefinition

## Typed resource for weapon data. Replaces raw JSON weapon definitions.

# ─── Identity ─────────────────────────────────────────────────────────────────
@export var weapon_id: String = ""
@export var display_name: String = ""
@export var archetype: String = ""   # ballistic, energy_beam, energy_pulse, missile_dumb, missile_guided
@export var description: String = ""

# ─── Stats ────────────────────────────────────────────────────────────────────
@export var stats: Dictionary = {}

# ─── Visual Overrides ─────────────────────────────────────────────────────────
@export var visual: Dictionary = {}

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
