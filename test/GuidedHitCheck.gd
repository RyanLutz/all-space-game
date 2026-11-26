extends Node3D

## Headless check (2026-11-26 Q0): a guided missile hits a ship and deals damage.
## Fires one missile from ship A at ship B with the old 0b1110 mask (expect a miss),
## then one with the pool's default mask (expect a hit). Prints [GuidedHitCheck] and quits.

@export var weapon_id: String = "torpedo_launcher-small"
@export var distance: float = 400.0
@export var missile_speed: float = 600.0
@export var wait_sec: float = 2.0


func _ready() -> void:
	var factory := ShipFactory.new()
	add_child(factory)
	var a := factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", Vector3.ZERO, "independent",
		false, {}, "default", self)
	var b := factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", Vector3(0, 0, -distance), "pirate",
		false, {}, "default", self)
	for s in [a, b]:
		s.set_physics_process(false)   # no AI flight: keep the geometry fixed
		for c in s.get_children():
			if c is AIController:
				c.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().create_timer(0.5).timeout
	var pool := get_node("GuidedProjectilePool") as GuidedProjectilePool
	var default_mask := pool.collision_layer_mask
	var dmg_old: float = await _fire(a, b, pool, 0b1110)
	var dmg_new: float = await _fire(a, b, pool, default_mask)
	var ok := dmg_old == 0.0 and dmg_new > 0.0
	print("[GuidedHitCheck] old mask damage %.1f, new mask damage %.1f -> %s" % [dmg_old, dmg_new, "PASS" if ok else "FAIL"])
	get_tree().quit(0 if ok else 1)


func _fire(a: Ship, b: Ship, pool: GuidedProjectilePool, mask: int) -> float:
	pool.collision_layer_mask = mask
	var before := b.hull_hp + b.shield_hp
	var dir := (b.position - a.position).normalized()
	LocationEventBus.of(self).request_spawn_guided.emit(a.position + dir * 30.0, dir * missile_speed,
		"auto_lock", { "weapon_id": weapon_id, "archetype": "missile_guided",
			"stats": ContentRegistry.get_weapon(weapon_id).stats }, EntityRegistry.id_of(a))
	await get_tree().create_timer(wait_sec).timeout
	if not is_instance_valid(b) or b.is_queued_for_deletion():
		return before   # destroyed by the hit
	return before - (b.hull_hp + b.shield_hp)
