# Fleet Command & Tactical Mode
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

Fleet Command is the system that lets the player command their fleet. It owns the **Tactical mode** interface (selection, orders), the **escort queue** — a player-curated ordered list of ships that fly in formation with the player in Pilot mode — and the **stance system** that governs each ship's combat disposition.

It is the translation layer between player intent and the event buses. The player clicks, drags, right-clicks, and uses context menus (Tactical mode); Fleet Command translates those actions into signals. It does not fly ships or run AI logic — it emits orders and `AIPilot` / `AIController` act on them.

**Design goals:**

- The player commands their fleet with RTS conventions in Tactical mode: drag-select, right-click on world, context menu on fleet ships. A player selects and orders only their own ships (R1b, B-9).
- The player's own ship is just another fleet ship — selectable, orderable, and subject to the same signals as AI ships.
- Mode switching (`Tab`) is a signal, not a polled variable — every system that cares listens to `game_mode_changed`.
- Escort is **opt-in and explicit**: ships only fly formation with the player after the player adds them to the escort queue via context menu.
- Stance is **scope-aware**: per-ship when the ship is an independent fleet member; queue-shared when the ship joins the escort.
- Cross-system communication goes through signals on the scoped buses (`GameEventBus` client side, `LocationEventBus` per instance). Exceptions as built: see §2 "Direct reads (deviation)".

**Outside this system's scope:**

- How AIPilot interprets orders and drives ship input. Stance is Fleet Command's concept; acting on it is `AIController`'s responsibility (`system-ai_behavior.md` §4.1).
- How a ship becomes part of the player's fleet. Fleet membership is determined by `player_fleet` group membership, established elsewhere.
- Visual design of the context menu, escort panel, or selection indicators. Those are the UI system's concern.
- Camera pan controls (edge-scroll, WASD). Owned by the Camera spec.

---

## 2. Architecture

As built (R1b, B-25):

```
Main scene (client)
├── GameCamera (Camera3D)
├── FleetCommandLayer (Node, FleetCommandLayer.gd)
│   ├── InputManager              ← one ShipCommand per tick (+ CommandSender child)
│   ├── TacticalInputHandler      ← selection, right-click dispatch, context menu trigger, Stop key
│   └── SelectionState            ← current selected ship ids; pruned on ship_destroyed
└── TacticalUI (CanvasLayer)
    ├── ContextMenu (PopupMenu)   ← multilevel menu on right-click of an own fleet ship
    └── EscortPanel (Control)     ← visible only when escort queue is non-empty

Session (autoload, server) → PlayerRecord (one per peer)
    ├── EscortQueue               ← ordered list of escort members; queue-shared stance
    ├── StanceController          ← per-ship stance; Defensive fan-out; pushes ship_stance_changed
    └── FormationController       ← formation tick; pushes slot destinations
```

The drag-select box is drawn by `ShipPips` (Q6), not a SelectionBox control.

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
| `StanceController` | Stores per-ship stance for non-escort fleet ships (fallback: the ship class `default_stance`); triggers Defensive fan-out on `ship_damaged`; pushes each ship's effective stance |

### Direct reads (deviation, R1b B-19)

