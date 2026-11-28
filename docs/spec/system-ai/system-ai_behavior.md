# AI Behavior — System Specification
*Tier 2 — System Authority. No code. No internal variable names.*
*Node names and signal names are interface contracts.*

---

## 1. Overview

The AI Behavior system gives ships autonomous decision-making. It watches the world,
decides what a ship should do, and sets goals for the AI Pilot system to execute. It
does not move ships directly — it tells the pilot where to go, what to face, and when
to fire.

Every autonomous ship in the game runs a behavioral profile — a combination of a state
machine and a set of tuning values that define how that ship responds to the world.
Enemy patrol ships, friendly escorts, merchant traders, and stationary guards are all
behavioral profiles. They share the same state machine architecture; what differs is
which states are active, what triggers their transitions, and how aggressively they act.

**The behavior system owns three things:**
- The state machine — what states a ship can be in and what causes transitions
- Detection — what the ship perceives and treats as relevant
- Goal production — what goal is handed to the AI Pilot each frame based on current state

The AI Pilot system (see `system-ai_pilot.md`) owns how the ship physically achieves
those goals. These two systems are siblings, not a hierarchy.

**Design goals:**
- Behavioral profiles are `AIBehaviorProfile` Resources — inspector-editable, assignable
  per ship or faction without code changes
- The state machine is data-driven — adding a new state does not require restructuring
  existing transitions
- Detection is passive — the physics engine notifies the ship of relevant bodies; the
  ship does not poll
- Enemy, friendly, and neutral behavioral profiles share the same architecture

---

## 2. Scene Tree

```
Any Autonomous Ship (RigidBody3D)
    ├── Ship.gd                   — physics, weapons, unified input interface
    ├── AIBehavior.gd             — state machine, detection, goal production
    ├── AIPilot.gd                — executes goals set by AIBehavior
    └── DetectionVolume (Area3D)  — SphereShape3D; passive threat and target sensing
```

`AIBehavior` is present only on ships with autonomous behavior. Player ships do not
carry `AIBehavior` — the player's own input drives decisions. `AIPilot` is present on
every ship including the player's.

**As built (F3, 2026-11-27):** the behavior node is named `AIController`
(`gameplay/ai/AIController.gd`), not `AIBehavior`: the name is used by Session (N-20), the
location transfer records and several tests, and the canonical metric names start with it.
It is on every simulated ship. On the player ship it is attack-only: no detection, no
wander; it runs only the TACTICAL\_ATTACK state when the player ship gets an attack order
(`system-fleet_command.md` §5.9). Its profile is `AIProfile` (pilot and behavior fields in
one resource). It produces goals on its sibling `AIPilot` and pauses its state machine while
the pilot runs a Fleet Command goal (priorities 1–3). `has_tactical_order()` is true while a
tactical move (pilot) or a tactical attack (behavior) is active (N-20 cancel in Session).

**Node name contracts:**
- `AIBehavior` — stable name; referenced by `ShipFactory`
- `AIPilot` — stable name; referenced by `AIBehavior` to set goals
- `DetectionVolume` — the `Area3D` sensor; stable name referenced by `AIBehavior`

---

## 3. Behavioral Profiles

A behavioral profile is an `AIBehaviorProfile` Resource assigned to `AIBehavior` via
an `@export` property. It defines which states are available, what the detection range
is, how aggressively the ship engages, and how accurately it aims.

Creating a new behavioral archetype — a new faction style, a cautious merchant, an
aggressive interceptor — means creating a new `.tres` file and assigning it. No code
changes.

The profile does not define *how* the ship flies. Thrust fractions and arrival tuning
live in `AIPilotProfile` (see `system-ai_pilot.md`). A ship carries both resources.

**Detection fields:**

| Field | Purpose |
|---|---|
| `detection_range` | Radius of `DetectionVolume` SphereShape3D |
| `detection_groups` | Which node groups this ship treats as threats or targets |

