extends Camera3D
class_name GameCamera

## Camera system supporting Pilot mode (spring-follow) and Tactical mode
## (free-pan). Sits above and behind the follow target at a fixed angle.
## Position is driven by a critically damped spring; zoom is height on Y.
## Never a child of any ship — always a sibling of the game world.

# ─── Zoom ─────────────────────────────────────────────────────────────────────
@export_group("Zoom")
## Floor of the full zoom arc (camera Y). Applies in all modes.
@export var zoom_height_min: float = 50.0
## Camera tilt at the closest zoom. Lower values angle toward the horizon; 90 is straight down.
@export var angle_at_min_height: float = 45.0
## Ceiling of the full zoom arc (camera Y). Sets the tactical maximum and the tilt-curve endpoint.
@export var zoom_height_max: float = 120000.0
## Camera tilt at the farthest zoom. 90 = perfectly top-down.
@export var angle_at_max_height: float = 90.0
## Each scroll tick changes height by this fraction of the current height. Higher = faster zoom at all distances.
@export var zoom_step_fraction: float = 0.15
## How quickly the camera interpolates toward the target zoom height. Higher = snappier.
@export var zoom_smoothing: float = 10.0
## Power curve applied to the tilt interpolation. < 1 = rapid angle change near the ground, gradual at altitude. 1 = linear. > 1 = slow near ground, rapid at altitude.
@export var angle_curve: float = 1.0

# ─── Pilot ────────────────────────────────────────────────────────────────────
@export_group("Pilot")
## Spring stiffness for position follow. Higher = camera snaps to ship faster.
@export var smoothing_speed: float = 7.0
## Maximum fraction the look-point drifts toward the cursor at full ship speed. 0 = always centred on ship.
@export var cursor_blend_max: float = 0.55
## Maximum world-unit distance the look-point can drift from the ship, regardless of speed.
@export var cursor_blend_cap: float = 900.0
## Zoom ceiling while in pilot mode. Scroll cannot exceed this height; tactical begins beyond it.
@export var zoom_height_max_pilot: float = 500.0
## Starting zoom height when entering or returning to pilot mode.
@export var default_zoom_height_pilot: float = 200.0

# ─── Tactical ────────────────────────────────────────────────────────────────
@export_group("Tactical")
## WASD and edge-scroll movement speed in world units per second. Scales with current zoom height.
@export var pan_speed: float = 800.0
## Pixels from the screen edge that trigger edge scrolling.
@export var edge_scroll_margin: float = 20.0
## Zoom height applied when entering tactical mode.
@export var default_zoom_height_tactical: float = 900.0

# ─── Runtime State ────────────────────────────────────────────────────────────
var _follow_target: Node3D = null
var _spring_velocity: Vector3 = Vector3.ZERO
var _target_height: float = 0.0
var _current_height: float = 0.0

var _tactical_mode: bool = false
var _saved_pilot_target: Node3D = null    # remembered for re-follow on exit tactical
var _height_min: float = 0.0             # active zoom floor (set by set_zoom_limits)
var _height_max: float = 0.0             # active zoom ceiling (set by set_zoom_limits)

# ─── Galaxy Map Mode ───────────────────────────────────────────────────────────
var _galaxy_map_active: bool = false
var _galaxy_map_camera_yaw: float = 0.0
var _galaxy_map_camera_pitch: float = 0.0
var _rmb_held: bool = false
var _last_click_time: int = 0
var _last_click_pos: Vector2 = Vector2.ZERO
var _active_selection: SFStarRecord = null

# Focus / orbit state
const FOCUS_DEFAULT_PITCH_DEG := -25.0   # initial orbit pitch when a star is focused
var _galaxy_focused: bool = false
var _focus_target: SFStarRecord = null
var _focus_index: int = -1
var _focus_distance: float = 120.0
var _focus_yaw: float = 0.0
var _focus_pitch: float = 0.0
var _navigable_stars: Array[SFStarRecord] = []

# Galaxy scene config (presentation — used in all modes for procedural field)
var _galaxy_scale: float = 100.0
var _proc_field_cell_size: float = 800.0
var _proc_field_sphere_radius: float = 8000.0

# Galaxy map camera config (interaction — map mode only)
var _cluster_view_distance: float = 40.0
var _cluster_view_angle: float = 45.0
var _free_flight_speed: float = 80.0
var _free_flight_fast_mult: float = 4.0
var _pan_speed: float = 1.2
var _focus_orbit_speed: float = 1.0
var _focus_zoom_speed: float = 120.0
var _focus_distance_min: float = 15.0
var _focus_distance_max: float = 600.0
var _focus_default_distance: float = 100.0
var _camera_rotation_speed: float = 0.003

# ─── Transition ────────────────────────────────────────────────────────────────
var _is_transitioning: bool = false
var _transition_duration: float = 0.8
var _transition_bodies_fade_fraction: float = 0.5
var _transition_tween: Tween = null

