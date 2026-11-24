extends Node

## Autoload owner of the effects compositor and atom pools. Supersedes VFXManager.
##
## Subscribes to GameEventBus and fires composite EffectResources by driving an
## atom-agnostic compositor: for each layer it waits the delay, acquires the
## layer atom's runtime node (pooled or transient), positions it (Y=0 enforced),
## applies scale, and plays it. One-shot composites are fire-and-forget; sustained
## composites return a handle the caller stops. The compositor never branches on
## atom type — it relies only on AtomResource.make_node() and the node's shared
## play()/stop()/is_alive() interface.
##
## Local, per-frame, node-attached effects (muzzle flashes, beams, engine plumes)
## are NOT routed here — they are called directly by their owning component.
## See docs/spec/system-vfx/system-effects.md §2, §5.

var _content_registry: Node
var _event_bus: Node
var _perf: Node

var _pools: Dictionary = {}                 # atom_id (String) -> EffectPool
var _transients: Array[Node] = []           # unpooled one-shot nodes awaiting reclaim
var _sustained: Array = []                  # active SustainedHandle list (for counting + cleanup)
var _ship_explosion_cache: Dictionary = {}  # int instance_id -> String explosion composite id
var _ship_warp_handles: Dictionary = {}     # int instance_id -> SustainedHandle (warp field)

const RECLAIM_INTERVAL := 0.5
var _reclaim_accum := 0.0


# ── Sustained handle ─────────────────────────────────────────────────────────
## Returned by sustained spawns. The caller holds it and calls stop() to end the
## effect (warp field on warp exit). Transient (non-pooled) nodes are freed.
class SustainedHandle extends RefCounted:
	var nodes: Array[Node] = []
	var _pooled: bool = false

	func stop() -> void:
		for n in nodes:
			if is_instance_valid(n):
				if n.has_method("stop"):
					n.stop()
				if not _pooled:
					n.queue_free()
		nodes.clear()


func _ready() -> void:
	_content_registry = ContentRegistry
	_event_bus = GameEventBus
	_perf = PerformanceMonitor

	_event_bus.effect_requested.connect(_on_effect_requested)
	_event_bus.projectile_hit.connect(_on_projectile_hit)
	_event_bus.shield_hit.connect(_on_shield_hit)
	_event_bus.ship_destroyed.connect(_on_ship_destroyed)
	_event_bus.missile_detonated.connect(_on_missile_detonated)
	_event_bus.warp_state_changed.connect(_on_warp_state_changed)
	_event_bus.ship_spawned.connect(_on_ship_spawned)
	_event_bus.shown_location_changed.connect(_on_shown_location_changed)

	_build_pools()


func _process(delta: float) -> void:
	_reclaim_accum += delta
	if _reclaim_accum >= RECLAIM_INTERVAL:
		_reclaim_accum = 0.0
		_perf.begin("EffectsService.pool_reclaim")
		_reclaim_transients()
		_perf.end("EffectsService.pool_reclaim")

	_perf.set_count("EffectsService.active_atoms", _count_active_atoms())
	_perf.set_count("EffectsService.active_sustained", _sustained.size())


# ── Pool construction ──────────────────────────────────────────────────────────

func _build_pools() -> void:
	_perf.begin("EffectsService.pool_build")
	var built := 0
	for atom_id in _content_registry.get_all_ids("effect_atoms"):
		var atom: AtomResource = _content_registry.get_atom(atom_id)
		if atom == null:
			continue
		var pool_size := _atom_pool_size(atom)
		if pool_size <= 0:
			continue   # 0 = atom disabled, no pool
		var pool := EffectPool.new()
		pool.atom_id = atom_id
		pool.build(pool_size, self, atom)
		if pool.size() > 0:
			_pools[atom_id] = pool
			built += 1
	_perf.end("EffectsService.pool_build")
	print("[EffectsService] Built %d atom pools" % built)


func _atom_pool_size(atom: AtomResource) -> int:
	if atom is ParticleAtomResource:
		return (atom as ParticleAtomResource).pool_size
	if atom is MeshAtomResource:
		return (atom as MeshAtomResource).pool_size
	return 0   # LightAtom / Decal are not pre-pooled; built transiently


# ── Public compositor API ────────────────────────────────────────────────────

