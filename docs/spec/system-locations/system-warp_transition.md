# Warp Transition
*Tier 2 — System Spec. Status: written 2026-11-24 (revision P1). Implemented in P3 (single
player); remote players in P6. Source: `docs/plan/revision_plan.md` §5.*

Supersedes `system-solar_system.md §6.6` (in-system warp as a speed mode) and the
`GameOrchestrator` exit / fly-in cinematic.

---

## 1. Overview

A warp transition moves one ship from one location instance to another. The warp effect on
the owner's client hides the instance swap and the load. There are two kinds:

| Kind | Destination | Selected on |
|---|---|---|
| In-system warp | Any other location in the current system | System map |
| Interstellar jump | The arrival location of a reachable system (existing `warp_range` rule) | Galaxy map |

Both kinds use the same server flow. Only the destination and the travel time differ.

---

## 2. Flow

```
Client                              Server (LocationManager)                Instance A / B
──────                              ───────────────────────                 ──────────────
select location
emit request_warp(id) ───────────▶  validate (§4)
                                    ├─ reject → warp_request_rejected ────▶ client HUD
                                    └─ accept → WarpDrive CHARGING ───────▶ A: warp_state_changed
                                    charge_time elapses (interruptible)
                                    capture ShipTransferRecord, free ship in A
warp_transition_started ◀────────── WarpDrive IN_TRANSIT; start travel timer
play tunnel, lock input             activate B if DORMANT / SLEEPING
                                    travel_time elapses
                                    spawn ship in B at entry point ────────▶ B: ship_spawned
InstanceRelay swaps A → B           WarpDrive IDLE
shown_location_changed(B)
arrival effect, unlock input        if A has no players → A SLEEPING
```