var _event_bus: Node = null
var _player_state: Node = null
var _galaxy_container: GalaxyContainer = null

# Procedural field (camera-aligned backdrop)
var _proc_field: MeshInstance3D = null

# ─── Celestial backdrop pass (scene camera) ─────────────────────────────────────
# Visual layer convention (system-solar_system.md §4): Layer 1 = gameplay,
# Layer 2 = backdrop (planets, moons, star corona haze).
const GAMEPLAY_LAYER := 1
const BACKDROP_LAYER := 2
@export_group("Scene Backdrop")
## Far plane for the backdrop camera (planets, moons, star corona). Must be large enough to cover orbital distances.
@export var backdrop_far: float = 2.0e6

var _celestial_viewport: SubViewport = null
var _scene_camera: Camera3D = null
var _backdrop_quad: MeshInstance3D = null


func _ready() -> void:
	add_to_group("game_camera")
	_height_min = zoom_height_min
	_height_max = zoom_height_max_pilot
	_current_height = default_zoom_height_pilot
	_target_height = default_zoom_height_pilot

	_load_galaxy_scene_config()
	_load_galaxy_camera_config()

	_event_bus = GameEventBus
	_player_state = PlayerState
	if _event_bus:
			_event_bus.player_ship_changed.connect(_on_player_ship_changed)
			_event_bus.game_mode_changed.connect(_on_game_mode_changed)
			_event_bus.origin_shifted.connect(_on_origin_shifted)

	_galaxy_container = get_node_or_null("../GalaxyContainer")
	_create_procedural_field()
	_create_celestial_pass()

	var player := get_tree().get_first_node_in_group("player")
	if player is Node3D:
		follow(player)


# ─── Celestial backdrop pass ────────────────────────────────────────────────────
# Backdrop bodies (Layer 2) live at orbital distances below the play plane. They
# render into a dedicated SubViewport that shares the main World3D, through a
# scene camera that mirrors this camera every frame. The SubViewport texture is
# composited behind gameplay by a screen-aligned quad on this camera that draws
# first with depth disabled, so Layer-1 gameplay always draws on top.
# See system-camera.md "Scene / Backdrop Camera".
func _create_celestial_pass() -> void:
	# This (gameplay) camera sees only gameplay; backdrop is excluded.
	cull_mask = 1 << (GAMEPLAY_LAYER - 1)

	_celestial_viewport = SubViewport.new()
	_celestial_viewport.name = "CelestialViewport"
	_celestial_viewport.transparent_bg = true
	_celestial_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_celestial_viewport.handle_input_locally = false
	_celestial_viewport.size = get_viewport().get_visible_rect().size
	# Defer World3D sharing until inside the tree (get_viewport() valid here).
	_celestial_viewport.world_3d = get_viewport().world_3d
	add_child(_celestial_viewport)

	_scene_camera = Camera3D.new()
	_scene_camera.name = "SceneCamera"
	_scene_camera.cull_mask = 1 << (BACKDROP_LAYER - 1)
	_scene_camera.far = backdrop_far
	_scene_camera.current = true
	_celestial_viewport.add_child(_scene_camera)

	# Screen-aligned quad that displays the celestial texture behind gameplay.
	_backdrop_quad = MeshInstance3D.new()
	_backdrop_quad.name = "BackdropComposite"
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_backdrop_quad.mesh = quad
	_backdrop_quad.layers = 1 << (GAMEPLAY_LAYER - 1)
	_backdrop_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_backdrop_quad.extra_cull_margin = 1.0e6
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://gameplay/camera/scene_backdrop.gdshader")
	mat.set_shader_parameter("backdrop", _celestial_viewport.get_texture())
	# Draw AFTER transparent layer-1 objects (galaxy stars, proc field at priority 0)
	# so planets composite over them. Opaque objects (ships) are unaffected —
	# they render in the opaque pass before any transparent priority applies.
	mat.render_priority = 10
	_backdrop_quad.material_override = mat
	add_child(_backdrop_quad)

	_update_backdrop_quad()


## Mirror the gameplay camera into the scene camera and keep the composite quad
## sized to the frustum. Called each frame after this camera's transform settles.
func _update_celestial_pass() -> void:
	if _scene_camera == null or not is_instance_valid(_scene_camera):
		return

	# Keep the SubViewport matched to the window so SCREEN_UV aligns 1:1.
	var vp_size := get_viewport().get_visible_rect().size
	if _celestial_viewport.size != Vector2i(vp_size):
		_celestial_viewport.size = Vector2i(vp_size)
		_update_backdrop_quad()

	# Scene camera mirrors transform/projection but keeps its own larger far.
	_scene_camera.global_transform = global_transform
	_scene_camera.fov = fov
	_scene_camera.keep_aspect = keep_aspect
	_scene_camera.near = near
	_scene_camera.far = backdrop_far
	_scene_camera.projection = projection


