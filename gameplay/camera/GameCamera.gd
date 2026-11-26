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

# ─── Galaxy Map ───────────────────────────────────────────────────────────────
@export_group("Galaxy Map")
## Height the camera ascends to during the galaxy map entry transition.
@export var galaxy_entry_height: float = 500000.0
# Transition speed + fade are tuned in GalaxyMapCameraConfig (galaxy_camera_config.tres):
# transition_duration (ascent/descent) and crossfade_duration (sun ↔ star fade).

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
var _galaxy_map_entering: bool = false
var _galaxy_map_exiting: bool = false
var _rmb_held: bool = false
var _mouse_in_window: bool = true   # OS mouse enter/exit (edge scroll gate)
var _lmb_held: bool = false
var _active_selection: SFStarRecord = null   # selection deferred (§13) — inert

# Container navigation (MAP_FREE) — player moves the container, camera is fixed.
var _pending_drag: Vector3 = Vector3.ZERO      # accumulated mouse drag this frame
var _pending_yaw: float = 0.0                  # accumulated rotate drag this frame
var _map_drag_vel: Vector3 = Vector3.ZERO      # world-XZ translation momentum
var _map_yaw_vel: float = 0.0                  # yaw momentum

# Hover + click-select tracking
var _hovered_star: GalaxyStar = null
var _lmb_drag_accum: float = 0.0              # pixel distance dragged since LMB down
var _last_hover_pos: Vector2 = Vector2(-1.0, -1.0)  # tracks mouse for process-based hover

# Galaxy scene config (presentation — used in all modes for procedural field)
var _galaxy_scale: float = 100.0
var _proc_field_cell_size: float = 800.0
var _proc_field_sphere_radius: float = 8000.0

# Galaxy map interaction config (feature_spec-pilot_galaxy_transition.md §4)
var _transition_duration: float = 2.5
var _crossfade_duration: float = 0.6
var _container_drag_speed: float = 1.0
var _container_rotation_speed: float = 0.005
var _container_zoom_speed: float = 0.1
var _container_zoom_min: float = 50.0
var _container_zoom_max: float = 10000.0
var _container_drag_damping: float = 4.0

# ─── Transition ────────────────────────────────────────────────────────────────
var _is_transitioning: bool = false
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
## Near plane for the backdrop camera. Keep backdrop_far / backdrop_near below ~1e6:
## a larger ratio makes the far frustum plane degenerate in float32 and the light
## culler errors every frame (system-camera.md, Scene / Backdrop Camera).
@export var backdrop_near: float = 10.0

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
			_event_bus.shown_location_changed.connect(_on_shown_location_changed)

	_galaxy_container = get_node_or_null("../GalaxyContainer")
	_create_procedural_field()
	_create_celestial_pass()

	var player: Node = _player_state.get_active_ship() if _player_state else null
	if player is Node3D and player.is_inside_tree():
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
	_celestial_viewport.size = get_viewport().size   # pixels, not the scaled UI rect
	# No world_3d of its own: it inherits the root viewport's world, so it follows the
	# shown instance when the root world changes (system-instance_isolation.md §2.1).
	add_child(_celestial_viewport)

	_scene_camera = Camera3D.new()
	_scene_camera.name = "SceneCamera"
	_scene_camera.cull_mask = 1 << (BACKDROP_LAYER - 1)
	_scene_camera.near = backdrop_near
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
	var vp_size: Vector2i = get_viewport().size   # pixels, not the scaled UI rect (UITokens.UI_SCALE)
	if _celestial_viewport.size != Vector2i(vp_size):
		_celestial_viewport.size = Vector2i(vp_size)
		_update_backdrop_quad()

	# Scene camera mirrors transform/projection but keeps its own near/far.
	_scene_camera.global_transform = global_transform
	_scene_camera.fov = fov
	_scene_camera.keep_aspect = keep_aspect
	_scene_camera.near = backdrop_near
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
	_transition_duration = cfg.transition_duration
	_crossfade_duration = cfg.crossfade_duration
	_container_drag_speed = cfg.container_drag_speed
	_container_rotation_speed = cfg.container_rotation_speed
	_container_zoom_speed = cfg.container_zoom_speed
	_container_zoom_min = cfg.container_zoom_min
	_container_zoom_max = cfg.container_zoom_max
	_container_drag_damping = cfg.container_drag_damping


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


