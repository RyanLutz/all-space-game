extends Node
class_name TacticalInputHandler

## Handles mouse and keyboard input in Tactical mode: click-select, shift-click
## toggle, drag-box select, right-click dispatch, and Stop key.
## While dragging, emits tactical_drag_box_changed (box + preview ids) for ShipPips to draw.
## Inactive in Pilot mode. Only the local player's own fleet ships are selectable or get a
## context menu (B-9). Every order is sent "replace" (no order queue, B-8).

var _active: bool = false
var _pressed: bool = false   # left button held since a press in Tactical
var _dragging: bool = false  # press moved past _drag_threshold
var _drag_start: Vector2 = Vector2.ZERO
var _drag_end: Vector2 = Vector2.ZERO
var _drag_threshold: float = 8.0  # pixels before a click becomes a drag (GameplayBalance)
const _BALANCE = preload("res://core/resources/default_balance.tres")

var _selection_state: SelectionState
var _event_bus: Node
var _perf: Node


func _ready() -> void:
	_event_bus = GameEventBus
	_perf = PerformanceMonitor
	_drag_threshold = _BALANCE.tactical_drag_threshold_px

	if _event_bus:
		_event_bus.game_mode_changed.connect(_on_game_mode_changed)


func set_selection_state(state: SelectionState) -> void:
	_selection_state = state


func _on_game_mode_changed(_old_mode: String, new_mode: String) -> void:
	_active = (new_mode == "tactical")
	_pressed = false
	_end_drag_box()


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return

	# Stop key
	if event.is_action_pressed("tactical_stop"):
		_on_stop_key()
		return

	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion and _pressed:
		var motion := event as InputEventMouseMotion
		if not (motion.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_pressed = false   # release went to a GUI control: drop the drag
			_end_drag_box()
			return
		var pos := motion.position
		if _dragging or pos.distance_to(_drag_start) >= _drag_threshold:
			_dragging = true
			_drag_end = pos
			_emit_drag_box()
	elif event is InputEventKey and _dragging and (event as InputEventKey).keycode == KEY_SHIFT:
		_emit_drag_box()   # Shift changes the preview (add vs replace)


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_drag_start = event.position
			_pressed = true
			_dragging = false
		elif _pressed:
			# Release — was it a click or a drag?
			_pressed = false
			_end_drag_box()
			var drag_distance := event.position.distance_to(_drag_start)
			if drag_distance < _drag_threshold:
				_on_left_click(event.position)
			else:
				_on_drag_select(_drag_start, event.position)

	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_on_right_click(event.position)


func _on_left_click(screen_pos: Vector2) -> void:
	var hit_ship := _raycast_fleet_ship(screen_pos)
	if hit_ship != null:
		var ship_id := EntityRegistry.id_of(hit_ship)
		if Input.is_key_pressed(KEY_SHIFT):
			_selection_state.toggle(ship_id)
		else:
			_selection_state.select_single(ship_id)
	else:
		# Click on empty space — deselect
		if not Input.is_key_pressed(KEY_SHIFT):
			_selection_state.clear()


func _on_drag_select(start: Vector2, end: Vector2) -> void:
	var selected := _fleet_ids_in(Rect2(start, end - start).abs())

	if selected.is_empty() and not Input.is_key_pressed(KEY_SHIFT):
		_selection_state.clear()
	elif Input.is_key_pressed(KEY_SHIFT):
		# Shift-drag adds to existing selection
		var current := _selection_state.get_selection()
		for id in selected:
			if id not in current:
				current.append(id)
		_selection_state.select_multiple(current)
	else:
		_selection_state.select_multiple(selected)


## Player-fleet ship ids whose projected position is inside rect (screen space).
func _fleet_ids_in(rect: Rect2) -> Array[int]:
	var ids: Array[int] = []
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return ids
	for ship in EntityRegistry.of(self).query(&"ship"):
		if not _is_own(ship) or camera.is_position_behind(ship.global_position):
			continue
		if rect.has_point(camera.unproject_position(ship.global_position)):
			ids.append(EntityRegistry.id_of(ship))
	return ids


func _emit_drag_box() -> void:
	var rect := Rect2(_drag_start, _drag_end - _drag_start).abs()
	_event_bus.tactical_drag_box_changed.emit(rect, _fleet_ids_in(rect), Input.is_key_pressed(KEY_SHIFT))


func _end_drag_box() -> void:
	if _dragging:
		_dragging = false
		_event_bus.tactical_drag_box_changed.emit(Rect2(), [], false)


func _on_right_click(screen_pos: Vector2) -> void:
	_perf.begin("FleetCommand.right_click_dispatch")

	var camera := get_viewport().get_camera_3d()
	if camera == null:
		_perf.end("FleetCommand.right_click_dispatch")
		return

	var ray_origin := camera.project_ray_origin(screen_pos)
	var ray_dir := camera.project_ray_normal(screen_pos)

	# Physics raycast to classify target
	var world: World3D = camera.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		ray_origin, ray_origin + ray_dir * 10000.0)
	var hit: Dictionary = space.intersect_ray(query)

	if not hit.is_empty():
		var node: Node = hit.collider
		if _is_own(node):
			_event_bus.context_menu_requested.emit(
				EntityRegistry.id_of(node), screen_pos)
			_perf.end("FleetCommand.right_click_dispatch")
			return
		if node is Station:
			_dispatch_dock(node as Station)
			_perf.end("FleetCommand.right_click_dispatch")
			return
		if node.is_in_group("enemies"):
			_dispatch_order("attack", EntityRegistry.id_of(node))
			_perf.end("FleetCommand.right_click_dispatch")
			return
		if node.is_in_group("asteroids"):
			_dispatch_order("mine", EntityRegistry.id_of(node))
			_perf.end("FleetCommand.right_click_dispatch")
			return

	# No target or unclassified — empty-space move order
	var destination := _ray_plane_intersect(ray_origin, ray_dir, 0.0)
	_dispatch_move_order(destination)
	_perf.end("FleetCommand.right_click_dispatch")