## Size and place the composite quad to exactly fill this camera's near frustum.
func _update_backdrop_quad() -> void:
	if _backdrop_quad == null:
		return
	var z := near + 0.05
	var vp_size := get_viewport().get_visible_rect().size
	var aspect: float = (vp_size.x / vp_size.y) if vp_size.y > 0.0 else 1.0
	var half_h := z * tan(deg_to_rad(fov * 0.5))
	var half_w := half_h * aspect
	_backdrop_quad.position = Vector3(0.0, 0.0, -z)
	_backdrop_quad.scale = Vector3(half_w * 2.0, half_h * 2.0, 1.0)


func _load_galaxy_scene_config() -> void:
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	if world_cfg == null or world_cfg.galaxy_scene == null:
		return
	var cfg: GalaxySceneConfig = world_cfg.galaxy_scene
	_galaxy_scale = cfg.galaxy_scale
	_proc_field_cell_size = cfg.proc_field_cell_size
	_proc_field_sphere_radius = cfg.proc_field_sphere_radius


func _load_galaxy_camera_config() -> void:
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	if world_cfg == null or world_cfg.galaxy_camera == null:
		return
	var cfg: GalaxyMapCameraConfig = world_cfg.galaxy_camera
	_cluster_view_distance = cfg.cluster_view_distance
	_cluster_view_angle = cfg.cluster_view_angle
	_free_flight_speed = cfg.free_flight_speed
	_free_flight_fast_mult = cfg.free_flight_fast_multiplier
	_pan_speed = cfg.pan_speed
	_focus_orbit_speed = cfg.focus_orbit_speed
	_focus_zoom_speed = cfg.focus_zoom_speed
	_focus_distance_min = cfg.focus_distance_min
	_focus_distance_max = cfg.focus_distance_max
	_focus_default_distance = cfg.focus_default_distance
	_camera_rotation_speed = cfg.camera_rotation_speed
	_transition_duration = cfg.transition_duration
	_transition_bodies_fade_fraction = cfg.transition_bodies_fade_fraction


func _create_procedural_field() -> void:
	_proc_field = MeshInstance3D.new()
	_proc_field.name = "ProceduralField"
	var sphere := SphereMesh.new()
	sphere.radius = _proc_field_sphere_radius
	sphere.height = _proc_field_sphere_radius * 2.0
	sphere.radial_segments = 64
	sphere.rings = 32
	_proc_field.mesh = sphere

	var mat := ShaderMaterial.new()
	mat.shader = preload("res://core/starfield/galaxy_map_field.gdshader")
	mat.set_shader_parameter("galaxy_scale", _galaxy_scale)
	mat.set_shader_parameter("proc_field_cell_size", _proc_field_cell_size)
	_proc_field.material_override = mat
	_proc_field.layers = 1
	_proc_field.visible = false
	add_child(_proc_field)


func _update_procedural_field() -> void:
	if _proc_field and _proc_field.material_override:
		var mat: ShaderMaterial = _proc_field.material_override
		mat.set_shader_parameter("galaxy_scale", _galaxy_scale)
		mat.set_shader_parameter("proc_field_cell_size", _proc_field_cell_size)


# ─── Target Management ────────────────────────────────────────────────────────

func follow(target: Node3D) -> void:
	_follow_target = target
	_spring_velocity = Vector3.ZERO


func release() -> void:
	_follow_target = null
	_spring_velocity = Vector3.ZERO


func get_follow_target() -> Node3D:
	return _follow_target


func set_zoom_limits(min_h: float, max_h: float) -> void:
	_height_min = min_h
	_height_max = max_h
	_target_height = clampf(_target_height, _height_min, _height_max)


func _on_player_ship_changed(ship: Node) -> void:
	if _tactical_mode:
		# Don't re-follow during tactical — just remember for when we exit
		_saved_pilot_target = ship as Node3D
		return
	if ship is Node3D:
		follow(ship)
	else:
		release()


func _on_origin_shifted(offset: Vector3) -> void:
	# Shift camera position by the same offset so the spring doesn't bounce.
	# OriginShifter moves all physics_bodies but not the camera; without this the
	# spring sees the ship suddenly jump by the full shift distance.
	global_position += offset
	# Zero spring velocity so accumulated momentum from before the shift is dropped.
	_spring_velocity = Vector3.ZERO


# ─── Mode Switching ──────────────────────────────────────────────────────────