## Location Boundary Hold (system-camera.md): radius of the shown location.
## INF until a location is shown (test scenes without locations never hold).
var _hold_radius: float = INF

func _on_shown_location_changed(location_id: StringName) -> void:
	var def := LocationDirectory.get_definition(location_id)
	_hold_radius = LocationDirectory.radius_of(def) if def != null else INF
	# New instance: snap to the next followed ship instead of springing across.
	_spring_velocity = Vector3.ZERO
	_snap_next = true
	# The backdrop pass renders the shown world. An inheriting SubViewport keeps the scenario
	# it entered with, so it is pointed at the new world explicitly (Q2).
	if _celestial_viewport != null:
		_celestial_viewport.world_3d = get_viewport().world_3d

var _snap_next: bool = false


# ─── Mode Switching ──────────────────────────────────────────────────────────

func _on_game_mode_changed(old_mode: String, new_mode: String) -> void:
	if _is_transitioning or _galaxy_map_entering or _galaxy_map_exiting:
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
	_galaxy_map_entering = true
	release()

	# Pilot model is follow-camera + per-system tilt. During the ascent the field
	# keeps following the camera (pinned each step) so it rides up with zero lag.
	if _galaxy_container != null:
		_galaxy_container.set_state_transition()

	var start_pos := global_position
	var start_height := _current_height
	var start_quat := global_transform.basis.get_rotation_quaternion()
	# Ease orientation to straight-down over the ascent so the map handoff is
	# continuous (no rotation snap at the top). Position rises straight up.
	var down_quat := Basis.from_euler(Vector3(-PI / 2.0, 0.0, 0.0)).get_rotation_quaternion()

	# Sun ↔ galaxy-star crossfade runs in the first _crossfade_duration seconds,
	# while the camera is still low and the two bodies are coincident (§10).
	var dur := _transition_duration
	var cf_frac: float = clampf(_crossfade_duration / dur, 0.0, 1.0) if dur > 0.0 else 1.0

	if _transition_tween and _transition_tween.is_valid():
		_transition_tween.kill()

	_transition_tween = create_tween()
	_transition_tween.set_trans(Tween.TRANS_QUAD)
	_transition_tween.set_ease(Tween.EASE_IN_OUT)
	_transition_tween.tween_method(
		func(t: float) -> void:
			var h := lerpf(start_height, galaxy_entry_height, t)
			_current_height = h
			_target_height = h
			var new_cam := Vector3(start_pos.x, h, start_pos.z)
			global_transform = Transform3D(Basis(start_quat.slerp(down_quat, t)), new_cam)
			if _galaxy_container != null:
				_galaxy_container.pin_to_camera()
			var ct: float = clampf(t / cf_frac, 0.0, 1.0) if cf_frac > 0.0 else 1.0
			_set_sun_alpha(1.0 - ct)
			if _galaxy_container != null:
				_galaxy_container.set_current_star_crossfade(ct),
		0.0, 1.0, dur)
	_transition_tween.finished.connect(_finish_enter_galaxy_map, CONNECT_ONE_SHOT)

	# Hide the rest of the solar system (planets, etc.) in the last 0.5s of the
	# ascent; the star itself is handled by the crossfade above (§10).
	var fade_delay := maxf(dur - 0.5, 0.0)
	get_tree().create_timer(fade_delay).timeout.connect(func():
		for backdrop in EntityRegistry.of(self).query(&"backdrop"):
			backdrop.visible = false
	, CONNECT_ONE_SHOT)

	print("[GameCamera] Galaxy map entry — ascending to %.0f" % galaxy_entry_height)


func _finish_enter_galaxy_map() -> void:
	_galaxy_map_entering = false
	_galaxy_map_active = true

	# Part two (§11): hand control to the player.
	# 1. Fix the camera straight down; it does not move again until exit.
	rotation = Vector3(-PI / 2.0, 0.0, 0.0)
	# 2. Detach the container into MAP_FREE and spawn the close-detail star tier.
	if _galaxy_container != null:
		_galaxy_container.activate_map_rendering()
		# 3. Current star + marker fully shown; sun fully out.
		_galaxy_container.set_current_star_crossfade(1.0)
	_set_sun_alpha(0.0)

	_current_height = global_position.y
	_target_height = _current_height
	set_zoom_limits(_container_zoom_min, _container_zoom_max)

	if _event_bus:
		_event_bus.cinematic_active_changed.emit(false)
		# 4 + 5. UI-facing open signal (§14); GalaxyMapUI reacts to this.
		_event_bus.galactic_map_toggled.emit(true)

	print("[GameCamera] Galaxy map active — container handoff (Y=%.1f)" % _current_height)


