extends SceneTree

## P4 PROTOTYPE-VERIFY (system-instance_isolation.md §2.2). Headless:
##   Godot --headless --fixed-fps 60 --path . --script res://test/InstancePrototypeCheck.gd
## Prints PASS/FAIL per check and the cost of 4 active spaces.

const BODIES_PER_SPACE := 400

var _vps: Array[SubViewport] = []
var _probe: Array[RigidBody3D] = []
var _frame := 0
var _t_phys: Array[float] = []
var _root_body: StaticBody3D
var _done := false


func _initialize() -> void:
	for i in 4:
		var vp := SubViewport.new()
		vp.world_3d = World3D.new()   # own World3D → own physics space
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		root.add_child(vp)
		var w := Node3D.new()
		vp.add_child(w)
		for b in BODIES_PER_SPACE:
			var rb := _body(Vector3(b * 10.0, 0, 0))
			rb.linear_velocity = Vector3(0, 0, 5)
			w.add_child(rb)
			if b == 0:
				_probe.append(rb)
		_vps.append(vp)
	# Check 3 setup: an Area3D in space 1 at the same place as probe body 0 of space 0.
	var area := Area3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = SphereShape3D.new()
	(cs.shape as SphereShape3D).radius = 50.0
	area.add_child(cs)
	area.name = "CrossArea"
	_vps[1].get_child(0).add_child(area)
	# Root-world swap probe: a static body under the root viewport.
	_root_body = StaticBody3D.new()
	var rcs := CollisionShape3D.new()
	rcs.shape = BoxShape3D.new()
	_root_body.add_child(rcs)
	root.add_child(_root_body)


func _body(pos: Vector3) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.gravity_scale = 0.0
	rb.can_sleep = false
	rb.position = pos
	var cs := CollisionShape3D.new()
	cs.shape = SphereShape3D.new()
	rb.add_child(cs)
	return rb


func _physics_process(_d: float) -> bool:
	_frame += 1
	var ms := _frame_ms()
	if _frame > 30:
		_t_phys.append(ms)
	if _frame == 120:
		_report()
	return _done


func _report() -> void:
	var spaces := {}
	for vp in _vps:
		spaces[vp.world_3d.space] = true
	_check("1 own space per SubViewport", spaces.size() == 4 and not spaces.has(root.world_3d.space))

	var moved := true
	for rb in _probe:
		moved = moved and rb.position.z > 1.0
	_check("2 bodies step with rendering disabled (z=%.2f)" % _probe[0].position.z, moved)

	var area: Area3D = _vps[1].get_child(0).get_node("CrossArea")
	var own_hits := 0
	for n in area.get_overlapping_bodies():
		if n.get_parent() == _vps[1].get_child(0):
			own_hits += 1
	var foreign := area.get_overlapping_bodies().size() - own_hits
	var q := PhysicsRayQueryParameters3D.create(Vector3(0, 0, -100), Vector3(0, 0, 100))
	var hit_a := _vps[0].world_3d.direct_space_state.intersect_ray(q)
	var hit_root := root.world_3d.direct_space_state.intersect_ray(q)
	_check("3 no cross-space overlap (own=%d foreign=%d), ray hits own space only" % [own_hits, foreign],
		foreign == 0 and not hit_a.is_empty() and hit_root.get("collider") == _root_body)

	# Space deactivation (SLEEPING) and root-world swap (shown instance).
	var z0 := _probe[3].position.z
	PhysicsServer3D.space_set_active(_vps[3].world_3d.space, false)
	root.world_3d = _vps[2].world_3d
	await physics_frame
	await physics_frame
	await physics_frame
	var z1 := _probe[3].position.z
	_check("5 space_set_active(false) stops stepping (dz=%.3f)" % (z1 - z0), absf(z1 - z0) < 0.001)
	var hit6 := _vps[2].world_3d.direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(0, 0, -5), Vector3(0, 0, 0)))
	_check("6 root.world_3d swap moves root nodes into the shown space",
		_root_body.get_world_3d() == _vps[2].world_3d and hit6.get("collider") == _root_body)

	_t_phys.sort()
	print("[proto] 4 active spaces x %d bodies: physics frame median %.3f ms, max %.3f ms" % [
		BODIES_PER_SPACE, _t_phys[_t_phys.size() / 2], _t_phys[-1]])
	# Same load with 3 spaces asleep (space inactive + subtree process-disabled).
	for i in [0, 1, 3]:
		PhysicsServer3D.space_set_active(_vps[i].world_3d.space, false)
		_vps[i].process_mode = Node.PROCESS_MODE_DISABLED
	_t_phys.clear()
	for f in 90:
		await physics_frame
		var ms := _frame_ms()
		if f > 30:
			_t_phys.append(ms)
	_t_phys.sort()
	print("[proto] 1 active + 3 sleeping spaces: physics frame median %.3f ms, max %.3f ms" % [
		_t_phys[_t_phys.size() / 2], _t_phys[-1]])
	_done = true


## Wall time since the previous physics frame. Run with --fixed-fps 60 so frames
## are not paced: the interval is then the real cost of one frame.
var _last_us := 0
func _frame_ms() -> float:
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0
	_last_us = now
	return ms


func _check(label: String, ok: bool) -> void:
	print("[proto] %s %s" % ["PASS" if ok else "FAIL", label])
