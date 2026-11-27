extends SpaceBody
class_name Ship

## Ship physics layer. Translates unified input interface into Jolt force/torque
## commands. Never writes velocity or position to produce motion — forces only.
## Stats are populated at spawn time via initialize_stats().

const _BALANCE = preload("res://core/resources/default_balance.tres")

# ─── Identity ─────────────────────────────────────────────────────────────────
var class_id: String = ""
var variant_id: String = ""
var faction: String = ""
var display_name: String = ""
var is_player: bool = false
## Peer that controls this ship (0 = none: AI, or the server's own player; system-netcode.md §3.1.1).
var owner_peer: int = 0
## Client copy driven by snapshots (system-netcode.md §5.3). Set by ShipFactory.
var replica: bool = false
## Replica only: newest snapshot velocity (system-netcode.md §5.1.3); a frozen body reports none.
var replica_velocity: Vector3 = Vector3.ZERO
var _hardpoints: Array = []

# ─── Physics (populated from resolved stats) ─────────────────────────────────
var thruster_force: float = 0.0
var torque_thrust_ratio: float = 0.0
var max_torque: float = 0.0

# ─── Combat resources ────────────────────────────────────────────────────────
var hull_hp: float = 0.0
var hull_max: float = 0.0
var power_current: float = 0.0
var power_capacity: float = 0.0
var power_regen: float = 0.0
var shield_hp: float = 0.0
var shield_max: float = 0.0
var shield_regen_rate: float = 0.0
var shield_regen_delay: float = 0.0
var shield_regen_power_draw: float = 0.0
var time_since_last_hit: float = 999.0

# ─── Unified Input Interface ─────────────────────────────────────────────────
## Player or AI writes these each frame. Ship.gd reads unconditionally.
var input_forward: float = 0.0      # -1.0 to 1.0
var input_strafe: float = 0.0       # -1.0 to 1.0
var input_aim_target: Vector3 = Vector3.ZERO  # world-space aim point (Y = 0)
var input_fire: Array[bool] = [false, false, false]

# ─── VFX references (set by ShipFactory) ─────────────────────────────────────
var shield_mesh: MeshInstance3D = null

# ─── Warp drive reference (discovered in _ready) ─────────────────────────────
var _warp_drive: WarpDrive = null

# ─── Cached services ─────────────────────────────────────────────────────────
var _perf: Node
var _event_bus: Node


static var _active_ship_count: int = 0

func _ready() -> void:
	_perf = PerformanceMonitor
	_event_bus = LocationEventBus.of(self)

	_warp_drive = get_node_or_null("WarpDrive") as WarpDrive

	add_to_group("physics_bodies")
	if replica:
		# READY turns physics processing back on after ShipFactory turned it off (P7):
		# a replica is driven by snapshots only (system-netcode.md §5.3).
		set_physics_process(false)

	_active_ship_count += 1
	if _perf:
		_perf.set_count("Ships.active_count", _active_ship_count)


func _exit_tree() -> void:
	_active_ship_count -= 1
	if _perf:
		_perf.set_count("Ships.active_count", _active_ship_count)


## Velocity to show (HUD speed, camera lead): the snapshot velocity on a replica.
func get_display_velocity() -> Vector3:
	return replica_velocity if replica else linear_velocity


## Hardpoints with a weapon, sorted by hardpoint_id: the same order on server and client
## (weapon-state message, fire events; system-netcode.md §5.1.3). Cached after assembly.
func get_hardpoints() -> Array:
	if _hardpoints.is_empty():
		for hp: HardpointComponent in find_children("*", "HardpointComponent", true, false):
			if hp.has_weapon():
				_hardpoints.append(hp)
		_hardpoints.sort_custom(func(a: HardpointComponent, b: HardpointComponent) -> bool:
			return a.hardpoint_id < b.hardpoint_id)
	return _hardpoints


## Called by ShipFactory (or test scene) after instantiation.
## stats is the resolved Dictionary: base_stats + all part deltas merged.
func initialize_stats(stats: Dictionary) -> void:
	# Physics
	mass = stats.get("mass", 1000.0)
	max_speed = stats.get("max_speed", 300.0)
	linear_damp = stats.get("linear_drag", 0.05)
	angular_damp = stats.get("angular_drag", 3.0)
	alignment_drag_base = stats.get("alignment_drag_base", stats.get("alignment_drag", 0.3))
	alignment_drag_current = alignment_drag_base
	thruster_force = stats.get("thruster_force", 12000.0)
	torque_thrust_ratio = stats.get("torque_thrust_ratio", 0.3)
	max_torque = stats.get("max_torque", 4000.0)

	# Combat
	hull_max = stats.get("hp", 100.0)
	hull_hp = hull_max
	power_capacity = stats.get("power_capacity", 100.0)
	power_current = power_capacity
	power_regen = stats.get("power_regen", 10.0)
	shield_max = stats.get("shield_max", 0.0)
	shield_hp = shield_max
	shield_regen_rate = stats.get("shield_regen_rate", 0.0)
	shield_regen_delay = stats.get("shield_regen_delay", 4.0)
	shield_regen_power_draw = stats.get("shield_regen_power_draw", 0.0)

	if _event_bus:
		_event_bus.ship_hull_changed.emit(self, hull_hp, hull_max)
		_event_bus.ship_shield_changed.emit(self, shield_hp, shield_max)
		_event_bus.ship_power_changed.emit(self, power_current, power_capacity)


# ─── Physics process ─────────────────────────────────────────────────────────