func _start_exit_galaxy_map() -> void:
	_galaxy_map_exiting = true
	_galaxy_map_active = false
	_rmb_held = false
	_lmb_held = false
	_map_drag_vel = Vector3.ZERO
	_map_yaw_vel = 0.0
	_pending_drag = Vector3.ZERO
	_pending_yaw = 0.0
	_active_selection = null
	if _hovered_star != null and is_instance_valid(_hovered_star):
		_hovered_star.set_hovered(false)
	_hovered_star = null
	_last_hover_pos = Vector2(-1.0, -1.0)

	# GameCamera owns the container transform for the descent (§12).
	if _galaxy_container != null:
		_galaxy_container.set_state_transition()
	if _event_bus:
		_event_bus.galactic_map_toggled.emit(false)

	# Show the solar system again so planets fade in as the camera descends; the
	# sun stays dark until the crossfade swaps it back at the bottom.
	for backdrop in EntityRegistry.of(self).query(&"backdrop"):
		backdrop.visible = true
	_set_sun_alpha(0.0)

	set_zoom_limits(zoom_height_min, zoom_height_max_pilot)

	# Tween both Y (down to pilot height) and XZ (back above the ship).
	var ship = _player_state.get_active_ship() if _player_state else null
	var start_pos := global_position
	var target_x := start_pos.x
	var target_z := start_pos.z
	if ship:
		target_x = ship.global_position.x
		target_z = ship.global_position.z
	var start_height := _current_height

	# At the bottom the field resumes following the camera; interpolate from the
	# (player-navigated) map pose to the live follow pose so there is no pop.
	var c_from := _galaxy_container.global_transform if _galaxy_container else Transform3D.IDENTITY

	var dur := _transition_duration
	var cf_frac: float = clampf(_crossfade_duration / dur, 0.0, 1.0) if dur > 0.0 else 1.0

	if _transition_tween and _transition_tween.is_valid():
		_transition_tween.kill()

	_transition_tween = create_tween()
	_transition_tween.set_trans(Tween.TRANS_QUAD)
	_transition_tween.set_ease(Tween.EASE_IN_OUT)
	_transition_tween.tween_method(
		func(t: float) -> void:
			var h := lerpf(start_height, default_zoom_height_pilot, t)
			_current_height = h
			_target_height = h
			global_position = Vector3(
				lerpf(start_pos.x, target_x, t),
				h,
				lerpf(start_pos.z, target_z, t))
			if _galaxy_container != null:
				_galaxy_container.global_transform = c_from.interpolate_with(_galaxy_container.get_pilot_lock_transform(), t)
			var ct: float = clampf((t - (1.0 - cf_frac)) / cf_frac, 0.0, 1.0) if cf_frac > 0.0 else 1.0
			_set_sun_alpha(ct)
			if _galaxy_container != null:
				_galaxy_container.set_current_star_crossfade(1.0 - ct),
		0.0, 1.0, dur)
	_transition_tween.finished.connect(_finish_exit_galaxy_map, CONNECT_ONE_SHOT)

	print("[GameCamera] Galaxy map exit — descending to %.0f" % default_zoom_height_pilot)


func _finish_exit_galaxy_map() -> void:
	_galaxy_map_exiting = false
	_current_height = _target_height

	# Hand the container back to PILOT_LOCK so its _process re-pins to the camera
	# each frame. Without this it stays in TRANSITION (where _process is a no-op)
	# and freezes wherever the descent tween left it — detached from the camera.
	if _galaxy_container != null:
		_galaxy_container.set_state_pilot_lock()

	var ship = _player_state.get_active_ship() if _player_state else null
	if ship:
		follow(ship)

	print("[GameCamera] Pilot mode resumed (Y=%.1f)" % _current_height)


