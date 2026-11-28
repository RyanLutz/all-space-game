# Fleet Command & Tactical Mode
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

Fleet Command is the system that lets the player command their fleet. It owns the **Tactical mode** interface (selection, orders), the **escort queue** — a player-curated ordered list of ships that fly in formation with the player in Pilot mode — and the **stance system** that governs each ship's combat disposition.

It is the translation layer between player intent and `GameEventBus`. The player clicks, drags, right-clicks, and uses context menus; Fleet Command translates those actions into signals. It does not fly ships or run AI logic — it emits orders onto the bus and `AIPilot` acts on them.

**Design goals:**

- The player commands their fleet with RTS conventions: drag-select, right-click on world, context menu on fleet ships.
- The player's own ship is just another fleet ship — selectable, orderable, and subject to the same signals as AI ships.
- Mode switching (`Tab`) is a signal, not a polled variable — every system that cares listens to `game_mode_changed`.
- Escort is **opt-in and explicit**: ships only fly formation with the player after the player adds them to the escort queue via context menu.
- Stance is **scope-aware**: per-ship when the ship is an independent fleet member; queue-shared when the ship joins the escort.
- All cross-system communication goes through `GameEventBus`. Fleet Command holds no direct references to AIController, Ship, or any other system.

**Outside this system's scope:**

- How AIPilot interprets orders and drives ship input. Stance is Fleet Command's concept; acting on it is AIPilot's responsibility.
- How a ship becomes part of the player's fleet. Fleet membership is determined by `player_fleet` group membership, established elsewhere.
- Visual design of the context menu, escort panel, or selection indicators. Those are the UI system's concern.
- Camera pan controls (edge-scroll, WASD). Owned by the Camera spec.

---

## 2. Architecture

```
Scene Root
├── GameCamera (Camera3D)
├── World
└── FleetCommand (Node)
    ├── InputManager              ← Tab key; mode state; player ship input routing
    ├── TacticalInputHandler      ← selection, right-click dispatch, context menu trigger, Stop key
    ├── SelectionState            ← current selected ship ids; pruned on ship_destroyed
    ├── EscortQueue               ← ordered list of escort members; queue-shared stance
    ├── FormationController       ← formation tick in Pilot mode; pushes slot destinations
    └── StanceController          ← per-ship stance for non-escort ships; Defensive fan-out

TacticalUI (CanvasLayer — sibling of FleetCommand, not a child)
    ├── SelectionBox (Control)    ← drag-select visual
    ├── ContextMenu (Control)     ← multilevel menu on right-click of fleet ship
    └── EscortPanel (Control)     ← visible only when escort queue is non-empty
```

**Placement from P5 (2026-11-24, N-14):** the client `FleetCommandLayer` scene keeps
`InputManager`, `TacticalInputHandler`, `SelectionState` and the Tactical UI. `EscortQueue`,
`FormationController` and `StanceController` are per-player server components, children of
the player's `PlayerRecord` under `Session` (`system-netcode/system-netcode.md §3.1`). Client
requests reach them through `RequestRouter`; they hear ship events from every instance bus;
their own orders go through the router's server-side emit; `escort_queue_changed` /
`escort_stance_changed` go to the owner peer only. `StanceController` pushes each fleet ship's
effective stance to its AI as `ship_stance_changed` on the ship's instance bus. The Tactical UI
(`ContextMenu`, `EscortPanel`) knows the queue only from `escort_queue_changed`.

### Node Responsibilities

| Node | Responsibility |
|---|---|
| `InputManager` | Builds one `ShipCommand` per tick for the player ship (P2). Listens to `game_mode_changed`; does not own the mode |
| `TacticalInputHandler` | Mouse input: drag-box selection, click-select, right-click target classification, order signal emission, Stop key |
| `SelectionState` | Tracks which ship ids are currently selected; cleared on mode transition; pruned on `ship_destroyed` |
| `EscortQueue` | Ordered list of escort member ids; queue-shared stance; away-on-orders tracking; emits `escort_queue_changed` |
| `FormationController` | Runs the formation tick in Pilot mode; emits `request_formation_destination` for each present queue member |
| `StanceController` | Stores per-ship stance for non-escort fleet ships; triggers Defensive fan-out on `ship_damaged` |

### Responsibility Split

