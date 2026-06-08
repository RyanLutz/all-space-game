extends Resource
class_name AtomResource

## Abstract base for every effect atom — the smallest indivisible visual behavior
## (a particle burst, a mesh shell, a light flash). Concrete subclasses
## (ParticleAtomResource, MeshAtomResource, LightAtomResource, DecalAtomResource)
## hold the structural parameters and supply a configured runtime node.
##
## The compositor relies on exactly two things from an atom: make_node() and the
## `sustained` flag. It NEVER branches on the concrete atom type — that is the
## property that lets new atom types be added without touching the compositor.
## See docs/spec/system-vfx/system-effects.md §3.

## Identifier; matches the content folder name for shared atoms. Empty for atoms
## defined inline inside a composite.
@export var atom_id: String = ""

## true  = runs until explicitly stopped (engine plume, beam, warp field).
## false = one-shot with a natural end (burst, flash, shockwave).
@export var sustained: bool = false


## Produce a configured runtime node. The returned node must implement the shared
## runtime interface the compositor calls uniformly:
##   play(global_xform: Transform3D, scale: float, params: Dictionary) -> void
##   stop() -> void
##   is_alive() -> bool
## Subclasses override. Returning null disables the atom (pool build skips it).
func make_node() -> Node3D:
	push_error("AtomResource.make_node() not overridden (atom_id='%s')" % atom_id)
	return null