func _galaxy_map_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_close_galaxy_map()
			return

	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				_lmb_held = e.pressed
				if e.pressed:
					_lmb_drag_accum = 0.0
				elif _lmb_drag_accum < 20.0 and _galaxy_map_active \
						and _galaxy_container != null and _galaxy_container.is_map_free():
					# Use release position: container didn't move (below drag threshold)
					# so the star is still under the cursor.
					_try_select_or_focus(e.position)
			MOUSE_BUTTON_RIGHT:
				_rmb_held = e.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if e.pressed:
					_zoom_container(1.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				if e.pressed:
					_zoom_container(-1.0)

	if event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		if _lmb_held:
			_pending_drag += Vector3(m.relative.x, 0.0, m.relative.y)
			_lmb_drag_accum += m.relative.length()
		if _rmb_held:
			_pending_yaw += m.relative.x
		# Hover: only raycast in MAP_FREE (stars exist; transitions in progress are excluded)
		if _galaxy_map_active and _galaxy_container != null and _galaxy_container.is_map_free():
			_update_galaxy_hover(m.position)


# ─── Container navigation (MAP_FREE) — §11 ─────────────────────────────────────
# The camera is fixed straight down; all input drives GalaxyContainer.global_transform.
# Translation and rotation carry momentum that decays as v *= exp(-damping * delta).

func _galaxy_map_process(delta: float) -> void:
	if _galaxy_container == null:
		return

	# Translation: drag while LMB held AND past the click dead-zone (20 px).
	# Below the threshold the input is treated as a click, not a drag, so the
	# container must stay still for the release-position raycast to work.
	if _lmb_held:
		if _lmb_drag_accum >= 20.0:
			var move := Vector3(_pending_drag.x, 0.0, _pending_drag.z) * _container_drag_speed
			_galaxy_container.global_transform.origin += move
			_map_drag_vel = move / maxf(delta, 0.0001)
		_pending_drag = Vector3.ZERO  # always clear so motion doesn't buffer up
	else:
		_galaxy_container.global_transform.origin += _map_drag_vel * delta
		_map_drag_vel *= exp(-_container_drag_damping * delta)

	# Rotation: yaw while RMB held, else coast on momentum.
	if _rmb_held:
		var dyaw := -_pending_yaw * _container_rotation_speed
		_rotate_container_yaw(dyaw)
		_map_yaw_vel = dyaw / maxf(delta, 0.0001)
		_pending_yaw = 0.0
	else:
		_rotate_container_yaw(_map_yaw_vel * delta)
		_map_yaw_vel *= exp(-_container_drag_damping * delta)


## Yaw the container about the vertical axis through the camera's XZ position so the
## field rotates around screen-centre rather than its own (off-screen) origin.
func _rotate_container_yaw(angle: float) -> void:
	if absf(angle) < 1e-7 or _galaxy_container == null:
		return
	var t := _galaxy_container.global_transform
	var pivot := Vector3(global_position.x, t.origin.y, global_position.z)
	var rot := Basis(Vector3.UP, angle)
	t.origin = pivot + rot * (t.origin - pivot)
	t.basis = rot * t.basis
	_galaxy_container.global_transform = t


## Scroll zoom: move the container along world Y, clamped to a distance band below
## the fixed camera. direction +1 = nearer (zoom in), -1 = farther (zoom out).
func _zoom_container(direction: float) -> void:
	if _galaxy_container == null:
		return
	var t := _galaxy_container.global_transform
	var dist := global_position.y - t.origin.y
	dist = clampf(dist * (1.0 - direction * _container_zoom_speed),
		_container_zoom_min, _container_zoom_max)
	t.origin.y = global_position.y - dist
	_galaxy_container.global_transform = t


## Crossfade helper — fades the star lights of the shown location (LocationBackdrop) via the instance
## registry (the star owns its fade).
func _set_sun_alpha(a: float) -> void:
	for s in EntityRegistry.of(self).query(&"backdrop"):
		if s.has_method("set_fade_alpha"):
			s.set_fade_alpha(a)


# ─── Selection ─────────────────────────────────────────────────────────────────
# Click selects a star; a second click on the selected, reachable star confirms
# the jump (warp_destination_selected → request_warp to its arrival location).

func _try_select_or_focus(screen_pos: Vector2) -> void:
	var space := get_world_3d().direct_space_state
	var origin := project_ray_origin(screen_pos)
	var end := origin + project_ray_normal(screen_pos) * 10000.0
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.collide_with_areas = true
	var hit := space.intersect_ray(query)
	if hit and hit.collider is GalaxyStar:
		var star := (hit.collider as GalaxyStar).star_record
		# Second click on the selected star confirms the jump (system-galaxy_map.md).
		if _active_selection != null and _active_selection.id == star.id:
			_try_warp_select(screen_pos)
			return
		_active_selection = star
		if _galaxy_container:
			_galaxy_container.select_star(star)
		return
	_active_selection = null
	if _galaxy_container:
		_galaxy_container.clear_selection()


func _update_galaxy_hover(screen_pos: Vector2) -> void:
	var space := get_world_3d().direct_space_state
	var origin := project_ray_origin(screen_pos)
	var end := origin + project_ray_normal(screen_pos) * 10000.0
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.collide_with_areas = true
	var hit := space.intersect_ray(query)

	var new_hover: GalaxyStar = null
	if hit and hit.collider is GalaxyStar:
		new_hover = hit.collider as GalaxyStar

	if new_hover == _hovered_star:
		return
	if _hovered_star != null and is_instance_valid(_hovered_star):
		_hovered_star.set_hovered(false)
	_hovered_star = new_hover
	if _hovered_star != null:
		_hovered_star.set_hovered(true)


func _try_warp_select(_screen_pos: Vector2) -> void:
	if _active_selection == null:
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
	# The mode owner emits game_mode_changed; _on_game_mode_changed runs the exit sequence.
	if _player_state:
		_player_state.request_mode("pilot")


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
	# Past the location radius the camera holds on the nearest point of the circle.
	var flat := Vector3(ship_pos.x, 0.0, ship_pos.z)
	if flat.length() > _hold_radius:
		ship_pos = flat.normalized() * _hold_radius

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

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_ENTER:
		_mouse_in_window = true
	elif what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_in_window = false


func _compute_pan_velocity(delta: float) -> Vector3:
	var pan := Vector3.ZERO

	# WASD pan (uses same input actions, but InputManager doesn't route them
	# to the ship in tactical mode — they come through as raw axis here)
	var fwd := Input.get_axis("move_backward", "move_forward")
	var strafe := Input.get_axis("move_left", "move_right")
	pan.z -= fwd   # forward = -Z in world
	pan.x += strafe

	# Edge scroll: only while the mouse is inside a focused window
	# (the last mouse position stays at the edge after the mouse leaves).
	var viewport := get_viewport()
	if viewport and _mouse_in_window and get_window().has_focus():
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
		_update_celestial_pass()
		return

	if _galaxy_map_entering:
		# Full transform (vertical zoom + look-at slerp) is driven by the entry tween;
		# just keep the dependent passes in sync.
		_update_procedural_field()
		_update_celestial_pass()
		return

	if _galaxy_map_exiting:
		# Position is driven by the exit tween; update orientation so tilt eases in
		# as the camera descends back to pilot height.
		_update_orientation()
		_update_procedural_field()
		_update_celestial_pass()
		return

	_update_zoom(delta)

	_update_procedural_field()

	if _galaxy_map_active:
		_galaxy_map_process(delta)
		# Poll mouse position for hover — more reliable than relying on _unhandled_input
		# alone, which can be blocked by UI nodes consuming the InputEventMouseMotion.
		if _galaxy_container != null and _galaxy_container.is_map_free():
			var mouse_pos := get_viewport().get_mouse_position()
			if mouse_pos != _last_hover_pos:
				_last_hover_pos = mouse_pos
				_update_galaxy_hover(mouse_pos)
	elif _tactical_mode:
		# Free-pan: move position directly, no spring follow
		var pan_delta := _compute_pan_velocity(delta)
		global_position.x += pan_delta.x
		global_position.z += pan_delta.z
		global_position.y = _current_height
		_update_orientation()
	else:
		var desired: Vector3 = _compute_desired_position()
		if _snap_next and _follow_target != null:
			global_position = desired
			_snap_next = false
		else:
			global_position = _smooth_follow(desired, delta)
		_update_orientation()

	_update_celestial_pass()