| Concern | Owner |
|---|---|
| Tab key → mode switch | `PlayerState` (mode owner, P2) |
| Drag-select, click-select, shift-click | `TacticalInputHandler` |
| Right-click target classification (fleet / enemy / asteroid / empty) | `TacticalInputHandler` |
| Right-click on fleet ship → context menu | `TacticalInputHandler` → `TacticalUI` |
| Right-click on enemy / asteroid / empty → order signal | `TacticalInputHandler` |
| Stop key (`S`) → cancel order | `TacticalInputHandler` |
| Current selection | `SelectionState` |
| Player ship input routing | `InputManager` → `CommandSender` (P2) |
| Tactical camera entry / exit | `GameCamera` (triggered by `game_mode_changed`) |
| Escort queue membership and order | `EscortQueue` |
| Escort queue stance | `EscortQueue` |
| Formation slot assignment and destination push | `FormationController` |
| Per-ship stance storage (non-escort ships) | `StanceController` |
| Stance → combat behavior | `AIBehavior` |
| Order → ship input interface | `AIPilot` |
| Capability check (can this ship attack? mine?) | `TacticalInputHandler` (filters selection before emitting) |

---

## 3. Resource Definitions

These Resource subclasses define formation data. All live in `/core/resources/fleet/`.

### FormationSlotResource

One entry per slot in a formation definition.

| Field | Type | Description |
|---|---|---|
| `role` | String | Descriptive label for this slot — e.g. `"wingman_port"`, `"trail_starboard"`. Documentation only; code does not read it. |
| `offset` | Vector3 | Position offset in the player ship's local frame, with `Y = 0`. `+Z` is behind the player (`-Z` is Godot forward). |

### FormationResource

One `.tres` per named formation configuration. Lives in `/content/formations/<id>/`.

| Field | Type | Description |
|---|---|---|
| `formation_id` | String | Canonical ID — matches the content folder name. |
| `display_name` | String | Human-readable label for UI display. |
| `is_default` | bool | Exactly one loaded formation must have `is_default = true`. The system asserts on startup if this is not satisfied. |
| `slots` | Array[FormationSlotResource] | Ordered slot definitions. Index determines assignment order — slot 0 goes to the first queue member, slot 1 to the second, and so on. |

The slot count determines the effective formation size. Queue members past the slot count remain in the queue but receive no formation destination and fly idle at their last position.

### Default Stance

A ship's default per-ship stance is declared as a `default_stance` field on `ShipClassResource`. This field is an integer matching the `Stance` enum values (`HOLD_FIRE = 0`, `DEFENSIVE = 1`, `AGGRESSIVE = 2`). If absent, `StanceController` falls back to `DEFENSIVE`.

This requires a minor addition to the Ship spec — `default_stance` is a fleet-behavioral property and belongs on `ShipClassResource` rather than in `ShipStatsResource`.

---

## 4. Data Model

### Mode State

`PlayerState` owns the current game mode (`"pilot"`, `"tactical"` or `"galaxy_map"`) and is the only emitter of `game_mode_changed` (audit N-13, revision P2). It handles the Tab and galaxy-map keys; other systems ask for a change with `PlayerState.request_mode()`. The value is never read by polling — systems that care receive `game_mode_changed` and maintain their own local state.

### Selection State

`SelectionState` tracks an ordered set of ship `net_id`s representing the current selection. It is cleared on every `game_mode_changed` transition and prunes dead ships automatically when `ship_destroyed` fires. The selection is always a subset of ships in the `player_fleet` group.

### Escort Queue

`EscortQueue` holds an ordered list of ship `net_id`s. Insertion order determines slot index: the first ship added is slot 0. Slot indices are derived from list position — there is no separate stored mapping.

One `Stance` value applies to every ship in the queue. When a ship joins the queue, its per-ship stance is cleared and the queue stance takes effect. When a ship leaves the queue, its per-ship stance resets to `DEFENSIVE` — the prior per-ship value is not restored.

A queue member that receives a tactical order is marked **away on orders**. Its slot remains reserved but empty — no other queue member shifts into it. When the away member's order completes or is stopped, it returns to its original slot on the next formation tick.

### Stance

The `Stance` enum has three values:

| Value | Behavior |
|---|---|
| `HOLD_FIRE` | Ship does not initiate combat. AIBehavior declines to engage. |
| `DEFENSIVE` | Ship does not seek combat. When a queue member is damaged, all queue members fan out to attack the attacker. |
| `AGGRESSIVE` | Ship engages enemies within detection range while en route. AIBehavior acts on this autonomously. |

