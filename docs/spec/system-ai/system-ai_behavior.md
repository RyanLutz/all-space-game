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
- Behavioral profiles are `AIProfile` Resources — inspector-editable, assignable
  per ship or faction without code changes
- The state machine is data-driven — adding a new state does not require restructuring
  existing transitions
- Detection is passive — the physics engine notifies the ship of relevant bodies; the
  ship does not poll
- Enemy, friendly, and neutral behavioral profiles share the same architecture

---

## 2. Scene Tree

```
Any Simulated Ship (RigidBody3D)
    ├── Ship.gd                   — physics, weapons, unified input interface
    ├── DetectionVolume (Area3D)  — SphereShape3D; passive threat and target sensing (AI ships)
    ├── AIController.gd           — behavior: state machine, detection, goal production
    └── AIPilot.gd                — executes goals set by AIController
```

The behavior node is `AIController` (`gameplay/ai/AIController.gd`; earlier drafts called it
`AIBehavior`: the name `AIController` is used by Session (N-20), the location transfer
records, tests and the canonical metric names). `ShipFactory` adds it to every simulated ship
(not to client replicas). On the player ship it is attack-only: no detection, no wander, no
autonomous engagement; it runs only the TACTICAL\_ATTACK state when the player ship gets an
attack order (`system-fleet_command.md` §5.9). Its profile is `AIProfile` (pilot and behavior
fields in one resource). It produces goals on its sibling `AIPilot`.
`has_tactical_order()` is true while a tactical move (pilot) or a tactical attack (behavior) is
active (N-20 cancel in Session).

**Node name contracts:**
- `AIController` — stable name; referenced by `ShipFactory`, Session (N-20), tests
- `AIPilot` — stable name; referenced by `AIController` to set goals
- `DetectionVolume` — the `Area3D` sensor; stable name referenced by `AIController`

---

## 3. Behavioral Profiles

A behavioral profile is an `AIProfile` Resource (`core/resources/AIProfile.gd`, files in
`data/ai_profiles/`) that `ShipFactory` assigns to `AIController` and `AIPilot` (one instance
for both). It defines which states are available, what the detection range
is, how aggressively the ship engages, and how accurately it aims.

Creating a new behavioral archetype — a new faction style, a cautious merchant, an
aggressive interceptor — means creating a new `.tres` file and assigning it. No code
changes.

The same resource also holds the pilot fields (thrust fractions, arrival tuning;
`system-ai_pilot.md` §7). There is no separate pilot profile.

**Detection fields:**

| Field | Purpose |
|---|---|
| `detection_range` | Radius of `DetectionVolume` SphereShape3D |
| `detection_groups` | Node groups this ship treats as targets (`PackedStringArray`; `default`: `player`, `fleet_default`: `enemies`) |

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

No reserved fields: FLEE tuning, a faction tag and a personality are not in the resource
(R1b, B-20: they were set in the `.tres` files but the class never declared them). Add them
with the state that reads them.

---

## 4. State Machine

### States

The state machine governs what a ship is doing at any moment. Each state produces a
goal for the AI Pilot. Transitions between states are declared as data — the table
is the authoritative record of what causes each change.

