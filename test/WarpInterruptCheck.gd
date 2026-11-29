extends Node3D

## F5 check (system-warp_transition.md §3): the warp interrupt sums the damage taken since the
## charge started (charge and forming-up hold); a shield-only hit counts (DamageResolver emits
## ship_damaged with shield + hull). Prints [WarpInterruptCheck] lines and quits 0 / 1.
## Headless: Godot --headless --path . res://test/WarpInterruptCheck.tscn

@export var hit: float = 8.0          # autocannon-size hit
@export var hold_charge_sec: float = 0.1

var _fail := 0
var _reasons: Array = []


func _ready() -> void:
	var factory := ShipFactory.new()
	add_child(factory)
	await get_tree().physics_frame
	var bus := LocationEventBus.of(self)
	var a := factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", Vector3.ZERO, "independent",
		false, {}, "default", self) as Ship
	var b := factory.spawn_ship("axum-fighter-1", "axum_fighter_patrol", Vector3(500, 0, 0), "independent",
		false, {}, "default", self) as Ship
	await get_tree().physics_frame
	bus.warp_interrupted.connect(func(s: Node, r: String) -> void: if s == a: _reasons.append(r))
	var w := a.get_node("WarpDrive") as WarpDrive
	var n := ceili(w.interrupt_damage / hit)   # 20 / 8 → 3
	_check("hits needed = 3", n == 3)

	# Charge: n - 1 hits keep it, the n-th interrupts with "damage". Hits on another ship do not count.
	w.begin_charge()
	for i in n - 1:
		bus.ship_damaged.emit(a, b, hit)
	bus.ship_damaged.emit(b, a, hit * 10.0)
	_check("%d hits of %.0f (sum %.0f < %.0f) keep the charge" % [n - 1, hit, hit * (n - 1), w.interrupt_damage],
		w.get_state_name() == "CHARGING")
	bus.ship_damaged.emit(a, b, hit)
	_check("hit %d interrupts" % n, w.get_state_name() == "IDLE" and _reasons == ["damage"])

	# A new charge starts from 0.
	w.begin_charge()
	for i in n - 1:
		bus.ship_damaged.emit(a, b, hit)
	_check("new charge: sum reset (%d hits keep it)" % (n - 1), w.get_state_name() == "CHARGING")
	w.interrupt("input")

	# Forming-up hold: charge full, drive held; hits still sum and interrupt.
	_reasons.clear()
	w.begin_charge(hold_charge_sec)
	w.hold = true
	await get_tree().create_timer(hold_charge_sec + 0.2).timeout
	_check("held at full charge", w.get_state_name() == "CHARGING" and w.get_charge_ratio() >= 1.0)
	for i in n:
		bus.ship_damaged.emit(a, b, hit)
	_check("hold: %d hits interrupt" % n, w.get_state_name() == "IDLE" and _reasons == ["damage"])

	# A shield-only impact emits ship_damaged (shield absorbed) and counts.
	var got: Array = []
	bus.ship_damaged.connect(func(v: Node, _at: Node, amt: float) -> void: if v == a: got.append(amt))
	var shield := a.shield_hp
	var hull := a.hull_hp
	bus.projectile_impact.emit(a.global_position, "autocannon_light", b.net_id, a)
	_check("shield-only impact: ship_damaged %s, shield %.1f → %.1f, hull %.0f → %.0f" % [got, shield, a.shield_hp, hull, a.hull_hp],
		got.size() == 1 and float(got[0]) > 0.0 and a.hull_hp == hull and a.shield_hp < shield)

	print("[WarpInterruptCheck] %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


func _check(what: String, ok: bool) -> void:
	print("[WarpInterruptCheck] %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fail += 1