func _on_game_mode_changed(old_mode: String, new_mode: String) -> void:
	if _is_transitioning:
		return

	if old_mode == "galaxy_map" and new_mode == "pilot":
		_start_exit_galaxy_map()
	elif old_mode == "pilot" and new_mode == "galaxy_map":
		_start_enter_galaxy_map()
	elif old_mode == "tactical" and new_mode == "pilot":
		_exit_tactical()
	elif old_mode == "pilot" and new_mode == "tactical":
		_enter_tactical()
	elif new_mode == "galaxy_map" and not _galaxy_map_active:
		_start_enter_galaxy_map()
	elif new_mode == "pilot" and _galaxy_map_active:
		_start_exit_galaxy_map()
	elif new_mode == "tactical" and not _tactical_mode:
		_enter_tactical()
	elif old_mode == "tactical" and new_mode == "galaxy_map":
		_start_enter_galaxy_map()
	elif old_mode == "galaxy_map" and new_mode == "tactical":
		_start_exit_galaxy_map()


func _enter_tactical() -> void:
	_saved_pilot_target = _follow_target
	release()
	set_zoom_limits(zoom_height_min, zoom_height_max)
	_target_height = clampf(default_zoom_height_tactical, zoom_height_min, zoom_height_max)
	_tactical_mode = true
	print("[GameCamera] Entering tactical mode — free pan enabled")


func _exit_tactical() -> void:
	_tactical_mode = false
	set_zoom_limits(zoom_height_min, zoom_height_max_pilot)
	_target_height = clampf(default_zoom_height_pilot, zoom_height_min, zoom_height_max_pilot)

	var target := _saved_pilot_target
	if target == null or not is_instance_valid(target):
		if _player_state and _player_state.active_ship:
			target = _player_state.active_ship
	if target:
		follow(target)
	_saved_pilot_target = null
	print("[GameCamera] Exiting tactical mode — following player")


# ─── Galaxy Map Mode ───────────────────────────────────────────────────────────

func _start_enter_galaxy_map() -> void:
	_is_transitioning = true
	release()

	# Hide solar system immediately
	var solar_system := get_tree().get_first_node_in_group("solar_systems")
	if solar_system:
		solar_system.visible = false

	# Freeze the galaxy where it is — it stops following the camera but does NOT
	# move. The current system's star keeps its world position, so the camera can
	# fly to it without the target sliding underfoot during the transition.
	if _galaxy_container != null:
		_galaxy_container._follow_camera = false

	# Current system is always known at transition time. Without it (or without a
	# container to resolve world positions) there is nothing to focus, so fall
	# back to finishing into free flight.
	var starfield := StarField
	if starfield == null or starfield.current_system == null or _galaxy_container == null:
		push_warning("GameCamera: cannot focus current system on galaxy map open — entering free flight")
		_finish_enter_galaxy_map()
		return

	# World position of the current system's star (galaxy stays put).
	var star_world := _galaxy_container.get_star_world_position(starfield.current_system)

	# Orbit placement matches _focus_on_star's defaults so the per-frame focused
	# update picks up exactly where the transition leaves off (no pop at handoff).
	var offset := _orbit_offset(0.0, deg_to_rad(FOCUS_DEFAULT_PITCH_DEG), _focus_default_distance)
	var camera_target := star_world + offset

	var start_pos := global_position
	var start_quat := global_transform.basis.get_rotation_quaternion()
	var target_quat := Basis.looking_at(star_world - camera_target, Vector3.UP).get_rotation_quaternion()

	if _transition_tween and _transition_tween.is_valid():
		_transition_tween.kill()

	_transition_tween = create_tween()
	_transition_tween.set_trans(Tween.TRANS_QUAD)
	_transition_tween.set_ease(Tween.EASE_IN_OUT)
	# Drive position and rotation from one method so they stay in sync, and slerp
	# the rotation (shortest arc) instead of interpolating Euler angles — the
	# latter wraps and produces a ~180° camera swing when the target yaw is near
	# the pilot yaw's antipode.
	_transition_tween.tween_method(
		func(t: float) -> void:
			global_transform = Transform3D(
				Basis(start_quat.slerp(target_quat, t)),
				start_pos.lerp(camera_target, t)),
		0.0, 1.0, _transition_duration)
	_transition_tween.finished.connect(_finish_enter_galaxy_map, CONNECT_ONE_SHOT)

	print("[GameCamera] Starting galaxy map transition (focus %s)" % starfield.current_system.system_id)


func _finish_enter_galaxy_map() -> void:
	_is_transitioning = false
	_galaxy_map_active = true

	# The container stays where it was frozen (galaxy stays put); focus/orbit math
	# resolves true world positions via GalaxyContainer.get_star_world_position().
	if _galaxy_container != null:
		_navigable_stars = _galaxy_container.get_navigable_stars()

	# Free-flight bounds + rotation seed, used after the player drops out of focus.
	set_zoom_limits(50.0, 10000.0)
	_current_height = global_position.y
	_target_height = _current_height
	_galaxy_map_camera_yaw = rotation.y
	_galaxy_map_camera_pitch = rotation.x

	# Enter focused orbit on the current system immediately.
	var starfield := StarField
	if starfield != null and starfield.current_system != null:
		var current_star: SFStarRecord = starfield.current_system
		var idx := -1
		for i in _navigable_stars.size():
			if _navigable_stars[i].id == current_star.id:
				idx = i
				break
		_focus_on_star(current_star, idx)

	if _event_bus:
		_event_bus.cinematic_active_changed.emit(false)

	print("[GameCamera] Entering galaxy map mode (Y=%.1f)" % _current_height)