## Fire a composite at a world position (with optional orienting basis baked into
## `base_xform`). Returns null for one-shot composites, a SustainedHandle for
## sustained ones.
func spawn(effect_or_id: Variant, base_xform: Transform3D, params: Dictionary = {}) -> Variant:
	var effect := _resolve(effect_or_id)
	if effect == null:
		return null

	if effect.sustained:
		return _spawn_sustained(effect, base_xform, params, false, self)

	_perf.begin("EffectsService.composite_spawn")
	for layer: CompositeLayerResource in effect.layers:
		if layer == null or layer.atom == null:
			continue
		if layer.delay > 0.0:
			get_tree().create_timer(layer.delay).timeout.connect(
				_fire_layer.bind(layer, base_xform, params))
		else:
			_fire_layer(layer, base_xform, params)
	_perf.end("EffectsService.composite_spawn")
	return null


## Spawn a sustained composite as children of `parent` so the effect follows it
## (warp field on a moving ship). Returns a SustainedHandle.
func spawn_attached(effect_or_id: Variant, parent: Node3D, params: Dictionary = {}) -> SustainedHandle:
	var effect := _resolve(effect_or_id)
	if effect == null or parent == null:
		return null
	return _spawn_sustained(effect, parent.global_transform, params, true, parent)


# ── Internal firing ────────────────────────────────────────────────────────────

func _fire_layer(layer: CompositeLayerResource, base_xform: Transform3D,
		params: Dictionary) -> void:
	var node := _acquire(layer.atom)
	if node == null:
		return
	var xform := base_xform
	var pos := base_xform.origin + base_xform.basis * layer.offset
	pos.y = 0.0   # world-space effects live on the play plane
	xform.origin = pos
	# Master "scale" param multiplies every layer's authored scale, preserving
	# per-layer art ratios (e.g. one explosion composite drives all size tiers).
	node.play(xform, layer.scale * float(params.get("scale", 1.0)), params)

	# A sustained atom inside a one-shot composite with stop_at lives briefly.
	if node.has_method("is_sustained") and node.is_sustained() and layer.stop_at > 0.0:
		get_tree().create_timer(layer.stop_at).timeout.connect(
			func(): if is_instance_valid(node): node.stop())


func _spawn_sustained(effect: EffectResource, base_xform: Transform3D,
		params: Dictionary, attached: bool, parent: Node) -> SustainedHandle:
	var handle := SustainedHandle.new()
	handle._pooled = false
	for layer: CompositeLayerResource in effect.layers:
		if layer == null or layer.atom == null:
			continue
		var node: Node3D = layer.atom.make_node()
		if node == null:
			continue
		parent.add_child(node)
		var xform: Transform3D
		if attached:
			# Local offset under the parent; Y kept at 0 relative to the parent.
			var off := layer.offset
			off.y = 0.0
			xform = base_xform * Transform3D(Basis(), off)
		else:
			xform = base_xform
			var pos := base_xform.origin + base_xform.basis * layer.offset
			pos.y = 0.0
			xform.origin = pos
		node.play(xform, layer.scale * float(params.get("scale", 1.0)), params)
		handle.nodes.append(node)
	_sustained.append(handle)
	return handle


func _acquire(atom: AtomResource) -> Node:
	if atom == null:
		return null
	if atom.atom_id != "" and _pools.has(atom.atom_id):
		return _pools[atom.atom_id].acquire()
	# Inline / unpooled atom: build a transient node reclaimed when it finishes.
	var n := atom.make_node()
	if n == null:
		return null
	add_child(n)
	_transients.append(n)
	return n


# ── Signal handlers (carried over from VFXManager) ─────────────────────────────

func _on_effect_requested(effect_id: String, position: Vector3, params: Dictionary) -> void:
	spawn(effect_id, Transform3D(Basis(), position), params)


func _on_projectile_hit(position: Vector3, normal: Vector3, surface_type: String) -> void:
	var effect_id := "impact_hull" if surface_type == "hull" else "impact_shield"
	spawn(effect_id, Transform3D(_basis_from_normal(normal), position))


func _on_shield_hit(_ship: Node3D, _hit_position_local: Vector3) -> void:
	# ShieldEffectPlayer subscribes to shield_hit directly and filters by its own
	# ship — no cross-system node traversal needed here.
	pass