```
         ┌──────────────────────────────────────────┐
         │   a target the stance allows is in contact │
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
                                              contact lost, target
                                              destroyed, or stance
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

| From | To | When |
|---|---|---|
| IDLE | PURSUE | A contact the stance allows exists (§4.1); the nearest one becomes the target |
| PURSUE | ENGAGE | Target within `engage_distance` |
| PURSUE, ENGAGE | IDLE | Target destroyed, contact lost (target left `DetectionVolume`), distance from the spawn point > `leash_range`, or the stance no longer allows the target |
| any | TACTICAL\_ATTACK | `request_tactical_attack` for this ship (a new target; the same target again is ignored, §7) |
| TACTICAL\_ATTACK | IDLE | Target destroyed (`navigation_order_completed`), `request_tactical_stop`, `request_tactical_move` |

Adding a new state means adding its transitions to the table and writing its goal
production. No existing state logic changes.

### 4.0 No engagement while docking (`system-docking.md` §11.1)

While the pilot has a dock goal, `_pick_target()` returns no target and a PURSUE / ENGAGE state goes
back to IDLE. A fight must not hold a lane. An explicit `request_tactical_attack` still works: it
cancels the dock first (`DockingService` and the pilot hear the same signal). A dock goal also ends a
TACTICAL\_ATTACK state.

### 4.1 Stance rules (R1b, user decision 2026-11-28)

The effective stance of a fleet ship comes from its owner's `StanceController`
(`ship_stance_changed`, `system-fleet_command.md` §4 Stance). A ship with no owner (hostile
or neutral AI) has no stance and acts as AGGRESSIVE. Stance rules apply to autonomous
engagement (PURSUE, ENGAGE). They apply the same way to an idle fleet ship, an escort in
formation and a ship en route on a move order.

| Stance | Autonomous engagement |
|---|---|
| HOLD\_FIRE | Never on its own. No pursue, no orbit, no fire. The ship still follows its orders and formation; an explicit attack order attacks and fires (below) |
| DEFENSIVE | Only a contact that damaged this ship (self-defence). Escorts also get the queue fan-out (attack orders) when a queue member or the player ship is hit (`system-fleet_command.md` §5.8) |
| AGGRESSIVE | Any contact |

A contact = a body in one of the profile's `detection_groups` that is inside
`DetectionVolume`. An attacker counts for DEFENSIVE when `ship_damaged` names this ship as
the victim and the attacker is in `detection_groups`; it stays an attacker until it is freed.

**Engagement outranks the order and formation.** While the ship is in PURSUE or ENGAGE,
`AIPilot` flies the behavior goal instead of its tactical move order or its formation slot,
but keeps both (`system-ai_pilot.md` §5). When the engagement ends (IDLE), the ship goes back
to its order (a group leader re-checks its path; a follower to its slot) or its formation slot.
An escort that engages on its own is not away on orders (it is not an order).

An explicit attack order (TACTICAL\_ATTACK) is an order, not autonomous engagement: it runs at
every stance and **overrides Hold Fire** (user decision 2026-11-28, R2): the ship attacks and
fires. Hold Fire only stops a ship from starting a fight on its own (was: flies and aims but
does not fire).

### State Change Events

Every state transition emits `ai_state_changed` on the ship's `LocationEventBus` with the
ship identity, outgoing state name, and incoming state name. No external system should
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
- While the pilot runs a Fleet Command goal (move order, formation), IDLE sets no wander goal;
  it only checks for contacts.
- Each frame, check the contacts against the stance (§4.1).
- Do not fire in IDLE.

**Transition to PURSUE:** a contact the stance allows exists.

**Stop holds the point (R1b, B-4):** on `request_tactical_stop` for a player fleet ship, the
anchor moves to the ship's position (a stopped ship, or an escort removed from the queue,
holds where it is instead of flying back to an old anchor).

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
**Transition to IDLE:** Distance from spawn point exceeds `leash_range`, contact lost, target
destroyed, or the stance no longer allows the target (§4.1).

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
  A repeat `request_tactical_attack` on the target the ship already attacks is ignored
  (R1b, B-2): no state re-entry, the circle direction is held (the Defensive fan-out sends
  the order again on every hit).
- Fire when the ship's current facing is within `fire_angle_threshold` degrees of
  the predicted aim position. Set `input_fire` accordingly.
- Each frame, verify the threat is still valid.

**Transition to IDLE:** Threat is destroyed, contact is lost (R1b, B-3: the target left
`DetectionVolume`), leash exceeded, or the stance no longer allows the target.

---

## 8. Aim Prediction

When a target is active, `AIController` computes a predicted aim position to account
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
`AIController` when relevant bodies enter or exit the volume. The ship does not poll
for targets.

- On body enter: if the body is in a group listed in `detection_groups`, add it to the
  contact list.
- On body exit: remove it from the contact list (contact lost for a target in PURSUE /
  ENGAGE).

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

`AIController` records the ship's world position at scene ready as its spawn point.
This is the wander anchor and the leash center — it does not change after initialization
(player fleet ships: see §5, F4).

Ships are placed by the location spawn tables (`system-locations.md`) or by tests; the
spawn point is where the ship enters the tree.

---

## 11. Signals Emitted

All events are emitted on the ship's `LocationEventBus` (instance scope, core_spec §5.1).
No external system polls AI state directly.

| Signal | When | Payload |
|---|---|---|
| `ai_state_changed` | Every state transition | Ship net_id, outgoing state name, incoming state name |
| `ai_target_acquired` | On entering PURSUE (R1b: was on every body enter) | Ship net_id, target net_id |
| `ai_target_lost` | On leaving PURSUE / ENGAGE for IDLE | Ship net_id |

---

## 12. Signals Consumed

All on the ship's `LocationEventBus`:

| Signal | Effect |
|---|---|
| `request_tactical_attack` | Enter TACTICAL\_ATTACK (ignored for the target already attacked) |
| `request_tactical_stop` | Leave TACTICAL\_ATTACK; a player fleet ship's anchor moves to its position |
| `request_tactical_move` | Leave TACTICAL\_ATTACK |
| `navigation_order_completed` | Player fleet ship: anchor moves to the arrival point (§5) |
| `ship_stance_changed` | Effective stance pushed by the owner's `StanceController` |
| `ship_damaged` | This ship is the victim: the attacker counts for DEFENSIVE (§4.1) |

Move and formation goals go to `AIPilot` directly (its override stack).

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
    AIController.gd       — state machine, detection, stance rules, goal production
    AIController.tscn     — scene instanced by ShipFactory
/core/resources/
    AIProfile.gd          — profile Resource (behavior + pilot fields)
/data/ai_profiles/
    default.tres          — standard patrol enemy (detection_groups: player)
    fleet_default.tres    — player fleet ships (detection_groups: enemies)
/test/
    StanceCheck.tscn      — R1b headless check: stance rules, repeat attack, contact lost,
                            removed escort
```

