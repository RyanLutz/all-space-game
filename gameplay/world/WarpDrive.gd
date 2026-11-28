class_name WarpDrive
extends Node

## Warp charge component. Attached to every ship by ShipFactory.
## States (system-warp_transition.md §3): IDLE → CHARGING → IN_TRANSIT.
## LocationManager starts a charge after it accepts a request_warp and moves the
## ship to the target instance when the drive reports IN_TRANSIT. There is no
## high-speed travel inside a location.

enum State { IDLE, CHARGING, IN_TRANSIT }

# ─── Stats (WarpConfig defaults, per-ship `warp` stats override) ─────────────
var charge_time: float = 2.5
var charge_energy_rate: float = 15.0
var interrupt_damage: float = 20.0

## Forming up (system-warp_transition.md §2.5): while set, a full charge waits in CHARGING
## (no drain) instead of going IN_TRANSIT. LocationManager sets and clears it; leaving
## CHARGING clears it.
var hold: bool = false

var _state: State = State.IDLE
var _charge: float = 0.0
var _charge_needed: float = 2.5   # this charge's length (jump: distance-scaled, Q5)
var _damage_taken: float = 0.0    # summed since begin_charge (§3, F5): charge and forming-up hold
var _ship: Ship = null
var _event_bus: Node = null


func _ready() -> void:
	_ship = get_parent() as Ship
	_event_bus = LocationEventBus.of(self)
	if _event_bus:
		_event_bus.ship_damaged.connect(_on_ship_damaged)


func setup(stats: Dictionary) -> void:
	var cfg: WarpConfig = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	charge_time        = float(stats.get("charge_time",        cfg.charge_time))
	charge_energy_rate = float(stats.get("charge_energy_rate", cfg.charge_energy_rate))
	interrupt_damage   = float(stats.get("interrupt_damage",   cfg.interrupt_damage))


# ─── Public API (server) ─────────────────────────────────────────────────────

func is_warp_active() -> bool:
	return _state != State.IDLE


func get_state_name() -> String:
	return State.keys()[_state]


func get_charge_ratio() -> float:
	if _charge_needed <= 0.0:
		return 0.0
	return clampf(_charge / _charge_needed, 0.0, 1.0)


## Start charging for `duration` seconds (< 0: the ship's charge_time). `jump` marks an
## interstellar fold charge (system-warp_transition.md §2.4). Returns false when busy.
func begin_charge(duration: float = -1.0, jump: bool = false) -> bool:
	if _state != State.IDLE:
		return false
	_charge = 0.0
	_damage_taken = 0.0
	_charge_needed = duration if duration >= 0.0 else charge_time
	_set_state(State.CHARGING)
	if _event_bus:
		_event_bus.warp_charge_started.emit(_ship, _charge_needed, jump)
	return true


## Cancel a charge. reason: "input" | "damage" | "power".
func interrupt(reason: String) -> void:
	if _state != State.CHARGING:
		return
	_charge = 0.0
	_set_state(State.IDLE)
	if _event_bus:
		_event_bus.warp_interrupted.emit(_ship, reason)


# ─── Charging ────────────────────────────────────────────────────────────────

func _physics_process(delta: float) -> void:
	if _state != State.CHARGING:
		return
	if _charge < _charge_needed:
		if not _ship.drain_power(charge_energy_rate, delta):
			interrupt("power")
			return
		_charge += delta
	if _charge >= _charge_needed and not hold:
		_set_state(State.IN_TRANSIT)


## Every hit while CHARGING (also during the forming-up hold) adds to the sum (§3, F5).
func _on_ship_damaged(victim: Node, _attacker: Node, amount: float) -> void:
	if victim != _ship or _state != State.CHARGING:
		return
	_damage_taken += amount
	if _damage_taken >= interrupt_damage:
		interrupt("damage")


func _set_state(s: State) -> void:
	var old := get_state_name()
	_state = s
	if s != State.CHARGING:
		hold = false
	if _event_bus:
		_event_bus.warp_state_changed.emit(_ship, old, get_state_name())
