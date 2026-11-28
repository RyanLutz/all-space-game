extends Node3D

## Headless check (R1a, spec review D-1/D-2/D-3). Prints [CombatRulesCheck] and quits 0 on PASS.
## D-2: a hit the shield fully absorbs resets the shield regen delay.
## D-3: a beam held on a target for 1 s deals damage_per_second × vs_hull (within 5 %).
## D-1: heat cools during the overheat lockout; with the trigger held the weapon fires again
##      after the lockout.

@export var beam_id: String = "beam_laser-small"
@export var hit_id: String = "autocannon-small"
@export var distance: float = 300.0

var _fired_at: Array[float] = []   # seconds since the D-1 start, ship A weapon_fired
var _t0: int = 0


func _ready() -> void:
	var factory := ShipFactory.new()
	add_child(factory)
	var a: Ship = factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", Vector3.ZERO, "independent",
		false, {}, "default", self)
	# B behind A: A's forward weapons (−Z) do not hit it during the D-1 part.
	var b: Ship = factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", Vector3(0, 0, distance), "pirate",
		false, {}, "default", self)
	for s in [a, b]:
		s.set_physics_process(false)   # no flight, no regen: values change only by the hits
		for c in s.get_children():
			if c is AIController:
				c.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().create_timer(0.5).timeout
	var bus := LocationEventBus.of(self)
	var ok := true

	# D-2 ───────────────────────────────────────────────────────────────────
	b.shield_max = 1000.0
	b.shield_hp = 1000.0
	b.time_since_last_hit = 100.0
	var hull_before := b.hull_hp
	bus.projectile_impact.emit(b.position, hit_id, EntityRegistry.id_of(a), b)
	var d2 := b.time_since_last_hit == 0.0 and b.shield_hp < 1000.0 and b.hull_hp == hull_before
	_log("D-2 shield-only hit: delay timer %.1f, shield %.1f, hull change %.1f -> %s" % [
		b.time_since_last_hit, b.shield_hp, hull_before - b.hull_hp, _pf(d2)])
	ok = ok and d2

	# D-3 ───────────────────────────────────────────────────────────────────
	b.shield_max = 0.0
	b.shield_hp = 0.0
	b.hull_max = 1.0e6
	b.hull_hp = 1.0e6
	var dps: float = float(ContentRegistry.get_weapon(beam_id).stats.get("damage_per_second", 0.0))
	var vs_hull: float = ContentRegistry.get_damage_type("energy_beam").vs_hull
	var dir := (b.position - a.position).normalized()
	var ticks := Engine.physics_ticks_per_second
	for i in ticks:   # 1 s of beam: one hitscan per physics tick, as WeaponComponent fires it
		bus.request_fire_hitscan.emit(a.position + dir * 20.0, dir, 600.0, beam_id,
			EntityRegistry.id_of(a), "")
		await get_tree().physics_frame
	await get_tree().physics_frame
	var dealt := 1.0e6 - b.hull_hp
	var expected := dps * vs_hull
	var d3 := expected > 0.0 and absf(dealt - expected) <= expected * 0.05
	_log("D-3 beam 1 s: dealt %.1f, expected %.1f (dps %.0f × vs_hull %.2f) -> %s" % [
		dealt, expected, dps, vs_hull, _pf(d3)])
	ok = ok and d3

	# D-1 ───────────────────────────────────────────────────────────────────
	var hp: HardpointComponent = null
	for h in a.get_hardpoints():
		if (h as HardpointComponent).has_weapon() and (h as HardpointComponent).heat_capacity > 0.0:
			hp = h
			break
	if hp == null:
		_log("D-1 no hardpoint with a weapon -> FAIL")
		get_tree().quit(1)
		return
	for h in a.get_hardpoints():   # only this hardpoint's weapon fires (weapon_fired has no hardpoint id)
		if h != hp and (h as HardpointComponent).has_weapon():
			(h as HardpointComponent).get_weapon().process_mode = Node.PROCESS_MODE_DISABLED
	a.power_current = a.power_capacity
	hp.apply_heat(hp.heat_capacity)   # overheat now
	_t0 = Time.get_ticks_msec()
	bus.weapon_fired.connect(func(ship: Node, _w: String, _p: Vector3) -> void:
		if ship == a:
			_fired_at.append((Time.get_ticks_msec() - _t0) / 1000.0))
	for i in a.input_fire.size():
		a.input_fire[i] = true
	var lock := hp.overheat_cooldown
	await get_tree().create_timer(lock * 0.5).timeout
	var heat_mid := hp.heat_current
	await get_tree().create_timer(lock * 0.5 + 1.0).timeout
	for i in a.input_fire.size():
		a.input_fire[i] = false
	var in_lock := _fired_at.filter(func(t: float) -> bool: return t < lock * 0.95).size()
	var after := _fired_at.filter(func(t: float) -> bool: return t >= lock * 0.95).size()
	var d1 := heat_mid < hp.heat_capacity and in_lock == 0 and after > 0
	_log("D-1 lockout %.1f s: heat at half %.1f / %.0f, shots in lockout %d, after %d -> %s" % [
		lock, heat_mid, hp.heat_capacity, in_lock, after, _pf(d1)])
	ok = ok and d1

	_log("RESULT %s" % _pf(ok))
	get_tree().quit(0 if ok else 1)


func _pf(b: bool) -> String:
	return "PASS" if b else "FAIL"


func _log(msg: String) -> void:
	print("[CombatRulesCheck] " + msg)