**Engagement fields:**

| Field | Purpose |
|---|---|
| `leash_range` | Maximum distance from spawn point before abandoning pursuit |
| `engage_distance` | Distance at which PURSUE transitions to ENGAGE |
| `preferred_engage_distance` | Distance the ship tries to maintain during ENGAGE |
| `fire_angle_threshold` | Degrees of facing tolerance within which the ship fires |
| `aim_accuracy` | 0.0 to 1.0; scales aim lead prediction; primary difficulty knob |

**Wander fields:**

| Field | Purpose |
|---|---|
| `wander_radius` | Maximum distance from spawn point for wander destinations |
| `wander_arrival_distance` | Distance at which a wander destination is considered reached |
| `wander_pause_min` | Minimum idle pause duration at a wander destination |
| `wander_pause_max` | Maximum idle pause duration at a wander destination |

**Reserved fields** (defined in the Resource; inactive until corresponding states or
systems are implemented):

| Field | Purpose |
|---|---|
| `flee_enabled` | Whether FLEE state is permitted for this profile |
| `flee_hp_threshold` | Hull integrity fraction that triggers FLEE |
| `faction` | Faction tag for future faction-aware behavior |
| `personality` | Behavioral variant within a faction |

---

## 4. State Machine

### States

The state machine governs what a ship is doing at any moment. Each state produces a
goal for the AI Pilot. Transitions between states are declared as data — the table
is the authoritative record of what causes each change.

```
         ┌──────────────────────────────────────────┐
         │       relevant body enters DetectionVolume│
  ┌──────▼─────┐                             ┌──────┴──────┐
  │    IDLE    │ ◄──────────────────────────  │   PURSUE   │
  │  (wander)  │   target beyond leash range  └──────┬──────┘
  └────────────┘   from spawn point                  │
                                               within engage
                                               distance
                                                     │
                                              ┌──────▼──────┐
                                              │   ENGAGE    │
                                              └──────┬──────┘
                                                     │
                                              target lost or
                                              target destroyed
                                                     │
                                              ┌──────▼──────┐
                                              │    IDLE     │
                                              └─────────────┘
```

**Reserved future states** — the state enum reserves these so they can be added
without restructuring the existing transition table:

| State | Intent |
|---|---|
| FLEE | Disengage and increase distance when hull integrity falls below threshold |
| REGROUP | Return to formation with squad mates after disengaging |
| SEARCH | Investigate last known target position after losing contact |
| ORBIT | Circle and guard a point of interest or docked asset |

### Transition Table

Adding a new state means adding its transitions to the table and writing its goal
production. No existing state logic changes.

### State Change Events

Every state transition emits `ai_state_changed` on `GameEventBus` with the ship
identity, outgoing state name, and incoming state name. No external system should
poll AI state directly.

---

## 5. State: IDLE

The ship has no active target. It wanders its patrol region.

**Goal produced:** REACH\_POSITION, refreshed on each arrival with a new random
point within `wander_radius` of the spawn point. The spawn point is the fixed wander
anchor — it never drifts, except on player fleet ships (F4): when the ship's tactical order
completes (`navigation_order_completed` for the ship), the anchor moves to the ship's
position, so an ordered fleet ship stays where its order ended. `fleet_default` has
`wander_radius` 0: an idle fleet ship holds its anchor point (a group stays in formation
after a group move, `system-fleet_command.md §5.10`).

**Behavior:**
- On entering IDLE, pick a random wander destination within `wander_radius` of the
  spawn point and set it as the pilot's goal.
- On arrival, pause for a random duration within `[wander_pause_min, wander_pause_max]`,
  then pick a new destination.
- During the pause, no goal is set — the pilot idles with no thrust.
- Each frame, check whether `DetectionVolume` has flagged a relevant target.
- Do not fire in IDLE.

**Transition to PURSUE:** A relevant target is flagged by `DetectionVolume`.