func _start_exit_galaxy_map() -> void:
	_is_transitioning = true
	_galaxy_map_active = false
	_rmb_held = false
	_unfocus()
	_active_selection = null
	_navigable_stars.clear()

	# Restore pilot zoom limits
	set_zoom_limits(zoom_height_min, zoom_height_max_pilot)

	# Compute target camera position behind the ship
	var ship = _player_state.get_active_ship() if _player_state else null
	var start_pos := global_position
	var target_pos: Vector3
	if ship:
		follow(ship)
		target_pos = _compute_desired_position()
	else:
		target_pos = Vector3(start_pos.x, default_zoom_height_pilot, start_pos.z)

	# Set post-transition target height
	_target_height = clampf(default_zoom_height_pilot, zoom_height_min, zoom_height_max_pilot)

	# Tween camera to pilot position
	var target_rot_degrees := Vector3(-_get_tilt_for_height(), 0, 0)
	_start_camera_tween(target_pos, target_rot_degrees, _transition_duration)

	# Drift the galaxy to the camera's final pilot position in parallel, so it
	# re-attaches as a fixed backdrop with no pop. Following is re-enabled only at
	# the end of the tween (in _finish_exit_galaxy_map), where the container is
	# already at target_pos so resuming follow is a no-op.
	if _galaxy_container != null and _transition_tween != null:
		_transition_tween.parallel().tween_property(_galaxy_container, "global_position", target_pos, _transition_duration)

	# Show solar system and finish when camera tween completes
	if _transition_tween != null:
		_transition_tween.finished.connect(func():
			var solar_system := get_tree().get_first_node_in_group("solar_systems")
			if solar_system:
				solar_system.visible = true
			_finish_exit_galaxy_map()
		, CONNECT_ONE_SHOT)
	else:
		var timer := get_tree().create_timer(_transition_duration)
		timer.timeout.connect(func():
			var solar_system := get_tree().get_first_node_in_group("solar_systems")
			if solar_system:
				solar_system.visible = true
			_finish_exit_galaxy_map()
		, CONNECT_ONE_SHOT)

	print("[GameCamera] Starting pilot transition")


func _finish_exit_galaxy_map() -> void:
	_is_transitioning = false
	_current_height = _target_height

	# Resume camera-following now that the container has drifted to the camera's
	# pilot position — no snap, the galaxy is already aligned as the backdrop.
	if _galaxy_container != null:
		_galaxy_container._follow_camera = true

	var ship = _player_state.get_active_ship() if _player_state else null
	if ship:
		follow(ship)

	print("[GameCamera] Exiting galaxy map mode (Y=%.1f)" % _current_height)


func _galaxy_map_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB:
				_cycle_focus(not event.shift_pressed)
				return
			KEY_ESCAPE:
				if _galaxy_focused:
					_unfocus()
				else:
					_close_galaxy_map()
				return

	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_held = e.pressed
		elif e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
			var now := Time.get_ticks_msec()
			var pos := get_viewport().get_mouse_position()
			if now - _last_click_time < 300 and pos.distance_to(_last_click_pos) < 10.0:
				_try_warp_select(pos)
			else:
				_try_select_or_focus(pos)
			_last_click_time = now
			_last_click_pos = pos
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			if _galaxy_focused:
				_focus_distance = clampf(_focus_distance - _focus_distance * zoom_step_fraction * 2.0, _focus_distance_min, _focus_distance_max)
			else:
				global_position -= transform.basis.z * maxf(_current_height, zoom_height_min) * zoom_step_fraction * 2.0
				_current_height = global_position.y
				_target_height = _current_height
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			if _galaxy_focused:
				_focus_distance = clampf(_focus_distance + _focus_distance * zoom_step_fraction * 2.0, _focus_distance_min, _focus_distance_max)
			else:
				global_position += transform.basis.z * maxf(_current_height, zoom_height_min) * zoom_step_fraction * 2.0
				_current_height = global_position.y
				_target_height = _current_height

	if event is InputEventMouseMotion and _rmb_held:
		if _galaxy_focused:
			_focus_yaw -= event.relative.x * _camera_rotation_speed
			_focus_pitch -= event.relative.y * _camera_rotation_speed
			_focus_pitch = clampf(_focus_pitch, deg_to_rad(-80.0), deg_to_rad(80.0))
		else:
			_galaxy_map_camera_yaw -= event.relative.x * _camera_rotation_speed
			_galaxy_map_camera_pitch -= event.relative.y * _camera_rotation_speed
			_galaxy_map_camera_pitch = clampf(
				_galaxy_map_camera_pitch,
				deg_to_rad(-80.0),
				deg_to_rad(80.0)
			)
			rotation = Vector3(_galaxy_map_camera_pitch, _galaxy_map_camera_yaw, 0.0)


