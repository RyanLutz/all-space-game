# Warp Transition
*Tier 2 — System Spec. Status: written 2026-11-24 (revision P1). Implemented in P3 (single
player); remote players in P6. Q4 (2026-11-26): in-system flip-and-burn transit, retarget, streak
view, transit markers (§2.1–§2.3, §4.1, §6). Q5 (2026-11-26): interstellar fold transition (§2.4, §6).
Source: `docs/plan/revision_plan.md` §5, `docs/plan/pre_merge_polish.md` §3, §4.*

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

Both kinds use the same charge and transfer (§2, §5). An in-system warp travels as a
flip-and-burn transit with a map position (§2.1); an interstellar jump is a **fold** (§2.4): a
charge whose length depends on the galaxy distance, a white flash, a fixed dark pause, and an
arrival ring. The jump has no map position and no transit.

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
warp_transition_started (jump) or   WarpDrive IN_TRANSIT; start travel timer
warp_transit_changed (in-system) ◀─ (jump) or WarpTransit (in-system)
flash + dark (jump), lock input     activate B if DORMANT / SLEEPING
                                    travel_time elapses
                                    spawn ship in B at entry point ────────▶ B: ship_spawned
InstanceRelay swaps A → B           WarpDrive IDLE
shown_location_changed(B)
arrival ring (jump), unlock input   if A has no players → A SLEEPING
```

1. The player selects a location on the system map (or a system on the galaxy map; the client
   converts it to that system's arrival location id).
2. The client emits `request_warp(location_id)`. Before P5 this is a bus signal; from P5 it is a
   reliable RPC to the server. The server knows the sender peer.
3. The server validates (§4). On failure it sends `warp_request_rejected(reason)` to that client.
4. The ship's `WarpDrive` enters `CHARGING`: in-system for the ship's `charge_time`, a jump for
   the distance-scaled jump charge (§6). It emits `warp_charge_started(ship, charge_time, jump)`
   (I+M) for the charge visual. The existing charge, power-drain and interrupt logic is kept for
   both. An interrupt returns the drive to `IDLE` and emits `warp_interrupted`.
   At the same time the fleet **forms up** (§2.5, pre-merge fix): the coming escorts fly to warp
   formation slots and every ship turns to the travel heading. The drive holds at full charge
   until the fleet is formed up or `form_up_timeout_sec` has elapsed.
5. On charge complete, the server captures a `ShipTransferRecord` (§5), frees the ship in
   instance A, sets the drive state `IN_TRANSIT`, and sends `warp_transition_started` to the
   owner's client for a jump only; an in-system warp sends `warp_transit_changed` to every peer
   instead (§2.1, C-15).
6. The server activates instance B if needed (`system-locations.md §5.4`). The travel time
   covers this work.
   The owner's `PlayerRecord.bus` is set to null (the player is in no instance; A can sleep, and
   a return to A re-enters A). In-system warps continue in §2.1.
7. When the jump pause (`jump_flash_sec + jump_dark_sec`, §6) elapses or the transit arrives
   (in-system, §2.1), the server spawns
   the ship in B at an entry point (§5), with the same `net_id`, hull, shield, power, heat and
   loadout. The drive returns to `IDLE`.
8. The client's `LocationManager` shows B (root world, metas, `InstanceRelay` swap) and emits
   `shown_location_changed(B)`. The camera
   snaps to the ship. The arrival effect plays. Input unlocks.
9. If A has no players left, A goes to `SLEEPING`.

### 2.1 In-system transit (Q4)

The server owns a `WarpTransit` (`gameplay/world/WarpTransit.gd`) per owner peer, from step 5 to
arrival: lead `net_id`, owner peer, `system_id`, location left, destination, the stand-in list
(class, variant, faction, formation offset per warping ship, lead first) and a list of **legs**.
Kinematics are deterministic on the system map (units: system-map units, seconds since start):

| Leg | Start speed | Motion |
|---|---|---|
| burn | 0 | accelerate at `a = 4 d / T²` for `T / 2`, flip, decelerate at `a` for `T / 2` (T from §6) |
| brake | v (current) | decelerate at the burn's `a` to a stop (`v / a` seconds) |

**Retarget** (§4.1) at time t: if the current leg is a burn, it is cut at t and a brake leg starts
from the current position and speed (before the flip the fleet turns and brakes; after the flip it
is already braking and stops at the old destination). If the current leg is a brake, it is kept.
Then a new burn from the stop point to the new destination. Position and speed never jump.
Choosing the location left is the same rule (going back).

The server sends `warp_transit_changed(transit)` (`WarpTransit.to_dict()`, with `elapsed`) to
**every** peer on start and on each retarget — no per-frame traffic; each machine samples the
state on its own clock. Arrival: when `now ≥ end_time`, the server removes the transit, sends
`warp_transit_ended(net_id)` to every peer, and spawns the fleet in the destination (§5) on the
entry point opposite the last leg's direction. A transit's destination instance is not freed by
the sleep timeout while the transit is under way.

### 2.2 Streak view (client, owner)

`WarpEffect` (controller, CanvasLayer `UITokens.WARP_CANVAS_LAYER` 6: above HUD and TacticalUI,
below the map window 7) starts `WarpStreakView` when `warp_transit_changed` names the local peer
as owner. The view is a SubViewport with its own World3D: visual-only stand-ins of the warping
ships (`ShipFactory.build_visual`: hull parts and faction colours, no body or weapons) and a
MultiMesh of bright streaks. No location content is in it (no other ships or asteroids). It has
the system backdrop (user decision 2026-11-28) and the sky bodies of both ends (user decision
2026-11-29):
- **Stars:** a `GalaxyContainer` of its own in `PILOT_LOCK`, bound to the view camera, so the
  galaxy stars look as they do in Pilot mode.
- **Nebula:** the `nebula` layer of the departure location's kind (`LocationBackdrop.build_nebula`,
  same system seed, so the same nebula as in every location of the system). It follows the view
  camera (parallax 0), scaled into the view camera's far plane.
- **Star light:** `LocationBackdrop.star_lights` at the fleet's sampled map position (backdrop
  `center` = −map position, the departure location's `stars`), updated every `light_update_sec`.
  The light direction changes as the fleet flies past the star. Ambient (`view_ambient_*`) stays.
- **Sky bodies (approach, 2026-11-29):** the sky bodies (planets and moons, system-locations.md
  §4.5) and the `star_body` layer of the departure and the destination location (`LocationBackdrop.build_sky_bodies`,
  the same builder and placement as in the location, §4.5 of system-locations.md). Distance is
  not real: it is emulated with transit time. Each set sits on the view camera position (parallax 0) with the root rotation rule of
  system-locations.md §4.5 (`tilt_follow`), scaled into the far plane like the nebula. Planet shaders write ALPHA (transparent pass, no
  depth), so the sky materials get render priority +1 (drawn after the far-pinned galaxy stars)
  and the streaks get priority 10 (drawn over the bodies). The departure set starts at its location placement
  and, over the first `sky_approach_sec` of the transit, slides off screen opposite to the
  travel direction by `sky_entry_offset` (tangent units) and shrinks to `sky_start_scale`
  (ease-in). The destination set is hidden until `sky_approach_sec` before `end_time`; it then
  enters from the travel direction, from `sky_entry_offset` ahead and `sky_start_scale`, and
  eases out to its location placement and scale 1 at `end_time`. On arrival (`shown_location_changed`) the
  view hides both sets at once and cuts to the new location, whose backdrop has the same
  bodies in the same place. A retarget
  rebuilds the destination set for the new `to_id`. Each set is capped to half the transit
  (short warps). Belts and dust (`asteroid_field`) are not in the view: they follow the
  play-plane camera height.

Each frame it samples the transit: streaks move opposite to the travel direction at
`streak_speed_scale × sqrt(map speed)` and stretch with speed. The stand-ins face the travel
direction for the whole transit: they do not flip when the fleet decelerates (user decision
2026-11-28; the map kinematics keep the flip point). A new course after a retarget turns the
formation and the ships smoothly onto it (`turn_sec` for 180°). The
camera height frames the formation: `max(camera_min_height, (max offset + camera_ship_radius) ×
camera_frame_factor)`.

**Cut, no fade (user decision 2026-11-30).** The view starts and ends with a hard cut
(`fade_in_sec` and `streak_arrival_fade_sec` are 0; values above 0 fade again). The cut is hidden
by matching the camera: at `begin` the view reads the shown camera pose relative to its ground
focus point (the forward ray at Y = 0) and starts there. It blends to the framing pose over
`camera_blend_sec` (ease in-out) and blends back to the start pose over the last
`camera_blend_sec` before `end_time` (each capped to half the transit). The arrival location's
camera then shows the same view. Streak energy scales with
`smoothstep(0, streak_dim_speed, speed)`, so the streaks are dark at rest at both cuts. The
view is hidden while the galaxy map is open. Works the same on the host and on remote clients.
The fold (§2.4, Q5) is the second transition type in `WarpEffect`.

**Input during transit:** `cinematic_active_changed(true)`: InputManager sends neutral commands
(weapons locked); `PlayerState` refuses Tactical (and leaves it if active; pre-merge fix: it
returns to Tactical on `cinematic_active_changed(false)` when the cinematic left it and the mode
is still Pilot). The system map (Y)
and the galaxy map (M) open as normal.

### 2.3 System map during transit

`SystemMap` keeps every received transit. While the window is open it draws, for each transit in
the shown system: the fleet marker at the sampled position with `ETA n s` (other players:
`Pn  ETA n s`), the remaining path (marker → pending stop point → destination) and the flip point
until it is passed. Own fleet `MAP_TRANSIT_OWN`, others `MAP_TRANSIT_OTHER`. During the own
transit every location dot and list entry (the one left too) is a valid destination: a click sends
`request_warp_retarget(id)` and the map stays open. Peers that join during a transit get the
active transits on join.

### 2.4 Fold (interstellar jump, Q5)

| Phase | Server | Client (`WarpEffect` + `FoldCharge`) |
|---|---|---|
| 1. Charge | `WarpDrive` `CHARGING` for the jump charge (§6); interrupts as §3 | Every peer that shows the instance: a glow that grows on the lead ship and on the owner's fleet ships (`player_fleet`, same `owner_peer`) within `escort_warp_radius`, and a screen-space distortion disc around each. Stops when the drive leaves `CHARGING` (interrupt: fades out; `IN_TRANSIT`: a short bright pop at each ship as it leaves) |
| 2. Flash | Charge complete: capture, free the ships in A, `warp_transition_started(to, jump_flash_sec + jump_dark_sec)` to the owner | Owner: full-screen white (`fold_flash_color`) that fades to black over `jump_flash_sec`; input locked (`cinematic_active_changed(true)`) |
| 3. Dark | Timer `jump_flash_sec + jump_dark_sec` (fixed, distance does not change it) | Owner: black screen with the destination name |
| 4. Arrival | Spawn the fleet in formation at B's entry point (§5) | Owner: black fades out over `arrival_fade_sec`; an expanding ring of light (`arrival_ring_*`) centred on the player ship, radius 0 → `arrival_ring_radius` over `arrival_ring_sec` |

The glow and distortion are client visuals attached to the ship nodes (server ships on the host,
replicas on remote clients). A remote peer in instance A sees the glow and pop of another player's
fleet (decided Q5); the arrival ring plays for the jumping owner only (other peers in B see the
ships appear). The jump sends no `warp_transit_changed`, so no system map shows a transit path for
it. The galaxy map shows the route to the selected reachable star (`system-galaxy_map.md §11`); no
route animation plays during the jump.

### 2.5 Forming up (pre-merge fix, user decision 2026-11-27)

Before any warp (in-system burn or fold jump) the fleet gets into warp formation, so the
formation is the same before, during and after the warp.

1. On an accepted request the server picks the coming escorts with the existing rule (owner's
   escort queue, within `escort_warp_radius` of the lead, §5). This set is fixed: the departure
   takes the same ships, also after a timeout. Coming escorts that are away on orders get
   `request_tactical_stop` first.
2. **Travel heading** = the travel direction (`_travel_dir`: map direction in-system, galaxy
   direction for a jump), XZ. Slot `i` of the queue order is `form_up_slots[i]`, a lead-local
   offset in the heading frame (+X right, +Z behind). Escorts past the slot count keep their
   captured offset and are not waited for.
3. `WarpFormUp` (server, `gameplay/world/WarpFormUp.gd`, driven by `LocationManager`) pushes
   `request_formation_destination(ship_id, lead position + heading frame × slot, heading)` every
   formation tick; the AI flies there with the existing formation flight and faces the heading.
   The owner's `FormationController` pauses while the owner's record has a `warp_heading`. The
   lead ship: the server replaces the owner's commands with a neutral command (no thrust, no
   fire) that aims along the heading (`PlayerRecord.warp_heading`, applied by Session).
4. **Formed up** = the lead is aligned and every coming escort with a slot is within
   `form_up_slot_tolerance` (m) of its slot and aligned. Aligned = the angle between the ship's
   forward and the heading is at most `form_up_align_deg`. When formed up, or when
   `form_up_timeout_sec` (default 8 s) has elapsed since the request, the
   **departure burn** starts once the charge is also complete, at `max(charge, forming up)` for
   both warp kinds (physics-only rule, 2026-11-28): for `departure_burn_sec` the lead gets full
   forward thrust on the heading (`PlayerRecord.warp_thrust` = 1, applied by Session) and each
   escort slot is pushed `lead velocity × departure_burn_sec` ahead, so the fleet burns away
   together. Then `WarpDrive.hold` is released and the drive goes `IN_TRANSIT` (departure). The
   drive stays `CHARGING` during the burn: damage still interrupts. The slots stay pushed until
   the departure.
5. The transfer records take the slot offset (not the measured one) for every escort with a slot.
   The streak view stand-ins (§2.2) and the arrival placement (§5) use these offsets, so the
   formation looks the same before, during and after the warp.
6. The server emits `warp_forming_changed(lead, true)` (I+M) on the request and
   `warp_forming_changed(lead, false)` when the hold is released or the charge ends (interrupt).
   The owner's PilotHUD warp panel reads `UITokens.WARP_FORMING_TEXT` ("WARP: FORMING UP")
   while forming up and `WARP: CHARGING` after. On an interrupt the panel header shows
   `WARP INTERRUPTED: <reason>` and on a rejected request `WARP REJECTED: <reason>` (F5; texts in
   `UITokens`, `system-ui_design.md` Warp Panel). Damage during the hold interrupts as during the
   charge (§3).
7. Multiplayer: server authority. Session players' fleets follow the same rule; remote clients
   only see the replicas move.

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
| `CHARGING` | Charging after an accepted request (in-system: `charge_time`; jump: §6 jump charge). Weapons stay enabled. Interruptible. With `hold` set (forming up, §2.5) the drive stays in `CHARGING` at full charge (no power drain) until `hold` is cleared; leaving `CHARGING` clears `hold` |
| `IN_TRANSIT` | Ship is in no instance. Only its `ShipTransferRecord` exists (in-system: plus the server's `WarpTransit`, §2.1, whose leg phase is accelerate / decelerate) |

Removed: `READY`, `ACTIVE`, `DECELERATING`, plotted / manual modes, boosted thrust, damping
override, `max_warp_speed`, `exclusion_margin`, `min_distance`, `arrival_distance`, and
`hold_energy_rate`. There is no high-speed travel inside a location.

**Interrupts while `CHARGING`** (the charge and the forming-up hold, §2.5): the damage the ship
has taken since the charge started (sum of every `ship_damaged.amount` for that ship: shield and
hull, §7) reaches `interrupt_damage` (`"damage"`, F5 2026-11-27: was one hit above the threshold,
which no weapon reached: autocannon 8, pulse laser 15, beam per frame). `begin_charge` resets the
sum to 0. Also: the player cancels (`"input"`: `request_warp(&"")`, an empty id, cancels the requester's charge — P3); power cannot pay `charge_energy_rate` (`"power"`). The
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

### 4.1 Retarget validation (Q4)

`request_warp_retarget(location_id)` goes through `RequestRouter` (it names no ship: the server
looks up the sender's own transit) as `warp_retarget_requested(peer_id, location_id)` to
`LocationManager`. Rejections send `warp_request_rejected(reason)` to the sender:

| Check | Reason |
|---|---|
| The sender has a transit under way (none after arrival: a retarget during or after the spawn is rejected) | `"not_in_transit"` |
| `location_id` exists | `"unknown_location"` |
| Same system as the transit | `"out_of_range"` |
| Not the transit's current destination (the location left is allowed) | `"same_location"` |
| The target instance can take the whole fleet | `"full"` |

---

## 5. Transfer Details

**`ShipTransferRecord`** (internal to `LocationManager`, a `Dictionary` in P3, not a `.tres`): `net_id`, owner peer,
class id, variant id, faction, hull, shield, power, heat per weapon, loadout, AI profile id,
stance, escort membership. `ShipFactory` rebuilds the ship from it in B
(`spawn_ship(..., parent, net_id)` registers the rebuilt ship under the same `net_id`).
Escort membership and per-ship stance live in `EscortQueue` / `StanceController`, keyed by
`net_id`, so they carry over without being copied. P3 copies hull, shield, power and per-hardpoint
heat; loadout is the player loadout (`PlayerRecord.loadout`, server) for the player ship and the
class default for AI ships. While a player ship is `IN_TRANSIT`, the owner's
`PlayerRecord.bus` is null and the client's shown ship is null.

**Entry point choice:** the entry point whose bearing (from B's centre) best matches the
direction from B back toward A (in-system: map positions; jump: galaxy positions), so the fleet
arrives on the side it came from (R2, C-6: wording matched to the code and §2.1). The ship spawns at
the entry position plus a random offset within `entry_scatter`, facing the travel heading, moving
along it at the fleet exit speed: `arrival_speed`, at most the slowest fleet ship's `max_speed`
and drag-limited top speed (`thruster_force / mass / linear_drag`). Heading and velocity are
spawn state, passed to `ShipFactory.spawn_ship` (`system-physics_and_movement.md` §2.1); the
entry `heading_deg` is not used for warp arrivals. **Arrival brake** (server, `LocationManager`):
a `WarpFormUp` on the arriving fleet keeps pushing the slots around the lead and holds the
owner's record on the heading; the lead gets reverse thrust
`warp_thrust = -clamp(forward speed / (accel × arrival_brake_response_sec), 0, 1)`
(accel = `thruster_force / mass`). It ends when the lead is below `arrival_stop_speed` or
`form_up_timeout_sec` has elapsed; then the owner's controls and `FormationController` resume.
If another body is within `entry_clearance`, the next offset is tried.

**Escort ships (Q1 — decided, user approved 2026-11-24):** `LocationManager` keeps the latest
`escort_queue_changed` list. Ships in the owner's escort queue within
`escort_warp_radius` of the owner at the request (pre-merge fix: the set is fixed when the
forming up starts, §2.5) warp with it, with the same travel time, and spawn in formation around
the owner's entry point (each keeps its warp formation slot offset, §2.5, rotated to the arrival
heading; an escort past the slot count keeps its offset from the owner at departure). Other fleet
ships stay.

---

## 6. Travel Time (N-03)

In-system (Q4, per burn leg):

```
T = max(min_travel_sec, sec_per_au × sqrt(map_distance / map_units_per_au))
```

`map_distance` is the distance between the burn's start point (a location's `system_position`,
or the stop point after a retarget) and the destination's `system_position`. Defaults:
`sec_per_au` 5, `map_units_per_au` 10,000 (1 AU = 5 s), `min_travel_sec` 2 (very short hops).
No cap. The flip is at `T / 2`. A retarget adds a brake leg and a new burn (§2.1).

Interstellar jump (Q5): distance changes only the charge.

```
jump charge = lerp(jump_charge_min_sec, jump_charge_max_sec, clamp(galaxy_distance / warp_range, 0, 1))
departure → arrival = jump_flash_sec + jump_dark_sec   (fixed)
```

`warp_range` is the destination's. Defaults: `jump_charge_min_sec` 4, `jump_charge_max_sec` 10,
`jump_flash_sec` 0.4, `jump_dark_sec` 2.5. The ship's `charge_energy_rate` is drained for the
whole charge. Removed: `jump_min_sec`, `jump_max_sec` (travel time no longer depends on distance).

**Combat lock (P3):** `LocationManager` records the time of every `ship_damaged` for the victim
and the attacker. A request fails with `"combat"` when that time is within `combat_lock_sec`.
Since F5 `ship_damaged` also fires for a hit the shield absorbs, so shield hits set the lock too.

All values live in a `WarpConfig` resource referenced from `data/world_config.tres` (replaces
the warp keys in the `solar_system` dictionary): `charge_time`, `charge_energy_rate`,
`interrupt_damage`, `combat_lock_sec`, `sec_per_au`, `map_units_per_au`, `min_travel_sec`,
`jump_charge_min_sec`, `jump_charge_max_sec`, `jump_flash_sec`, `jump_dark_sec`, `entry_scatter`, `entry_clearance`, `escort_warp_radius`, and the
streak view group (Q4): `streak_count` 260, `streak_color`, `streak_energy` 4, `streak_width` 1.5,
`streak_min_length` 2, `streak_length_per_speed` 0.06, `streak_speed_scale` 20,
`streak_field_scale` 2.5, `streak_depth_scale` 1, `camera_min_height` 60, `camera_frame_factor`
2.2, `camera_ship_radius` 15, `camera_pitch_deg` 60, `turn_sec` 1.2, `light_update_sec` 0.1, `fade_in_sec` 0,
`arrival_fade_sec` 0.8 (fold), `streak_arrival_fade_sec` 0, `camera_blend_sec` 1.0, `streak_dim_speed` 150, `sky_approach_sec` 2.5, `sky_entry_offset` 1.6, `sky_start_scale` 0.6, and the fold group (Q5): `fold_glow_color`, `fold_glow_energy` 6,
`fold_glow_radius` (× ship radius at full charge) 1.6, `fold_distortion_strength` 0.04,
`fold_distortion_radius` (× ship radius) 4, `fold_pop_sec` 0.35, `fold_flash_color` (white),
`arrival_ring_color`, `arrival_ring_energy` 5, `arrival_ring_radius` 250, `arrival_ring_width` 20,
`arrival_ring_sec` 1.4. Forming up group (pre-merge fix, §2.5): `form_up_slots` (lead-local offsets in the heading
frame, +X right, +Z behind; default an 8-slot wedge behind the lead at 60 m steps),
`form_up_slot_tolerance` 40 (m; more than the AI `arrival_distance` 25), `form_up_align_deg` 12,
`form_up_timeout_sec` 8. Flown departure and arrival (2026-11-28, §2.5, §5):
`departure_burn_sec` 1.5, `arrival_speed` 150 (m/s), `arrival_stop_speed` 2 (m/s),
`arrival_brake_response_sec` 0.3.
Per-ship `warp` stats (`charge_time`, `charge_energy_rate`, `interrupt_damage`) override the
`WarpConfig` values for that ship. Defaults: `charge_time` 2.5, `charge_energy_rate` 15,
`interrupt_damage` 20, `combat_lock_sec` 5, `entry_scatter` 300, `entry_clearance` 150, `escort_warp_radius` 3000.

---

## 7. Signals

| Signal | Args | Scope | Emitted By | Listened By |
|---|---|---|---|---|
| `request_warp` | `location_id: StringName` | G→I | SystemMap, galaxy-map flow | LocationManager |
| `warp_request_rejected` | `reason: String` | G | LocationManager → requester | HUD |
| `warp_state_changed` | `ship, old_state, new_state` | I+M | WarpDrive | HUD, effects |
| `warp_interrupted` | `ship, reason` | I+M | WarpDrive | HUD, effects |
| `warp_charge_started` | `ship, charge_time: float, jump: bool` | I+M | WarpDrive (begin_charge, Q5) | WarpEffect → FoldCharge (jump only) |
| `warp_forming_changed` | `ship, forming: bool` | I+M | LocationManager (forming up start / end, §2.5) | PilotHUD (warp panel text) |
| `request_formation_destination` | `ship_id: int, destination: Vector3, facing: Vector3` | I | FormationController (`facing` = leader heading, F3), WarpFormUp (`facing` = travel heading) | AIPilot |
| `warp_transition_started` | `to_location_id: StringName, travel_time: float` | G | LocationManager → owner (interstellar jump only, Q4); `travel_time` = flash + dark (Q5) | WarpEffect (fold flash + dark) |
| `warp_transit_changed` | `transit: Dictionary` (`WarpTransit.to_dict`) | G (all peers) | LocationManager → every peer, on start and retarget (Q4) | WarpEffect (owner: streak view), SystemMap (markers) |
| `warp_transit_ended` | `net_id: int` | G (all peers) | LocationManager → every peer, on arrival (Q4) | SystemMap |
| `request_warp_retarget` | `location_id: StringName` | G→I | SystemMap (click during own transit) | RequestRouter → `warp_retarget_requested` |
| `warp_retarget_requested` | `peer_id: int, location_id: StringName` | G (server) | RequestRouter | LocationManager |
| `shown_location_changed` | `location_id: StringName` | G | LocationManager (`_show`) | HUD, Radar, GameCamera, StarField (sets `current_system`), Backdrop, EffectsService |
| `cinematic_active_changed` | `active: bool` | G | Warp effect controller (client) | InputManager, PlayerState (Tactical lock) |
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
gameplay/effects/WarpEffect.gd          client transition controller: streak view (in-system) + fold (jump) (P3, Q4, Q5)
gameplay/effects/FoldCharge.gd          jump charge glow + distortion on ship nodes, departure pop, arrival ring (Q5)
gameplay/effects/WarpStreakView.gd      in-system streak view, own World3D, stand-ins (Q4), sky body approach (§2.2)
gameplay/world/WarpTransit.gd           flip-and-burn transit state + kinematics (Q4)
gameplay/world/WarpFormUp.gd            server forming up before a warp: slots, alignment, timeout (§2.5)
test/WarpTransitCheck.tscn              headless kinematics check (Q4)
test/WarpInterruptCheck.tscn            headless damage-sum interrupt check (F5, §3)
ui/tactical/WarpPlotMenu.gd             deleted (P3): plotted warp removed
gameplay/world/GameOrchestrator.gd      _execute_transition removed (P3)
```

