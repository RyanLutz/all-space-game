extends AtomResource
class_name LightAtomResource

## An OmniLight3D / SpotLight3D atom: explosion flashes, muzzle light kicks, warp
## glow, ambient pulses. Explosions read flat without a light kick.
## See docs/spec/system-vfx/system-effects.md §4.

## "omni" or "spot".
@export var light_type: String = "omni"
@export var color: Color = Color(1, 0.9, 0.7)
## Energy over normalized lifetime (0..1) — drives the flash/pulse shape. When
## null, the node uses a default fast-attack / quick-decay curve.
@export var energy_curve: Curve = null
## Peak energy the curve is multiplied by.
@export var energy: float = 8.0
## Light range in world units.
@export var range: float = 12.0
## Seconds the light is active (one-shot atoms).
@export var lifetime: float = 0.18


func make_node() -> Node3D:
	var node := LightAtomNode.new()
	node.configure(self)
	return node
