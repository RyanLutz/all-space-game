# GameEventBus — Signal Contract
*Cross-System Event Catalog*

All cross-system communication goes through an event bus: the global `GameEventBus.gd`
autoload or the per-instance `LocationEventBus` (`core_spec.md §5.1`). No system should
ever call methods on another system directly or use `get_node()` to reach across system
boundaries. Every signal has one scope. See **Bus Scope** below.

Signals are defined in `core/GameEventBus.gd`. **Define signals here before
implementing them.** The emitter and listener columns define the dependency graph
between systems. If a new system needs a new signal, add a row to this document
and the signal definition to `GameEventBus.gd` before any implementation begins.

---

## Naming Convention

- **Past tense for events:** something happened → `ship_destroyed`, `projectile_hit`
- **Present tense for requests:** do something → `request_spawn_dumb`, `request_fire_hitscan`

## Type Contract

All world-space positions and velocities are **`Vector3`**, even though Y is always 0.
This matches the 3D play plane contract in `core_spec.md` Section 2.

- ✅ `position: Vector3` — correct (Y = 0 enforced by the emitting system)
- ✅ `velocity: Vector3` — correct (velocity.y = 0 always)
- ❌ `position: Vector2` — banned; no 2D world-space values anywhere
- ❌ `Vector2i` — banned in signal arguments (the chunk-grid exception was removed 2026-11-24)
- ✅ `screen_pos: Vector2` — permitted for screen-space UI coordinates only

Entity references use `Node` (not `Node3D` or `RigidBody3D`) to keep listeners
decoupled from the concrete scene node type.

---

## Signal Definitions

The canonical signal definitions live in `SIGNAL_CATALOG.md`. That file is the
authoritative source for GDScript signal declarations and should be copied verbatim
into `core/GameEventBus.gd`.

This document (the tier 2 spec) defines the **contract** — what each signal means,
who emits it, who listens, and what the arguments represent. The catalog defines
the **syntax** — exact GDScript declarations.

---

## Bus Scope (added 2026-11-24 — revision plan §3.4, `core_spec.md §5.1`)

Scope codes:

| Code | Meaning |
|---|---|
| **I** | Instance. Declared on `LocationEventBus`. Emitted and heard only inside one location instance (server side). |
| **I+M** | Instance with client mirror. As **I**, plus `InstanceRelay` re-emits it on `GameEventBus` for the **shown** instance, with the same name and arguments. Client systems listen to the mirror. |
| **I+M(owner)** | As **I+M**, but mirrored only to the client that owns the ship or fleet named in the arguments. |
| **G** | Global. Declared on `GameEventBus` only. Session, UI, mode, maps, local player. |
| **G→I** | Client request. The client emits it on `GameEventBus`. The server-side `RequestRouter` checks that the sender owns every ship named, then re-emits it on the `LocationEventBus` of the instance that holds those ships. Rejected requests are dropped and logged. |

Node arguments in mirrored signals refer to the node **on the receiving machine** (from P5,
the client replica found by `net_id`). Integer entity IDs (`owner_id`, `ship_id`, `target_id`,
`ship_ids`) become `net_id` values in P2 (see `system-netcode/system-instance_isolation.md`).

Code status: from P4 (2026-11-24) the scopes are live. `I` signals are declared only on
`LocationEventBus`; `I+M` signals on both buses; `G` and `G→I` only on `GameEventBus`. The N-06
deletions are done. P4 additions to the mirror and the routed requests are marked "P4" below.