func _on_ship_destroyed(ship: Node, position: Vector3, _faction: String) -> void:
	# Keyed by net_id: with network lag the ship may be gone when the event arrives
	# (InstanceRelay.event_net_ids, system-netcode.md §5.1.1).
	var nid: int = EntityRegistry.id_of(ship) if ship != null else \
		(int(InstanceRelay.event_net_ids[0]) if not InstanceRelay.event_net_ids.is_empty() else 0)
	var slot: Array = _ship_explosion_cache.get(nid, ["", {}])
	_ship_explosion_cache.erase(nid)
	if ship != null:
		_ship_warp_handles.erase(ship.get_instance_id())
	var explosion_id: String = slot[0]
	if explosion_id.is_empty():
		return
	spawn(explosion_id, Transform3D(Basis(), position), slot[1])


func _on_missile_detonated(position: Vector3, explosion_id: String) -> void:
	if explosion_id.is_empty():
		return
	spawn(explosion_id, Transform3D(Basis(), position))


func _on_warp_state_changed(ship: Node, _old_state: String, new_state: String) -> void:
	if ship == null:
		return
	var id := ship.get_instance_id()
	var warping := new_state == "CHARGING"   # warp field shows while the drive charges
	if warping and not _ship_warp_handles.has(id):
		var slot := _ship_effect_slot(ship, "warp_field")
		var effect_id: String = slot[0]
		if effect_id.is_empty():
			return
		var handle := spawn_attached(effect_id, ship as Node3D, slot[1])
		if handle != null:
			_ship_warp_handles[id] = handle
	elif not warping and _ship_warp_handles.has(id):
		var handle: SustainedHandle = _ship_warp_handles[id]
		handle.stop()
		_sustained.erase(handle)
		_ship_warp_handles.erase(id)


## Another instance is shown: stop the warp fields (system-instance_isolation.md §5).
## Engine plumes belong to their ships; pooled one-shot atoms expire on their own.
func _on_shown_location_changed(_location_id: StringName) -> void:
	for handle: SustainedHandle in _ship_warp_handles.values():
		handle.stop()
		_sustained.erase(handle)
	_ship_warp_handles.clear()


func _on_ship_spawned(ship: Node) -> void:
	# Cache the resolved [id, params] slot now — the ship's class is gone by the
	# time it's destroyed. params carries e.g. explosion scale per size tier.
	var slot := _ship_effect_slot(ship, "explosion")
	if not String(slot[0]).is_empty():
		_ship_explosion_cache[EntityRegistry.id_of(ship)] = slot


# ── Helpers ────────────────────────────────────────────────────────────────────

func _resolve(effect_or_id: Variant) -> EffectResource:
	if effect_or_id is EffectResource:
		return effect_or_id as EffectResource
	if effect_or_id is String:
		return _content_registry.get_composite(effect_or_id)
	return null


## Resolve a ship effect slot to [id, params]. Slot is a bare id String or a
## { "id":..., <params> } Dictionary (e.g. explosion scale per ship size tier).
func _ship_effect_slot(ship: Node, key: String) -> Array:
	if ship == null or not (ship is Ship):
		return ["", {}]
	var class_id: String = (ship as Ship).class_id
	if class_id.is_empty():
		return ["", {}]
	var class_data: ShipDefinition = _content_registry.get_ship(class_id)
	if class_data == null:
		return ["", {}]
	return EffectsUtils.resolve_slot(class_data.effects.get(key, ""))


func _reclaim_transients() -> void:
	for i in range(_transients.size() - 1, -1, -1):
		var n := _transients[i]
		if not is_instance_valid(n):
			_transients.remove_at(i)
		elif not n.has_method("is_alive") or not n.is_alive():
			n.queue_free()
			_transients.remove_at(i)


func _count_active_atoms() -> int:
	var n := 0
	for atom_id in _pools:
		n += (_pools[atom_id] as EffectPool).count_active()
	for t in _transients:
		if is_instance_valid(t) and t.has_method("is_alive") and t.is_alive():
			n += 1
	return n


func _basis_from_normal(normal: Vector3) -> Basis:
	# Orthonormal basis with +Y aligned to the surface normal so a particle atom's
	# local-+Y emission direction emits along the normal in world space.
	if normal.length_squared() < 0.0001:
		return Basis()
	var nrm := normal.normalized()
	var ref := Vector3.FORWARD if absf(nrm.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x := ref.cross(nrm).normalized()
	var z := nrm.cross(x).normalized()
	return Basis(x, nrm, z)