func _galaxy_map_process(delta: float) -> void:
	if _galaxy_focused:
		_process_focused(delta)
	else:
		_process_unfocused(delta)


func _process_unfocused(delta: float) -> void:
	# Camera-relative WASD movement
	var move := Vector3.ZERO
	if Input.is_action_pressed("move_forward"):   move -= transform.basis.z
	if Input.is_action_pressed("move_backward"):  move += transform.basis.z
	if Input.is_action_pressed("move_left"):      move -= transform.basis.x
	if Input.is_action_pressed("move_right"):     move += transform.basis.x

	var speed := _free_flight_speed
	if Input.is_key_pressed(KEY_SHIFT):
		speed *= _free_flight_fast_mult

	if move.length_squared() > 0.0:
		global_position += move.normalized() * speed * delta

	# Track Y for mode transitions
	_current_height = global_position.y

	# Q/E pan (adjust pitch directly)
	var pan_input := 0.0
	if Input.is_action_pressed("galaxy_pan_up"):   pan_input += 1.0
	if Input.is_action_pressed("galaxy_pan_down"): pan_input -= 1.0
	if pan_input != 0.0:
		var effective_pan_speed := _pan_speed
		if Input.is_key_pressed(KEY_SHIFT):
			effective_pan_speed *= _free_flight_fast_mult
		_galaxy_map_camera_pitch += pan_input * effective_pan_speed * delta
		_galaxy_map_camera_pitch = clampf(_galaxy_map_camera_pitch, deg_to_rad(-80.0), deg_to_rad(80.0))
		rotation = Vector3(_galaxy_map_camera_pitch, _galaxy_map_camera_yaw, 0.0)


func _process_focused(delta: float) -> void:
	if _focus_target == null or _galaxy_container == null:
		_unfocus()
		return

	var focus_pos := _galaxy_container.get_star_world_position(_focus_target)

	# W/S zoom in/out
	var zoom_input := Input.get_axis("move_backward", "move_forward")
	if zoom_input != 0.0:
		var zoom_speed := _focus_zoom_speed
		if Input.is_key_pressed(KEY_SHIFT):
			zoom_speed *= _free_flight_fast_mult
		_focus_distance = clampf(_focus_distance - zoom_input * zoom_speed * delta, _focus_distance_min, _focus_distance_max)

	# A/D orbit yaw (left/right around target)
	var yaw_input := Input.get_axis("move_left", "move_right")
	if yaw_input != 0.0:
		var orbit_speed := _focus_orbit_speed
		if Input.is_key_pressed(KEY_SHIFT):
			orbit_speed *= _free_flight_fast_mult
		_focus_yaw += yaw_input * orbit_speed * delta

	# Q/E orbit pitch (up/down around target)
	var pitch_input := 0.0
	if Input.is_action_pressed("galaxy_pan_up"):   pitch_input += 1.0
	if Input.is_action_pressed("galaxy_pan_down"): pitch_input -= 1.0
	if pitch_input != 0.0:
		var orbit_speed := _focus_orbit_speed
		if Input.is_key_pressed(KEY_SHIFT):
			orbit_speed *= _free_flight_fast_mult
		_focus_pitch += pitch_input * orbit_speed * delta
		_focus_pitch = clampf(_focus_pitch, deg_to_rad(-80.0), deg_to_rad(80.0))

	# Spherical offset from focus target
	var offset := _orbit_offset(_focus_yaw, _focus_pitch, _focus_distance)
	global_position = focus_pos + offset
	look_at(focus_pos, Vector3.UP)


## Spherical orbit offset from a focus point, given orbit yaw/pitch and distance.
## Shared by the focus-entry transition and the per-frame focused orbit update so
## both produce identical camera placement (no pop when the transition hands off).
func _orbit_offset(yaw: float, pitch: float, distance: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw) * distance


func _focus_on_star(star: SFStarRecord, index: int = -1) -> void:
	if star == null:
		return
	_galaxy_focused = true
	_focus_target = star
	_focus_index = index
	_focus_distance = _focus_default_distance
	_focus_yaw = 0.0
	_focus_pitch = deg_to_rad(FOCUS_DEFAULT_PITCH_DEG)

	# Also select it
	_active_selection = star
	if _galaxy_container:
		_galaxy_container.select_star(star)
	if _event_bus:
		_event_bus.tactical_selection_changed.emit([star.system_id])

	print("[GameCamera] Focused on star: %s" % star.system_id)