| Signal | Scope | Fate |
|---|---|---|
| `projectile_hit` | I+M | Keep |
| `projectile_impact` | I | Keep. Server only (DamageResolver) |
| `missile_detonated` | I+M | Keep |
| `ship_destroyed` | I+M | Keep |
| `weapon_fired` | I+M | Keep. In P6 it also drives client projectile visuals (fire event) |
| `beam_fired` | — | **Deleted in P4** (N-06; no emitter, no listener) |
| `hardpoint_state_changed` | I+M | Keep. Not emitted yet: hardpoint damage not built (todo, D-4) |
| `hardpoint_destroyed` | I+M | Keep. Not emitted yet: hardpoint damage not built (todo, D-4) |
| `shield_hit` | I+M | Keep |
| `projectile_spawned` | — | **Deleted in P4** (N-06; replaced by `weapon_fired` fire events, D7) |
| `effect_requested` | I+M | Keep |
| `request_spawn_dumb` | I | Keep |
| `request_fire_hitscan` | I | Keep |
| `hitscan_resolved` | I | Keep |
| `request_spawn_guided` | I | Keep |
| `ship_spawned` | I+M | Keep |
| `shield_depleted` | I+M | Keep |
| `hull_critical` | I+M | Keep |
| `power_depleted` | — | **Deleted in P4** (N-06) |
| `ship_hull_changed` | — | **Deleted in R1a** (A-2, 2026-11-28): emitted every frame, no listener (the HUD polls the local ship, remote ships use the snapshot, N-10) |
| `ship_shield_changed` | — | **Deleted in R1a** (A-2), as `ship_hull_changed` |
| `ship_power_changed` | — | **Deleted in R1a** (A-2), as `ship_hull_changed` |
| `ai_state_changed` | I | Keep |
| `ai_target_acquired` | I | Keep |
| `ai_target_lost` | I | Keep |
| `chunk_loaded` | — | **Delete in P3** (no chunk streaming, D2) |
| `chunk_unloaded` | — | **Delete in P3** (D2) |
| `explosion_triggered` | I+M | Keep |
| `star_exclusion_entered` | — | **Deleted in P4** (N-06; duplicate of the exclusion-zone pair) |
| `game_mode_changed` | G | Keep. One emitter: the client mode owner (N-13, P2) |
| `galactic_map_toggled` | G | Keep |
| `warp_destination_selected` | G | Keep. Galaxy-map selection; the client turns it into `request_warp` to the target system's arrival location |
| `request_tactical_move` | G→I | Keep |
| `request_tactical_attack` | G→I | Keep. StanceController (server) emits it directly on the instance bus |
| `request_tactical_mine` | G→I | Keep |
| `request_tactical_dock` | G→I | Keep (docking is planned; N-06) |
| `request_tactical_stop` | G→I | Keep |
| `request_tactical_set_stance` | G→I | Keep |
| `request_tactical_set_escort_stance` | G→I | Keep. Applies to the sender's own escort queue |
| `request_tactical_add_to_escort` | G→I | Keep |
| `request_tactical_remove_from_escort` | G→I | Keep |
| `tactical_selection_changed` | G | Keep. Client UI state |
| `context_menu_requested` | G | Keep. Client UI |
| `tactical_drag_box_changed` | G | New (Q6). Client UI: drag box and preview |
| `escort_queue_changed` | G (owner, P5) | Keep. Per-player queue (N-14): sent by the server `PlayerRecord` to its owner peer and emitted on `GameEventBus`; no longer on `LocationEventBus` |
| `escort_stance_changed` | G (owner, P5) | Same as `escort_queue_changed` |
| `request_formation_destination` | I (P5) | Keep. Emitted by the server `FormationController` directly on the instance bus that holds the ship; removed from `GameEventBus` |
| `navigation_order_completed` | I (P5) | Keep. Heard by the server fleet layer through `Session`; no longer mirrored |
| `ship_stance_changed` | I (new, P5) | `ship_id: int, stance: int`. Emitted by the owner's server `StanceController` on the ship's instance bus; `AIController` keeps the value (replaces the `StanceController` autoload lookup) |
| `instance_bus_ready` | G server (new, P5) | `bus: Node`. Emitted by each `LocationEventBus` in `_ready`; server systems outside instances connect to it |
| `warp_requested` | G server (new, P5) | `peer_id: int, ship: Node, location_id: StringName`. `RequestRouter` → `LocationManager` after the ownership check |
| `warp_retarget_requested` | G server (new, Q4) | `peer_id: int, location_id: StringName`. `RequestRouter` → `LocationManager`; it checks that the sender has a transit |
| `ship_damaged` | I+M | Keep |
| `system_loaded` | — | **Delete in P3**. Replaced by `shown_location_changed` |
| `system_unloaded` | — | **Delete in P3** |
| `origin_shifted` | — | **Delete in P3** (no origin shifting, D2) |
| `exclusion_zone_entered` | — | **Delete in P3**. Stars are backdrop only; no location contains a star exclusion zone (N-05, `system-locations.md §4`) |
| `exclusion_zone_exited` | — | **Delete in P3** |
| `warp_state_changed` | I+M | Keep. States change (`system-warp_transition.md §3`) |
| `warp_interrupted` | I+M | Keep |
| `warp_charge_started` | I+M | New (Q5): `ship, charge_time, jump`; WarpDrive on charge start → WarpEffect fold charge visual |
| `warp_forming_changed` | I+M | New (pre-merge): `ship, forming`; LocationManager when the forming up before a warp starts / ends → PilotHUD warp panel |
| `request_group_move` | I | New (F4): `group_id, ship_ids, offsets, speed`; server `GroupMove` after a `request_tactical_move` passed the ownership check → AIPilot (leader path / follower slot) |
| `group_path_changed` | I+M(owner) | New (F4): `ship, path`; group leader's AIPilot → ShipPips Tactical path line (owner of the leader only) |
| `warp_destination_plotted` | — | **Delete in P3**. Replaced by `request_warp` |
| `dock_requested` | I | Keep, reserved (docking planned) |
| `dock_complete` | I+M(owner) | Keep, reserved |
| `undock_requested` | I | Keep, reserved |
| `loadout_changed` | I+M(owner) | Keep, reserved (station and loadout) |
| `player_ship_changed` | G | Keep. Emitted after the ship is in the tree (N-08, P2) |
| `cinematic_active_changed` | G | Keep. Input lock during the warp effect |
| `system_transition_started` | — | **Deleted in P4** (N-06) |
| `system_transition_complete` | — | **Delete in P3**. Replaced by `shown_location_changed` |
| `debug_toggled` | G | Keep |

