extends AtomResource
class_name MeshAtomResource

## A MeshInstance3D atom: shockwave rings, warp shells, beam bodies, energy domes.
##
## `material` is authoritative when supplied (authored in VisualShader, typically
## time-driven for expansion/fade). When unset, the runtime node builds an
## additive placeholder from `color`. See docs/spec/system-vfx/system-effects.md §4.

## Instances pre-allocated at startup. 0 = atom disabled.
@export var pool_size: int = 4
## The geometry — shockwave ring/torus, sphere shell, quad, beam box, etc.
@export var mesh: Mesh = null
## Appearance + animation. Null = placeholder additive material from `color`.
@export var material: ShaderMaterial = null
## Seconds before the mesh is hidden and reclaimed (one-shot atoms).
@export var lifetime: float = 0.5
## Whether the mesh faces the camera.
@export var billboard: bool = false

@export_group("Placeholder (used only when material is unset)")
@export var color: Color = Color(1, 1, 1, 0.6)
## Apply the canonical local-Y → local-Z correction (beams / directional shells).
## See EffectsUtils.gd. Oriented meshes must set this; rings/domes leave it false.
@export var orient_to_z: bool = false
## Grow the mesh from `start_scale`×scale to `end_scale`×scale over its lifetime
## (placeholder expansion for shockwaves). 1/1 = no growth.
@export var start_scale: float = 1.0
@export var end_scale: float = 1.0


func make_node() -> Node3D:
	var node := MeshAtomNode.new()
	node.configure(self)
	return node