These server-side reads and calls cross system lines without a signal. They are kept: all are
on the server, inside one process, and a signal round trip would add a frame of delay or a
request/answer pair for a plain read (decisions_log 2026-11-28 R1b).
- `EscortQueue`, `StanceController` call `Session.router.emit_server` / `emit_to_ship` (their
  own orders and stance pushes; the router is the server's emit path).
- `FormationController` and `GroupMove` read the player ship and fleet ships (position, yaw,
  `AIPilot.cruise_speed()`) through `PlayerRecord` / the instance registry.
- `AIPilot` (group follower) reads its leader's node and `AIPilot` through the instance
  registry every frame (`system-ai_pilot.md` §4.1).
- Session reads `AIController.has_tactical_order()` for N-20 and the F4 command rule.

### Responsibility Split

| Concern | Owner |
|---|---|
| Tab key → mode switch | `PlayerState` (mode owner, P2) |
| Drag-select, click-select, shift-click (own ships only) | `TacticalInputHandler` |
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
| Stance → combat behavior | `AIController` (`system-ai_behavior.md` §4.1) |
| Order → ship input interface | `AIPilot` |
| Capability check (can this ship attack? mine?) | Not built (R1b, B-13: deferred; every selected ship gets the order) |

---

## 3. Resource Definitions

As built (R1b, B-24): one resource class, `FormationData` (`core/resources/FormationData.gd`).
The only formation is `content/formations/v_wing/formation.tres`; `FormationController` loads
that fixed path (there is no `is_default` field and no formation choice yet).

### FormationData

| Field | Type | Description |
|---|---|---|
| `display_name` | String | Human-readable label. |
| `slots` | Array of Dictionary | Ordered slots, each `{ "role": String, "offset": [x, y, z] }`. `role` is a label only (code does not read it). `offset` is in the leader's local frame, `Y = 0`, `+X` right, `+Z` behind. Index = assignment order: slot 0 goes to the first queue member, and so on. |

The slot count determines the effective formation size. Queue members past the slot count remain in the queue but receive no formation destination and fly idle at their last position.

### Default Stance

A ship's default per-ship stance is the `default_stance` field of its class resource (`ShipDefinition`, R1b B-12). It is an integer matching the `Stance` enum values (`HOLD_FIRE = 0`, `DEFENSIVE = 1`, `AGGRESSIVE = 2`), default `DEFENSIVE`. `StanceController` records it when an owned ship spawns and uses it when the ship has no per-ship stance.

---

## 4. Data Model

### Mode State

`PlayerState` owns the current game mode (`"pilot"`, `"tactical"` or `"galaxy_map"`) and is the only emitter of `game_mode_changed` (audit N-13, revision P2). It handles the Tab and galaxy-map keys; other systems ask for a change with `PlayerState.request_mode()`. The value is never read by polling — systems that care receive `game_mode_changed` and maintain their own local state.

### Selection State

`SelectionState` tracks an ordered set of ship `net_id`s representing the current selection. It is cleared on every `game_mode_changed` transition and prunes dead ships automatically when `ship_destroyed` fires. The selection is always a subset of ships in the `player_fleet` group.

### Escort Queue

`EscortQueue` holds an ordered list of ship `net_id`s. Insertion order determines slot index: the first ship added is slot 0. Slot indices are derived from list position — there is no separate stored mapping.

One `Stance` value applies to every ship in the queue. When a ship joins the queue, its per-ship stance is cleared and the queue stance takes effect. When a ship leaves the queue, its per-ship stance is cleared, so it falls back to its class `default_stance` (R1b; `DEFENSIVE` for every current class) — the prior per-ship value is not restored.

A queue member that receives a tactical move or attack order is marked **away on orders**. Its slot remains reserved but empty — no other queue member shifts into it. When the away member's order completes or is stopped, it returns to its original slot on the next formation tick. Dock orders mark a ship away too (`request_tactical_dock`, built D2): `DockingService` ends the dock with `navigation_order_completed`, which clears the flag. Mine orders do not mark a ship away (R1b, B-5: no system acts on them, so nothing would ever clear the flag).

### Stance

The `Stance` enum has three values:

| Value | Behavior |
|---|---|
| `HOLD_FIRE` | Never engages on its own: no pursue, no orbit, no fire. Still follows orders and formation. |
| `DEFENSIVE` | Does not seek combat. Engages a contact that damaged it. Escorts: when a queue member or the player ship is damaged, all queue members fan out to attack the attacker (§5.8). |
| `AGGRESSIVE` | Engages any enemy in detection range (`detection_groups`), also while en route on a move order or in formation; then returns to the order / formation. |

The rules apply to idle fleet ships too (R1b, user decision 2026-11-28; before R1b an idle fleet ship attacked at every stance). Details: `system-ai_behavior.md` §4.1.

`StanceController` stores per-ship stance for non-escort ships. For ships in the escort queue (and the player ship, §5.9), the effective stance is always the queue's shared stance. `StanceController.get_effective_stance(ship_id)` is the single server lookup; the AI does not look it up: `StanceController` pushes the effective stance to the ship as `ship_stance_changed` on its instance bus (on spawn, on a stance change, on a queue change) (R1b, B-31).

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
`facing: Vector3`: the AI turns the nose to `facing` near the slot (FormationController sends
the leader heading, F3); `Vector3.ZERO` = hold the current heading near the slot (R1b, B-18).

---

## 5. Behavioral Descriptions

### 5.1 Mode Transition (Tab Key)

Pressing Tab toggles between `"pilot"` and `"tactical"` and emits
`game_mode_changed(old_mode, new_mode)` on `GameEventBus`. All downstream state changes
are signal-driven; no system polls the mode.

**On entering Tactical:** the player ship gets a neutral command (no thrust, no fire), selection clears,
camera releases to free-pan, and the tactical UI activates. Formation keeps running while
the player ship has a tactical move order (F4, user decision 2026-11-27: escorts in the
queue that are not away on orders follow the player ship as in Pilot mode). While the player
ship is idle in Tactical, formation does not tick and escorts hold their last slot point
(they do not move, the player ship does not move either). Decision F4: an escort that
completed its own order in Tactical stays at its destination until the player ship moves
again (move order or Pilot mode); with formation always on it would fly back at once.

**On entering Pilot:** player input resumes, selection clears, formation resumes, and
the camera re-follows the player ship.

**System map open (R1b, B-11, user decision 2026-11-28):** while the system map is open
(`system_map_toggled(true)`), `InputManager` sends a neutral command (no thrust, no fire), as
for the galaxy map and the warp cinematic.

**Drag box and preview (Q6).** A left press becomes a drag when the mouse moves
`tactical_drag_threshold_px` (GameplayBalance, 8 px, R1b B-32) from the press point with the button held. While dragging,
`TacticalInputHandler` emits `tactical_drag_box_changed(rect, ship_ids, additive)` on each
motion and on a Shift press/release: `rect` = the screen rectangle (viewport canvas
coordinates, the same space as `InputEvent.position` and `Camera3D.unproject_position`;
with the 2x `content_scale_factor` both are in UI units), `ship_ids` = the `player_fleet`
ships the local player owns whose projected position is inside it (the same test as the release), `additive` =
Shift held. On release (or mode change) it emits once with `Rect2()` (zero size = ended),
then applies the selection as before (Shift adds, else replace; empty box without Shift
clears). `ShipPips` draws the box (`UITokens.DRAG_BOX_FILL` / `DRAG_BOX_BORDER`) and a
preview ring (`UITokens.PIP_PREVIEW_RING`) on each ship in the box. Preview of the result:
without Shift, current selected rings are hidden for ships outside the box (they will be
dropped); with Shift they stay, and box ships not yet selected get the preview ring.

### 5.2 Drag-Box Selection

Drag-box selection projects each own fleet ship's position to the screen (R1b, B-32 wording)
and selects the ships whose projected point is inside the rectangle. Click selects a single ship
(physics ray under the cursor). Shift-click toggles membership without affecting other
selections. Selection changes emit `tactical_selection_changed`.

**Own ships only (R1b, B-9):** selectable = in `player_fleet` and owned by the local player
(`owner_peer` = the local peer; on the server / single player also `owner_peer` 0, which the
server gives to its own peer). Another player's fleet ships are not selectable and get no
context menu (a right-click there is a move order). The server `RequestRouter` still rejects
any order for a ship the sender does not own.

### 5.3 Right-Click Dispatch

Right-click is **target-type-dispatched**, not selection-gated. `TacticalInputHandler`
classifies the target under the cursor and emits the appropriate order signal:

- Fleet ship → opens context menu
- Enemy → `request_tactical_attack`
- Asteroid → `request_tactical_mine`
- Station → `request_tactical_dock(selection, station_key)` (checked before the empty-space move; `system-docking.md` §11.4)
- Empty space → `request_tactical_move` (after ray-plane intersection at `Y = 0`)

Empty selections are silently ignored. There is no capability filter (B-13, deferred). All
world-space destinations are `Vector3` with `Y = 0`. Every order is sent with `queue_mode`
`"replace"` (there is no order queue; Shift-append is out of scope, `docs/todo.md`, user
decision 2026-11-28 B-8). The `S` key stops all selected ships.

### 5.4 Context Menu

In Tactical mode, right-clicking an own fleet ship opens a multilevel context menu at cursor
position with Stance and Escort submenus. Stance is disabled (shown grey, R1b B-30) for
escort-queue members (queue stance is set via the escort panel). Escort shows "Add" or
"Remove" depending on membership (the player ship: a disabled "(Player ship)" entry). The menu
works regardless of current selection. **Tactical only** (user decision 2026-11-28, B-7): in
Pilot mode right-click is secondary fire.

### 5.5 Escort Queue Operations

**Adding a ship** cancels its active orders, appends it to the queue, clears its per-ship
stance, and emits `escort_queue_changed`. On the next formation tick it flies to its
assigned slot.

**Removing a ship** compacts remaining slot indices, clears its per-ship stance (class
default, §4), emits `escort_queue_changed`, and sends `request_tactical_stop` for the ship
(R1b, B-4): its AI drops the formation goal and any order, moves its anchor to its position
and acts as a normal fleet ship at its stance.

**Queue stance change** emits `escort_stance_changed`; `StanceController` is the single
lookup point for effective stance. Slot assignment and compaction are in `EscortQueue.gd`.

### 5.6 Away-on-Orders Tracking

When a queue member receives a tactical order, it is marked away on orders and its slot
is reserved but empty. When the order completes or is stopped, the away flag clears and
the ship returns to formation on the next tick. Order completion is signalled by
`navigation_order_completed(ship_id)` from `AIPilot` (move) or `AIController` (attack). There
is no fallback heuristic. Autonomous engagement (Aggressive / Defensive self-defence) is not an
order and does not mark a ship away.

### 5.7 Formation Tick

`FormationController` ticks at approximately 0.25 seconds in Pilot mode, and in Tactical
mode while the player ship has a tactical move order (§5.1, F4). Each tick
reads the escort queue, computes world-space slot destinations from the player ship's
position and yaw, and emits `request_formation_destination` for present members. Ships
past the slot count idle at their last position. `request_formation_destination` is a
distinct signal that does not mark ships as away on orders. Slot math is in
`FormationController.gd` with the slots of `content/formations/v_wing/formation.tres`.

### 5.8 Defensive Stance Fan-Out

When `ship_damaged` fires, `StanceController` checks whether the victim is a queue member
or the owner's player ship (R1b, B-1: escorts defend the player ship) and whether the queue
stance is `DEFENSIVE`. If so, every queue member receives `request_tactical_attack` targeting
the attacker. Each member becomes away on orders; their slots are reserved but empty. When
the attacker is destroyed or the order is stopped, members return to formation. The fan-out
is sent again on every hit; a ship already attacking that target ignores the repeat (B-2).

Aggressive engagement and Defensive self-defence are owned by `AIController`
(`system-ai_behavior.md` §4.1). Hold Fire: `AIController` never engages on its own.

### 5.9 Player Ship Routing

The player ship is a fleet ship like any other — selectable, orderable, and driven through
the same unified input interface. In Pilot mode, `InputManager` sends a `ShipCommand` with the player's input each tick
(`system-netcode/system-command_input.md`). In Tactical mode it sends a neutral command
(no thrust, no fire, aim held). While the ship has a tactical order the server does not copy
that neutral command into the ship (R1b B-16: it would replace the AI inputs, which act one
frame late; `system-command_input.md` §3 step 3).
On returning to Pilot, player input resumes immediately.

**Attack orders on the player ship (F3, 2026-11-27):** `request_tactical_attack` works on the
player ship like on any fleet ship: its behavior node (`AIController`, attack-only on the
player ship) flies MAINTAIN\_DISTANCE around the target through `AIPilot`, aims with lead, and
fires its primary group within `fire_angle_threshold`. The player ship is not in the escort
queue; for firing it uses the queue stance (`StanceController` pushes the queue stance to the
player ship; an attack order fires at every stance, also HOLD\_FIRE: `system-ai_behavior.md` §4.1, R2). The order ends when the target dies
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

**Group speed.** The leader's speed is limited to `group_speed_fraction` (0.9, kept by user decision 2026-11-28, B-10) × the lowest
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

Client signals (`[G]`) are on `GameEventBus`; requests reach the server through `RequestRouter`; order and ship signals are on the ship's instance `LocationEventBus` (`[I]`, core_spec §5.1; scopes in `SIGNAL_CATALOG.md`). Local Godot signals between parent/child nodes do not go through a bus (EscortQueue → PlayerRecord).

| Signal | Payload | Emitted By | Listened By |
|---|---|---|---|
| `game_mode_changed` | `old_mode: String, new_mode: String` | `PlayerState` | `GameCamera`, `FormationController`, `SelectionState`, `TacticalUI`, any system that is mode-aware |
| `tactical_selection_changed` | `ship_ids: Array[int]` | `SelectionState` | `ShipPips` (selected rings) |
| `tactical_drag_box_changed` | `rect: Rect2, ship_ids: Array, additive: bool` | `TacticalInputHandler` | `ShipPips` (drag box, preview rings) |
| `context_menu_requested` | `ship_id: int, screen_pos: Vector2` | `TacticalInputHandler` | `TacticalUI` |
| `request_tactical_move` | `ship_ids: Array[int], destination: Vector3, queue_mode: String` | `TacticalInputHandler` | `AIPilot`, `EscortQueue` |
| `request_tactical_attack` | `ship_ids: Array[int], target_id: int, queue_mode: String` | `TacticalInputHandler`, `StanceController` | `AIPilot`, `AIController`, `EscortQueue` |
| `request_tactical_mine` | `ship_ids: Array[int], asteroid_id: int, queue_mode: String` | `TacticalInputHandler` | (Future) `MiningController` |
| `request_tactical_stop` | `ship_ids: Array[int]` | `TacticalInputHandler`, `EscortQueue` (add, remove), Session (N-20) | `AIPilot`, `AIController`, `EscortQueue` |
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
| `ship_stance_changed` | `ship_id: int, stance: int` | `StanceController` (server, on the ship's instance bus) | `AIController` |
| `ship_damaged` | `victim: Node, attacker: Node, amount: float` | `DamageResolver` | `StanceController` (fan-out), `AIController` (Defensive self-defence) |
| `ship_destroyed` | `ship: Node, position: Vector3, faction: String` | `DamageResolver`, `LocationBoundary` (ship lost) | `SelectionState`, `EscortQueue`, `StanceController` |
| `player_ship_changed` | `ship: Node` | `PlayerState` | `InputManager`, `FormationController` |

**`queue_mode` values:** `"replace"` (the only value sent). `"append"` is reserved for an order queue (not built, `docs/todo.md`); receivers treat it as `"replace"`.

---

## 7. Performance Instrumentation

Fleet Command is input-triggered and low-frequency. Instrument the following spans:

| Metric | Name |
|---|---|
| Mode switch (`PlayerState.request_mode`: emission of `game_mode_changed` with all its listeners) | `FleetCommand.mode_switch` |
| Right-click classification and dispatch | `FleetCommand.right_click_dispatch` |
| Escort queue add/remove operation | `FleetCommand.escort_queue_op` |
| Formation tick (full per-member pass) | `FleetCommand.formation_tick` |
| Group path planning, re-plan and follower avoidance checks (F4) | `AIPilot.path_plan` |
| Defensive fan-out response | `FleetCommand.stance_response` |

Counters sampled on relevant signals:

| Counter | Name |
|---|---|
| Current selection size (client, `SelectionState` on every change) | `FleetCommand.selection_size` |
| Escort queue size (server, the local player's `EscortQueue` on every change) | `FleetCommand.escort_queue_size` |

---

## 8. Files

```
/core/resources/
    FormationData.gd
    ShipDefinition.gd           ← default_stance (R1b)

/gameplay/
    /fleet_command/
        FleetCommandLayer.gd/.tscn ← client scene root: InputManager, TacticalInputHandler, SelectionState
        InputManager.gd
        TacticalInputHandler.gd
        SelectionState.gd
        EscortQueue.gd           ← server, child of PlayerRecord
        FormationController.gd   ← server, child of PlayerRecord
        StanceController.gd      ← server, child of PlayerRecord
        GroupMove.gd             ← F4: server, builds the group of a move order (leader, slots, speed)
    /ai/
        GroupPath.gd             ← F4: obstacle circles, straight-line check, waypoint planning

/ui/
    /tactical/
        ContextMenu.gd           ← multilevel menu; Stance / Escort submenus
        EscortPanel.gd           ← visible only when queue is non-empty; queue stance selector

/content/
    /formations/
        /v_wing/
            formation.tres       ← FormationData (the only formation; fixed path)

/test/
    StanceCheck.tscn             ← R1b headless check (stances, repeat attack, contact lost, removed escort)
```

---

## 9. Dependencies

| Dependency | Why |
|---|---|
| `GameEventBus.gd`, `LocationEventBus` | Every order, queue change, mode change, and stance change is a signal |
| `PerformanceMonitor.gd` | Required instrumentation contract |
| `GameCamera` (`Camera3D`) | Must respond to `game_mode_changed` by releasing follow / re-following and adjusting zoom |
| `AIController.gd`, `AIPilot.gd` | Receive the order signals; emit `navigation_order_completed`; `AIController` receives the effective stance (`ship_stance_changed`); drive ships through the unified input interface |
| `PlayerState` (autoload) | `FormationController` reads the player ship's position and yaw each formation tick |
| Ship damage pipeline | Must emit `ship_damaged(victim, attacker)` and `ship_destroyed` |
| `player_fleet`, `enemies`, `asteroids` groups | Target classification depends on correct group membership |
| `ShipDefinition.default_stance` | Ship class default stance (R1b) |

---

## 10. Assumptions

1. **Fleet composition.** How ships join `player_fleet` is outside this spec.
2. **Selection visual feedback.** Required behaviorally; visual mechanism is the UI system's concern.
3. **Order destination markers.** Required behaviorally; visual mechanism deferred.
4. **Context menu layout.** Multilevel with Stance + Escort submenus is required; visual styling is the UI system's concern.
5. **Escort panel layout.** Panel is visible only when queue is non-empty. Stance selector lives in the panel. Ship representation and ordering are UI concerns.
6. **Formation tick rate.** Approximately 0.25 seconds is a starting value; tune after playtesting.
7. **Excess queue ships.** When the queue exceeds the slot count, surplus ships idle at their last position. A loose-follow fallback for these ships is a future refinement.
8. **Capability check shape.** Not built (B-13, deferred). When built, the mechanism by which `TacticalInputHandler` determines whether a ship can attack or mine is the Ship spec's decision.
9. **Order completion signal.** `navigation_order_completed(ship_id)` from `AIController` is required for correct away-on-orders tracking. The formation tick arrival heuristic is a fallback only; it should not be the shipping path.
10. **Queue visualization.** No order queue (B-8, `docs/todo.md`).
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
- [ ] Right-click on an own fleet ship in Tactical mode opens the multilevel context menu, regardless of selection state.
- ~~Orders are dispatched only to ships capable of them.~~ Deferred (B-13).
- [ ] Every order signal carries `queue_mode` `"replace"` (B-8: no append).
- [ ] A client cannot select, drag-select or open the menu on another player's ships (B-9).
- [ ] Pressing `S` with a non-empty selection emits `request_tactical_stop`.
- [ ] Orders with an empty selection are silently ignored.

### Context Menu

- [ ] The menu has two top-level entries: Stance and Escort.
- [ ] The Stance submenu is disabled when the target ship is in the escort queue.
- [ ] The Escort submenu shows "Add to escort" if the ship is not in the queue.
- [ ] The Escort submenu shows "Remove from escort" if the ship is in the queue.
- [ ] The menu opens only in Tactical mode (B-7); in Pilot mode right-click is secondary fire.

### Escort Queue

- [ ] Adding a ship appends it to the next available slot.
- [ ] Adding a ship cancels any active orders for that ship immediately via `request_tactical_stop`.
- [ ] Removing a ship compacts remaining slot indices.
- [ ] Removing a ship clears its per-ship stance (class default) and its formation goal (B-4).
- [ ] `escort_queue_changed(ship_ids)` fires on every add and remove.
- [ ] The escort panel is visible if and only if the queue is non-empty.
- [ ] Queue order is insertion order. No manual reordering.
- [ ] Ships past the formation slot count remain in the queue but receive no slot destination.

### Formation

- [ ] In Pilot mode, queue members not away on orders receive a `request_formation_destination` signal each formation tick.
- [ ] Slot destination is the player ship's position plus the slot's offset rotated by the player ship's yaw.
- [ ] In Tactical mode, the formation tick runs only while the player ship has a move order (F4).
- [ ] A queue member that receives a tactical order is marked away on orders; its slot is reserved but empty.
- [ ] When a queue member's order completes or is stopped, it returns to the same slot on the next formation tick.

### Stance

- [ ] Every fleet ship has an effective stance: `HOLD_FIRE`, `DEFENSIVE`, or `AGGRESSIVE`.
- [ ] Default stance is `DEFENSIVE` unless `ShipDefinition.default_stance` specifies otherwise.
- [ ] Setting stance on a non-escort ship via the context menu emits `request_tactical_set_stance(ship_id, stance)`.
- [ ] Setting stance on the escort queue via the escort panel emits `request_tactical_set_escort_stance(stance)`.
- [ ] A ship in the queue reports its effective stance as the queue's stance, overriding any per-ship value.
- [ ] When a queue member is damaged and queue stance is `DEFENSIVE`, every queue member receives `request_tactical_attack` targeting the attacker.
- [ ] A damaged non-queue fleet ship does not trigger Defensive fan-out (it defends itself at Defensive).
- [x] A damaged player ship triggers the fan-out at queue stance `DEFENSIVE` (`test/StanceCheck.tscn`).
- [x] Hold Fire, Defensive and Aggressive act as §4 Stance, also for idle fleet ships and en route (`test/StanceCheck.tscn`).

### Player Ship Routing

- [ ] In Pilot mode, player keyboard/mouse drives the player ship via the unified input interface.
- [ ] In Tactical mode (and while the system map is open), `InputManager` sends a neutral command; it never writes into the ship.
- [ ] The player ship is selectable, drag-selectable, and orderable like any AI ship.
- [ ] On switching back to Pilot, player input resumes immediately.

### Architectural

- [ ] Fleet Command holds no direct references to `AIController`, Ship, or any other system, except the server reads in §2 "Direct reads (deviation)".
- [ ] All world-space positions in order payloads are `Vector3` with `Y = 0`.
- [ ] `request_formation_destination` does not mark a ship as away on orders.
- [ ] `StanceController.get_effective_stance(ship_id)` is the single lookup point for stance — callers never inspect the queue directly.
- [ ] `GameCamera` is never parented to any ship during any mode.
- [ ] All PerformanceMonitor metrics listed in Section 7 are registered and sampled.
- [ ] All formation data is editable in the Godot Inspector without opening a script.
