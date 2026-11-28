extends Node
class_name FormationController

## Per-player formation (server, child of PlayerRecord; N-14). Pushes formation slot
## destinations for escort queue members while the owner pilots (Pilot-mode commands).
##
## Runs on a timer (~0.25s). Each tick reads the escort queue, skips ships
## that are away on orders, and emits request_formation_destination for each
## active slot. Slot destination = player ship position + offset rotated by
## player ship's yaw.
##
## The formation definition is loaded from JSON at startup.

# ─── Formation data ────────────────────────────────────────────────────────
var _formation_def: FormationData = null
var _slots: Array = []

# ─── Timer ─────────────────────────────────────────────────────────────────
var _tick_timer: Timer
var _tick_interval: float = 0.25

const _BALANCE = preload("res://core/resources/default_balance.tres")

# ─── Owner (server; set by PlayerRecord) ───────────────────────────────────
var record: PlayerRecord

var _perf: Node


func _ready() -> void:
	_perf = PerformanceMonitor
	_tick_interval = _BALANCE.formation_tick_interval
	_load_default_formation()

	_tick_timer = Timer.new()
	_tick_timer.wait_time = _tick_interval
	_tick_timer.autostart = true
	_tick_timer.timeout.connect(_formation_tick)
	add_child(_tick_timer)


# ─── Formation Loading ────────────────────────────────────────────────────

func _load_default_formation() -> void:
	var path := "res://content/formations/v_wing/formation.tres"
	if not ResourceLoader.exists(path):   # N-09: works in exports (.remap)
		push_error("[FormationController] Default formation not found: %s" % path)
		return

	var formation_res: FormationData = ResourceLoader.load(path)
	if formation_res == null:
		push_error("[FormationController] Failed to load formation: %s" % path)
		return

	_formation_def = formation_res
	_slots = _formation_def.slots

	if _slots.is_empty():
		push_warning("[FormationController] Formation has no slots")
	else:
		print("[FormationController] Loaded formation '%s' with %d slots" % [
			_formation_def.display_name, _slots.size()])


# ─── Formation Tick ───────────────────────────────────────────────────────

func _formation_tick() -> void:
	if record == null or not record.pilot or record.warp_heading != Vector3.ZERO:
		return   # forming up before a warp: WarpFormUp pushes the slots
	var player_ship := record.controlled_ship()
	if player_ship == null:
		return

	_perf.begin("FleetCommand.formation_tick")
	var queue := record.escort.get_queue()
	var registry := EntityRegistry.of(player_ship)
	var bus := LocationEventBus.of(player_ship)
	var player_pos := player_ship.global_position
	player_pos.y = 0.0

	# Player ship's yaw rotation for offset transformation
	var player_yaw := -player_ship.transform.basis.z
	player_yaw.y = 0.0
	if player_yaw.length() < 0.001:
		player_yaw = Vector3.FORWARD
	player_yaw = player_yaw.normalized()

	# Build rotation basis from player's forward direction
	var forward := player_yaw
	var right := Vector3.UP.cross(forward).normalized()

	for i in queue.size():
		if i >= _slots.size():
			break    # more ships than slots; surplus ships idle

		var ship_id: int = queue[i]
		if record.escort.is_away(ship_id):
			continue    # slot reserved but empty — no destination push

		var ship := registry.get_entity(ship_id) as Node3D
		if ship == null:
			continue

		var slot_def: Dictionary = _slots[i]
		var offset_arr: Array = slot_def.get("offset", [0.0, 0.0, 0.0])
		var local_offset := Vector3(offset_arr[0], 0.0, offset_arr[2])

		# Transform local offset by player's facing direction
		# local_offset.x = right, local_offset.z = forward (positive z = behind = +forward in Godot terms)
		var world_offset := right * local_offset.x + forward * local_offset.z
		var destination := player_pos + world_offset
		destination.y = 0.0

		bus.request_formation_destination.emit(ship_id, destination, forward)   # face the leader heading near the slot (F3)

	_perf.end("FleetCommand.formation_tick")