`StanceController` stores per-ship stance for non-escort ships. For ships in the escort queue, the effective stance is always the queue's shared stance. `StanceController.get_effective_stance(ship_id)` is the single lookup point — AIPilot never inspects the queue directly.

### Formation State

`FormationController` holds no persistent slot assignments. On each formation tick (Pilot mode, and Tactical mode while the player ship has a move order — F4; approximately every 0.25 seconds), it reads the current escort queue, looks up each member's slot from its queue position, computes the slot destination in world space, and emits `request_formation_destination` for each member not currently away on orders.

Slot destinations are derived each tick: the player ship's world position plus the slot's offset rotated by the player ship's current yaw.

**Slot frame (F4 fix):** the offset is rotated by the player ship's yaw as a basis (`+X` right,
`+Z` behind, as §3 says), the same frame `WarpFormUp` uses. Before F4 the tick used
`forward × z` and `UP × forward` (= left) as "right", which mirrored every slot through the
player ship (the V-wing flew ahead of the player). Slot `i` past the formation slot count gets
the offset of slot `i mod n` moved back by `(i div n) × group_extra_row_depth` (GameplayBalance);
the formation tick still pushes only the first `n` slots (§3), group moves (§5.10) use all.

**Warp forming up (pre-merge fix, `system-warp_transition.md §2.5`):** while the owner's
`PlayerRecord.warp_heading` is set (a warp request is forming up), `FormationController` does not
tick. `WarpFormUp` pushes the warp formation slots (`WarpConfig.form_up_slots`, heading frame)
instead, with `facing` = the travel heading. `request_formation_destination` carries
`facing: Vector3`: `Vector3.ZERO` = face the destination (FormationController), otherwise the AI
aims along `facing` while it flies to the slot.

---

## 5. Behavioral Descriptions

### 5.1 Mode Transition (Tab Key)

Pressing Tab toggles between `"pilot"` and `"tactical"` and emits
`game_mode_changed(old_mode, new_mode)` on `GameEventBus`. All downstream state changes
are signal-driven; no system polls the mode.

**On entering Tactical:** player input is detached from the ship, selection clears,
camera releases to free-pan, and the tactical UI activates. Formation keeps running while
the player ship has a tactical move order (F4, user decision 2026-11-27: escorts in the
queue that are not away on orders follow the player ship as in Pilot mode). While the player
ship is idle in Tactical, formation does not tick and escorts hold their last slot point
(they do not move, the player ship does not move either). Decision F4: an escort that
completed its own order in Tactical stays at its destination until the player ship moves
again (move order or Pilot mode); with formation always on it would fly back at once.

**On entering Pilot:** player input resumes, selection clears, formation resumes, and
the camera re-follows the player ship.

Detailed signal emission order and state machine transitions live in
`phase-selection_system.md` (tier 3 — not yet written).

**Drag box and preview (Q6).** A left press becomes a drag when the mouse moves
`_drag_threshold` (8 px) from the press point with the button held. While dragging,
`TacticalInputHandler` emits `tactical_drag_box_changed(rect, ship_ids, additive)` on each
motion and on a Shift press/release: `rect` = the screen rectangle (viewport canvas
coordinates, the same space as `InputEvent.position` and `Camera3D.unproject_position`;
with the 2x `content_scale_factor` both are in UI units), `ship_ids` = the `player_fleet`
ships whose projected position is inside it (the same test as the release), `additive` =
Shift held. On release (or mode change) it emits once with `Rect2()` (zero size = ended),
then applies the selection as before (Shift adds, else replace; empty box without Shift
clears). `ShipPips` draws the box (`UITokens.DRAG_BOX_FILL` / `DRAG_BOX_BORDER`) and a
preview ring (`UITokens.PIP_PREVIEW_RING`) on each ship in the box. Preview of the result:
without Shift, current selected rings are hidden for ships outside the box (they will be
dropped); with Shift they stay, and box ships not yet selected get the preview ring.

### 5.2 Drag-Box Selection

Drag-box selection projects the screen rectangle into world space and selects all
`player_fleet` ships within it. Click selects a single ship. Shift-click toggles
membership without affecting other selections. Selection changes emit
`tactical_selection_changed`. Full projection math and hit-test logic live in
`phase-selection_system.md` (tier 3 — not yet written).

