extends Node

## Runtime physics-only guard (system-physics_and_movement.md §2.1). Runs another test scene
## (`-- --target res://test/X.tscn`, default FlightCheck) and samples every simulated ship once
## per physics frame. Between two samples a ship may only change by one physics step:
##   position:  Δp ≈ v_now × dt   (Jolt symplectic Euler)     → a position write breaks this
##   yaw:       Δyaw ≈ ω_now × dt                              → a rotation write breaks this
##   velocity:  |Δv| ≤ (thrust / mass + (drag + align) × |v|) × dt × margin → a velocity write
##   spin:      |Δω| ≤ (max_torque / I + angular_drag × |ω|) × dt × margin
## Frames with contacts (collisions push bodies) and a ship's first sample are skipped.
## Replicas, frozen bodies, ships in a sleeping instance (physics space paused) and ships a test
## drives on purpose (meta "test_driven") are left out; meta "test_teleport" skips one frame.
## Prints [PhysicsMotionCheck] PASS / FAIL when the target quits.
## Headless: Godot --headless --path . res://test/PhysicsMotionCheck.tscn -- --target res://test/GroupMoveCheck.tscn
## A target that does not quit: add `--max-sec <s>`. Targets that find nodes by relative path
## from their own root (GuidedHitCheck) do not run wrapped.

@export var target_scene: String = "res://test/FlightCheck.tscn"
@export var pos_tol_m: float = 0.05          # plus pos_tol_frac × |v| × dt
@export var pos_tol_frac: float = 0.05
@export var yaw_tol_rad: float = 0.01
@export var accel_margin: float = 1.25
@export var accel_slack: float = 2.0         # m/s² added to the bound (solver noise)
@export var spin_slack: float = 0.5          # rad/s² added to the bound
@export var max_reports: int = 20

var _prev: Dictionary = {}    # instance_id → [pos, yaw, vel, omega, had_contact]
var _checked: int = 0
var _skipped: int = 0
var _fails: int = 0
var _worst := { "pos": 0.0, "yaw": 0.0, "acc": 0.0, "spin": 0.0 }   # error / bound ratios


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--target")
	if i >= 0 and i + 1 < args.size():
		target_scene = args[i + 1]
	var m := args.find("--max-sec")
	if m >= 0 and m + 1 < args.size():   # for targets that do not quit by themselves
		get_tree().create_timer(float(args[m + 1])).timeout.connect(func() -> void: get_tree().quit())
	print("[PhysicsMotionCheck] target %s" % target_scene)
	process_physics_priority = 1000   # sample after the other scripts of this frame
	add_child((load(target_scene) as PackedScene).instantiate())


func _physics_process(delta: float) -> void:
	var seen: Dictionary = {}
	for n in get_tree().get_nodes_in_group("physics_bodies"):
		var s := n as Ship
		if s == null or s.replica or s.freeze or not s.is_inside_tree() or not s.can_process() \
				or s.has_meta("test_driven"):   # can_process false: sleeping instance, space paused
			continue
		if s.has_meta("test_teleport"):   # one test-only teleport: restart this ship's samples
			s.remove_meta("test_teleport")
			continue
		var id := s.get_instance_id()
		seen[id] = true
		if not s.contact_monitor:
			s.contact_monitor = true
			s.max_contacts_reported = 4
		var now := [s.global_position, s.global_rotation.y, s.linear_velocity, s.angular_velocity.y,
			s.get_contact_count() > 0]
		if _prev.has(id):
			var p: Array = _prev[id]
			if p[4] or now[4]:
				_skipped += 1
			else:
				_check(s, p, now, delta)
		_prev[id] = now
	for id in _prev.keys():
		if not seen.has(id):
			_prev.erase(id)


func _check(s: Ship, p: Array, now: Array, dt: float) -> void:
	_checked += 1
	var v: Vector3 = now[2]
	var v_xz := Vector3(v.x, 0.0, v.z)
	var dp: Vector3 = (now[0] as Vector3) - (p[0] as Vector3)
	dp.y = 0.0
	var pos_err := dp.distance_to(v_xz * dt)
	var pos_bound := pos_tol_m + pos_tol_frac * v_xz.length() * dt
	var yaw_err := absf(wrapf(float(now[1]) - float(p[1]) - float(now[3]) * dt, -PI, PI))
	var dv := Vector3((now[2] as Vector3).x - (p[2] as Vector3).x, 0.0, (now[2] as Vector3).z - (p[2] as Vector3).z)
	var speed := maxf(v_xz.length(), Vector3((p[2] as Vector3).x, 0.0, (p[2] as Vector3).z).length())
	var acc_bound := (s.thruster_force / maxf(s.mass, 0.001)
		+ (s.linear_damp + s.alignment_drag_base) * speed) * accel_margin + accel_slack
	var acc := dv.length() / dt
	var inv := s.get_inverse_inertia_tensor()
	var spin_bound := (s.max_torque * inv.y.y + s.angular_damp * maxf(absf(float(now[3])), absf(float(p[3])))) \
		* accel_margin + spin_slack
	var spin := absf(float(now[3]) - float(p[3])) / dt
	_worst.pos = maxf(_worst.pos, pos_err / pos_bound)
	_worst.yaw = maxf(_worst.yaw, yaw_err / yaw_tol_rad)
	_worst.acc = maxf(_worst.acc, acc / acc_bound)
	_worst.spin = maxf(_worst.spin, spin / spin_bound)
	var why: Array[String] = []
	if pos_err > pos_bound:
		why.append("position jump %.2f m (bound %.2f)" % [pos_err, pos_bound])
	if yaw_err > yaw_tol_rad:
		why.append("yaw jump %.3f rad" % yaw_err)
	if acc > acc_bound:
		why.append("accel %.0f m/s² (bound %.0f)" % [acc, acc_bound])
	if spin > spin_bound:
		why.append("spin accel %.1f rad/s² (bound %.1f)" % [spin, spin_bound])
	if why.is_empty():
		return
	_fails += 1
	if _fails <= max_reports:
		var inst := s.get_parent() as LocationInstance
		print("[PhysicsMotionCheck] FAIL frame %d %s (%d) in %s: %s; %s → %s, v %s" % [Engine.get_physics_frames(),
			s.display_name, s.net_id, inst.definition.id if inst else &"-", ", ".join(why),
			(p[0] as Vector3).round(), (now[0] as Vector3).round(), (now[2] as Vector3).round()])


func _exit_tree() -> void:
	print("[PhysicsMotionCheck] worst error / bound: position %.2f, yaw %.2f, accel %.2f, spin %.2f" % [
		_worst.pos, _worst.yaw, _worst.acc, _worst.spin])
	print("[PhysicsMotionCheck] %s (%d ship-frames checked, %d skipped for contacts, %d over)" % [
		"PASS" if _fails == 0 and _checked > 0 else "FAIL", _checked, _skipped, _fails])
