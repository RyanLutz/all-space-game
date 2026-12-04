# GameEventBus — Signal Contract
*Cross-System Event Catalog*

All cross-system communication goes through an event bus: the global `GameEventBus.gd`
autoload or the per-instance `LocationEventBus` (`core_spec.md §5.1`). No system should
ever call methods on another system directly or use `get_node()` to reach across system
boundaries. Every signal has one scope. See **Bus Scope** below.

Signals are defined in `core/GameEventBus.gd` (scopes G, G→I, and the I+M client mirror)
and `gameplay/world/LocationEventBus.gd` (scopes I and I+M). **Define signals here before
implementing them.** The emitter and listener columns define the dependency graph
between systems. If a new system needs a new signal, add a row to this document
and the signal definition to the bus of its scope before any implementation begins.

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

The canonical signal definitions live in `SIGNAL_CATALOG.md` (hand-maintained). Its
Block A matches `core/GameEventBus.gd` and its Block B matches `LocationEventBus.gd`.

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

Node arguments in mirrored signals refer to the node **on the receiving machine** (the client
replica found by `net_id`). Integer entity IDs (`owner_id`, `ship_id`, `target_id`,
`ship_ids`) are `net_id` values (see `system-netcode/system-instance_isolation.md`).

Code status: the scopes are live. `I` signals are declared only on `LocationEventBus`;
`I+M` signals on both buses; `G` and `G→I` only on `GameEventBus`. **Reserved** = declared,
but no emitter or no listener yet (kept for a planned feature; do not delete).

