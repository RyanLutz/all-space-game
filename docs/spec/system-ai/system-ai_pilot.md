# AI Pilot — System Specification
*Tier 2 — System Authority. No code. No internal variable names.*
*Node names and signal names are interface contracts.*

---

## 1. Overview

The AI Pilot system is the flight intelligence for every ship in the game. It reads a
ship's current physical state — position, velocity, facing — and a goal, and produces
the most physically competent set of control inputs to achieve that goal this frame.

It is not a navigation controller. It does not compute a destination and hand off to a
separate flight computer. The pilot reasons directly about the ship's momentum and
produces `input_forward`, `input_strafe`, and `input_aim_target` simultaneously, the
way a real pilot would — adjusting rotation and thrust together, not sequentially.

The result is ships that feel physical. They turn while thrusting. They brake before
arrival without overshooting. They do not slide sideways because they waited to align
before applying force.

**Every ship in the game uses this system.** Enemy ships use it to execute behavior
decisions. The player's ship uses it when autopilot is active. Escort ships use it to
hold formation. The same reasoning applies in every case.

**Design goals:**
- Ships feel like they have mass and momentum — inputs are chosen with the current
  velocity vector in mind, not just the destination direction
- Simultaneous rotation and thrust — no sequential "rotate then go" behavior
- Physics-honest braking — the pilot reads actual ship mass and thruster force to
  estimate stopping distance; no magic deceleration
- No flight-computer layer between the AI and the ship — the pilot writes inputs
  directly
- All tuning values are Resource fields — inspector-editable per ship class

---

## 2. Scene Tree

```
Any Ship (RigidBody3D)
    ├── Ship.gd          — physics, weapons, unified input interface
    └── AIPilot.gd       — physics-aware input reasoning; present on every ship
```

`AIPilot` is a child node on every ship — AI and player alike. On AI ships, the
behavior system (see `system-ai_behavior.md`) sets goals each frame. On player ships,
goals arrive from Fleet Command signals when autopilot is active. When no goal is
active on a player ship, `AIPilot` writes nothing — the player's own inputs drive
the ship directly.

**Node name contract:**
- `AIPilot` — stable name; referenced by `ShipFactory`, the behavior system, and
  Fleet Command signal handlers

**As built (F3, 2026-11-27):** `ShipFactory` adds `AIPilot` (script only, no scene) after
the behavior node on every simulated ship (not on replicas). The behavior node keeps the
name `AIController` (see `system-ai_behavior.md` §2). Sibling order matters: the behavior
node runs first in the physics frame and sets its goal, then `AIPilot` writes the inputs.
On the server the player's `ShipCommand` is applied before both (Session priority). It does
**not** override a pilot goal by order of writes: `Ship._physics_process` (the parent) applies
its forces before its children write their inputs, so AI inputs act one physics frame late,
and a copied neutral command would replace them every frame. Session therefore does not copy a
non-pilot command while the ship has a tactical order (F4 fix,
`system-netcode/system-command_input.md` §3 step 3).

---

## 3. Unified Ship Input Interface

`AIPilot` writes to the ship's unified input interface each frame when a goal is
active. The ship's physics system reads only from these values — it does not know
whether the source is a human or a pilot system.

| Field | Range | Purpose |
|---|---|---|
| `input_forward` | –1.0 to 1.0 | Thrust along ship's forward/backward axis |
| `input_strafe` | –1.0 to 1.0 | Thrust along ship's lateral axis |
| `input_aim_target` | Vector3 (XZ, Y = 0) | World-space point the ship rotates toward |
| `input_fire` | Array[bool] | Written by the behavior system, not the pilot |

`input_fire` is explicitly outside the pilot's responsibility. The pilot moves the
ship. The behavior system decides when to shoot.

---

## 4. Goal Types

The pilot system accepts one active goal at a time. Goals are set by the behavior
system or by Fleet Command signal handlers. The pilot pursues the active goal until
it is cleared or replaced.

