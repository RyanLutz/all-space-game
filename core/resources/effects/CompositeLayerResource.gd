extends Resource
class_name CompositeLayerResource

## One atom slot inside a composite effect: the atom plus its timing and transform
## within the effect. The atom may be a shared .tres or defined inline here.
## See docs/spec/system-vfx/system-effects.md §4.

## The atom this layer fires. Any AtomResource subclass.
@export var atom: AtomResource = null
## Seconds after effect start before this layer fires.
@export var delay: float = 0.0
## Scale multiplier applied to this layer's atom instance.
@export var scale: float = 1.0
## Local positional offset from the effect's spawn position. Y is forced to 0 for
## world-space effects by the compositor.
@export var offset: Vector3 = Vector3.ZERO
## For a sustained atom inside a one-shot composite: seconds after start to stop
## this layer. 0 = lives with the effect.
@export var stop_at: float = 0.0