| Signal | Scope | Notes |
|---|---|---|
| `projectile_hit` | I+M | |
| `projectile_impact` | I | Server only (DamageResolver) |
| `missile_detonated` | I+M | |
| `ship_destroyed` | I+M | |
| `weapon_fired` | I+M | Reserved listener (Audio). Client projectile visuals use the fire events (`request_spawn_*`, `hitscan_resolved`, `system-netcode.md`) |
| `hardpoint_state_changed` | I+M | Reserved: hardpoint damage not built (todo, D-4) |
| `hardpoint_destroyed` | I+M | Reserved: hardpoint damage not built (todo, D-4) |
| `shield_hit` | I+M | |
| `effect_requested` | I+M | |
| `request_spawn_dumb` | I | |
| `request_fire_hitscan` | I | |
| `hitscan_resolved` | I | |
| `request_spawn_guided` | I | |
| `ship_spawned` | I+M | |
| `shield_depleted` | I+M | Reserved: no listener |
| `hull_critical` | I+M | Reserved: no listener |
| `ai_state_changed` | I | Reserved: no listener |
| `ai_target_acquired` | I | Reserved: no listener |
| `ai_target_lost` | I | Reserved: no listener |
| `explosion_triggered` | I+M | Reserved: no listener (Audio / physics impulse) |
| `game_mode_changed` | G | One emitter: the client mode owner `PlayerState` (N-13) |
| `galactic_map_toggled` | G | Reserved: no listener |
| `warp_destination_selected` | G | Galaxy-map selection; `SystemMap` turns it into `request_warp` to the target system's arrival location |
| `request_tactical_move` | G→I | |
| `request_tactical_attack` | G→I | StanceController and EscortQueue (server) emit it through `RequestRouter.emit_server` |
| `request_tactical_mine` | G→I | No instance listener (mining not built); `RequestRouter.note_order` marks nothing away (B-5) |
| `request_tactical_dock` | G→I | `ship_ids, station_key`; `RequestRouter` turns it into `dock_requested` per instance bus (`system-docking.md §8.1`). No emitter on the client yet (D2: right click on a station) |
| `request_dock` | G→I | `station_key`; the controlled ship and its free escorts dock by autopilot; `RequestRouter._request_dock` (D3: `DockPanel`, key G) |
| `request_undock` | G→I | `ship_ids` (empty = the controlled ship); `RequestRouter` → `undock_requested` on every instance bus (D3/D4: `DockPanel`) |
| `dock_state_changed` | G (owner) | `ship_id, state, info`; server `DockingService` → owner of the ship only (`system-docking.md §8.3`) |
| `request_tactical_stop` | G→I | |
| `request_tactical_set_stance` | G→I | |
| `request_tactical_set_escort_stance` | G→I | Applies to the sender's own escort queue |
| `request_tactical_add_to_escort` | G→I | |
| `request_tactical_remove_from_escort` | G→I | |
| `tactical_selection_changed` | G | Client UI state |
| `context_menu_requested` | G | Client UI |
| `tactical_drag_box_changed` | G | Client UI: drag box and preview (Q6) |
| `escort_queue_changed` | G (owner) | Per-player queue (N-14): sent by the server `PlayerRecord` to its owner peer and emitted on `GameEventBus` |
| `escort_stance_changed` | G (owner) | Same as `escort_queue_changed` |
| `request_formation_destination` | I | Emitted by the server `FormationController` and `WarpFormUp` on the instance bus that holds the ship |
| `navigation_order_completed` | I | Heard by `AIController` and by the server fleet layer through `Session`; not mirrored |
| `ship_stance_changed` | I | `ship_id: int, stance: int`. Emitted by the owner's server `StanceController` on the ship's instance bus; `AIController` keeps the value |
| `instance_bus_ready` | G server | `bus: Node`. Emitted by each `LocationEventBus` in `_ready`; `Session` connects to the instance signals it needs |
| `warp_requested` | G server | `peer_id: int, ship: Node, location_id: StringName`. `RequestRouter` → `LocationManager` after the ownership check |
| `warp_retarget_requested` | G server | `peer_id: int, location_id: StringName`. `RequestRouter` → `LocationManager`; it checks that the sender has a transit (Q4) |
| `ship_damaged` | I+M | |
| `warp_state_changed` | I+M | States `IDLE`, `CHARGING`, `IN_TRANSIT` (`system-warp_transition.md §3`) |
| `warp_interrupted` | I+M | |
| `warp_charge_started` | I+M | `ship, charge_time, jump`; WarpDrive on charge start → FoldCharge (Q5) |
| `warp_forming_changed` | I+M | `ship, forming`; LocationManager when the forming up before a warp starts / ends → PilotHUD warp panel |
| `request_group_move` | I | `group_id, ship_ids, offsets, speed`; server `GroupMove` after a `request_tactical_move` passed the ownership check → AIPilot (F4) |
| `group_path_changed` | I+M(owner) | `ship, path`; group leader's AIPilot → ShipPips Tactical path line (owner of the leader only, F4) |
| `dock_requested` | I | `peer_id, ship_ids, station_key`; `RequestRouter` (after the ownership check) → `DockingService` |
| `undock_requested` | I | `peer_id, ship_ids`; `RequestRouter` → `DockingService` (each service handles the ids it stores) |
| `request_dock_goal` | I | `ship_id, goal`; `DockingService` → `AIPilot` (listener in D2; `{}` = no goal) |
| `peer_ships_removed` | I | `peer_id`; `Session` at the end of the disconnect grace → `DockingService` |
| `loadout_changed` | I+M(owner) | Reserved (station and loadout) |
| `player_ship_changed` | G | Emitted after the ship is in the tree (N-08) |
| `cinematic_active_changed` | G | Input lock during the warp effect |
| `debug_toggled` | G | Reserved: emitted only by test scenes (PilotLoopTest, CombatTest F3); no listener |

Deleted signals (P3, P4, R1a) are listed in the **Audit Log**; they have no rows here.

### New signals (revision)

Defined here before implementation (spec-before-code). Owners are the listed specs.

