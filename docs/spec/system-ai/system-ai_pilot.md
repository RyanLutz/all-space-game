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
| REACH\_POSITION | Behavior system, Fleet Command | Fly to a world-space XZ position and arrive with near-zero velocity |
| MAINTAIN\_DISTANCE | Behavior system | Hold a preferred distance from a moving target; close or retreat as needed |
| HOLD\_FORMATION | Fleet Command (FormationController) | Match a continuously updated slot position relative to a leader |
| EMERGENCY\_BRAKE | Fleet Command (WarpDrive interrupt) | Bleed velocity to zero as quickly as possible |

Goals are mutually exclusive. A new goal replaces the current one. Priority is
determined by the override stack (Section 5), not by the pilot itself — the pilot
executes whichever goal it is given.

---

## 5. Override Priority Stack

When multiple systems want to set a goal simultaneously, the override stack
determines which wins. The pilot executes the highest-priority active goal each frame.

| Priority | Goal | Trigger | Clears When |
|---|---|---|---|
| 1 (highest) | EMERGENCY\_BRAKE | `request_emergency_stop` signal | Velocity drops to near zero |
| 2 | REACH\_POSITION (tactical) | `request_tactical_move` signal | Arrival; or `request_tactical_stop` signal |
| 3 | HOLD\_FORMATION | `request_formation_destination` signal | Replaced by higher priority; never self-clears |
| 4 (lowest) | Behavior system goal | Set directly by `AIPilot`'s behavior sibling | Behavior system manages its own goals |

REACH\_POSITION from Fleet Command preempts HOLD\_FORMATION. EMERGENCY\_BRAKE
preempts everything.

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
`arrival_distance` of the target position. On arrival at a REACH\_POSITION goal,
the pilot zeroes thrust inputs and clears the goal.

**Decoupled aim and thrust.** For goals where the ship's aim target differs from its
movement destination — such as MAINTAIN\_DISTANCE during ENGAGE, where the ship faces
the threat while maneuvering around it — `input_aim_target` and thrust inputs are set
independently. The pilot does not require the ship to be facing the direction of
thrust.

---

## 7. AIPilotProfile Resource

Flight tuning values are defined in an `AIPilotProfile` Resource assigned to `AIPilot`
via an `@export` property. Each ship class can carry its own profile. A destroyer
needs a larger arrival bubble and earlier braking than a fighter — separate profiles
handle this without code changes.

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

---

## 8. Signals Emitted

| Signal | When | Payload |
|---|---|---|
| `navigation_order_completed` | Arrival from a tactical REACH\_POSITION goal | Ship identity |

---

## 9. Signals Consumed

| Signal | Source | Effect |
|---|---|---|
| `request_tactical_move` | `GameEventBus` (TacticalInputHandler) | Sets REACH\_POSITION goal at priority 2 |
| `request_tactical_stop` | `GameEventBus` (TacticalInputHandler) | Clears priority 2 goal if active |
| `request_formation_destination` | `GameEventBus` (FormationController) | Sets HOLD\_FORMATION goal at priority 3 |
| `request_emergency_stop` | `GameEventBus` (WarpDrive) | Sets EMERGENCY\_BRAKE goal at priority 1 |

---

## 10. Performance Instrumentation

Pilot work is measured as part of the per-ship AI update. There is no separate pilot
metric — the behavior system and pilot together represent the total cost of running a
ship, and they are instrumented as one.

| Metric | What it measures |
|---|---|
| `AIController.state_updates` | Total behavior + pilot processing time across all ships per frame |
| `AIController.active_count` | Number of ships with active behavior or autopilot this frame |

---

## 11. Files

```
/gameplay/ai/
    AIPilot.gd          — physics-aware input reasoning; goal execution
    AIPilot.tscn        — reusable scene; instanced as child of Ship.tscn
/content/
    /ai_profiles/
        default.tres    — AIPilotProfile Resource; standard ship class values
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
- [ ] A fighter and a destroyer arrive correctly using their respective profile values
- [ ] Heavier or faster ships begin braking earlier than light or slow ones
- [ ] Ships with a lateral velocity component use strafe thrust to correct it, not
      only forward/backward thrust
- [ ] `input_aim_target` and thrust inputs are independent — a ship can face one
      direction while thrusting in another
- [ ] Player ship in Tactical mode navigates to destinations using `AIPilot`
- [ ] Autopilot disengages on arrival; player regains direct control immediately
- [ ] `navigation_order_completed` emits on tactical arrival
- [ ] Escort ships hold formation under HOLD\_FORMATION goal
- [ ] Warp interrupt brakes the ship to a halt via EMERGENCY\_BRAKE goal
- [ ] All tuning values are editable in the Godot Inspector without recompile
- [ ] Adding a new ship class profile requires only a new `.tres` file
- [ ] No file references `NavigationController`, `nav_controller`, or `Navigation.update`