### New signals (revision)

Defined here before implementation (spec-before-code). Owners are the listed specs.

| Signal | Args | Scope | Phase | Emitted By | Listened By |
|---|---|---|---|---|---|
| `system_map_toggled` | `open: bool` | G | P3 | SystemMap UI | InputManager, GameCamera, HUD |
| `request_warp` | `location_id: StringName` | G→I | P3 | SystemMap UI, galaxy-map warp flow | LocationManager (through RequestRouter from P5). An empty id cancels the requester's charge (`warp_interrupted` reason `"input"`) |
| `warp_request_rejected` | `reason: String` | G | P3 | LocationManager (to the requesting client) | HUD (message) |
| `warp_transition_started` | `to_location_id: StringName, travel_time: float` | G | P3 | LocationManager (to the warping ship's owner; interstellar jumps only from Q4; `travel_time` = fold flash + dark, Q5) | WarpEffect (fold) |
| `warp_transit_changed` | `transit: Dictionary` | G (all peers) | Q4 | LocationManager (to every peer, in-system transit start / retarget) | WarpEffect (owner), SystemMap |
| `warp_transit_ended` | `net_id: int` | G (all peers) | Q4 | LocationManager (to every peer, on arrival) | SystemMap |
| `request_warp_retarget` | `location_id: StringName` | G→I | Q4 | SystemMap (click during own transit) | RequestRouter → LocationManager |
| `shown_location_changed` | `location_id: StringName` | G | P3 | `LocationManager` (after it switches `InstanceRelay` and the root world) | HUD, Radar, GameCamera, StarField, EffectsService (clear pools) |
| `location_boundary_warning` | `ship: Node, distance_outside: float` | I+M(owner) | P3 | LocationBoundary | HUD (edge warning) |
| `session_started` | `is_server: bool` | G | P5 | Session | Main, UI |
| `session_ended` | `reason: String` | G | P5 | Session | Main, UI |
| `peer_joined` | `peer_id: int` | G | P6 | Session (server) | LocationManager, UI |
| `peer_left` | `peer_id: int` | G | P6 | Session (server) | LocationManager, UI |

Argument contracts for these signals are in `system-locations/system-warp_transition.md` and
`system-netcode/system-netcode.md`.

---

## Combat Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `projectile_hit` | `position: Vector3, normal: Vector3, surface_type: String` | ProjectileManager | EffectsService |
| `projectile_impact` | `position: Vector3, weapon_id: String, owner_id: int, target: Node` | ProjectileManager | Damage pipeline |
| `missile_detonated` | `position: Vector3, explosion_id: String` | GuidedProjectilePool | EffectsService |
| `ship_destroyed` | `ship: Node, position: Vector3, faction: String` | Ship | SelectionState, EscortQueue, StanceController, EffectsService, future: Audio |
| `weapon_fired` | `ship: Node, weapon_id: String, position: Vector3` | WeaponComponent, ProjectileManager (hitscan) | Future: Audio |
| `beam_fired` | `origin: Vector3, end: Vector3, weapon_id: String` | WeaponComponent | *(beam visual is local via BeamRenderer)* |
| `hardpoint_state_changed` | `ship: Node, hardpoint_id: String, new_state: String` | HardpointComponent (not emitted yet: hardpoint damage not built, todo) | Future: Ship (capability update), UI |
| `hardpoint_destroyed` | `ship: Node, hardpoint_id: String` | DamageResolver (not emitted yet: hardpoint damage not built, todo) | UI, Audio |
| `shield_hit` | `ship: Node3D, hit_position_local: Vector3` | Damage pipeline | ShieldEffectPlayer (per-ship) |
| `projectile_spawned` | `position: Vector3, velocity: Vector3, weapon_data: Dictionary` | *(not yet emitted)* | Future: VFX (tracer), Debug overlay |
| `effect_requested` | `effect_id: String, position: Vector3, params: Dictionary` | Any system | EffectsService |

**`hardpoint_state_changed` — `new_state` values:** `"nominal"`, `"damaged"`, `"critical"`, `"destroyed"`

**`projectile_hit` — note:** Emitted after damage has already been applied by ProjectileManager. Listeners use this for VFX and audio only — damage application is not their responsibility. `surface_type` values: `"hull"`, `"shield"`.

**`missile_detonated` — `explosion_id` note:** References a `content/effects/composites/` explosion composite. EffectsService resolves it via `ContentRegistry.get_composite()` and fires the layered explosion.

**`effect_requested` — note:** Generic world-space one-shot request — the general entry point for effects without a dedicated signal. `effect_id` names a composite under `content/effects/composites/`; `params` carries any of the composite's `dynamic_params` values. Consumed by EffectsService. See [`system-vfx/system-effects.md`](../system-vfx/system-effects.md).

**`projectile_spawned` — status:** Defined but not yet emitted by any system. Reserved for VFX tracer effects.

---

## Request Signals (Present Tense)

Request signals cross a system boundary: the sender cannot or should not call the
receiver directly. The receiver owns the behavior; the sender owns the trigger.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `request_spawn_dumb` | `position: Vector3, velocity: Vector3, lifetime: float, weapon_id: String, owner_id: int` | WeaponComponent | ProjectileManager |
| `request_fire_hitscan` | `origin: Vector3, direction: Vector3, range_val: float, weapon_id: String, owner_id: int, hardpoint_id: String` | WeaponComponent | ProjectileManager |
| `hitscan_resolved` | `origin: Vector3, end: Vector3, hit: bool, weapon_id: String, owner_id: int, hardpoint_id: String` | ProjectileManager | WeaponComponent |
| `request_spawn_guided` | `position: Vector3, velocity: Vector3, guidance_mode: String, weapon_data: Dictionary, owner_id: int` | WeaponComponent | GuidedProjectilePool |

**`owner_id` note:** Pass the owner ship's `net_id` (`EntityRegistry.id_of(ship)`; P2).
The pools resolve it once at spawn through the instance `EntityRegistry` and keep the
owner body's RID, so a ship never collides with its own projectiles. `projectile_impact`
carries the same `net_id`; `DamageResolver` resolves the attacker through the registry.

**`range_val` note:** The parameter is named `range_val` (not `range`) to avoid
shadowing GDScript's built-in `range()` function.

---

## Ship State Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `ship_spawned` | `ship: Node` | ShipFactory | VFXManager (caches explosion_id per ship) |
| `shield_depleted` | `ship: Node` | Ship | Future: AI (press advantage), Audio, VFX |
| `hull_critical` | `ship: Node, percent: float` | Ship | Future: AI (flee trigger), UI (hull warning) |
| `power_depleted` | `ship: Node` | *(not yet emitted)* | Future: WeaponComponent (cease fire), UI (power warning) |

**`hull_critical` threshold:** Emitted when hull drops below `GameplayBalance.hull_critical_fraction`
(default 0.25, `core/resources/default_balance.tres`) of max. `percent`
is the current HP as a fraction of max HP (e.g. `0.18` for 18%). Emit only once per
threshold crossing — do not emit every frame while hull is below threshold.

**`shield_depleted` note:** Emitted when `shield_hp` reaches zero. Not re-emitted
while shields remain depleted. Emitted again the next time shields are depleted after
recovering above zero.

**`power_depleted` — status:** Defined but not yet emitted. Reserved for future power management.

**`ship_spawned` note:** Emitted after the ship is fully assembled and added to the scene tree by ShipFactory. VFXManager listens to cache an `explosion_id` per ship so the correct explosion effect is available immediately when `ship_destroyed` fires.

---

## AI Signals

AI state transitions use flat scalar args rather than a Dictionary. Prefer flat args
for signals that are emitted at high frequency (once per state transition per ship)
— it avoids Dictionary allocation overhead.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `ai_state_changed` | `ship_id: int, old_state: String, new_state: String` | AIController | Future: Debug overlay, UI |
| `ai_target_acquired` | `ship_id: int, target_id: int` | AIController | Future: UI, Audio |
| `ai_target_lost` | `ship_id: int` | AIController | Future: UI, Audio |

**`ai_state_changed` — `new_state` values:** `"IDLE"`, `"PURSUE"`, `"ENGAGE"`,
`"FLEE"`, `"REGROUP"`, `"SEARCH"`, `"ORBIT"`, `"TACTICAL_ATTACK"` (TACTICAL_ATTACK added in Phase 14).

**`ship_id` / `target_id`:** `net_id` values (P2, `system-netcode/system-instance_isolation.md §4`).
Listeners that need the node call `EntityRegistry.of(self).get_entity(id)` and null-check —
the ship may have been freed between emission and receipt. The same applies to every
`ship_id` / `ship_ids` / `target_id` / `asteroid_id` in the tactical, escort and formation signals.

---

## Damage Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `ship_damaged` | `victim: Node, attacker: Node, amount: float` | DamageResolver | StanceController (defensive fan-out), WarpDrive (interrupt sum), LocationManager (combat lock), PilotHUD (hit flash). `amount` = shield absorbed + hull damage of one impact; fires when it is > 0, also for a hit the shield absorbs fully (F5, 2026-11-27) |

**`attacker` note:** May be `null` if the attacker is unknown or has been freed.
Listeners must null-check. `attacker_id` is resolved via `instance_from_id()` in
Ship.apply_damage before emitting.

**`amount` note:** The final damage value after shield absorption. Listeners may use this
to determine the significance of the hit — AI defensive response, screen shake magnitude,
etc.

---

## World Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `chunk_loaded` | `chunk_coords: Vector2i` | ChunkStreamer | Future: AI spawner, Debug overlay |
| `chunk_unloaded` | `chunk_coords: Vector2i` | ChunkStreamer | Future: AI spawner (despawn), Debug overlay |
| `explosion_triggered` | `position: Vector3, radius: float, intensity: float` | Asteroid (on destruction), GuidedProjectilePool (blast) | Future: Audio, physics impulse system. VFX is **not** driven from here — see note |

**`chunk_loaded` / `chunk_unloaded` — superseded:** deleted in P3 with ChunkStreamer.
The `Vector2i` exception that these signals used is removed from `core_spec.md §2`.

**`explosion_triggered` — `intensity`:** A normalized float (0.0–1.0) representing
the relative scale of the explosion. `1.0` for a ship death or large asteroid.
`0.4–0.6` for a small asteroid. Reserved for future Audio / physics-impulse consumers.

**`explosion_triggered` — VFX is decoupled:** Explosion *visuals* are not spawned from
this signal, to avoid double-spawning. Each source emits its own dedicated VFX request
alongside `explosion_triggered`: missiles emit `missile_detonated` (explicit effect id),
and asteroids emit `effect_requested("explosion_<tier>", …)`. Both are consumed by
EffectsService. A single VFX consumer on `explosion_triggered` would fire twice for
missiles (which emit both signals), so the broadcast is left to non-VFX consumers.

---

## Game Mode Signals

Mode transitions affect the camera, input routing, UI, and audio. All systems that
care about the current mode listen to `game_mode_changed` rather than polling a global.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `game_mode_changed` | `old_mode: String, new_mode: String` | PlayerState (the one client mode owner, N-13; Tab / galaxy-map key / `request_mode()`) | GameCamera, InputManager, ModeSwitch, SelectionState, TacticalInputHandler, FormationController, AIController, HUDs |

**`new_mode` / `old_mode` values:** `"pilot"`, `"tactical"`. Galactic mode is a Phase 3
concern and is not defined here.

**Transition contract:** The signal is emitted **after** the mode variable has been
updated, so any listener can safely read the current mode from the emitter. Audio and
camera transitions should begin immediately on receipt — mode switches must complete
within one frame to feel responsive.

---

## Tactical Order Signals

These signals carry orders issued from the Tactical mode interface (RTS drag-select,
right-click commands). They are request signals — present tense — because they
instruct AIController to act, not notify that an act has occurred.

`ship_ids` is `Array` (untyped) rather than `Array[int]` because GDScript typed arrays
in signals have limited editor support in Godot 4.x. Listeners cast elements to `int`
and call `instance_from_id()`.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `request_tactical_move` | `ship_ids: Array, destination: Vector3, queue_mode: String` | TacticalInputHandler | AIController, EscortQueue (away-on-orders) |
| `request_tactical_attack` | `ship_ids: Array, target_id: int, queue_mode: String` | TacticalInputHandler, StanceController (defensive fan-out) | AIController, EscortQueue (away-on-orders) |
| `request_tactical_mine` | `ship_ids: Array, asteroid_id: int, queue_mode: String` | TacticalInputHandler | EscortQueue (away-on-orders), future: MiningController |
| `request_tactical_dock` | `ship_ids: Array, station_id: int` | TacticalInputHandler | Future: Station |
| `request_tactical_stop` | `ship_ids: Array` | TacticalInputHandler, EscortQueue (recall) | AIController, EscortQueue |
| `request_tactical_set_stance` | `ship_id: int, stance: int` | ContextMenu, EscortQueue (stance reset on remove) | StanceController |
| `request_tactical_set_escort_stance` | `stance: int` | EscortPanel | EscortQueue |
| `request_tactical_add_to_escort` | `ship_id: int` | ContextMenu | EscortQueue |
| `request_tactical_remove_from_escort` | `ship_id: int` | ContextMenu | EscortQueue |
| `tactical_selection_changed` | `ship_ids: Array` | SelectionState | ShipPips (selected rings, Q6) |
| `context_menu_requested` | `ship_id: int, screen_pos: Vector2` | TacticalInputHandler | ContextMenu |
| `tactical_drag_box_changed` | `rect: Rect2, ship_ids: Array, additive: bool` | TacticalInputHandler | ShipPips (drag box, preview rings) |

**`queue_mode` note:** Added in Phase 13. Values: `"replace"` (clear existing orders),
`"append"` (queue after current). Default is `"replace"`. Used by EscortQueue to
detect when an escort ship receives direct orders (away-on-orders).

**`destination` note:** Always `Vector3` with Y = 0. TacticalInputHandler derives this
from a mouse-to-world ray-plane intersection against Y = 0 before emitting.

**`tactical_selection_changed` note:** Emitted on every selection change, including
clearing the selection (empty `ship_ids` array). UI must handle empty arrays gracefully.

**`tactical_drag_box_changed` note (Q6):** Emitted on each mouse motion while a left drag is
past the drag threshold, and once with `Rect2()` (zero size) when the drag ends (release or mode
change). `rect` is in viewport canvas coordinates (same space as `InputEvent.position` and
`Camera3D.unproject_position`). `ship_ids` = the `player_fleet` ships whose projected position is
inside `rect`; `additive` = Shift is held (the release will add to the selection).

**`context_menu_requested` — `screen_pos`:** `Vector2` is permitted here because this
is a screen-space coordinate, not a world-space position.

**`stance` values:** Use the `Stance` enum from StanceController: `0 = HOLD_FIRE`,
`1 = DEFENSIVE`, `2 = AGGRESSIVE`, `-1 = clear stance`.

---

## Escort & Formation Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `escort_queue_changed` | `ship_ids: Array` | EscortQueue | StanceController, EscortPanel |
| `escort_stance_changed` | `stance: int` | EscortQueue | StanceController, EscortPanel |
| `request_formation_destination` | `ship_id: int, destination: Vector3, facing: Vector3` | FormationController (`facing` = leader heading, F3), WarpFormUp (travel heading) | AIPilot |
| `navigation_order_completed` | `ship_id: int` | AIController | EscortQueue (return-to-escort check) |

**`escort_queue_changed` note:** Emitted whenever ships are added to or removed from
the escort queue. `ship_ids` is a copy of the internal queue array at the time of emission.

**`navigation_order_completed` note:** Emitted by AIController when it finishes executing
a tactical order. EscortQueue uses this to clear the away-on-orders flag and return
ships to formation on the next tick.

---

## Station Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `dock_requested` | `ship: Node, station: Node` | *(not yet emitted)* | Future: Station |
| `dock_complete` | `ship: Node, station: Node` | *(not yet emitted)* | Future: LoadoutUI, Audio |
| `undock_requested` | `ship: Node` | *(not yet emitted)* | Future: Station |
| `loadout_changed` | `ship: Node, slot_id: String, item_id: String` | *(not yet emitted)* | Future: economy, save system |

**Status:** All station signals are reserved for the Station & Loadout phase. None are currently emitted or listened to.

---

## Player State Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `player_ship_changed` | `ship: Node` | PlayerState | GameCamera, InputManager, ChunkStreamer, ShipFactoryTest |

**`player_ship_changed` note:** Emitted on game start (initial ship) and any time the
active player ship changes (future: ship transfer, respawn). The signal carries the
new ship. A `null` value is valid — signals that the player has no active ship
(e.g. during a cinematic). Listeners must null-check before reading ship state.

---

## Debug Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `debug_toggled` | `visible: bool` | PilotLoopTest (F3 key) | Future: Debug overlays |

---

## Cinematic Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `cinematic_active_changed` | `active: bool` | WarpEffect (client) | InputManager (sends neutral commands) |
| `system_transition_started` | `destination_id: String` | GameOrchestrator | UI, Audio (future) |
| `system_transition_complete` | `system_id: String` | GameOrchestrator | UI, AI spawners (future) |

**`cinematic_active_changed` note:** `WarpEffect` emits `true` when `warp_transition_started` (jump) or the own `warp_transit_changed` (in-system, Q4) arrives and `false` after the arrival effect. While `true`, PlayerState refuses Tactical (Q4); if the cinematic left Tactical, PlayerState returns to it on `false` when the mode is still Pilot (pre-merge fix). While `true`, InputManager sends neutral commands. (P2: the `GameOrchestrator` cinematic emitted it and the command applier paused; both deleted in P3.)

---

## Solar System Signals

> **Superseded 2026-11-24.** All five signals are deleted in P3 (see **Bus Scope**).
> Locations replace the streamed solar system.

These signals are required by `system-solar_system.md`. They must be added to
`GameEventBus.gd` before any Solar System implementation begins.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `system_loaded` | `system_id: String` | SolarSystem | ChunkStreamer (begin streaming), AI, UI |
| `system_unloaded` | `system_id: String` | SolarSystem | ChunkStreamer (clear chunks), AI |
| `origin_shifted` | `offset: Vector3` | OriginShifter | Any system tracking absolute world positions |
| `exclusion_zone_entered` | `ship: Node, star_index: int` | Star | VFX (heat shimmer), Audio (alarm), UI (warning) |
| `exclusion_zone_exited` | `ship: Node, star_index: int` | Star | VFX, Audio (clear alarm), UI |

**`origin_shifted` — `offset`:** The world-space translation applied to all physics
bodies. Systems that cache absolute positions (e.g. AI waypoints, navigation targets)
must subtract this offset from their stored values.

**`exclusion_zone_entered` / `exited` — `star_index`:** Zero-based index into the
system's star array. `0` for a single star; `0` or `1` for a binary pair. Listeners
that need the star node call `SolarSystem.get_star(star_index)`.

**Status:** Not yet implemented. Reserved for the Solar System implementation phase.

---

## Warp Signals

> **Amended 2026-11-24.** `warp_state_changed` and `warp_interrupted` stay. The state set
> changes in P3 (`READY`, `ACTIVE`, `DECELERATING` removed; `IN_TRANSIT` added; see
> `system-locations/system-warp_transition.md §3`). `warp_destination_plotted` is deleted in P3.

These signals are required by `system-solar_system.md` (WarpDrive state machine).
They must be added to `GameEventBus.gd` before WarpDrive implementation begins.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `warp_state_changed` | `ship: Node, old_state: String, new_state: String` | WarpDrive | VFX (engine trail), Audio (warp hum), UI |
| `warp_interrupted` | `ship: Node, reason: String` | WarpDrive | VFX (discharge flash), Audio (interrupt SFX) |
| `warp_destination_plotted` | `destination: Vector3` | WarpDrive / TacticalInputHandler | WarpDrive |

**`warp_state_changed` — `new_state` / `old_state` values:** `"IDLE"`, `"CHARGING"`,
`"READY"`, `"ACTIVE"`, `"DECELERATING"`.

**`warp_interrupted` — `reason` values:** `"damage"` (hit above interrupt threshold),
`"exclusion"` (approached star exclusion zone), `"input"` (player released key).

**Status:** Not yet implemented. Reserved for the Solar System / WarpDrive
implementation phase.

---

## How to Add a New Signal

0. Choose the scope (I, I+M, I+M(owner), G, G→I) and add a row to **Bus Scope**.
1. Add the signal definition to the bus of that scope (`core/GameEventBus.gd`, or `LocationEventBus` from P4) in the correct category block.
2. Add a row to the relevant table above with emitter and listener columns filled in.
3. Follow the naming convention: past tense for events, present tense for requests.
4. Use `Vector3` for all world-space positions and velocities; `Node` for entity refs.
5. Keep the GDScript definitions block at the top of this document in sync.

Do not emit a signal from a system before it is defined in this document.
Do not listen to a signal without being listed in the Listened By column —
undocumented listeners create invisible dependencies that break future refactoring.

---

## Audit Log

**2026-11-24 — Revision P1: bus scoping (spec only):**
Added **Bus Scope** with a scope and a fate for every signal, and the new revision signals.
Decided N-06: delete `beam_fired`, `projectile_spawned`, `power_depleted`,
`star_exclusion_entered`, `system_transition_started` in P4; keep the docking/station group.
Chunk, origin-shift, system-load, exclusion-zone and plotted-warp signals are deleted in P3.
The `Vector2i` argument exception is removed. Code is unchanged until the listed phases.

**2026-05-14 — Spec corrections from codebase audit:**
Spec updated to match authoritative code in all cases.
- `projectile_hit`: replaced damage-application signature with VFX-notification signature `(position, normal, surface_type)`. Emitter updated to ProjectileManager only; listener updated to VFXManager only.
- `ship_damaged`: added `amount: float` third parameter (final post-absorption damage value).
- `ship_spawned`: added to Ship State Signals — emitted by ShipFactory after full assembly.
- `missile_detonated`: added to Combat Signals — emitted by GuidedProjectilePool with `explosion_id`.
- GDScript definitions block updated to match all table changes.

**2026-05-04 — Solar System + Warp signals added (spec-only):**
Added `system_loaded`, `system_unloaded`, `origin_shifted`, `exclusion_zone_entered`,
`exclusion_zone_exited` (Solar System) and `warp_state_changed`, `warp_interrupted`
(WarpDrive) per `system-solar_system.md`. All are reserved — not yet implemented.
Signal definitions added to the GDScript block above.

**Phase 16 audit (2026-04-21):** Reconciled spec with code after phases 12–15.

Signals added to spec (were in code but undocumented):
- `request_tactical_stop`, `request_tactical_set_stance`, `request_tactical_set_escort_stance`,
  `request_tactical_add_to_escort`, `request_tactical_remove_from_escort` — Phase 13–14 tactical orders
- `context_menu_requested` — Phase 14 context menu
- `escort_queue_changed`, `escort_stance_changed`, `request_formation_destination`,
  `tactical_order_completed` — Phase 14 escort & formation
- `ship_damaged` — Phase 14 damage/stance system
- `debug_toggled` — PilotLoopTest debug toggle

Signature changes documented:
- `request_tactical_move`, `request_tactical_attack`, `request_tactical_mine` —
  gained `queue_mode: String` parameter (Phase 13)

Emitter/listener columns updated to reflect actual connections as built.

Signals defined but not yet emitted (reserved for future phases):
- `projectile_spawned` — future VFX tracers
- `power_depleted` — future power management
- `dock_requested`, `dock_complete`, `undock_requested`, `loadout_changed` — Station & Loadout phase

---

## Files

```
/core/
    GameEventBus.gd     ← signal definitions; no logic, no state
```

`GameEventBus.gd` is an autoload singleton that contains only signal declarations.
It holds no state and runs no logic. Systems connect to its signals in their own
`_ready()` calls and emit via the shared reference.

---

## Dependencies

- None. `GameEventBus` is the lowest-level dependency in the project.
- All other systems depend on it. Build it first, before any system that needs
  cross-system communication.

---

## Success Criteria

- [x] All signals listed in this document are defined in `core/GameEventBus.gd`
- [x] No system calls methods on another system directly — all cross-system
  communication goes through these signals
- [x] All world-space position and velocity arguments are `Vector3` — no `Vector2`
  in any signal argument (`context_menu_requested.screen_pos` is screen-space, permitted)
- [x] Adding a new signal requires a row in this document and a definition in
  `GameEventBus.gd` — nothing else
- [x] `tactical_selection_changed` with an empty array does not crash any listener
- [x] `player_ship_changed` with `null` does not crash any listener
- [x] AI signals (`ai_state_changed`, `ai_target_acquired`) survive the emitting
  ship being freed between emission and receipt — all listeners null-check
  `instance_from_id()` results
