extends Resource
class_name EffectResource

## A composite effect: an ordered list of atom layers fired in time. This is the
## authored unit gameplay systems reference (by id, resolved via ContentRegistry).
##
## A composite is never pooled directly — pooling happens at the atom layer, so
## one shared atom pool is reused across every composite that references it.
## See docs/spec/system-vfx/system-effects.md §4.

## Identifier; matches the content folder name.
@export var effect_id: String = ""
## Ordered layers, fired by the compositor with per-layer delay, scale, offset.
@export var layers: Array[CompositeLayerResource] = []
## true  = runs until explicitly stopped (engine burn, warp field, beam).
## false = one-shot (explosion, impact, muzzle flash).
@export var sustained: bool = false
## Default parameter values for this composite. Merged with per-spawn params
## (weapon dict overrides these). Use for tunable behavior like start_size,
## end_size, speed, length, spread — consumed by atoms at play time.
@export var default_params: Dictionary = {}
## Names of runtime parameters this effect accepts (e.g. ["intensity"]). Empty for
## fully-authored effects. Atoms that read dynamic input declare which names they
## consume; others ignore the params dictionary.
@export var dynamic_params: Array[String] = []
