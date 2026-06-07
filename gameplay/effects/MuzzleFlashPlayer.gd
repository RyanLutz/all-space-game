extends Node3D
class_name MuzzleFlashPlayer

## Local muzzle-flash adapter. Attached as a child of WeaponModel by ShipFactory;
## called directly by WeaponComponent (`play()`) — no GameEventBus interaction.
## It does not own its own particles: it asks EffectsService (a direct autoload
## call, not a bus signal) to fire the weapon's muzzle composite from pooled atoms
## at the Muzzle marker. Empty effect_id = graceful no-op.
## See docs/spec/system-vfx/system-effects.md §2, §6.
##
## Supports both one-shot and sustained effects. Sustained effects are attached
## to the muzzle marker so they follow the weapon while firing.

var effect_id: String = ""
var effect_params: Dictionary = {}   # spawn params from the weapon's muzzle slot (e.g. color)
var _muzzle_marker: Node3D = null
var _effects: Node = null
var _sustained_handle: Variant = null


func _ready() -> void:
	_muzzle_marker = get_parent().find_child("Muzzle", true, false) as Node3D
	_effects = EffectsService


func play() -> void:
	if effect_id.is_empty() or _effects == null:
		return
	var effect := ContentRegistry.get_composite(effect_id) as EffectResource
	if effect != null and effect.sustained:
		var attach: Node3D = _muzzle_marker if _muzzle_marker != null else self
		_sustained_handle = _effects.spawn_attached(effect_id, attach, effect_params)
	else:
		var pos: Vector3 = _muzzle_marker.global_position if _muzzle_marker != null \
			else global_position
		_effects.spawn(effect_id, Transform3D(global_transform.basis, pos), effect_params)


func stop() -> void:
	if _sustained_handle != null:
		_sustained_handle.stop()
		_sustained_handle = null
