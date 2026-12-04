# GameEventBus Signal Catalog
*Reference document for `docs/spec/system-game_event_bus/system-game_event_bus.md`*

**Status:** Hand-maintained. When a signal changes, update the bus spec, this file, and the
bus script (`core/GameEventBus.gd` and/or `gameplay/world/LocationEventBus.gd`) together.
The signal lines match the code; the trailing comments may be longer here.

---

## Signal Definitions

Scopes come from **Bus Scope** in
`system-game_event_bus.md`. Tags: `[I]` instance only, `[I+M]` instance with client mirror,
`[I+M owner]` mirrored to the owning client only, `[G]` global, `[G→I]` client request routed
to an instance.

Block A is `core/GameEventBus.gd`, block B is
`gameplay/world/LocationEventBus.gd`. Signals tagged `[I+M]` / `[I+M owner]` are declared in
**both** blocks with identical signatures. The *Removed* signals are gone from the code.

### Block A — `core/GameEventBus.gd` (global + client mirror)

```gdscript
# core/GameEventBus.gd
extends Node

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
signal ship_damaged(victim: Node, attacker: Node, amount: float)                  # [I+M] amount = shield absorbed + hull damage of one impact; also for shield-only hits (F5)
signal warp_state_changed(ship: Node, old_state: String, new_state: String)       # [I+M]
signal warp_interrupted(ship: Node, reason: String)                               # [I+M]
signal warp_charge_started(ship: Node, charge_time: float, jump: bool)            # [I+M] Q5; WarpDrive.begin_charge → fold charge visual
signal warp_forming_changed(ship: Node, forming: bool)                           # [I+M] pre-merge; LocationManager: forming up before a warp starts / ends → PilotHUD warp panel
signal group_path_changed(ship: Node, path: Array)                               # [I+M owner] F4; group leader's remaining waypoints (last = destination), empty = order ended → ShipPips path line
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
signal request_dock(station_key: String)                                               # [G→I] controlled ship + free escorts dock (autopilot)
signal request_undock(ship_ids: Array)                                                 # [G→I] empty = the sender's controlled ship
signal dock_state_changed(ship_id: int, state: StringName, info: Dictionary)           # [G owner] DockingService → owner (system-docking.md §8.3)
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
```

### Block B — `LocationEventBus` (one per instance, from P4)

```gdscript
# gameplay/world/LocationEventBus.gd
extends Node

# ─── Combat ────────────────────────────────────────────────────────────────────
signal projectile_hit(position: Vector3, normal: Vector3, surface_type: String)   # [I+M]
signal projectile_impact(position: Vector3, weapon_id: String, owner_id: int, target: Node) # [I]
signal missile_detonated(position: Vector3, explosion_id: String)                 # [I+M]
signal ship_destroyed(ship: Node, position: Vector3, faction: String)             # [I+M]
signal weapon_fired(ship: Node, weapon_id: String, position: Vector3)             # [I+M]
signal hardpoint_state_changed(ship: Node, hardpoint_id: String, new_state: String) # [I+M]
signal hardpoint_destroyed(ship: Node, hardpoint_id: String)                      # [I+M]
signal shield_hit(ship: Node3D, hit_position_local: Vector3)                      # [I+M]
signal effect_requested(effect_id: String, position: Vector3, params: Dictionary) # [I+M]
signal explosion_triggered(position: Vector3, radius: float, intensity: float)    # [I+M]

# ─── Requests ──────────────────────────────────────────────────────────────────
signal request_spawn_dumb(position: Vector3, velocity: Vector3, lifetime: float,
                          weapon_id: String, owner_id: int)                       # [I]
signal request_fire_hitscan(origin: Vector3, direction: Vector3, range_val: float,
                            weapon_id: String, owner_id: int, hardpoint_id: String) # [I]
signal hitscan_resolved(origin: Vector3, end: Vector3, hit: bool,
                        weapon_id: String, owner_id: int, hardpoint_id: String)   # [I]
signal request_spawn_guided(position: Vector3, velocity: Vector3,
                            guidance_mode: String, weapon_data: Dictionary,
                            owner_id: int)                                        # [I]

# ─── Ship State ────────────────────────────────────────────────────────────────
signal ship_spawned(ship: Node)                                                   # [I+M]
signal shield_depleted(ship: Node)                                                # [I+M]
signal hull_critical(ship: Node, percent: float)                                  # [I+M]
signal ship_damaged(victim: Node, attacker: Node, amount: float)                  # [I+M] amount = shield absorbed + hull damage of one impact; also for shield-only hits (F5)

# ─── AI ────────────────────────────────────────────────────────────────────────
signal ai_state_changed(ship_id: int, old_state: String, new_state: String)       # [I]
signal ai_target_acquired(ship_id: int, target_id: int)                           # [I]
signal ai_target_lost(ship_id: int)                                               # [I]

# ─── Tactical orders (emitted here by RequestRouter after the ownership check, P5) ─
signal request_tactical_move(ship_ids: Array, destination: Vector3, queue_mode: String)
signal request_tactical_attack(ship_ids: Array, target_id: int, queue_mode: String)
signal request_tactical_mine(ship_ids: Array, asteroid_id: int, queue_mode: String)
signal request_tactical_dock(ship_ids: Array, station_key: String)
signal request_tactical_stop(ship_ids: Array)
signal ship_stance_changed(ship_id: int, stance: int)                             # [I] P5; owner's StanceController → AIController

# ─── Formation ─────────────────────────────────────────────────────────────────
signal request_formation_destination(ship_id: int, destination: Vector3, facing: Vector3)  # [I] P5; server FormationController (facing = leader heading, F3; ZERO = hold heading near the slot); WarpFormUp (facing = travel heading, pre-merge); heard by AIPilot
signal navigation_order_completed(ship_id: int)                                   # [I] P5; heard by the server fleet layer
signal request_group_move(group_id: int, ship_ids: Array, offsets: Array, speed: float)  # [I] F4; server GroupMove after request_tactical_move: ship_ids[0] = leader, offsets = slot offsets (leader frame), speed = leader limit; heard by AIPilot
signal group_path_changed(ship: Node, path: Array)                               # [I+M owner] F4; group leader AIPilot

# ─── Warp drive ────────────────────────────────────────────────────────────────
signal warp_state_changed(ship: Node, old_state: String, new_state: String)       # [I+M]
signal warp_interrupted(ship: Node, reason: String)                               # [I+M]
signal warp_charge_started(ship: Node, charge_time: float, jump: bool)            # [I+M] Q5
signal warp_forming_changed(ship: Node, forming: bool)                           # [I+M] pre-merge

# ─── Location ──────────────────────────────────────────────────────────────────
signal location_boundary_warning(ship: Node, distance_outside: float)             # [I+M owner]

# ─── Station / docking (system-docking.md §8.2) ────────────────────────────────
signal dock_requested(peer_id: int, ship_ids: Array, station_key: String)         # [I] RequestRouter → DockingService
signal undock_requested(peer_id: int, ship_ids: Array)                            # [I] RequestRouter → DockingService
signal request_dock_goal(ship_id: int, goal: Dictionary)                          # [I] DockingService → AIPilot ({} = no goal)
signal peer_ships_removed(peer_id: int)                                           # [I] Session (end of disconnect grace) → DockingService
signal loadout_changed(ship: Node, slot_id: String, item_id: String)              # [I+M owner]
```