func _unfocus() -> void:
	if not _galaxy_focused:
		return
	_galaxy_focused = false
	_focus_target = null
	_focus_index = -1
	# Drop to free flight directly above the last focus point. Skipped during the
	# exit transition, where the camera is about to tween back to the ship anyway.
	if not _is_transitioning and _active_selection != null and _galaxy_container != null:
		var star_pos := _galaxy_container.get_star_world_position(_active_selection)
		global_position = Vector3(star_pos.x, _current_height, star_pos.z)
	# Restore free-flight rotation from current look direction
	_galaxy_map_camera_yaw = rotation.y
	_galaxy_map_camera_pitch = rotation.x
	rotation = Vector3(_galaxy_map_camera_pitch, _galaxy_map_camera_yaw, 0.0)
	print("[GameCamera] Unfocused")


func _cycle_focus(forward: bool) -> void:
	if _navigable_stars.is_empty():
		return
	var count := _navigable_stars.size()
	var next_index: int
	if _focus_index < 0 or _focus_index >= count:
		next_index = 0 if forward else count - 1
	else:
		next_index = (_focus_index + (1 if forward else -1)) % count
		if next_index < 0:
			next_index += count
	_focus_on_star(_navigable_stars[next_index], next_index)


func _try_select_or_focus(screen_pos: Vector2) -> void:
	var space := get_world_3d().direct_space_state
	var origin := project_ray_origin(screen_pos)
	var end := origin + project_ray_normal(screen_pos) * 10000.0
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.collide_with_areas = true
	var hit := space.intersect_ray(query)

	if hit and hit.collider is GalaxyStar:
		var star := (hit.collider as GalaxyStar).star_record
		# Find index in navigable list for Tab cycling continuity
		var idx := -1
		for i in _navigable_stars.size():
			if _navigable_stars[i].id == star.id:
				idx = i
				break
		_focus_on_star(star, idx)
		return

	# Clicked off — unfocus if focused, else clear selection
	if _galaxy_focused:
		_unfocus()
	else:
		_active_selection = null
		if _galaxy_container:
			_galaxy_container.clear_selection()


func _try_warp_select(_screen_pos: Vector2) -> void:
	# Only warp if we have an active selection that's focused and reachable
	if _active_selection == null or not _galaxy_focused:
		return
	if _is_reachable(_active_selection):
		if _event_bus:
			_event_bus.warp_destination_selected.emit(_active_selection.system_id)
		_close_galaxy_map()


func _is_reachable(star: SFStarRecord) -> bool:
	var starfield := StarField
	if starfield == null or starfield.current_system == null:
		return false
	var current_system: SFStarRecord = starfield.current_system
	var dist := current_system.galaxy_position.distance_to(star.galaxy_position)
	return dist <= star.warp_range


func _close_galaxy_map() -> void:
	_galaxy_map_active = false
	if _event_bus:
		_event_bus.game_mode_changed.emit("galaxy_map", "pilot")


# ─── Transition Helpers ───────────────────────────────────────────────────────

func _start_camera_tween(target_pos: Vector3, target_rot_degrees: Vector3, duration: float) -> void:
	if _transition_tween and _transition_tween.is_valid():
		_transition_tween.kill()

	_transition_tween = create_tween()
	_transition_tween.set_trans(Tween.TRANS_QUAD)
	_transition_tween.set_ease(Tween.EASE_IN_OUT)
	_transition_tween.parallel().tween_property(self, "global_position", target_pos, duration)
	_transition_tween.parallel().tween_property(self, "rotation_degrees", target_rot_degrees, duration)


# ─── Cursor ───────────────────────────────────────────────────────────────────

## Returns the world-space XZ position under the mouse cursor.
## Uses ray-plane intersection against Y = 0 — get_global_mouse_position() does
## not exist in 3D. Returns Vector3.ZERO as a fallback (cursor above horizon).
func get_cursor_world_position() -> Vector3:
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var ray_origin: Vector3 = project_ray_origin(mouse_pos)
	var ray_dir: Vector3 = project_ray_normal(mouse_pos)
	var play_plane := Plane(Vector3.UP, 0.0)
	var intersect = play_plane.intersects_ray(ray_origin, ray_dir)
	if intersect != null:
		return intersect
	return Vector3.ZERO


# ─── Position Computation ─────────────────────────────────────────────────────