### 5.3 Right-Click Dispatch

Right-click is **target-type-dispatched**, not selection-gated. `TacticalInputHandler`
classifies the target under the cursor and emits the appropriate order signal:

- Fleet ship → opens context menu
- Enemy → `request_tactical_attack`
- Asteroid → `request_tactical_mine`
- Empty space → `request_tactical_move` (after ray-plane intersection at `Y = 0`)

Orders are filtered to capable ships only; empty selections are silently ignored. All
world-space destinations are `Vector3` with `Y = 0`. Shift+right-click appends to the
order queue; plain right-click replaces. The `S` key stops all selected ships.

Full raycast logic, capability filtering, and queue-mode routing live in
`phase-order_routing.md` (tier 3 — not yet written).

### 5.4 Context Menu

Right-clicking any fleet ship opens a multilevel context menu at cursor position with
Stance and Escort submenus. Stance is hidden for escort-queue members (queue stance is
set via the escort panel). Escort shows "Add" or "Remove" depending on membership. The
menu works in both Pilot and Tactical modes regardless of current selection.

### 5.5 Escort Queue Operations

**Adding a ship** cancels its active orders, appends it to the queue, clears its per-ship
stance, and emits `escort_queue_changed`. On the next formation tick it flies to its
assigned slot.

**Removing a ship** compacts remaining slot indices, resets per-ship stance to
`DEFENSIVE`, and emits `escort_queue_changed`. The ship idles at its last position.

**Queue stance change** emits `escort_stance_changed`; `StanceController` is the single
lookup point for effective stance. Full slot assignment and compaction logic live in
`phase-escort_queue.md` (tier 3 — not yet written).

### 5.6 Away-on-Orders Tracking

When a queue member receives a tactical order, it is marked away on orders and its slot
is reserved but empty. When the order completes or is stopped, the away flag clears and
the ship returns to formation on the next tick. Order completion is signalled by
`navigation_order_completed(ship_id)` from `AIController`. Full away-flag logic and
fallback heuristics live in `phase-escort_queue.md` (tier 3 — not yet written).

### 5.7 Formation Tick

`FormationController` ticks at approximately 0.25 seconds in Pilot mode, and in Tactical
mode while the player ship has a tactical move order (§5.1, F4). Each tick
reads the escort queue, computes world-space slot destinations from the player ship's
position and yaw, and emits `request_formation_destination` for present members. Ships
past the slot count idle at their last position. `request_formation_destination` is a
distinct signal that does not mark ships as away on orders. Full tick logic and slot
math live in `phase-formation_controller.md` (tier 3 — not yet written).

### 5.8 Defensive Stance Fan-Out

When `ship_damaged` fires, `StanceController` checks whether the victim is a queue member
in `player_fleet` and whether the queue stance is `DEFENSIVE`. If so, every queue member
receives `request_tactical_attack` targeting the attacker. Each member becomes away on
orders; their slots are reserved but empty. When the attacker is destroyed or the order
is stopped, members return to formation.

Aggressive stance behavior (engaging enemies within detection range) is owned by
`AIBehavior`. Hold Fire is the null case: `AIBehavior` declines to initiate combat.

Full fan-out logic and stance storage schema live in `phase-stance_system.md`
(tier 3 — not yet written).

### 5.9 Player Ship Routing

The player ship is a fleet ship like any other — selectable, orderable, and driven through
the same unified input interface. In Pilot mode, `InputManager` sends a `ShipCommand` with the player's input each tick
(`system-netcode/system-command_input.md`). In Tactical mode it sends a neutral command
(no thrust, no fire, aim held); the server applies it before AI runs, so active orders
driven by `AIPilot` override it.
On returning to Pilot, player input resumes immediately.

**Attack orders on the player ship (F3, 2026-11-27):** `request_tactical_attack` works on the
player ship like on any fleet ship: its behavior node (`AIController`, attack-only on the
player ship) flies MAINTAIN\_DISTANCE around the target through `AIPilot`, aims with lead, and
fires its primary group within `fire_angle_threshold`. The player ship is not in the escort
queue; for firing it uses the queue stance (`StanceController` pushes the queue stance to the
player ship; HOLD\_FIRE = fly and aim, no fire). The order ends when the target dies
(`navigation_order_completed`), on `request_tactical_stop`, on a move order, or by N-20.

