extends Node

## Global bus (core_spec.md §5.1): session, UI, mode, maps, local player, G→I
## requests, and the client mirror of the shown instance (InstanceRelay).
## Instance signals live on LocationEventBus. Block A of SIGNAL_CATALOG.md.

# ─── Client mirror of the shown instance (re-emitted by InstanceRelay) ────────
signal projectile_hit(position: Vector3, normal: Vector3, surface_type: String)   # [I+M]
signal missile_detonated(position: Vector3, explosion_id: String)                 # [I+M]
signal ship_destroyed(ship: Node, position: Vector3, faction: String)             # [I+M]
signal weapon_fired(ship: Node, weapon_id: String, position: Vector3)             # [I+M]
signal hardpoint_state_changed(ship: Node, hardpoint_id: String, new_state: String) # [I+M]
signal hardpoint_destroyed(ship: Node, hardpoint_id: String)                      # [I+M]
signal shield_hit(ship: Node3D, hit_position_local: Vector3)                      # [I+M]
signal effect_requested(effect_id: String, position: Vector3, params: Dictionary) # [I+M]
signal ship_spawned(ship: Node)                                                   # [I+M]
signal shield_depleted(ship: Node)                                                # [I+M]
signal hull_critical(ship: Node, percent: float)                                  # [I+M]
signal explosion_triggered(position: Vector3, radius: float, intensity: float)    # [I+M]
signal ship_damaged(victim: Node, attacker: Node, amount: float)                  # [I+M]
signal warp_state_changed(ship: Node, old_state: String, new_state: String)       # [I+M]
signal warp_interrupted(ship: Node, reason: String)                               # [I+M]
signal warp_charge_started(ship: Node, charge_time: float, jump: bool)            # [I+M] Q5
signal warp_forming_changed(ship: Node, forming: bool)                           # [I+M] pre-merge; forming up before a warp
signal group_path_changed(ship: Node, path: Array)                               # [I+M owner] F4; own group leader's path → ShipPips
signal loadout_changed(ship: Node, slot_id: String, item_id: String)              # [I+M owner]
signal location_boundary_warning(ship: Node, distance_outside: float)             # [I+M owner]

# ─── Game Mode / Maps ──────────────────────────────────────────────────────────
signal game_mode_changed(old_mode: String, new_mode: String)                      # [G]
signal galactic_map_toggled(open: bool)                                           # [G]
signal warp_destination_selected(system_id: StringName)                           # [G]
signal system_map_toggled(open: bool)                                             # [G]

# ─── Warp transition (local player) ───────────────────────────────────────────
signal request_warp(location_id: StringName)                                      # [G→I]
signal warp_request_rejected(reason: String)                                      # [G]
signal warp_transition_started(to_location_id: StringName, travel_time: float)    # [G]
signal shown_location_changed(location_id: StringName)                            # [G]
signal cinematic_active_changed(active: bool)                                     # [G]
signal request_warp_retarget(location_id: StringName)                             # [G→I] Q4; owner changes an in-system transit's destination
signal warp_transit_changed(transit: Dictionary)                                  # [G all] Q4; server → every peer on transit start / retarget (WarpTransit.to_dict)
signal warp_transit_ended(net_id: int)                                            # [G all] Q4; server → every peer when the transit arrives

# ─── Tactical requests (client → server, routed by RequestRouter) ─────────────
signal request_tactical_move(ship_ids: Array, destination: Vector3, queue_mode: String) # [G→I]
signal request_tactical_attack(ship_ids: Array, target_id: int, queue_mode: String)    # [G→I]
signal request_tactical_mine(ship_ids: Array, asteroid_id: int, queue_mode: String)    # [G→I]
signal request_tactical_dock(ship_ids: Array, station_key: String)                     # [G→I]
signal request_tactical_stop(ship_ids: Array)                                          # [G→I]

# ─── Docking (system-docking.md §8) ────────────────────────────────────────────
signal request_dock(station_key: String)                                          # [G→I] controlled ship + escorts dock (autopilot)
signal request_undock(ship_ids: Array)                                            # [G→I] empty = the sender's controlled ship
signal dock_state_changed(ship_id: int, state: StringName, info: Dictionary)      # [G owner] server DockingService → owner of the ship
signal request_tactical_set_stance(ship_id: int, stance: int)                          # [G→I]
signal request_tactical_set_escort_stance(stance: int)                                 # [G→I]
signal request_tactical_add_to_escort(ship_id: int)                                    # [G→I]
signal request_tactical_remove_from_escort(ship_id: int)                               # [G→I]

# ─── Tactical UI (client) ──────────────────────────────────────────────────────
signal tactical_selection_changed(ship_ids: Array)                                # [G]
signal context_menu_requested(ship_id: int, screen_pos: Vector2)                  # [G] screen-space
signal tactical_drag_box_changed(rect: Rect2, ship_ids: Array, additive: bool) # [G] Q6; screen-space; empty rect = drag ended

# ─── Player / Session ──────────────────────────────────────────────────────────
signal player_ship_changed(ship: Node)                                            # [G]
signal escort_queue_changed(ship_ids: Array)                                      # [G owner] P5; server PlayerRecord → owner
signal escort_stance_changed(stance: int)                                         # [G owner] P5; server PlayerRecord → owner
signal session_started(is_server: bool)                                           # [G] P5
signal session_ended(reason: String)                                              # [G] P5
signal peer_joined(peer_id: int)                                                  # [G] P6
signal peer_left(peer_id: int)                                                    # [G] P6

# ─── Server-only (P5) ──────────────────────────────────────────────────────────
signal instance_bus_ready(bus: Node)                                              # [G server] each LocationEventBus
signal warp_requested(peer_id: int, ship: Node, location_id: StringName)          # [G server] RequestRouter → LocationManager
signal warp_retarget_requested(peer_id: int, location_id: StringName)             # [G server] Q4; RequestRouter → LocationManager

# ─── Debug ─────────────────────────────────────────────────────────────────────
signal debug_toggled(visible: bool)                                               # [G]