| Goal | Set By | Description |
|---|---|---|
| REACH\_POSITION | Behavior system, Fleet Command | Fly to a world-space XZ position and arrive with near-zero velocity. A behavior goal can give the target's velocity (PURSUE: chase a moving point) and its own arrival distance (IDLE wander) |
| MAINTAIN\_DISTANCE | Behavior system | Hold a preferred distance from a moving target; close or retreat as needed; circle it in a set direction |
| HOLD\_FORMATION | Fleet Command (FormationController, WarpFormUp) | Match a continuously updated slot position relative to a leader; face the given `facing` near the slot |
| EMERGENCY\_BRAKE | `request_emergency_stop()` (method on `AIPilot`) | Bleed velocity to zero as quickly as possible |
| DOCK\_APPROACH | `DockingService` (`request_dock_goal`, built D2) | Dock flight in three modes, §4.2 |

**As built:** a behavior goal can also carry an aim point. Then `AIPilot` writes that aim
(decoupled aim, §6) and does not choose the nose direction itself. PURSUE, ENGAGE and
TACTICAL\_ATTACK give an aim point; IDLE wander does not. With no behavior goal (IDLE
pause), `AIPilot` writes zero thrust on AI ships and nothing on the player ship.

HOLD\_FORMATION reads only the destinations it is sent: it estimates the slot velocity
from two pushes in a row and extrapolates the slot between pushes. When no push arrives for
two push intervals (the leader went to Tactical mode), the slot is held still.

### 4.1 Group move (F4, 2026-11-27)

A tactical REACH\_POSITION can belong to a group (`system-fleet_command.md §5.10`).
`request_group_move(group_id, ship_ids, offsets, speed)` arrives on the bus right after the
`request_tactical_move` of the same order and turns the priority 2 goal of each listed ship
into one of two forms:

