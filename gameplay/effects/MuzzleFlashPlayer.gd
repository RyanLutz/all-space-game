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
## to the muzzle marker so they follow the weapon while firing. The weapon dict
## drives behavior via the `sustained` and `size` keys.

var effect_id: String = ""
var effect_params: Dictionary = {}   # spawn params from the weapon's muzzle slot
var sustained: bool = false
var _muzzle_marker: Node3D = null
var _effects: Node = null
var _sustained_handle: Variant = null
## Flashes started in this process (diagnostics, HostedSessionTest).
static var plays: int = 0


func _ready() -> void:
	_muzzle_marker = get_parent().find_child("Muzzle", true, false) as Node3D
	_effects = EffectsService


func play() -> void:
	if effect_id.is_empty() or _effects == null:
		return
	plays += 1
	var effect := ContentRegistry.get_composite(effect_id) as EffectResource
	if effect == null:
		return

	# Merge composite default_params with weapon-specific params
	var merged: Dictionary = effect.default_params.duplicate(true)
	merged.merge(effect_params, true)

	# Apply size scaling to behavior fields
	if merged.has("size"):
		var sz := float(merged["size"])
		for key in ["start_size", "end_size", "speed", "particle_lifetime"]:
			if merged.has(key):
				merged[key] = float(merged[key]) * sz
		# Also forward as generic scale so mesh/light atoms are sized
		merged["scale"] = sz

	# Forward sustained override to atoms that read it (e.g. ParticleAtomNode)
	merged["sustained"] = sustained

	if sustained:
		var attach: Node3D = _muzzle_marker if _muzzle_marker != null else self
		_sustained_handle = _effects.spawn_attached(effect_id, attach, merged)
	else:
		var pos: Vector3 = _muzzle_marker.global_position if _muzzle_marker != null \
			else global_position
		_effects.spawn(effect_id, Transform3D(global_transform.basis, pos), merged)


func stop() -> void:
	if _sustained_handle != null:
		_sustained_handle.stop()
		_sustained_handle = null
