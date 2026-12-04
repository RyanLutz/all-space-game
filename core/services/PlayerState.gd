extends Node

## Local player view (client, system-netcode.md §3.1). Holds the game mode (the one
## mode owner, audit N-13) and the controlled ship, resolved from the net_id the
## server sends. Identity and loadout live in the server PlayerRecord (Session).
## Camera, input and UI listen to player_ship_changed.

# ─── Controlled ship (resolved in the shown instance) ────────────────────────
var active_ship: RigidBody3D = null

# ─── Game mode (client; the one owner — audit N-13) ──────────────────────────
## "pilot" | "tactical" | "galaxy_map". Only this node emits game_mode_changed.
## InputManager, GameCamera, ModeSwitch and the HUDs listen only.
var game_mode: String = "pilot"

var _event_bus: Node
## net_id the server named; on a remote client the replica may arrive later (P6).
var _want_id: int = 0
## During a warp cinematic Tactical is locked; the maps stay open (Q4). A cinematic that
## left Tactical returns to it at its end (pre-merge fix: the player keeps their view).
var _cinematic: bool = false
## Station key while the controlled ship is stored (system-docking.md §9.3). Set from the owner event.
var docked_at: String = ""
var _cinematic_left_tactical: bool = false

func _ready() -> void:
	_event_bus = GameEventBus
	_event_bus.ship_spawned.connect(func(ship: Node) -> void:
		if _want_id != 0 and ship != active_ship and EntityRegistry.id_of(ship) == _want_id:
			client_set_controlled(_want_id))
	_event_bus.dock_state_changed.connect(func(_id: int, state: StringName, info: Dictionary) -> void:
		if not info.get("controlled", false):
			return
		docked_at = String(info.get("station_key", "")) if state == &"docked" else "")
	_event_bus.cinematic_active_changed.connect(func(active: bool) -> void:
		_cinematic = active
		if active and game_mode == "tactical":
			_cinematic_left_tactical = true
			request_mode("pilot")
		elif not active and _cinematic_left_tactical:
			_cinematic_left_tactical = false
			if game_mode == "pilot":
				request_mode("tactical"))


## Mode keys: Tab toggles Pilot ↔ Tactical, the galaxy-map key opens / closes the
## map (closing always returns to Pilot). Client-side UI input (core_spec rule 13).
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_mode"):
		if game_mode != "galaxy_map":
			request_mode("tactical" if game_mode == "pilot" else "pilot")
	elif event.is_action_pressed("toggle_galaxy_map"):
		request_mode("pilot" if game_mode == "galaxy_map" else "galaxy_map")


## Change the game mode. Other systems call this instead of emitting
## game_mode_changed themselves.
func request_mode(mode: String) -> void:
	if mode == game_mode or (mode == "tactical" and _cinematic):
		return
	var old_mode := game_mode
	game_mode = mode
	print("[PlayerState] Mode: %s → %s" % [old_mode, mode])
	if _event_bus:
		PerformanceMonitor.begin("FleetCommand.mode_switch")
		_event_bus.game_mode_changed.emit(old_mode, mode)
		PerformanceMonitor.end("FleetCommand.mode_switch")


# ─── Server → client ─────────────────────────────────────────────────────────

## The server names the controlled ship (0 = none).
func client_set_controlled(net_id: int) -> void:
	_want_id = net_id
	var ship := EntityRegistry.of(self).get_entity(net_id) as RigidBody3D if net_id != 0 else null
	if ship != null and not ship.is_inside_tree():
		ship = null   # replica not in the tree yet: ship_spawned resolves it
	if ship == active_ship:
		return
	if ship == null:
		clear_active_ship()
	else:
		set_active_ship(ship)


# ─── Ship reference ──────────────────────────────────────────────────────────

func set_active_ship(ship: RigidBody3D) -> void:
	active_ship = ship
	# A destroyed or lost ship must not stay referenced after it is freed.
	if ship:
		ship.tree_exiting.connect(func() -> void:
			if active_ship == ship:
				clear_active_ship(), CONNECT_ONE_SHOT)
	if _event_bus:
		_event_bus.player_ship_changed.emit(ship)
	print("[PlayerState] Active ship set: %s" % (ship.display_name if ship else "null"))


func get_active_ship() -> RigidBody3D:
	return active_ship if is_instance_valid(active_ship) else null


func clear_active_ship() -> void:
	active_ship = null
	if _event_bus:
		_event_bus.player_ship_changed.emit(null)