| Signal | Args | Scope | Phase | Emitted By | Listened By |
|---|---|---|---|---|---|
| `system_map_toggled` | `open: bool` | G | P3 | SystemMap UI | InputManager (neutral command while open, B-11) |
| `request_warp` | `location_id: StringName` | G→I | P3 | SystemMap UI (also for a galaxy-map jump) | RequestRouter → `warp_requested` → LocationManager. An empty id cancels the requester's charge (`warp_interrupted` reason `"input"`) |
| `warp_request_rejected` | `reason: String` | G | P3 | LocationManager, RequestRouter (to the requesting client) | PilotHUD (`WARP REJECTED: <reason>`) |
| `warp_transition_started` | `to_location_id: StringName, travel_time: float` | G | P3 | LocationManager (to the warping ship's owner; interstellar jumps only; `travel_time` = fold flash + dark, Q5) | WarpEffect (fold) |
| `warp_transit_changed` | `transit: Dictionary` | G (all peers) | Q4 | LocationManager (to every peer, in-system transit start / retarget) | WarpEffect (owner), SystemMap |
| `warp_transit_ended` | `net_id: int` | G (all peers) | Q4 | LocationManager (to every peer, on arrival) | SystemMap |
| `request_warp_retarget` | `location_id: StringName` | G→I | Q4 | SystemMap (WARP button during own transit) | RequestRouter → `warp_retarget_requested` → LocationManager |
| `shown_location_changed` | `location_id: StringName` | G | P3 | `LocationManager` (after it switches `InstanceRelay` and the root world) | ArrivalBanner, BoundaryIndicator, EffectsService, FoldCharge, GalaxyContainer, GameCamera, SnapshotClient, StarField, SystemMap, WarpEffect |
| `location_boundary_warning` | `ship: Node, distance_outside: float` | I+M(owner) | P3 | LocationBoundary | Reserved: no listener (BoundaryIndicator reads the ship position itself) |
| `session_started` | `is_server: bool` | G | P5 | Session | Reserved: no listener |
| `session_ended` | `reason: String` | G | P5 | Session | Reserved: no listener |
| `peer_joined` | `peer_id: int` | G | P6 | Session (server) | LocationManager |
| `peer_left` | `peer_id: int` | G | P6 | Session (server) | Reserved: no listener (Session handles the leave grace itself) |

Argument contracts for these signals are in `system-locations/system-warp_transition.md` and
`system-netcode/system-netcode.md`.

---

## Combat Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `projectile_hit` | `position: Vector3, normal: Vector3, surface_type: String` | ProjectileManager, GuidedProjectilePool | EffectsService |
| `projectile_impact` | `position: Vector3, weapon_id: String, owner_id: int, target: Node` | ProjectileManager, GuidedProjectilePool | DamageResolver (sole subscriber per instance) |
| `missile_detonated` | `position: Vector3, explosion_id: String` | GuidedProjectilePool | EffectsService |
| `ship_destroyed` | `ship: Node, position: Vector3, faction: String` | DamageResolver (hull 0), LocationBoundary (loss beyond the edge) | EffectsService, SelectionState, Session (fleet layer: EscortQueue, StanceController), future: Audio |
| `weapon_fired` | `ship: Node, weapon_id: String, position: Vector3` | WeaponComponent | Reserved: future Audio |
| `hardpoint_state_changed` | `ship: Node, hardpoint_id: String, new_state: String` | HardpointComponent (not emitted in play: hardpoint damage not built, todo) | Future: Ship (capability update), UI |
| `hardpoint_destroyed` | `ship: Node, hardpoint_id: String` | DamageResolver (not emitted in play: hardpoint damage not built, todo) | Future: UI, Audio |
| `shield_hit` | `ship: Node3D, hit_position_local: Vector3` | DamageResolver | ShieldEffectPlayer (per ship, self-subscribed), EffectsService |
| `effect_requested` | `effect_id: String, position: Vector3, params: Dictionary` | Asteroid (destruction), any system | EffectsService |

**`hardpoint_state_changed` — `new_state` values:** `"nominal"`, `"damaged"`, `"critical"`, `"destroyed"`

**`projectile_hit` — note:** Emitted after `projectile_impact` for the same hit (damage is applied by DamageResolver on `projectile_impact`). Listeners use this for VFX and audio only. `surface_type` values: `"hull"`, `"shield"`.

**`missile_detonated` — `explosion_id` note:** References a `content/effects/composites/` explosion composite. EffectsService resolves it via `ContentRegistry.get_composite()` and fires the layered explosion.

**`effect_requested` — note:** Generic world-space one-shot request — the general entry point for effects without a dedicated signal. `effect_id` names a composite under `content/effects/composites/`; `params` carries any of the composite's `dynamic_params` values. Consumed by EffectsService. See [`system-vfx/system-effects.md`](../system-vfx/system-effects.md).

---

## Request Signals (Present Tense)

Request signals cross a system boundary: the sender cannot or should not call the
receiver directly. The receiver owns the behavior; the sender owns the trigger.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `request_spawn_dumb` | `position: Vector3, velocity: Vector3, lifetime: float, weapon_id: String, owner_id: int` | WeaponComponent | ProjectileManager, SnapshotServer (fire event) |
| `request_fire_hitscan` | `origin: Vector3, direction: Vector3, range_val: float, weapon_id: String, owner_id: int, hardpoint_id: String` | WeaponComponent | ProjectileManager |
| `hitscan_resolved` | `origin: Vector3, end: Vector3, hit: bool, weapon_id: String, owner_id: int, hardpoint_id: String` | ProjectileManager | WeaponComponent (beam / pulse visual), SnapshotServer (fire event) |
| `request_spawn_guided` | `position: Vector3, velocity: Vector3, guidance_mode: String, weapon_data: Dictionary, owner_id: int` | WeaponComponent | GuidedProjectilePool, SnapshotServer (fire event) |

On a client, `SnapshotServer` fire events re-emit `request_spawn_*` / `hitscan_resolved`
in the replica instance for visuals only (`system-netcode.md`).

**`owner_id` note:** Pass the owner ship's `net_id` (`EntityRegistry.id_of(ship)`).
The pools resolve it once at spawn through the instance `EntityRegistry` and keep the
owner body's RID, so a ship never collides with its own projectiles. `projectile_impact`
carries the same `net_id`; `DamageResolver` resolves the attacker through the registry.

**`range_val` note:** The parameter is named `range_val` (not `range`) to avoid
shadowing GDScript's built-in `range()` function.

---

## Ship State Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `ship_spawned` | `ship: Node` | ShipFactory | EffectsService (caches the explosion id per ship), PlayerState, Session, SnapshotServer |
| `shield_depleted` | `ship: Node` | DamageResolver | Reserved: future AI, Audio, VFX |
| `hull_critical` | `ship: Node, percent: float` | Ship | Reserved: future AI, UI (hull warning) |

**`hull_critical` threshold:** Emitted when hull drops below `GameplayBalance.hull_critical_fraction`
(default 0.25, `core/resources/default_balance.tres`) of max. `percent`
is the current HP as a fraction of max HP (e.g. `0.18` for 18%). Emit only once per
threshold crossing — do not emit every frame while hull is below threshold.

**`shield_depleted` note:** Emitted when `shield_hp` reaches zero. Not re-emitted
while shields remain depleted. Emitted again the next time shields are depleted after
recovering above zero.

**`ship_spawned` note:** Emitted after the ship is fully assembled and added to the scene tree by ShipFactory. EffectsService listens to cache an explosion id per ship so the correct explosion effect is available immediately when `ship_destroyed` fires.

---

## AI Signals

AI state transitions use flat scalar args rather than a Dictionary. Prefer flat args
for signals that are emitted at high frequency (once per state transition per ship)
— it avoids Dictionary allocation overhead.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `ai_state_changed` | `ship_id: int, old_state: String, new_state: String` | AIController | Reserved: future Debug overlay, UI |
| `ai_target_acquired` | `ship_id: int, target_id: int` | AIController | Reserved: future UI, Audio |
| `ai_target_lost` | `ship_id: int` | AIController | Reserved: future UI, Audio |

**`ai_state_changed` — `new_state` values:** `"IDLE"`, `"PURSUE"`, `"ENGAGE"`,
`"FLEE"`, `"REGROUP"`, `"SEARCH"`, `"ORBIT"`, `"TACTICAL_ATTACK"`.

**`ship_id` / `target_id`:** `net_id` values (`system-netcode/system-instance_isolation.md §4`).
Listeners that need the node call `EntityRegistry.of(self).get_entity(id)` and null-check —
the ship may have been freed between emission and receipt. The same applies to every
`ship_id` / `ship_ids` / `target_id` / `asteroid_id` in the tactical, escort and formation signals.

---

## Damage Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `ship_damaged` | `victim: Node, attacker: Node, amount: float` | DamageResolver | AIController (stance self-defence), Session (fleet layer: StanceController defensive fan-out), WarpDrive (interrupt sum), LocationManager (combat lock), PilotHUD (hit flash) |

**`attacker` note:** May be `null` if the attacker is unknown or has been freed.
Listeners must null-check. `DamageResolver` resolves the attacker from `owner_id`
through the instance `EntityRegistry` before emitting.

**`amount` note:** shield absorbed + hull damage of one impact. It fires when the sum
is > 0, also for a hit the shield absorbs fully (F5, 2026-11-27). Listeners may use it
to judge the size of the hit (warp interrupt sum, AI defensive response).

---

## World Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `explosion_triggered` | `position: Vector3, radius: float, intensity: float` | Asteroid (on destruction), GuidedProjectilePool (blast) | Reserved: future Audio, physics impulse system. VFX is **not** driven from here — see note |

**`explosion_triggered` — `intensity`:** A normalized float (0.0–1.0) representing
the relative scale of the explosion. `1.0` for a ship death or large asteroid.
`0.4–0.6` for a small asteroid.

**`explosion_triggered` — VFX is decoupled:** Explosion *visuals* are not spawned from
this signal, to avoid double-spawning. Each source emits its own dedicated VFX request
alongside `explosion_triggered`: missiles emit `missile_detonated` (explicit effect id),
and asteroids emit `effect_requested("explosion_<tier>", …)`. Both are consumed by
EffectsService.

---

## Game Mode Signals

Mode transitions affect the camera, input routing, UI, and audio. All systems that
care about the current mode listen to `game_mode_changed` rather than polling a global.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `game_mode_changed` | `old_mode: String, new_mode: String` | PlayerState (the one client mode owner, N-13; Tab / galaxy-map key / `request_mode()`) | GameCamera, InputManager, ModeSwitch, SelectionState, TacticalInputHandler, PilotHUD, ShipPips, SystemMap, GalaxyContainer, WarpEffect |
| `galactic_map_toggled` | `open: bool` | GameCamera | Reserved: no listener |

**`new_mode` / `old_mode` values:** `"pilot"`, `"tactical"`, `"galaxy_map"`.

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
and resolve them through the instance `EntityRegistry`.

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `request_tactical_move` | `ship_ids: Array, destination: Vector3, queue_mode: String` | TacticalInputHandler, EscortQueue (server) | RequestRouter → GroupMove → `request_group_move`; AIController, AIPilot; `PlayerRecord.note_order` (escort away-on-orders) |
| `request_tactical_attack` | `ship_ids: Array, target_id: int, queue_mode: String` | TacticalInputHandler, StanceController (defensive fan-out), EscortQueue (server) | AIController, AIPilot; `PlayerRecord.note_order` (away-on-orders) |
| `request_tactical_mine` | `ship_ids: Array, asteroid_id: int, queue_mode: String` | TacticalInputHandler | No instance listener (mining not built) |
| `request_tactical_dock` | `ship_ids: Array, station_key: String` | *(client emitter in D2)* | RequestRouter → `dock_requested` |
| `request_tactical_stop` | `ship_ids: Array` | TacticalInputHandler, EscortQueue (recall / remove), LocationManager, Session (server) | AIController, AIPilot |
| `request_tactical_set_stance` | `ship_id: int, stance: int` | ContextMenu | RequestRouter → owner's StanceController |
| `request_tactical_set_escort_stance` | `stance: int` | EscortPanel | RequestRouter → owner's EscortQueue |
| `request_tactical_add_to_escort` | `ship_id: int` | ContextMenu | RequestRouter → owner's EscortQueue |
| `request_tactical_remove_from_escort` | `ship_id: int` | ContextMenu | RequestRouter → owner's EscortQueue |
| `tactical_selection_changed` | `ship_ids: Array` | SelectionState | ShipPips (selected rings, Q6) |
| `context_menu_requested` | `ship_id: int, screen_pos: Vector2` | TacticalInputHandler | ContextMenu |
| `tactical_drag_box_changed` | `rect: Rect2, ship_ids: Array, additive: bool` | TacticalInputHandler | ShipPips (drag box, preview rings) |

Server systems send orders with `RequestRouter.emit_server(sig, ids, rest)`: it calls
`note_order` on every `PlayerRecord` and emits on each instance bus that holds some of the ships.

**`queue_mode` note:** Always `"replace"` (B-8). Shift-append is not built (docs/todo.md).

**`destination` note:** Always `Vector3` with Y = 0. TacticalInputHandler derives this
from a mouse-to-world ray-plane intersection against Y = 0 before emitting.

**`tactical_selection_changed` note:** Emitted on every selection change, including
clearing the selection (empty `ship_ids` array). UI must handle empty arrays gracefully.

**`tactical_drag_box_changed` note (Q6):** Emitted on each mouse motion while a left drag is
past the drag threshold, and once with `Rect2()` (zero size) when the drag ends (release or mode
change). `rect` is in viewport canvas coordinates (same space as `InputEvent.position` and
`Camera3D.unproject_position`). `ship_ids` = the own `player_fleet` ships whose projected position is
inside `rect`; `additive` = Shift is held (the release will add to the selection).

**`context_menu_requested` — `screen_pos`:** `Vector2` is permitted here because this
is a screen-space coordinate, not a world-space position.

**`stance` values:** Use the `Stance` enum from StanceController: `0 = HOLD_FIRE`,
`1 = DEFENSIVE`, `2 = AGGRESSIVE`, `-1 = clear stance`.

---

## Escort & Formation Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `escort_queue_changed` | `ship_ids: Array` | PlayerRecord (server → owner peer) | EscortPanel, ContextMenu |
| `escort_stance_changed` | `stance: int` | PlayerRecord (server → owner peer) | EscortPanel |
| `request_formation_destination` | `ship_id: int, destination: Vector3, facing: Vector3` | FormationController (`facing` = leader heading, F3), WarpFormUp (travel heading) | AIPilot |
| `navigation_order_completed` | `ship_id: int` | AIController, AIPilot | AIController, Session (fleet layer: EscortQueue return-to-escort) |
| `request_group_move` | `group_id: int, ship_ids: Array, offsets: Array, speed: float` | GroupMove (server) | AIPilot |
| `group_path_changed` | `ship: Node, path: Array` | AIPilot (group leader) | ShipPips (owner) |

**`escort_queue_changed` note:** Emitted whenever ships are added to or removed from
the escort queue. `ship_ids` is a copy of the internal queue array at the time of emission.

**`navigation_order_completed` note:** Emitted when a ship finishes a tactical order.
The fleet layer uses this to clear the away-on-orders flag and return ships to
formation on the next tick.

---

## Station Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `dock_requested` | `peer_id: int, ship_ids: Array, station_key: String` | RequestRouter | DockingService |
| `undock_requested` | `peer_id: int, ship_ids: Array` | RequestRouter | DockingService |
| `request_dock_goal` | `ship_id: int, goal: Dictionary` | DockingService | AIPilot (D2) |
| `peer_ships_removed` | `peer_id: int` | Session | DockingService |
| `request_dock` (G) | `station_key: String` | DockPanel (D3) | RequestRouter |
| `request_undock` (G) | `ship_ids: Array` | DockPanel (D3) | RequestRouter |
| `dock_state_changed` (G, owner) | `ship_id: int, state: StringName, info: Dictionary` | DockingService (through `Session.to_peer`) | DockPanel (D3) |
| `loadout_changed` | `ship: Node, slot_id: String, item_id: String` | *(not yet emitted)* | Future: economy, save system |

**Status:** the docking signals are built (D1, `system-stations/system-docking.md §8`). `dock_complete` was removed (its ship argument is freed at the dock; `dock_state_changed` replaces it). `loadout_changed` is still reserved.

---

## Player State Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `player_ship_changed` | `ship: Node` | PlayerState | GameCamera, InputManager, PilotHUD |

**`player_ship_changed` note:** Emitted on game start (initial ship) and any time the
shown player ship changes (warp rebuild, respawn). The signal carries the
new ship. A `null` value is valid — signals that the player has no active ship
(e.g. during a cinematic). Listeners must null-check before reading ship state.

---

## Debug Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `debug_toggled` | `visible: bool` | PilotLoopTest, CombatTest (test scenes only) | Reserved: no listener |

---

## Cinematic Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `cinematic_active_changed` | `active: bool` | WarpEffect (client) | InputManager (sends neutral commands), PlayerState (Tactical lock), ArrivalBanner |

**`cinematic_active_changed` note:** `WarpEffect` emits `true` when `warp_transition_started` (jump) or the own `warp_transit_changed` (in-system, Q4) arrives and `false` after the arrival effect. While `true`, PlayerState refuses Tactical (Q4); if the cinematic left Tactical, PlayerState returns to it on `false` when the mode is still Pilot. While `true`, InputManager sends neutral commands.

---

## Warp Signals

| Signal | Args | Emitted By | Listened By |
|---|---|---|---|
| `warp_state_changed` | `ship: Node, old_state: String, new_state: String` | WarpDrive | EffectsService, FoldCharge, LocationManager |
| `warp_interrupted` | `ship: Node, reason: String` | WarpDrive | PilotHUD (`WARP INTERRUPTED: <reason>`) |
| `warp_charge_started` | `ship: Node, charge_time: float, jump: bool` | WarpDrive | FoldCharge |
| `warp_forming_changed` | `ship: Node, forming: bool` | LocationManager | PilotHUD |

**`warp_state_changed` — values:** `"IDLE"`, `"CHARGING"`, `"IN_TRANSIT"`
(`system-locations/system-warp_transition.md §3`).

**`warp_interrupted` — `reason` values:** `"damage"` (damage summed since the charge
started reached `interrupt_damage`, F5), `"power"` (not enough power to keep charging),
`"input"` (the owner cancelled: `request_warp` with an empty id).

Other warp signals (`request_warp`, `warp_transition_started`, `warp_transit_*`,
`shown_location_changed`) are in **New signals (revision)** above.

---

## How to Add a New Signal

0. Choose the scope (I, I+M, I+M(owner), G, G→I) and add a row to **Bus Scope**.
1. Add the signal definition to the bus of that scope (`core/GameEventBus.gd` and/or `gameplay/world/LocationEventBus.gd`) in the correct category block. A mirrored signal is also added to `InstanceRelay.MIRRORED`.
2. Add a row to the relevant table above with emitter and listener columns filled in.
3. Follow the naming convention: past tense for events, present tense for requests.
4. Use `Vector3` for all world-space positions and velocities; `Node` for entity refs.
5. Keep `SIGNAL_CATALOG.md` in sync (hand-maintained).

Do not emit a signal from a system before it is defined in this document.
Do not listen to a signal without being listed in the Listened By column —
undocumented listeners create invisible dependencies that break future refactoring.

---

## Audit Log

**2026-11-28 — R3 spec drift pass (A-3, A-4, A-14..A-20):**
Rows for deleted signals removed. Deleted so far: `chunk_loaded`, `chunk_unloaded`,
`system_loaded`, `system_unloaded`, `origin_shifted`, `exclusion_zone_entered`,
`exclusion_zone_exited`, `warp_destination_plotted`, `system_transition_complete` (P3);
`beam_fired`, `projectile_spawned`, `power_depleted`, `star_exclusion_entered`,
`system_transition_started` (P4, N-06); `ship_hull_changed`, `ship_shield_changed`,
`ship_power_changed` (R1a, A-2). Signals with no emitter or no listener marked
**Reserved**. Emitter / listener columns rewritten from the code (F3 / F4 / P5 / Q4–Q8).
`instance_from_id` references replaced by `EntityRegistry`. `ship_damaged.amount`,
warp states and interrupt reasons corrected.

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
- `loadout_changed` — Station & Loadout phase

---

## Files

```
/core/
    GameEventBus.gd         ← global bus: G, G→I and the I+M client mirror; no logic, no state
/gameplay/world/
    LocationEventBus.gd     ← per-instance bus: I and I+M; LocationEventBus.of(node)
/gameplay/net/
    InstanceRelay.gd        ← re-emits I+M signals of the shown instance on GameEventBus
    RequestRouter.gd        ← G→I ownership check, emit_server
```

`GameEventBus.gd` is an autoload that contains only signal declarations. `LocationEventBus`
is a node under each `LocationInstance`; it holds a reference to its instance `EntityRegistry`.
Systems connect to the signals in their own `_ready()` calls.

---

## Dependencies

- None. `GameEventBus` is the lowest-level dependency in the project.
- All other systems depend on it. Build it first, before any system that needs
  cross-system communication.

---

## Success Criteria

- [x] All signals listed in this document are defined on the bus of their scope
- [x] No system calls methods on another system directly — all cross-system
  communication goes through these signals
- [x] All world-space position and velocity arguments are `Vector3` — no `Vector2`
  in any signal argument (`context_menu_requested.screen_pos` is screen-space, permitted)
- [x] Adding a new signal requires a row in this document and a definition on the
  bus of its scope — nothing else
- [x] `tactical_selection_changed` with an empty array does not crash any listener
- [x] `player_ship_changed` with `null` does not crash any listener
- [x] AI signals (`ai_state_changed`, `ai_target_acquired`) survive the emitting
  ship being freed between emission and receipt — all listeners null-check
  `EntityRegistry.get_entity()` results