---

## 10. Success Criteria

Ticked (R2, C-26): passed in LocationWarpTest (33 ok, 0 FAIL), WarpTransitCheck and
WarpInterruptCheck runs (2026-11-28). Visual items stay open for the hand test.

- [x] Warp between 3 locations in one system works; hull, shield, power and loadout carry over.
- [x] A jump to a second system lands at its arrival location.
- [x] Travel time follows §6.
- [x] Damage summed since the charge started reaching `interrupt_damage` during `CHARGING`
      (charge or forming-up hold) cancels the warp; 2 hits of 8 do not, a 3rd does; a new charge
      starts from 0 (WarpInterruptCheck, LocationWarpTest). The HUD shows the interrupt or
      rejection reason.
- [x] The ship never exists in two instances at once; `net_id` is unchanged after transfer.
- [x] The source instance sleeps when its last player leaves.
- [ ] No position teleport inside an instance; no `ACTIVE` / `DECELERATING` code remains.
- [x] (Q4) In-system travel time = 5 s × sqrt(d / 10,000), at least `min_travel_sec`; flip at T/2.
- [x] (Q4) Retarget before and after the flip, and back to the location left: speed never jumps,
      the fleet arrives at the new destination (WarpTransitCheck, LocationWarpTest).
- [ ] (Q4) Only the warping ships and streaks are shown; streaks follow speed and stop at arrival.
- [x] (Q5) Jump charge = lerp(4, 10 s) by galaxy distance / warp_range; departure → arrival is
      `jump_flash_sec + jump_dark_sec` whatever the distance (LocationWarpTest).
- [x] (Q5) Escorts within `escort_warp_radius` arrive with the owner, in formation (LocationWarpTest).
- [x] (§2.5) Before a warp the coming escorts fly to their warp slots and every ship faces the
      heading; the burn / jump starts when formed up or after `form_up_timeout_sec`; the HUD
      shows `WARP: FORMING UP`; the streak view and the arrival show the same slot formation.
- [x] (pre-merge fix) The camera zoom after a warp or a jump is the zoom before it, in Pilot and
      in Tactical (Tactical returns after the cinematic, `system-camera.md`).
- [x] (Q5) Damage summed to `interrupt_damage` during a jump charge cancels it and the glow stops.
- [ ] (Q5) Glow grows during the charge; white flash; dark pause; ring at arrival. No tunnel code.
- [ ] (Q4) The system map shows the moving marker, ETA and flip point; another player's transit is
      shown on every peer's map (HostedSessionTest). Tactical is locked; maps open.