**Leader (`ship_ids[0]`) — path.** On the signal the leader plans a path from its position
to the destination (`GroupPath`): obstacle circles = asteroids (`Asteroid.nav_radius`) and
stations (`StationPlacement.nav_radius` around its mesh) of the instance with radius ≥
`group_obstacle_min_radius`, each inflated by `group_path_clearance`. A segment is blocked
when its closest point to a circle centre is inside the circle (circles that contain an end
of the segment are skipped). For the first blocking circle along the segment the detour
waypoint is the crossing point of the two tangent lines from the segment ends, on the side
with the shorter path that is not inside another circle (no crossing in front of both ends:
the point at √2 × the radius on that side); both halves are checked again, to
`group_path_max_depth` levels. It flies the waypoints in order: toward an intermediate
waypoint with a target velocity of the speed limit along the segment (no braking), passing it
within `group_waypoint_radius`; the last point is a normal REACH\_POSITION with arrival. The
desired velocity is limited to the group `speed` (and the ship's `max_speed`). Every
`group_replan_sec` it checks the segment ahead and plans again from its position when the
segment is blocked. Path heading = direction of the current segment (from the last passed
point). It emits `group_path_changed` (§8) on plan, waypoint pass, re-plan and order end.

**Follower — slot.** Target = leader position + leader path-heading frame × `offset`
(`+X` right, `+Z` behind), target velocity = leader velocity, nose = path heading near the
slot (as HOLD\_FORMATION, `formation_thrust_fraction`). It reads the leader node through the
instance registry each frame (no pushes). Every `group_avoid_check_sec` it checks the slot
point and the line to it against all obstacle circles (no minimum radius) inflated by
`group_avoid_clearance`; the checked slot point is the slot `group_avoid_lookahead_sec` ahead
(slot + leader velocity × lookahead), so a ship in its slot sees an obstacle before it reaches it: a slot point inside a circle is moved to the circle edge; a blocked
line gives a dodge point (same detour rule) that it flies to at the leader velocity until the
line is clear, then it flies to the slot again. Only a follower does this, only for itself.
- Leader arrived: the slot around the stopped leader becomes fixed; the follower arrives
  there (arrival rule §6) and emits `navigation_order_completed`.
- Leader's order ended before arrival (stop, new order, attack, N-20): the follower ends at
  once and emits `navigation_order_completed`.
- Leader destroyed: the follower flies to destination + path-heading frame × `offset`.

A new `request_tactical_move` (plain or group) also clears the ship's HOLD\_FORMATION goal
(F4 fix: an escort that completed an order flew back to its stale slot point); formation
returns with the next push, as after an attack order.

A plain `request_tactical_move` with no `request_group_move` (tests that emit on the bus)
stays a straight REACH\_POSITION with no speed limit.

Goals are mutually exclusive. A new goal replaces the current one. Priority is
determined by the override stack (Section 5), not by the pilot itself — the pilot
executes whichever goal it is given.

---

### 4.2 Dock goal DOCK\_APPROACH (`system-docking.md` §11.1, built D2)

`DockingService` pushes the goal with `request_dock_goal(ship_id, goal)` (`{}` = none). The pilot only
flies. The service decides every end (dock, clear, cancel). All points are on Y = 0. The pilot writes
only `input_forward`, `input_strafe` and `input_aim_target`.

| `mode` | Keys | Flight |
|---|---|---|
| `wait` | `point`, `facing` | Group path to `point` (planned with `GroupPath`, re-planned when blocked, speed cap = cruise). It arrives, then holds the point with the nose on `facing`. It never ends by itself. |
| `lane` | `mouth`, `hold`, `facing`, `bands` | Phase 1: group path to `mouth`, last leg at the band speed of the mouth along `facing` (INF band = cruise). Phase 2 (within `group_waypoint_radius` of the mouth): drive to `hold` with free strafe. Speed cap = `BerthDefinition.limit_at(bands, d)` and early braking for the next slower band. The aim point on the lane axis is `dock_lane_lead` metres ahead of the ship's place on the axis (inside that distance: the hold point), so a ship off the axis curves onto it. The arrival braking of `_fly` makes the stop. |
| `leave` | `point`, `facing` | `_fly` to `point` (out along the lane), nose out. The service puts `point` `dock_tolerance_m` beyond `undock_clear_m` so the braking ship passes the clear test. |

API: `has_dock_goal()`, `_on_dock_goal(ship_id, goal)`, `_dock_fly(delta)`. `has_tactical_order()` is true
while a dock goal is set, so `AIController.has_tactical_order()`, the Session command rule and N-20 see it
as an order. `request_tactical_move` / `_attack` / `_stop` clear it. A new goal ends the tactical order and
the formation goal. `request_formation_destination` is ignored while it is set. New `AIProfile` field:
`dock_lane_lead` (m, default 100).

## 5. Override Priority Stack

When multiple systems want to set a goal simultaneously, the override stack
determines which wins. The pilot executes the highest-priority active goal each frame.

| Priority | Goal | Trigger | Clears When |
|---|---|---|---|
| 1 (highest) | EMERGENCY\_BRAKE | `request_emergency_stop()` method (no caller yet) | Velocity drops to near zero |
| 1a | DOCK\_APPROACH | `request_dock_goal` signal (`DockingService`) | `request_dock_goal` with `{}`; `request_tactical_move` / `_attack` / `_stop` |
| 1b | Behavior goal while engaging | Behavior sibling in PURSUE / ENGAGE (R1b, `system-ai_behavior.md` §4.1) | The engagement ends; priorities 2 and 3 are kept, not cleared |
| 2 | REACH\_POSITION (tactical) | `request_tactical_move` signal | Arrival; or `request_tactical_stop` signal |
| 3 | HOLD\_FORMATION | `request_formation_destination` signal | `request_tactical_move` / `_attack` / `_stop` for the ship (comes back with the next push) |
| 4 (lowest) | Behavior system goal | Set directly by `AIPilot`'s behavior sibling | Behavior system manages its own goals |

REACH\_POSITION from Fleet Command preempts HOLD\_FORMATION. EMERGENCY\_BRAKE
preempts everything. Autonomous engagement (1b) preempts the order and the formation slot but
does not end them: the ship flies back to them when it leaves PURSUE / ENGAGE. While engaging,
formation pushes still update the stored slot.

**Stop clears formation (R1b, B-4):** `request_tactical_stop` for the ship also clears its
HOLD\_FORMATION goal. A queue member gets it back with the next push; an escort removed from
the queue (EscortQueue sends a stop) gets no push and acts as a normal fleet ship.

**As built:** an attack order (`request_tactical_attack`) for the ship clears its
priority 2 and 3 goals; the behavior system then flies the attack (MAINTAIN\_DISTANCE goal).
A move order for the ship ends a tactical attack in the behavior system. The formation
goal comes back on the next formation push after the ship stops being away on orders.

HOLD\_FORMATION does not emit `navigation_order_completed` on arrival — formation
slots are continuously refreshed and the escort queue does not treat formation
following as an order in progress.

On arrival from a tactical REACH\_POSITION, `AIPilot` emits `navigation_order_completed`
on `GameEventBus` before clearing the goal.

---

## 6. Physics-Aware Reasoning

This section describes how the pilot thinks — the principles behind input selection.
Implementing agents determine the specific algorithm; this is the observable contract.

**Velocity awareness.** The pilot reads the ship's current `linear_velocity` each
frame. Thrust inputs are chosen relative to the velocity vector, not just the
destination direction. A ship moving fast toward the right does not simply point left
and thrust — it accounts for its existing momentum.

**Simultaneous rotation and thrust.** The pilot does not wait until the ship is
aligned before applying forward thrust. Rotation and thrust are computed together.
A ship closing on a destination rotates toward it and thrusts toward it in the same
frame, bleeding lateral drift with strafe inputs as needed.

**Physics-honest braking.** To estimate when to begin braking, the pilot reads the
ship's actual mass and thruster force from the ship's physical properties. Stopping
distance is computed from real physics values, not a fixed threshold. A heavier ship
or a ship moving faster begins braking earlier. A safety margin is applied so ships
arrive slightly before the estimated stop point rather than overshooting.

**Arrival.** A destination is considered reached when the ship is within
`arrival_distance` of the target position and its speed is below `arrival_speed`. On
arrival at a REACH\_POSITION goal, the pilot zeroes thrust inputs, holds the current
heading, and clears the goal.

**Decoupled aim and thrust.** For goals where the ship's aim target differs from its
movement destination — such as MAINTAIN\_DISTANCE during ENGAGE, where the ship faces
the threat while maneuvering around it — `input_aim_target` and thrust inputs are set
independently. The pilot does not require the ship to be facing the direction of
thrust.

**As built (F3) — the algorithm.** Each frame, for the active goal:
1. *Desired velocity.* Target velocity (zero for a fixed point, the slot velocity, the
   threat velocity) plus a closing speed toward the target point. Closing speed =
   min(sqrt(2 · a · d / `brake_safety_margin`), d / (4 · `velocity_response_sec`)),
   where d is the distance and a = thrust fraction × `thruster_force` / `mass`. The first
   term is the physics-honest braking curve; the second is a critically damped final
   approach, so there is no overshoot. The result is limited to the ship's `max_speed`.
   Linear damping is not counted (it only shortens the stop).
2. *Desired acceleration* A = (desired velocity − velocity) / `velocity_response_sec`,
   limited to a. A includes the lateral velocity to cancel.
3. *Nose.* The nose points toward the target, tilted toward the lateral part of A (the
   drift to cancel). When A brakes (points back from the target), the nose still faces the
   target and the ship brakes with reverse thrust: in `Ship.gd` reverse and lateral thrust
   are as strong as main thrust, so a flip gives no physical gain. Near the target
   (within `station_keep_distance`) the nose turns to the goal's `facing` (formation) or
   holds its heading: fully within that distance, blended up to two times that distance.
4. *Thrust.* A is projected on the ship's forward and right axes. Main (forward) thrust
   is always allowed. Reverse and strafe thrust are allowed only to cancel motion relative
   to the target (braking, drift), never to push the ship sideways toward the target. So a
   ship turns while it thrusts: forward thrust grows as the nose comes around. Free
   strafe (full projection) is allowed only for fine station keeping (within two times
   `station_keep_distance` of a formation slot or a reached point, the zone where the nose
   turns to the facing) and for
   MAINTAIN\_DISTANCE (combat orbit, the nose is on the threat).
5. *MAINTAIN\_DISTANCE* target point = the point at the preferred distance on the line
   from the threat to the ship; target velocity = threat velocity + circle velocity
   (sqrt(`strafe_thrust_fraction` · thrust / mass · distance), the circle speed this
   lateral thrust can hold).
6. *EMERGENCY\_BRAKE* = desired velocity zero, nose along the velocity line (the end that
   needs the smaller turn); clears when speed < `default_ai_emergency_stop_speed`
   (`GameplayBalance`).

---

## 7. Pilot fields of AIProfile

Flight tuning values are fields of the ship's `AIProfile` (see "As built" below). Each
ship class can carry its own profile. A heavy ship needs a larger arrival bubble and earlier
braking than a fighter — separate profiles handle this without code changes.

| Field | Purpose |
|---|---|
| `arrival_distance` | Distance at which a destination is considered reached |
| `brake_safety_margin` | Multiplier on estimated stopping distance; absorbs physics approximation error |
| `wander_thrust_fraction` | Thrust fraction used during IDLE wander |
| `pursue_thrust_fraction` | Thrust fraction used during PURSUE |
| `engage_thrust_fraction` | Thrust fraction used while closing during ENGAGE |
| `strafe_thrust_fraction` | Thrust fraction used while circling during ENGAGE |
| `autopilot_thrust_fraction` | Thrust fraction used during player tactical autopilot |
| `formation_thrust_fraction` | Thrust fraction used while holding formation |

Thrust fractions are set by the behavior system or by the override mode before the
pilot runs each frame. The pilot applies them to scale the computed input values.

**As built (F3):** there is no separate `AIPilotProfile` class. The pilot fields live in
`AIProfile` (`core/resources/AIProfile.gd`, files in `data/ai_profiles/`), the one profile
resource a ship already carries; `AIPilot` and the behavior node read the same instance.
Added fields:

| Field | Purpose |
|---|---|
| `arrival_speed` | Speed below which a ship within `arrival_distance` has arrived |
| `velocity_response_sec` | Time to correct a velocity error; also sets the final-approach slope |
| `station_keep_distance` | Distance to the target inside which the nose holds the goal facing (blend up to 2×; free strafe inside 2×) |

Group move values (F4) are global, in `GameplayBalance` (`core/resources/default_balance.tres`,
group "Fleet / Group Move"): `group_speed_fraction`, `group_obstacle_min_radius`,
`group_path_clearance`, `group_avoid_clearance`, `group_path_max_depth`,
`group_waypoint_radius`, `group_replan_sec`, `group_avoid_check_sec`, `group_avoid_lookahead_sec`,
`group_extra_row_depth`.

---

## 8. Signals Emitted

| Signal | When | Payload |
|---|---|---|
| `navigation_order_completed` | Arrival from a tactical REACH\_POSITION goal (on the ship's `LocationEventBus`); group follower arrival or early end (§4.1) | Ship identity |
| `group_path_changed` | Group leader plans, passes a waypoint, re-plans, or its order ends (empty path) | Leader ship node, remaining waypoints (last = destination) |

---

## 9. Signals Consumed

| Signal | Source | Effect |
|---|---|---|
| `request_tactical_move` | `LocationEventBus` (TacticalInputHandler via RequestRouter) | Sets REACH\_POSITION goal at priority 2 |
| `request_tactical_stop` | `LocationEventBus` | Clears the priority 2 and 3 goals (R1b) |
| `request_tactical_attack` | `LocationEventBus` | Clears priority 2 and 3 goals (the behavior flies the attack) |
| `request_formation_destination` | `LocationEventBus` (FormationController, WarpFormUp) | Sets HOLD\_FORMATION goal at priority 3 (ignored while priority 1 or 2 is active) |
| `request_dock_goal` | `LocationEventBus` (DockingService, server) | Sets or clears the DOCK\_APPROACH goal (priority 1a, below EMERGENCY\_BRAKE) |
| `request_group_move` | `LocationEventBus` (GroupMove, server) | Makes the priority 2 goal a group leader path or a follower slot (§4.1) |

EMERGENCY\_BRAKE is a method call, `request_emergency_stop()`, not a signal (no system
calls it yet; the warp interrupt does not brake).

---

## 10. Performance Instrumentation

Pilot work is measured as part of the per-ship AI update. There is no separate pilot
metric — the behavior system and pilot together represent the total cost of running a
ship, and they are instrumented as one.

| Metric | What it measures |
|---|---|
| `AIController.state_updates` | Total behavior + pilot processing time across all ships per frame (both nodes time their work under this one name) |
| `AIController.active_count` | Number of ships with active behavior or autopilot this frame |
| `AIPilot.path_plan` | F4: group path planning, re-plan checks and follower avoidance checks (inside the state update time) |

---

## 11. Files

```
/gameplay/ai/
    AIPilot.gd          — physics-aware input reasoning; goal execution (added with new())
    GroupPath.gd        — F4: obstacle circles, straight-line check, detour waypoints
/data/
    /ai_profiles/
        default.tres    — AIProfile Resource (pilot + behavior fields)
/test/
    FlightCheck.tscn    — headless check: move from rest / sideways, cruise lateral speed,
                          overshoot, formation follow, emergency stop
    GroupMoveCheck.tscn — F4 headless check: group speed and formation, path around an
                          obstacle, follower dodge, player-only order with escorts
```

No file in the project may reference `NavigationController`, `nav_controller`,
or `Navigation.update`.

---

## 12. Dependencies

- `Ship.gd` — `AIPilot` reads ship mass and thruster force; writes through the
  unified input interface (`input_forward`, `input_strafe`, `input_aim_target`)
- `GameEventBus.gd` — required before any ship enters the scene tree
- `PerformanceMonitor` — registered before any ship enters the scene tree
- `ShipFactory.gd` — attaches `AIPilot` to every ship at spawn

---

## 13. Success Criteria

- [ ] Ships rotate and thrust simultaneously — no sequential align-then-go behavior
- [ ] Ships brake before arrival and do not overshoot the destination
- [x] A fighter and the test-only corvette (`corvette_patrol`) arrive correctly (`test/FlightCheck.tscn`)
- [ ] Heavier or faster ships begin braking earlier than light or slow ones
- [ ] Ships with a lateral velocity component use strafe thrust to correct it, not
      only forward/backward thrust
- [ ] `input_aim_target` and thrust inputs are independent — a ship can face one
      direction while thrusting in another
- [ ] Player ship in Tactical mode navigates to destinations using `AIPilot`
- [ ] Autopilot disengages on arrival; player regains direct control immediately
- [ ] `navigation_order_completed` emits on tactical arrival
- [ ] Escort ships hold formation under HOLD\_FORMATION goal
- ~~Warp interrupt brakes the ship to a halt via EMERGENCY\_BRAKE goal~~ — removed (user
      decision 2026-11-28, B-15): a warp interrupt does not brake; `request_emergency_stop()`
      has no caller
- [ ] All tuning values are editable in the Godot Inspector without recompile
- [ ] Adding a new ship class profile requires only a new `.tres` file
- [ ] No file references `NavigationController`, `nav_controller`, or `Navigation.update`