**N-20 (user decision 2026-11-24):** the player's direct control in Pilot mode always cancels
the player ship's own pending tactical orders. The server does it when it applies a Pilot-mode
command (`system-netcode/system-command_input.md §3` step 6). Other fleet ships keep their orders.
When the player ship led a group move (§5.10), the group's followers end their order at once
(`navigation_order_completed`); escorts then fall back to normal formation on the player ship.

### 5.10 Group Move (F4, user decisions 2026-11-27)

A move order (`request_tactical_move`) moves its ships **as a unit**. The server builds the
group after the ownership check (`RequestRouter`, then `GroupMove`, per instance: only the
ships of the order that are in one instance form that instance's group). A player can only
group ships they own (the ownership check rejects the whole order otherwise).

**Leader.** The player ship if it is in the order; else the first ship of the escort queue
that is in the order; else the first ship of the order (selection order).

**Slots.** The other ships (followers) hold escort formation slots (`FormationResource`,
§3) around the leader, in the leader's **path heading** frame (the direction of the leader's
current path segment, so the frame turns only at waypoints and is the heading toward the
destination on the last segment). Slot assignment: when the player ship leads, an escort
follower keeps its own queue slot index (the same slot `FormationController` gives it, so
escorts that follow by formation never share a slot with a group follower) and other
followers take the indices after the queue length; otherwise followers take slots 0, 1, …
in escort queue order first, then in order order. Slots past the slot count use extra rows
(§4 Formation State).

**Group speed.** The leader's speed is limited to `group_speed_fraction` × the lowest
cruise speed of the group (GameplayBalance). Cruise speed of a ship = the lower of its
`max_speed` and its real top speed under autopilot thrust (`autopilot_thrust_fraction` ×
`thruster_force` / `mass` / `linear_damp`). The fraction leaves the slowest follower speed to
close gaps. When the player ship alone gets a move order, the group speed also counts the
escorts that will follow it in formation (in the queue, not away, in the instance, within
the slot count). A one-ship order with no followers is not limited (its own cruise speed).

**Path.** The leader plans one path when the order arrives: a straight-line check against
the obstacle circles of the instance (asteroids, stations; only radius ≥
`group_obstacle_min_radius`), inflated by `group_path_clearance`; a blocked segment gets a
waypoint around the first blocking circle and both halves are checked again (to
`group_path_max_depth`). The leader re-checks the segment ahead every `group_replan_sec`
and plans again from its position when it is blocked. Details: `system-ai_pilot.md` §4.1.

**Followers dodge by themselves.** A follower whose slot point, or its line to the slot,
is blocked by any obstacle (inflated by `group_avoid_clearance`) flies to a point around that
obstacle and then back to its slot. Only that ship computes it, every
`group_avoid_check_sec`.

**Arrival.** The leader stops at the destination; each follower stops at its slot around
the stopped leader. Each ship emits `navigation_order_completed` on its own arrival
(EscortQueue clears its away flag, §5.6). A fleet ship that is not an escort then holds at its
arrival point (`system-ai_behavior.md` §5).

**Ending early.** When the leader's order ends before arrival (stop, a new order, attack,
N-20), every follower ends its order at once and emits `navigation_order_completed`.
When the leader is destroyed, followers continue to their slot at the destination.
`queue_mode` `"append"` is handled as `"replace"` (as before F4: there is no order queue).
Stop, attack, warp forming up (`system-warp_transition.md §2.5`) are unchanged.