---

## 6. State: PURSUE

The ship has detected a target and is closing to engagement range.

**Goal produced:** REACH\_POSITION targeting the threat's current position, updated
each frame.

**Behavior:**
- Set the pilot's goal to the threat's current position each frame.
- Set `input_aim_target` to the threat's position so the ship faces it while closing.
- Each frame, check leash range from spawn point and proximity to threat.
- Do not fire in PURSUE.

**Leash range** is measured from the spawn point, not from where detection occurred.
A ship that strays beyond `leash_range` while pursuing abandons the chase — this
prevents AI ships from being kited across the map.

**Transition to ENGAGE:** Threat is within `engage_distance`.
**Transition to IDLE:** Distance from spawn point exceeds `leash_range`.

---

## 7. State: ENGAGE

The ship is in active combat. It maneuvers relative to the threat and fires when
conditions are met.

**Goal produced:** MAINTAIN\_DISTANCE at `preferred_engage_distance` from the threat.
The circle is part of this goal (circle direction + circle speed from
`strafe_thrust_fraction`, `system-ai_pilot.md` §6); the pilot strafes to hold it.
TACTICAL\_ATTACK (a Fleet Command attack order) produces the same goal around the ordered
target.

**Behavior:**
- Set the pilot's goal to maintain `preferred_engage_distance` from the threat.
  The pilot handles the actual approach or retreat thrust.
- Set `input_aim_target` to the predicted aim position (see Section 8), not the
  threat's current position. The ship faces where its shot will land, not where
  the threat is now.
- Circle the threat with lateral input to avoid presenting a static target.
  Circle direction is chosen randomly on entering ENGAGE and held for the duration
  of that engagement — this makes the circling feel intentional rather than jittery.
- Fire when the ship's current facing is within `fire_angle_threshold` degrees of
  the predicted aim position. Set `input_fire` accordingly.
- Each frame, verify the threat is still valid.

**Transition to IDLE:** Threat is destroyed or contact is lost.

---

## 8. Aim Prediction

When a target is active, `AIBehavior` computes a predicted aim position to account
for target movement and projectile travel time. The ship aims where the target will
be when the shot arrives, not where it is now.

`aim_accuracy` scales how far ahead the prediction leads. At 1.0 the prediction is
perfect. At 0.0 the ship aims at the target's current position with no lead — shots
miss fast-moving targets at range but connect reliably at close range. Values between
0.0 and 1.0 produce imperfect but plausible leading behavior.

`aim_accuracy` is a prediction scale, not random scatter. The miss behavior at lower
values emerges from the physics of the shot arriving behind a moving target — no
artificial noise is applied.

**`aim_accuracy` is the primary difficulty lever.** Adjust this value first when
tuning combat feel.

---

## 9. Detection

`DetectionVolume` is an `Area3D` with a `SphereShape3D` whose radius is set from
the profile's `detection_range`. It operates passively — the physics engine notifies
`AIBehavior` when relevant bodies enter or exit the volume. The ship does not poll
for targets.

- On body enter: check whether the body belongs to a group listed in
  `detection_groups`. If so, flag the target and cache a reference.
- On body exit: clear the flag and the cached reference.

Which groups are treated as threats is defined in the profile, not hardcoded. An enemy
patrol ship detects the player group. A guard ship might detect both the player group
and a hostile faction group. Changing what a ship reacts to means changing the profile.

The collision layer and mask on `DetectionVolume` must be configured to match the
groups the ship can detect.

**As built (P7, budget):** player ships are on physics layer 9 (`player_ships`,
`AIController.PLAYER_DETECT_LAYER`) as well as layer 1, set by `ShipFactory`. The
`DetectionVolume` mask is layer 9 only, so an enemy AI volume overlaps player ships only.
Escort fleet ships (group `player_fleet`, set after spawn) widen their mask to layer 1 one
frame later (deferred) because they hunt `enemies`. Reason: with mask 1 every AI volume
(800 m) overlapped every ship and asteroid near it; at 250 ships + 750 asteroids the Jolt
step grew from 0.6 ms to 11–14 ms per physics frame as the battle closed in
(decisions_log 2026-11-25 P7).

