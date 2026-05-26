extends Resource
class_name EffectDefinition

## Typed resource for effect data. Replaces raw JSON effect definitions.

@export var type: String = ""
@export var pool_size: int = 0
@export var lifetime: float = 0.35
@export var particle_count: int = 16
@export var particle_speed_min: float = 20.0
@export var particle_speed_max: float = 60.0
@export var scale: float = 1.0
@export var emit_direction: String = "sphere"
@export var color_primary: Array = [1.0, 1.0, 1.0, 1.0]
@export var flash_duration: float = 0.12
@export var color_core: Array = [0.55, 0.85, 1.0, 1.0]
@export var color_glow: Array = [0.2, 0.5, 1.0, 0.4]
@export var width_core: float = 0.08
@export var width_glow: float = 0.35
@export var flicker_hz: float = 14.0
@export var alpha: float = 1.0
@export var linger_duration: float = 0.15
@export var ripple_speed: float = 2.5
@export var ripple_falloff: float = 1.8
@export var color: Array = [0.4, 0.7, 1.0, 0.8]
@export var layers: Array = []

# ─── Internal (set by ContentRegistry at load time) ───────────────────────────
var _id: String = ""
var _base_path: String = ""

func get_id() -> String:
	return _id

func get_base_path() -> String:
	return _base_path
