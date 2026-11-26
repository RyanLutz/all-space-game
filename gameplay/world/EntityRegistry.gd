extends Node
class_name EntityRegistry

## net_id → node lookup for one location instance (system-instance_isolation.md §4).
## Replaces global group queries and instance_from_id() for entity references.
##
## Found through the instance root: the nearest ancestor that carries the
## INSTANCE_META meta. With no instance root above it (single-scene test scenes)
## of() falls back to the current scene and creates its registry on first use.

const INSTANCE_META := &"entity_registry"

## Session-wide id counter. Ids are positive and never reused.
static var _next_net_id: int = 1
## First id a remote client gives its own local-only entities (backdrop, stars), so they
## never collide with the server ids of replicas (system-netcode.md §5.3).
const CLIENT_LOCAL_ID_BASE := 1 << 30


static func use_client_id_range() -> void:
	_next_net_id = maxi(_next_net_id, CLIENT_LOCAL_ID_BASE)

var _by_id: Dictionary = {}     # int → Node
var _kind_of: Dictionary = {}   # int → StringName
var _by_kind: Dictionary = {}   # StringName → { int → Node }


## The registry of the instance that holds `context`.
static func of(context: Node) -> EntityRegistry:
	var n: Node = context
	while n != null:
		if n.has_meta(INSTANCE_META):
			return n.get_meta(INSTANCE_META)
		n = n.get_parent()
	# Default instance: the current scene is the instance root (system-instance_isolation.md §2).
	var root: Node = context.get_tree().current_scene if context.is_inside_tree() else null
	if root == null:
		push_error("EntityRegistry.of(): no instance root for %s" % context)
		return null
	if root.has_meta(INSTANCE_META):
		return root.get_meta(INSTANCE_META)   # context lives outside the instance (autoloads)
	var reg := EntityRegistry.new()
	reg.name = "EntityRegistry"
	root.set_meta(INSTANCE_META, reg)
	root.add_child.call_deferred(reg)
	return reg


## The net_id of `node`, or 0 when it has none.
static func id_of(node: Object) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var v = node.get(&"net_id")
	return v if v is int else 0


func register(node: Node, kind: StringName) -> int:
	var id := id_of(node)
	if id != 0 and _by_id.get(id) == node:
		return id
	if id == 0:
		id = _next_net_id
		_next_net_id += 1
		if &"net_id" in node:
			node.set(&"net_id", id)
		else:
			node.set_meta(&"net_id", id)
	_by_id[id] = node
	_kind_of[id] = kind
	if not _by_kind.has(kind):
		_by_kind[kind] = {}
	_by_kind[kind][id] = node
	node.tree_exiting.connect(unregister.bind(id), CONNECT_ONE_SHOT)
	return id


func unregister(net_id: int) -> void:
	var kind = _kind_of.get(net_id)
	if kind != null:
		_by_kind[kind].erase(net_id)
	_by_id.erase(net_id)
	_kind_of.erase(net_id)


## Spec name is get_node(); renamed because Node.get_node() cannot be overridden
## (decisions_log 2026-11-24, P2).
func get_entity(net_id: int) -> Node:
	var n = _by_id.get(net_id)
	if n == null or not is_instance_valid(n):
		return null
	return n


func query(kind: StringName) -> Array:
	var out: Array = []
	for n in _by_kind.get(kind, {}).values():
		if is_instance_valid(n):
			out.append(n)
	return out


func query_radius(kind: StringName, center: Vector3, radius: float) -> Array:
	var out: Array = []
	var r2 := radius * radius
	for n in query(kind):
		var d: Vector3 = (n as Node3D).global_position - center
		if d.x * d.x + d.z * d.z <= r2:
			out.append(n)
	return out