1. The player selects a location on the system map (or a system on the galaxy map; the client
   converts it to that system's arrival location id).
2. The client emits `request_warp(location_id)`. Before P5 this is a bus signal; from P5 it is a
   reliable RPC to the server. The server knows the sender peer.
3. The server validates (§4). On failure it sends `warp_request_rejected(reason)` to that client.
4. The ship's `WarpDrive` enters `CHARGING` for `charge_time`. The existing charge, power-drain
   and interrupt logic is kept. An interrupt returns the drive to `IDLE` and emits
   `warp_interrupted`.
5. On charge complete, the server captures a `ShipTransferRecord` (§5), frees the ship in
   instance A, sets the drive state `IN_TRANSIT`, and sends `warp_transition_started` to the
   owner's client.
6. The server activates instance B if needed (`system-locations.md §5.4`). The travel time
   covers this work.
7. When `travel_time` elapses, the server spawns the ship in B at an entry point (§5), with the
   same `net_id`, hull, shield, power, heat and loadout. The drive returns to `IDLE`.
8. The client's `InstanceRelay` swaps to B and emits `shown_location_changed(B)`. The camera
   snaps to the ship. The arrival effect plays. Input unlocks.
9. If A has no players left, A goes to `SLEEPING`.

The existing galaxy-map camera transition (`feature_spec-pilot_galaxy_transition.md`) stays as
a client visual before step 2 of an interstellar jump.

---

## 3. WarpDrive States (amended)

```
IDLE ──accepted request──▶ CHARGING ──charged──▶ IN_TRANSIT ──spawned in B──▶ IDLE
                              │
                              └──interrupt──▶ IDLE
```

| State | Meaning |
|---|---|
| `IDLE` | No warp activity |
| `CHARGING` | Charging after an accepted request. Weapons stay enabled. Interruptible |
| `IN_TRANSIT` | Ship is in no instance. Only its `ShipTransferRecord` exists |

Removed: `READY`, `ACTIVE`, `DECELERATING`, plotted / manual modes, boosted thrust, damping
override, `max_warp_speed`, `exclusion_margin`, `min_distance`, `arrival_distance`, and
`hold_energy_rate`. There is no high-speed travel inside a location.

**Interrupts while `CHARGING`:** damage above `interrupt_damage` in one hit (`"damage"`); the
player cancels (`"input"`: `request_warp(&"")`, an empty id, cancels the requester's charge — P3); power cannot pay `charge_energy_rate` (`"power"`). The
`"exclusion"` reason is removed (no star in any location).

---

## 4. Validation

The server rejects a request when any check fails. `reason` strings in brackets.

| Check | Reason |
|---|---|
| The sender owns the ship and the ship is in an instance | `"not_owner"` |
| The drive is `IDLE` | `"busy"` |
| The ship has not taken or dealt damage in the last `combat_lock_sec` | `"combat"` |
| `location_id` exists | `"unknown_location"` |
| `location_id` is not the current location | `"same_location"` |
| In-system: same `system_id`. Jump: target is an `arrival` location of a system within `warp_range` of the ship's current system (P6: the ship's system, not the host's shown system) | `"out_of_range"` |
| The target instance can accept one more ship (budget, §7 of the locations spec) | `"full"` |

---

## 5. Transfer Details

**`ShipTransferRecord`** (internal to `LocationManager`, a `Dictionary` in P3, not a `.tres`): `net_id`, owner peer,
class id, variant id, faction, hull, shield, power, heat per weapon, loadout, AI profile id,
stance, escort membership. `ShipFactory` rebuilds the ship from it in B
(`spawn_ship(..., parent, net_id)` registers the rebuilt ship under the same `net_id`).
Escort membership and per-ship stance live in `EscortQueue` / `StanceController`, keyed by
`net_id`, so they carry over without being copied. P3 copies hull, shield, power and per-hardpoint
heat; loadout is the player loadout (`PlayerState.loadout`) for the player ship and the class
default for AI ships. While a player ship is `IN_TRANSIT`, `PlayerState.active_ship` is null.

**Entry point choice:** the entry point whose map bearing best matches the direction from A's
`system_position` to B's, so the ship arrives from the side it left toward. The ship spawns at
the entry position plus a random offset within `entry_scatter`, at rest, facing `heading_deg`.
If another body is within `entry_clearance`, the next offset is tried.

**Escort ships (Q1 — decided, user approved 2026-11-24):** `LocationManager` keeps the latest
`escort_queue_changed` list. Ships in the owner's escort queue within
`escort_warp_radius` of the owner at charge completion warp with it, with the same travel time,
and spawn in formation around the owner's entry point (each keeps its offset from the owner at
charge completion, rotated to the arrival heading). Other fleet ships stay.

---

## 6. Travel Time (N-03)

In-system:

```
travel_time = clamp(min_travel_sec + map_distance × sec_per_map_unit, min_travel_sec, max_travel_sec)
```

`map_distance` is the distance between the two `system_position` values. Defaults:
`min_travel_sec` 5, `max_travel_sec` 30 (N-03: scaled with distance, capped).

Interstellar jump: `jump_travel_sec` scaled the same way by galaxy distance over `warp_range`,
inside `[jump_min_sec, jump_max_sec]`.

**Combat lock (P3):** `LocationManager` records the time of every `ship_damaged` for the victim
and the attacker. A request fails with `"combat"` when that time is within `combat_lock_sec`.

All values live in a `WarpConfig` resource referenced from `data/world_config.tres` (replaces
the warp keys in the `solar_system` dictionary): `charge_time`, `charge_energy_rate`,
`interrupt_damage`, `combat_lock_sec`, `min_travel_sec`, `max_travel_sec`, `sec_per_map_unit`,
`jump_min_sec`, `jump_max_sec`, `entry_scatter`, `entry_clearance`, `escort_warp_radius`.
Per-ship `warp` stats (`charge_time`, `charge_energy_rate`, `interrupt_damage`) override the
`WarpConfig` values for that ship. Defaults: `charge_time` 2.5, `charge_energy_rate` 15,
`interrupt_damage` 20, `combat_lock_sec` 5, `sec_per_map_unit` 0.001, `jump_min_sec` 8,
`jump_max_sec` 30, `entry_scatter` 300, `entry_clearance` 150, `escort_warp_radius` 3000.

---

## 7. Signals

| Signal | Args | Scope | Emitted By | Listened By |
|---|---|---|---|---|
| `request_warp` | `location_id: StringName` | G→I | SystemMap, galaxy-map flow | LocationManager |
| `warp_request_rejected` | `reason: String` | G | LocationManager → requester | HUD |
| `warp_state_changed` | `ship, old_state, new_state` | I+M | WarpDrive | HUD, effects |
| `warp_interrupted` | `ship, reason` | I+M | WarpDrive | HUD, effects |
| `warp_transition_started` | `to_location_id: StringName, travel_time: float` | G | LocationManager → owner | Warp effect, InputManager, HUD, StarField |
| `shown_location_changed` | `location_id: StringName` | G | InstanceRelay | HUD, Radar, GameCamera, StarField, Backdrop, EffectsService |
| `cinematic_active_changed` | `active: bool` | G | Warp effect controller (client) | InputManager |
| `warp_destination_selected` | `system_id: StringName` | G | Galaxy map (second click on the selected, reachable star) | SystemMap UI → `request_warp(&"<system_id>/arrival")` |

Deleted in P3: `warp_destination_plotted`, `system_transition_complete`, `system_loaded`,
`system_unloaded`.

---

## 8. Performance Instrumentation

| Metric | Trigger |
|---|---|
| `LocationManager.warp_transfer` | Wraps capture + free in A, and spawn in B (two separate begin/end pairs) |
| `LocationManager.activate` | Activation of B, when needed (see locations spec) |

---

## 9. Files

```
gameplay/world/WarpDrive.gd             states reduced (§3) (P3)
gameplay/world/LocationManager.gd       warp transfer, validation (P3)
core/resources/WarpConfig.gd            new (P3)
gameplay/effects/WarpEffect.gd          client tunnel + arrival effect (P3; built in code, no .tscn)
ui/tactical/WarpPlotMenu.gd             deleted (P3): plotted warp removed
gameplay/world/GameOrchestrator.gd      _execute_transition removed (P3)
```

---

## 10. Success Criteria

- [ ] Warp between 3 locations in one system works; hull, shield, power and loadout carry over.
- [ ] A jump to a second system lands at its arrival location.
- [ ] Travel time follows §6 and never exceeds the cap.
- [ ] Damage above `interrupt_damage` during `CHARGING` cancels the warp.
- [ ] The ship never exists in two instances at once; `net_id` is unchanged after transfer.
- [ ] The source instance sleeps when its last player leaves.
- [ ] No position teleport inside an instance; no `ACTIVE` / `DECELERATING` code remains.