**Path display.** While a group order is active, the leader's `AIPilot` emits
`group_path_changed(leader, path)` on its instance bus ([I+M owner]: mirrored to the
leader's owner) with the remaining waypoints (last = destination) when it plans, passes a
waypoint or re-plans, and an empty path when the order ends. In Tactical mode `ShipPips` draws
a line from the leader through the waypoints (`UITokens.GROUP_PATH_LINE`,
`GROUP_PATH_WIDTH`), a dot on each waypoint (`GROUP_PATH_WAYPOINT`, `GROUP_PATH_DOT_RADIUS`)
and a ring on the destination (`GROUP_PATH_DEST_RADIUS`).

---

## 6. Signals

All signals route through `GameEventBus`. Local Godot signals between parent/child nodes within the FleetCommand scene tree do not go through the bus.

| Signal | Payload | Emitted By | Listened By |
|---|---|---|---|
| `game_mode_changed` | `old_mode: String, new_mode: String` | `PlayerState` | `GameCamera`, `FormationController`, `SelectionState`, `TacticalUI`, any system that is mode-aware |
| `tactical_selection_changed` | `ship_ids: Array[int]` | `SelectionState` | `ShipPips` (selected rings) |
| `tactical_drag_box_changed` | `rect: Rect2, ship_ids: Array, additive: bool` | `TacticalInputHandler` | `ShipPips` (drag box, preview rings) |
| `context_menu_requested` | `ship_id: int, screen_pos: Vector2` | `TacticalInputHandler` | `TacticalUI` |
| `request_tactical_move` | `ship_ids: Array[int], destination: Vector3, queue_mode: String` | `TacticalInputHandler` | `AIPilot`, `EscortQueue` |
| `request_tactical_attack` | `ship_ids: Array[int], target_id: int, queue_mode: String` | `TacticalInputHandler`, `StanceController` | `AIPilot`, `EscortQueue` |
| `request_tactical_mine` | `ship_ids: Array[int], asteroid_id: int, queue_mode: String` | `TacticalInputHandler` | (Future) `MiningController`, `EscortQueue` |
| `request_tactical_stop` | `ship_ids: Array[int]` | `TacticalInputHandler`, `EscortQueue` | `AIPilot`, `EscortQueue` |
| `request_tactical_set_stance` | `ship_id: int, stance: int` | `TacticalUI` (context menu) | `StanceController` |
| `request_tactical_set_escort_stance` | `stance: int` | `TacticalUI` (escort panel) | `EscortQueue` |
| `request_tactical_add_to_escort` | `ship_id: int` | `TacticalUI` (context menu) | `EscortQueue` |
| `request_tactical_remove_from_escort` | `ship_id: int` | `TacticalUI` (context menu) | `EscortQueue` |
| `escort_queue_changed` | `ship_ids: Array[int]` | `EscortQueue` | `TacticalUI` (escort panel) |
| `escort_stance_changed` | `stance: int` | `EscortQueue` | `TacticalUI` (escort panel) |
| `request_formation_destination` | `ship_id: int, destination: Vector3, facing: Vector3` | `FormationController` (`facing` = leader heading, F3), `WarpFormUp` (travel heading) | `AIPilot` |
| `request_group_move` | `group_id: int, ship_ids: Array[int], offsets: Array[Vector3], speed: float` | `GroupMove` (server, after `request_tactical_move`; `ship_ids[0]` = leader, `offsets[i]` = slot offset of `ship_ids[i]`, leader frame; `speed` = leader speed limit) | `AIPilot` |
| `group_path_changed` | `leader: Node, path: Array[Vector3]` | `AIPilot` of the leader ([I+M owner]; empty = order ended) | `ShipPips` (Tactical path line) |
| `navigation_order_completed` | `ship_id: int` | `AIPilot` (move, group follower), `AIController` (attack) | `EscortQueue`, `AIController` (hold point) |
| `ship_damaged` | `victim: Node, attacker: Node` | Ship damage pipeline | `StanceController` |
| `ship_destroyed` | `ship: Node, position: Vector3, faction: String` | Ship damage pipeline | `SelectionState`, `EscortQueue` |
| `player_ship_changed` | `ship: Node` | `PlayerState` | `InputManager`, `FormationController` |

**`queue_mode` values:** `"replace"` cancels existing orders before applying the new one. `"append"` adds behind existing orders. Default is `"replace"`; `Shift` at right-click makes it `"append"`.

---

## 7. Performance Instrumentation

Fleet Command is input-triggered and low-frequency. Instrument the following spans:

| Metric | Name |
|---|---|
| Mode switch (Tab key to signal emission) | `FleetCommand.mode_switch` |
| Right-click classification and dispatch | `FleetCommand.right_click_dispatch` |
| Escort queue add/remove operation | `FleetCommand.escort_queue_op` |
| Formation tick (full per-member pass) | `FleetCommand.formation_tick` |
| Group path planning, re-plan and follower avoidance checks (F4) | `AIPilot.path_plan` |
| Defensive fan-out response | `FleetCommand.stance_response` |

Counters sampled on relevant signals:

| Counter | Name |
|---|---|
| Current selection size | `FleetCommand.selection_size` |
| Escort queue size | `FleetCommand.escort_queue_size` |

---

## 8. Files

```
/core/
    /resources/
        /fleet/
            FormationResource.gd
            FormationSlotResource.gd

/gameplay/
    /fleet_command/
        InputManager.gd
        TacticalInputHandler.gd
        SelectionState.gd
        EscortQueue.gd
        FormationController.gd
        StanceController.gd
        GroupMove.gd             ← F4: server, builds the group of a move order (leader, slots, speed)
        FleetCommand.tscn        ← scene root; composes the above nodes
    /ai/
        GroupPath.gd             ← F4: obstacle circles, straight-line check, waypoint planning

/ui/
    /tactical/
        SelectionBox.gd          ← drag-select visual (CanvasLayer)
        ContextMenu.gd           ← multilevel menu; Stance / Escort submenus
        EscortPanel.gd           ← visible only when queue is non-empty; queue stance selector
        TacticalUI.tscn

/content/
    /formations/
        /v_wing/
            v_wing.tres          ← FormationResource (is_default = true)
```

Files modified by this system:

- `/core/GameEventBus.gd` — add all signals listed in Section 6
- `../system-game_event_bus/system-game_event_bus.md` — document the new signals
- `../system-ship/system-ship.md` — add `default_stance` field to `ShipClassResource` definition

---

## 9. Dependencies

| Dependency | Why |
|---|---|
| `GameEventBus.gd` | Every order, queue change, mode change, and stance change is a signal |
| `PerformanceMonitor.gd` | Required instrumentation contract |
| `GameCamera` (`Camera3D`) | Must respond to `game_mode_changed` by releasing follow / re-following and adjusting zoom |
| `AIController.gd` | Receives all order signals; emits `navigation_order_completed`; reads effective stance via `StanceController`; drives ships through the unified input interface |
| `PlayerState` (autoload) | `FormationController` reads the player ship's position and yaw each formation tick |
| Ship damage pipeline | Must emit `ship_damaged(victim, attacker)` and `ship_destroyed` |
| `player_fleet`, `enemies`, `asteroids` groups | Target classification depends on correct group membership |
| `ShipClassResource.default_stance` | Requires minor addition to the Ship spec |

---

## 10. Assumptions

1. **Fleet composition.** How ships join `player_fleet` is outside this spec.
2. **Selection visual feedback.** Required behaviorally; visual mechanism is the UI system's concern.
3. **Order destination markers.** Required behaviorally; visual mechanism deferred.
4. **Context menu layout.** Multilevel with Stance + Escort submenus is required; visual styling is the UI system's concern.
5. **Escort panel layout.** Panel is visible only when queue is non-empty. Stance selector lives in the panel. Ship representation and ordering are UI concerns.
6. **Formation tick rate.** Approximately 0.25 seconds is a starting value; tune after playtesting.
7. **Excess queue ships.** When the queue exceeds the slot count, surplus ships idle at their last position. A loose-follow fallback for these ships is a future refinement.
8. **Capability check shape.** The mechanism by which `TacticalInputHandler` determines whether a ship can attack or mine is the Ship spec's decision.
9. **Order completion signal.** `navigation_order_completed(ship_id)` from `AIController` is required for correct away-on-orders tracking. The formation tick arrival heuristic is a fallback only; it should not be the shipping path.
10. **Queue visualization.** Chain visualization for queued (appended) orders is deferred.
11. **Context menu dismissal.** Click-elsewhere and Esc both dismiss. UI concern.
12. **Formation slot count.** Determined by the default formation's slot array length. Extending the formation to support more ships requires adding `FormationSlotResource` entries — no code changes.

---

## 11. Success Criteria

### Mode & Camera

- [ ] Pressing Tab toggles between `"pilot"` and `"tactical"` mode.
- [ ] `game_mode_changed(old_mode, new_mode)` fires on every transition.
- [ ] On entering Tactical, the camera releases follow and begins a smooth zoom-out from its current position.
- [ ] On entering Pilot, the camera smoothly zooms in and re-follows the player ship.
- [ ] Player input remains live during camera transitions.

### Selection

- [ ] Only ships in `player_fleet` are selectable.
- [ ] Click selects a single ship, clearing prior selection.
- [ ] Shift-click toggles a single ship's membership without affecting other selections.
- [ ] Drag-box selects all fleet ships whose world position falls within the screen-projected quad.
- [ ] Left-click on empty space with no drag deselects all.
- [ ] Selection clears on every mode transition.
- [ ] `tactical_selection_changed(ship_ids)` fires on every change, including when cleared.
- [ ] Selected ships are visually distinct from unselected ships.
- [ ] A drag draws a visible box from the press point to the cursor until release.
- [ ] Ships inside the box show a preview ring before release; Shift-drag keeps the current selection rings.
- [ ] Selected ships show a ring around their pip (system-ui_design.md, Ship Pips).
- [ ] A destroyed ship is removed from the selection automatically.

### Right-Click Dispatch

- [ ] Right-click on empty space emits `request_tactical_move` with a `Vector3` destination at `Y = 0`.
- [ ] Right-click on an enemy emits `request_tactical_attack`.
- [ ] Right-click on an asteroid emits `request_tactical_mine`.
- [ ] Right-click on a fleet ship opens the multilevel context menu, regardless of mode or selection state.
- [ ] Orders are dispatched only to ships capable of them.
- [ ] Every order signal carries a `queue_mode` of `"replace"` or `"append"`.
- [ ] Default `queue_mode` is `"replace"`; Shift at right-click makes it `"append"`.
- [ ] Pressing `S` with a non-empty selection emits `request_tactical_stop`.
- [ ] Orders with an empty selection are silently ignored.

### Context Menu

- [ ] The menu has two top-level entries: Stance and Escort.
- [ ] The Stance submenu is hidden when the target ship is in the escort queue.
- [ ] The Escort submenu shows "Add to escort" if the ship is not in the queue.
- [ ] The Escort submenu shows "Remove from escort" if the ship is in the queue.
- [ ] The menu works in both Pilot and Tactical modes.

### Escort Queue

- [ ] Adding a ship appends it to the next available slot.
- [ ] Adding a ship cancels any active orders for that ship immediately via `request_tactical_stop`.
- [ ] Removing a ship compacts remaining slot indices.
- [ ] Removing a ship resets its per-ship stance to `DEFENSIVE`.
- [ ] `escort_queue_changed(ship_ids)` fires on every add and remove.
- [ ] The escort panel is visible if and only if the queue is non-empty.
- [ ] Queue order is insertion order. No manual reordering.
- [ ] Ships past the formation slot count remain in the queue but receive no slot destination.

### Formation

- [ ] In Pilot mode, queue members not away on orders receive a `request_formation_destination` signal each formation tick.
- [ ] Slot destination is the player ship's position plus the slot's offset rotated by the player ship's yaw.
- [ ] In Tactical mode, the formation tick is halted.
- [ ] A queue member that receives a tactical order is marked away on orders; its slot is reserved but empty.
- [ ] When a queue member's order completes or is stopped, it returns to the same slot on the next formation tick.

### Stance

- [ ] Every fleet ship has an effective stance: `HOLD_FIRE`, `DEFENSIVE`, or `AGGRESSIVE`.
- [ ] Default stance is `DEFENSIVE` unless `ShipClassResource.default_stance` specifies otherwise.
- [ ] Setting stance on a non-escort ship via the context menu emits `request_tactical_set_stance(ship_id, stance)`.
- [ ] Setting stance on the escort queue via the escort panel emits `request_tactical_set_escort_stance(stance)`.
- [ ] A ship in the queue reports its effective stance as the queue's stance, overriding any per-ship value.
- [ ] When a queue member is damaged and queue stance is `DEFENSIVE`, every queue member receives `request_tactical_attack` targeting the attacker.
- [ ] A damaged non-queue fleet ship does not trigger Defensive fan-out.

### Player Ship Routing

- [ ] In Pilot mode, player keyboard/mouse drives the player ship via the unified input interface.
- [ ] In Tactical mode, `InputManager` writes nothing to the player ship's input interface.
- [ ] The player ship is selectable, drag-selectable, and orderable like any AI ship.
- [ ] On switching back to Pilot, player input resumes immediately.

### Architectural

- [ ] Fleet Command holds no direct references to `AIController`, Ship, or any other system.
- [ ] All world-space positions in order payloads are `Vector3` with `Y = 0`.
- [ ] `request_formation_destination` does not mark a ship as away on orders.
- [ ] `StanceController.get_effective_stance(ship_id)` is the single lookup point for stance — callers never inspect the queue directly.
- [ ] `GameCamera` is never parented to any ship during any mode.
- [ ] All PerformanceMonitor metrics listed in Section 7 are registered and sampled.
- [ ] All formation data is editable in the Godot Inspector without opening a script.
