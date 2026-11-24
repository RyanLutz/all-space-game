extends Node

## Authoritative source for the player's persistent identity and loadout.
## Camera, input, and UI listen to player_ship_changed — no hardcoded ship references.
## On new game: call new_game(orchestrator_config). On load: call load_save() (future).
## GameOrchestrator reads ship_class/variant/faction/loadout from here at spawn time.

# ─── Active ship ─────────────────────────────────────────────────────────────
var active_ship: RigidBody3D = null

# ─── Player identity (persisted in save file) ────────────────────────────────
var ship_class: String = ""
var ship_variant: String = ""
var faction: String = ""

## Equipped weapon loadout. Schema mirrors ShipDefinition.default_loadout:
##   { "weapons": { hardpoint_id: weapon_id, ... },
##     "fire_groups": { hardpoint_id: [group_int, ...], ... } }
## Empty dict means "not yet initialized" — ShipFactory falls back to default_loadout.
var loadout: Dictionary = {}

# ─── Game mode (client; the one owner — audit N-13) ──────────────────────────
## "pilot" | "tactical" | "galaxy_map". Only this node emits game_mode_changed.
## InputManager, GameCamera, ModeSwitch and the HUDs listen only.
var game_mode: String = "pilot"

var _event_bus: Node

func _ready() -> void:
	_event_bus = GameEventBus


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
	if mode == game_mode:
		return
	var old_mode := game_mode
	game_mode = mode
	print("[PlayerState] Mode: %s → %s" % [old_mode, mode])
	if _event_bus:
		_event_bus.game_mode_changed.emit(old_mode, mode)


# ─── Initialization ──────────────────────────────────────────────────────────

## Called by GameOrchestrator on first boot (no save file present).
## config is the orchestrator block from world_config.tres.
func new_game(config: Dictionary) -> void:
	ship_class   = config.get("player_ship_class",   "axum-fighter-1")
	ship_variant = config.get("player_ship_variant", "axum_fighter_patrol")
	faction      = config.get("player_faction",      "militia")
	loadout      = config.get("player_starting_loadout", {}).duplicate(true)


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
	return active_ship


func clear_active_ship() -> void:
	active_ship = null
	if _event_bus:
		_event_bus.player_ship_changed.emit(null)
