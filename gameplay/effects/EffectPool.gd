extends RefCounted
class_name EffectPool

## Generic ring-buffer pool of atom runtime nodes for one atom_id. When the pool
## is exhausted the oldest instance is silently recycled — a missed spark or flash
## is visually invisible at speed. Pool members live flat under EffectsService and
## are positioned in world space at play() time.
##
## Atom-agnostic: it holds whatever node AtomResource.make_node() produced and
## only ever calls the shared is_alive() interface. See system-vfx/system-effects.md §5.

var atom_id: String = ""
var _instances: Array[Node] = []
var _next: int = 0


func build(count: int, parent: Node, atom: AtomResource) -> void:
	for i in count:
		var n := atom.make_node()
		if n == null:
			return   # atom produces no node (disabled / reserved) — leave pool empty
		parent.add_child(n)
		_instances.append(n)


func acquire() -> Node:
	if _instances.is_empty():
		return null
	var inst := _instances[_next]
	_next = (_next + 1) % _instances.size()
	return inst


func size() -> int:
	return _instances.size()


func count_active() -> int:
	var n := 0
	for inst in _instances:
		if is_instance_valid(inst) and inst.has_method("is_alive") and inst.is_alive():
			n += 1
	return n