func _dispatch_order(order_type: String, target_id: int) -> void:
	if _selection_state.get_selection().is_empty():
		return
	var queue_mode := "replace"
	var ship_ids := _selection_state.get_selection()
	match order_type:
		"attack":
			_event_bus.request_tactical_attack.emit(ship_ids, target_id, queue_mode)
		"mine":
			_event_bus.request_tactical_mine.emit(ship_ids, target_id, queue_mode)


func _dispatch_dock(station: Station) -> void:
	if _selection_state.get_selection().is_empty():
		return
	_event_bus.request_tactical_dock.emit(_selection_state.get_selection(), station.station_key)


func _dispatch_move_order(destination: Vector3) -> void:
	if _selection_state.get_selection().is_empty():
		return
	var queue_mode := "replace"
	_event_bus.request_tactical_move.emit(
		_selection_state.get_selection(), destination, queue_mode)


func _on_stop_key() -> void:
	if _selection_state.get_selection().is_empty():
		return
	_event_bus.request_tactical_stop.emit(_selection_state.get_selection())


func _raycast_fleet_ship(screen_pos: Vector2) -> Node:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return null

	var ray_origin := camera.project_ray_origin(screen_pos)
	var ray_dir := camera.project_ray_normal(screen_pos)

	var world: World3D = camera.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		ray_origin, ray_origin + ray_dir * 10000.0)
	var hit: Dictionary = space.intersect_ray(query)

	if not hit.is_empty():
		var node: Node = hit.collider
		if _is_own(node):
			return node
	return null


## B-9: a fleet ship the local player owns (owner_peer 0 = the server's own peer).
static func _is_own(node: Node) -> bool:
	if not node.is_in_group("player_fleet"):
		return false
	var peer := int(node.get(&"owner_peer")) if node.get(&"owner_peer") != null else 0
	return peer == Session.local_peer or (peer == 0 and not Session.is_client())


func _ray_plane_intersect(origin: Vector3, direction: Vector3, plane_y: float) -> Vector3:
	if absf(direction.y) < 0.0001:
		return Vector3(origin.x, plane_y, origin.z)
	var t := (plane_y - origin.y) / direction.y
	return origin + direction * t


func _get_player_ship() -> Node:
	var player_state: Node = PlayerState
	if player_state == null:
		return null
	return player_state.get_active_ship()
