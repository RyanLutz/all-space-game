extends AtomResource
class_name DecalAtomResource

## A Decal atom: scorch marks, hull damage projection.
##
## SLOT RESERVED — declared so the atom library is complete, but no runtime node
## is built until a consuming effect requires it (spec §4). make_node() returns
## null, which the pool treats as "disabled".

@export var texture: Texture2D = null
@export var size: Vector3 = Vector3(2, 2, 2)
@export var fade_time: float = 2.0


func make_node() -> Node3D:
	push_warning("DecalAtomResource is a reserved slot — no runtime node yet (atom_id='%s')" % atom_id)
	return null