func _physics_process(delta: float) -> void:
	_perf.begin("Physics.thruster_allocation")
	_apply_thrust_forces()
	_apply_alignment_drag()
	_perf.end("Physics.thruster_allocation")

	# Reset per-frame overrides — anything wanting elevated alignment drag
	# must write it again next frame
	alignment_drag_current = alignment_drag_base

	# Combat resource regen
	_update_shield_regen(delta)
	_update_power_regen(delta)
	time_since_last_hit += delta

	# Y-enforcement backstop
	enforce_play_plane()


# ─── Assisted Steering ────────────────────────────────────────────────────────

func _compute_steering_torque() -> float:
	var heading_error := get_heading_error(input_aim_target)
	var omega := angular_velocity.y

	# How far will we rotate before angular velocity hits zero at max torque?
	# Approximate moment of inertia from inverse inertia tensor.
	var inv_tensor := get_inverse_inertia_tensor()
	var I_yy := 1.0 / maxf(inv_tensor.y.y, 0.001)
	var max_alpha := max_torque / maxf(I_yy, 0.001)
	var stopping_distance := (omega * omega) / (2.0 * maxf(max_alpha, 0.001))

	# If we'll overshoot, brake. Otherwise accelerate toward the target.
	if stopping_distance >= absf(heading_error) and signf(omega) == signf(heading_error):
		return -signf(omega) * max_torque   # brake
	else:
		return signf(heading_error) * max_torque  # accelerate toward target


# ─── Thruster Budget Allocation ───────────────────────────────────────────────

func _apply_thrust_forces() -> void:
	# 1. Compute desired torque from assisted steering
	var torque_demand := _compute_steering_torque()
	var torque_cost := absf(torque_demand) * torque_thrust_ratio
	var remaining := maxf(0.0, thruster_force - torque_cost)

	# 2. Translation gets whatever is left
	var forward_dir := get_heading()
	var right_dir := transform.basis.x
	var fwd := input_forward
	var strafe := input_strafe

	# Clamp diagonal input to unit magnitude — no extra thrust for holding W+D
	var input_len_sq := fwd * fwd + strafe * strafe
	if input_len_sq > 1.0:
		var inv_len := 1.0 / sqrt(input_len_sq)
		fwd *= inv_len
		strafe *= inv_len

	var translation_force := (forward_dir * fwd + right_dir * strafe) * remaining

	# 3. Hand off to Jolt
	apply_central_force(translation_force)
	apply_torque(Vector3(0.0, torque_demand, 0.0))


# ─── Alignment Drag ──────────────────────────────────────────────────────────

func _apply_alignment_drag() -> void:
	var heading := get_heading()
	var v := linear_velocity
	v.y = 0.0

	var axial := heading * v.dot(heading)
	var lateral := v - axial

	# Drag force opposes lateral velocity, scaled by the current coefficient
	var drag_force := -lateral * alignment_drag_current * mass
	apply_central_force(drag_force)


# ─── Combat Resource Regen ────────────────────────────────────────────────────

func _update_shield_regen(delta: float) -> void:
	if shield_max <= 0.0 or shield_hp >= shield_max:
		return
	if time_since_last_hit < shield_regen_delay:
		return
	if power_current < shield_regen_power_draw * delta:
		return
	var regen := shield_regen_rate * delta
	shield_hp = minf(shield_hp + regen, shield_max)
	power_current -= shield_regen_power_draw * delta
	if _event_bus:
		_event_bus.ship_shield_changed.emit(self, shield_hp, shield_max)
		_event_bus.ship_power_changed.emit(self, power_current, power_capacity)


func _update_power_regen(delta: float) -> void:
	if power_current < power_capacity:
		power_current = minf(power_current + power_regen * delta, power_capacity)
		if _event_bus:
			_event_bus.ship_power_changed.emit(self, power_current, power_capacity)


# ─── Power Draw (for weapons) ────────────────────────────────────────────────

func draw_power(amount: float) -> bool:
	if power_current >= amount:
		power_current -= amount
		if _event_bus:
			_event_bus.ship_power_changed.emit(self, power_current, power_capacity)
		return true
	return false


## Drain power per frame (rate in units/sec). Returns true if sufficient energy.
func drain_power(rate: float, delta: float) -> bool:
	var cost := rate * delta
	if power_current >= cost:
		power_current -= cost
		if _event_bus:
			_event_bus.ship_power_changed.emit(self, power_current, power_capacity)
		return true
	return false


# ─── Damage (SpaceBody contract) ─────────────────────────────────────────────

func apply_damage(amount: float, attacker_id: int = -1) -> void:
	time_since_last_hit = 0.0

	var was_above: bool = hull_hp / hull_max >= _BALANCE.hull_critical_fraction
	hull_hp -= amount
	if _event_bus:
		_event_bus.ship_hull_changed.emit(self, hull_hp, hull_max)

	if hull_hp <= 0.0:
		_die()
	elif was_above and hull_hp / hull_max < _BALANCE.hull_critical_fraction and _event_bus:
		_event_bus.hull_critical.emit(self, hull_hp / hull_max)


func _die() -> void:
	queue_free()


# ─── Warp drive query delegates ───────────────────────────────────────────────

var warp_state: String:
	get:
		if _warp_drive != null:
			return _warp_drive.get_state_name()
		return "IDLE"


var warp_charge: float:
	get:
		if _warp_drive != null:
			return _warp_drive.get_charge_ratio()
		return 0.0


func is_warp_active() -> bool:
	if _warp_drive != null:
		return _warp_drive.is_warp_active()
	return false

