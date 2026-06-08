extends Node3D
class_name EnginePlumePlayer

## Local sustained engine-plume player. Attached to an EngineEmpty_* marker by
## ShipFactory; driven by the thruster system via set_intensity() on throttle
## change — no GameEventBus interaction. Spawns the ship's sustained engine-plume
## composite as children (so it rides with the ship) and scales it by throttle
## through the `intensity` dynamic param. Empty effect_id = graceful no-op.
## See docs/spec/system-vfx/system-effects.md §6.

var effect_id: String = ""
var _effects: Node = null
var _handle = null            # EffectsService.SustainedHandle
var _intensity: float = 0.0


func _ready() -> void:
	_effects = EffectsService
	if effect_id.is_empty() or _effects == null:
		return
	_handle = _effects.spawn_attached(effect_id, self, {"intensity": 0.0})


## Throttle 0..1. Drives plume particle density; silent at zero.
func set_intensity(value: float) -> void:
	_intensity = clampf(value, 0.0, 1.0)
	if _handle == null:
		return
	for n in _handle.nodes:
		if n is GPUParticles3D:
			(n as GPUParticles3D).amount_ratio = _intensity
			(n as GPUParticles3D).emitting = _intensity > 0.02
