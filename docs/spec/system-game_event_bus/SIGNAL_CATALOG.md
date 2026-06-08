# GameEventBus Signal Catalog
*Reference document — generated from `docs/spec/system-game_event_bus/system-game_event_bus.md`*

**Status:** This file is auto-generated from the tier 2 spec. Do not edit directly — update the spec instead.

---

## Signal Definitions

Copy this block verbatim into `core/GameEventBus.gd`. Signals are grouped by category for readability.

```gdscript
# core/GameEventBus.gd
extends Node

# ─── Combat ────────────────────────────────────────────────────────────────────
signal projectile_hit(position: Vector3, normal: Vector3, surface_type: String)
signal missile_detonated(position: Vector3, explosion_id: String)
signal beam_fired(origin: Vector3, end: Vector3, weapon_id: String)
signal projectile_impact(position: Vector3, weapon_id: String, owner_id: int, target: Node)
signal ship_destroyed(ship: Node, position: Vector3, faction: String)
signal weapon_fired(ship: Node, weapon_id: String, position: Vector3)
signal hardpoint_state_changed(ship: Node, hardpoint_id: String, new_state: String)
signal hardpoint_destroyed(ship: Node, hardpoint_id: String)
signal shield_hit(ship: Node3D, hit_position_local: Vector3)
signal projectile_spawned(position: Vector3, velocity: Vector3,
                          weapon_data: Dictionary)

# ─── Effects ─────────────────────────────────────────────────────────────────
signal effect_requested(effect_id: String, position: Vector3, params: Dictionary)

# ─── Requests ──────────────────────────────────────────────────────────────────
signal request_spawn_dumb(position: Vector3, velocity: Vector3, lifetime: float,
                          weapon_id: String, owner_id: int)
signal request_fire_hitscan(origin: Vector3, direction: Vector3, range_val: float,
                            weapon_id: String, owner_id: int, hardpoint_id: String)
signal hitscan_resolved(origin: Vector3, end: Vector3, hit: bool,
                        weapon_id: String, owner_id: int, hardpoint_id: String)
signal request_spawn_guided(position: Vector3, velocity: Vector3,
                            guidance_mode: String, weapon_data: Dictionary,
                            owner_id: int)

# ─── Ship State ─────────────────────────────────────────────────────────────────
signal ship_spawned(ship: Node)
signal shield_depleted(ship: Node)
signal hull_critical(ship: Node, percent: float)
signal power_depleted(ship: Node)

# ─── AI ────────────────────────────────────────────────────────────────────────
signal ai_state_changed(ship_id: int, old_state: String, new_state: String)
signal ai_target_acquired(ship_id: int, target_id: int)
signal ai_target_lost(ship_id: int)

# ─── World ─────────────────────────────────────────────────────────────────────
signal chunk_loaded(chunk_coords: Vector2i)
signal chunk_unloaded(chunk_coords: Vector2i)
signal explosion_triggered(position: Vector3, radius: float, intensity: float)
signal star_exclusion_entered(star_id: int, ship_id: int)

# ─── Game Mode ─────────────────────────────────────────────────────────────────
signal game_mode_changed(old_mode: String, new_mode: String)

# ─── Galactic Map ────────────────────────────────────────────────────────────
signal galactic_map_toggled(open: bool)
signal warp_destination_selected(system_id: StringName)

# ─── Tactical Orders ───────────────────────────────────────────────────────────
signal request_tactical_move(ship_ids: Array, destination: Vector3, queue_mode: String)
signal request_tactical_attack(ship_ids: Array, target_id: int, queue_mode: String)
signal request_tactical_mine(ship_ids: Array, asteroid_id: int, queue_mode: String)
signal request_tactical_dock(ship_ids: Array, station_id: int)
signal request_tactical_stop(ship_ids: Array)
signal request_tactical_set_stance(ship_id: int, stance: int)
signal request_tactical_set_escort_stance(stance: int)
signal request_tactical_add_to_escort(ship_id: int)
signal request_tactical_remove_from_escort(ship_id: int)
signal tactical_selection_changed(ship_ids: Array)
signal context_menu_requested(ship_id: int, screen_pos: Vector2)

# ─── Escort & Formation ───────────────────────────────────────────────────────
signal escort_queue_changed(ship_ids: Array)
signal escort_stance_changed(stance: int)
signal request_formation_destination(ship_id: int, destination: Vector3)
signal navigation_order_completed(ship_id: int)

# ─── Damage ───────────────────────────────────────────────────────────────────
signal ship_damaged(victim: Node, attacker: Node, amount: float)

# ─── Station ───────────────────────────────────────────────────────────────────
signal dock_requested(ship: Node, station: Node)
signal dock_complete(ship: Node, station: Node)
signal undock_requested(ship: Node)
signal loadout_changed(ship: Node, slot_id: String, item_id: String)

# ─── Player State ──────────────────────────────────────────────────────────────
signal player_ship_changed(ship: Node)

# ─── Solar System ──────────────────────────────────────────────────────────────
signal system_loaded(system_id: String)
signal system_unloaded(system_id: String)
signal origin_shifted(offset: Vector3)
signal exclusion_zone_entered(ship: Node, star_index: int)
signal exclusion_zone_exited(ship: Node, star_index: int)

# ─── Warp ───────────────────────────────────────────────────────────────────────
signal warp_state_changed(ship: Node, old_state: String, new_state: String)
signal warp_interrupted(ship: Node, reason: String)
signal warp_destination_plotted(destination: Vector3)

# ─── Cinematics ────────────────────────────────────────────────────────────────
signal cinematic_active_changed(active: bool)
signal system_transition_started(destination_id: String)
signal system_transition_complete(system_id: String)

# ─── Debug ─────────────────────────────────────────────────────────────────────
signal debug_toggled(visible: bool)
```

---

## Stance Enum Values

| Value | Name | Description |
|---|---|---|
| `0` | `HOLD_FIRE` | Ship does not initiate combat |
| `1` | `DEFENSIVE` | Ship does not seek combat; defensive fan-out on queue member damage |
| `2` | `AGGRESSIVE` | Ship engages enemies within detection range |
| `-1` | *(clear)* | Clear per-ship stance (used when joining escort queue) |

## Warp State Values

| State | Description |
|---|---|
| `"IDLE"` | No warp activity |
| `"CHARGING"` | Spooling up; player holding warp input |
| `"READY"` | Plotted destination, awaiting engage input |
| `"ACTIVE"` | Warp active; boosted thrust, near-zero damping |
| `"DECELERATING"` | Braking to a stop after warp ends |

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