func _compute_desired_position() -> Vector3:
	if _follow_target == null:
		return global_position

	var ship_pos: Vector3 = _follow_target.global_position

	# Speed-based cursor blend: at rest the camera centres on the ship; at full
	# speed the look-point drifts up to cursor_blend_max toward the cursor so the
	# visible area leads in the direction of travel.
	var look_point := ship_pos
	var cursor_world := get_cursor_world_position()
	if cursor_world != Vector3.ZERO:
		var speed_ratio := 0.0
		if _follow_target is RigidBody3D:
			var rb := _follow_target as RigidBody3D
			var max_spd: float = rb.get("max_speed") if rb.get("max_speed") != null else 300.0
			speed_ratio = clampf(rb.linear_velocity.length() / maxf(max_spd, 1.0), 0.0, 1.0)
		var raw_offset := (cursor_world - ship_pos) * speed_ratio * cursor_blend_max
		# Cap drift so the camera never wanders more than cursor_blend_cap from ship
		if raw_offset.length() > cursor_blend_cap:
			raw_offset = raw_offset.normalized() * cursor_blend_cap
		look_point = ship_pos + raw_offset

	var tilt_angle := _get_tilt_for_height()
	var depth_back: float = _current_height * tan(deg_to_rad(90.0 - tilt_angle))

	return Vector3(
		look_point.x,
		_current_height,
		look_point.z + depth_back
	)


## Critically damped spring follow — no overshoot, no oscillation, frame-rate
## independent. Integrates internal spring velocity across frames.
func _smooth_follow(desired: Vector3, delta: float) -> Vector3:
	var omega: float = smoothing_speed
	var exp_term: float = exp(-omega * delta)

	var delta_pos: Vector3 = global_position - desired
	var new_pos: Vector3 = desired + (delta_pos + (_spring_velocity + omega * delta_pos) * delta) * exp_term
	_spring_velocity = (_spring_velocity - omega * omega * delta_pos * delta) * exp_term

	return new_pos


func _get_tilt_for_height() -> float:
	var t: float = (_current_height - zoom_height_min) / (zoom_height_max - zoom_height_min)
	return lerpf(angle_at_min_height, angle_at_max_height, pow(clampf(t, 0.0, 1.0), angle_curve))


func _update_orientation() -> void:
	# Fixed orientation - no rotation based on target or mouse
	# Camera tilt: 45° (angled) at zoom_in to 90° (top-down) at zoom_out
	# In Godot, negative X rotation looks downward
	var tilt_angle := _get_tilt_for_height()
	rotation_degrees = Vector3(-tilt_angle, 0, 0)


# ─── Tactical Pan ────────────────────────────────────────────────────────────

func _compute_pan_velocity(delta: float) -> Vector3:
	var pan := Vector3.ZERO

	# WASD pan (uses same input actions, but InputManager doesn't route them
	# to the ship in tactical mode — they come through as raw axis here)
	var fwd := Input.get_axis("move_backward", "move_forward")
	var strafe := Input.get_axis("move_left", "move_right")
	pan.z -= fwd   # forward = -Z in world
	pan.x += strafe

	# Edge scroll
	var viewport := get_viewport()
	if viewport:
		var mouse_pos := viewport.get_mouse_position()
		var screen_size := viewport.get_visible_rect().size
		if mouse_pos.x < edge_scroll_margin:
			pan.x -= 1.0
		elif mouse_pos.x > screen_size.x - edge_scroll_margin:
			pan.x += 1.0
		if mouse_pos.y < edge_scroll_margin:
			pan.z -= 1.0
		elif mouse_pos.y > screen_size.y - edge_scroll_margin:
			pan.z += 1.0

	if pan.length_squared() > 1.0:
		pan = pan.normalized()

	# Scale pan speed with height — panning should feel consistent at any zoom
	var height_scale: float = _current_height / default_zoom_height_pilot
	return pan * pan_speed * height_scale * delta


# ─── Zoom ─────────────────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if _galaxy_map_active:
		_galaxy_map_input(event)
		return

	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_target_height = clampf(_target_height - _target_height * zoom_step_fraction, _height_min, _height_max)
			MOUSE_BUTTON_WHEEL_DOWN:
				_target_height = clampf(_target_height + _target_height * zoom_step_fraction, _height_min, _height_max)


func _update_zoom(delta: float) -> void:
	_current_height = lerpf(
		_current_height,
		_target_height,
		1.0 - exp(-zoom_smoothing * delta)
	)


# ─── Main Loop ────────────────────────────────────────────────────────────────

func _physics_process(delta: float) -> void:
	if not is_inside_tree():
		return

	if _follow_target != null and not is_instance_valid(_follow_target):
		release()

	if _is_transitioning:
		# Transform is driven by the tween this frame; still mirror the backdrop
		# so it tracks during the move.
		_update_celestial_pass()
		return

	_update_zoom(delta)

	_update_procedural_field()

	if _galaxy_map_active:
		_galaxy_map_process(delta)
	elif _tactical_mode:
		# Free-pan: move position directly, no spring follow
		var pan_delta := _compute_pan_velocity(delta)
		global_position.x += pan_delta.x
		global_position.z += pan_delta.z
		global_position.y = _current_height
		_update_orientation()
	else:
		var desired: Vector3 = _compute_desired_position()
		global_position = _smooth_follow(desired, delta)
		_update_orientation()

	_update_celestial_pass()