Integer entity IDs (`owner_id`, `ship_id`, `target_id`, `asteroid_id`, `station_id`,
`ship_ids`) carry `net_id` values.

### Removed

| Signal | Removed in | Reason |
|---|---|---|
| `beam_fired` | P4 | N-06: no emitter, no listener |
| `projectile_spawned` | P4 | N-06; fire events (`request_spawn_*`, `hitscan_resolved`) replace it |
| `power_depleted` | P4 | N-06 |
| `star_exclusion_entered` | P4 | N-06; duplicate |
| `system_transition_started` | P4 | N-06 |
| `chunk_loaded`, `chunk_unloaded` | P3 | No chunk streaming (D2) |
| `origin_shifted` | P3 | No origin shifting (D2) |
| `system_loaded`, `system_unloaded` | P3 | Replaced by `shown_location_changed` |
| `system_transition_complete` | P3 | Replaced by `shown_location_changed` |
| `exclusion_zone_entered`, `exclusion_zone_exited` | P3 | Stars are backdrop only |
| `warp_destination_plotted` | P3 | Replaced by `request_warp` |
| `ship_hull_changed`, `ship_shield_changed`, `ship_power_changed` | R1a | A-2: emitted every frame, no listener (HUD polls, N-10) |

---

## Stance Enum Values

| Value | Name | Description |
|---|---|---|
| `0` | `HOLD_FIRE` | Ship never engages (B-1) |
| `1` | `DEFENSIVE` | Ship engages only an attacker of its group or of the player ship (escort fan-out) |
| `2` | `AGGRESSIVE` | Ship engages enemies within detection range, also en route and in formation |
| `-1` | *(clear)* | Clear per-ship stance (used when joining escort queue) |

## Warp State Values

| State | Description |
|---|---|
| `"IDLE"` | No warp activity |
| `"CHARGING"` | Charging after an accepted `request_warp`; interruptible |
| `"IN_TRANSIT"` | Ship has left the source instance; warp effect plays on the owner's client. In-system (Q4): a `WarpTransit` (flip-and-burn legs) gives its map position, shared with every peer through `warp_transit_changed` |

See `system-locations/system-warp_transition.md §3`.

## AI State Values

| State | Description |
|---|---|
| `"IDLE"` | No target, no orders |
| `"PURSUE"` | Moving toward detected target |
| `"ENGAGE"` | Within weapon range, attacking |
| `"FLEE"` | Retreating |
| `"REGROUP"` | Returning to formation |
| `"SEARCH"` | Looking for lost target |
| `"ORBIT"` | Orbiting a point |
| `"TACTICAL_ATTACK"` | Executing a tactical attack order |

## Hardpoint State Values

| State | Description |
|---|---|
| `"nominal"` | Full performance |
| `"damaged"` | Reduced performance |
| `"critical"` | Severely degraded |
| `"destroyed"` | Non-functional |

## Surface Type Values

| Value | Description |
|---|---|
| `"hull"` | Projectile hit ship hull |
| `"shield"` | Projectile hit active shield |