---

## 10. Spawning and Patrol Regions

`AIBehavior` records the ship's world position at scene ready as its spawn point.
This is the wander anchor and the leash center — it does not change after initialization
(player fleet ships: see §5, F4).

Ships are placed in scenes by a designer or a spawner. When chunk-based patrol regions
are added, the spawner will set the spawn point explicitly before initialization. The
architecture supports this without change.

---

## 11. Signals Emitted

All events are emitted on `GameEventBus`. No external system polls AI state directly.

| Signal | When | Payload |
|---|---|---|
| `ai_state_changed` | Every state transition | Ship identity, outgoing state name, incoming state name |
| `ai_target_acquired` | On entering PURSUE or ENGAGE | Ship identity, target identity |
| `ai_target_lost` | On losing target contact | Ship identity |

---

## 12. Signals Consumed

**As built:** `AIController` consumes `request_tactical_attack` (enter TACTICAL\_ATTACK),
`request_tactical_stop` and `request_tactical_move` (leave TACTICAL\_ATTACK), and
`ship_stance_changed` (effective stance from the owner's StanceController).

`AIBehavior` does not consume Fleet Command signals directly. Those are handled by
`AIPilot`'s override stack. `AIBehavior` produces goals; Fleet Command overrides them
through the pilot system's priority stack.

---

## 13. Performance Instrumentation

| Metric | What it measures |
|---|---|
| `AIController.state_updates` | Total behavior processing time across all ships per frame |
| `AIController.active_count` | Number of ships with active behavior this frame |

Behavior and pilot work are measured together under a single metric per ship — they
represent the total cost of running an autonomous ship and are not useful in isolation.

---

## 14. Files

```
/gameplay/ai/
    AIBehavior.gd         — state machine, detection, goal production
    AIBehavior.tscn       — reusable scene; instanced as child of Ship.tscn
/content/
    /ai_profiles/
        default.tres      — AIBehaviorProfile Resource; standard patrol enemy
```

---

## 15. Dependencies

- `AIPilot.gd` — `AIBehavior` sets goals on the pilot; pilot must be present on the
  same ship
- `Ship.gd` — `AIBehavior` writes `input_aim_target` and `input_fire` through the
  unified ship input interface
- `GameEventBus.gd` — required before any autonomous ship enters the scene tree
- `PerformanceMonitor` — registered before any autonomous ship enters the scene tree
- `ShipFactory.gd` — attaches `AIBehavior` to autonomous ships at spawn; does not
  attach it to player ships

---

## 16. Success Criteria

- [ ] Ships wander visibly within their patrol region when no target is detected
- [ ] Ship transitions to PURSUE when a relevant target enters `DetectionVolume`
- [ ] Ship closes to `engage_distance` and transitions to ENGAGE
- [ ] Ship maintains `preferred_engage_distance` in ENGAGE — retreats when too close,
      advances when too far
- [ ] Ship circles the target laterally during ENGAGE
- [ ] Circle direction is consistent within an engagement — no jitter or reversal
- [ ] Ship leads shots using aim prediction — hits are plausible but not perfect
- [ ] Ship fires only when facing within `fire_angle_threshold` of the predicted position
- [ ] Ship abandons pursuit when leash range is exceeded and returns to IDLE
- [ ] All state transitions emit `ai_state_changed` on `GameEventBus`
- [ ] Changing which groups a ship detects requires only a profile field change
- [ ] Adding a new behavioral archetype requires only a new `.tres` file
- [ ] 15+ simultaneous autonomous ships run within frame budget at 60 fps
- [ ] All tuning values are editable in the Godot Inspector without recompile