Unused `GameplayBalance` fields (no reader since F3): `default_ai_engagement_ratio_close`,
`default_ai_engagement_ratio_far`, `default_ai_retreat_distance`.

---

## 15. Dependencies

- `AIPilot.gd` — `AIController` sets goals on the pilot; pilot must be present on the
  same ship
- `Ship.gd` — `AIController` writes `input_fire` (and the aim through the pilot) through the
  unified ship input interface
- `LocationEventBus` — the instance bus, found with `LocationEventBus.of(self)`
- `PerformanceMonitor` — registered before any autonomous ship enters the scene tree
- `ShipFactory.gd` — attaches `AIController` to every simulated ship at spawn (attack-only
  on the player ship)
- `StanceController` (Fleet Command, server) — pushes `ship_stance_changed` for owned ships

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
- [ ] All state transitions emit `ai_state_changed` on the instance bus
- [x] R1b: a Hold Fire escort does not engage an enemy in range (`test/StanceCheck.tscn`)
- [x] R2: a Hold Fire escort with an explicit attack order attacks and fires (`test/StanceCheck.tscn`)
- [x] R1b: a Defensive escort engages an enemy that hits the player ship, not one only in range
- [x] R1b: an Aggressive escort engages an enemy in range while on a move order, then resumes the order
- [x] R1b: a repeat attack order on the same target keeps the circle direction
- [x] R1b: contact lost ends ENGAGE
- [x] R1b: an escort removed from the queue no longer holds formation
- [ ] Changing which groups a ship detects requires only a profile field change
- [ ] Adding a new behavioral archetype requires only a new `.tres` file
- [ ] 15+ simultaneous autonomous ships run within frame budget at 60 fps
- [ ] All tuning values are editable in the Godot Inspector without recompile
