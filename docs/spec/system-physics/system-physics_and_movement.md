# Physics & Movement System
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

A sim-lite, force-based physics system built on `RigidBody3D` and Jolt. Ships are
proper rigid bodies — forces and torques are applied each frame and Jolt integrates
them. Heavier ships turn and accelerate more slowly as a natural consequence of mass
and moment of inertia; no special-casing in code required.

Gameplay is constrained to the **XZ plane (Y = 0)** by freezing Y translation and
X/Z rotation axes in Jolt. Ship heading is yaw — rotation around Y. Forward is
`-transform.basis.z`, Godot's default 3D forward.

**Core Feel:**
- Ships feel heavy and purposeful, not floaty
- Space feels nearly drag-free — ships coast, top speed is a soft limit rather than
  a hard wall, and lateral momentum mostly persists through turns (target; **not as built**,
  see Linear Drag in §7: today drag is high and ships stop within about a second)
- Turning takes time — ships can optionally bite into their own lateral momentum to
  carve tighter turns at a cost (see Alignment Drag below)
- Projectiles inherit the firing ship's velocity at fire time
- A fighter and a destroyer feel meaningfully different with no other changes
- Assisted steering behaves like a competent flight computer, not a cheat

**Design Goals:**
- `Ship.gd` is a translator between input and Jolt force commands — not a physics
  engine
- All tunable physics values live in `.tres` Resource files — no JSON parsers, no
  string-key typos, full Inspector editability
- The unified input interface is the only contract between the input layer and the
  physics layer — player and AI write to it identically
- Adding a new ship class with different feel requires only a new `ShipStatsResource`
  and `PartStatsResource` entries — no code changes

---

## 2. Architecture

```
ContentRegistry (autoload)
    └── Loads ShipClassResource for each ship class folder
            └── ShipStatsResource   ← base physics values
            └── PartStatsResource   ← per-part delta values

Ship.tscn (RigidBody3D)
    └── Ship.gd
            ├── Reads unified input interface (input_forward, input_strafe,
            │   input_aim_target, input_fire)
            ├── Computes steering torque (assisted steering algorithm)
            ├── Allocates thruster budget (turning takes priority)
            ├── Applies alignment drag (lateral velocity bleed)
            ├── Calls apply_central_force() and apply_torque()
            └── Enforces Y = 0 backstop after each physics step

AIPilot.gd (child of Ship.tscn in scene tree)
    └── Present on every ship — player and AI
    └── Reads goals from AIBehavior (autonomous ships) or Fleet Command (player ship)
    └── Writes the same four input fields Ship.gd reads
    └── No physics knowledge — purely writes intent, reads result

AIBehavior.gd (sibling of AIPilot in scene tree — autonomous ships only)
    └── State machine, detection, goal production
    └── Sets goals on AIPilot each frame

Jolt Physics Integration (engine-managed)
    └── Integrates queued forces against mass and inertia
    └── Applies axis locks (Y translation, X/Z rotation)
    └── Applies linear and angular damping from ShipStatsResource
    └── Ship.gd has no involvement in this step
```

Three layers, strictly separated:

**Layer 1 — Input.** Player keyboard/mouse, AIPilot, or AIBehavior writes
`input_forward`, `input_strafe`, `input_aim_target`, and `input_fire` each
frame. No physics knowledge. No force or velocity writes.

**Layer 2 — Ship.gd.** Reads the input interface, translates it into
`apply_central_force()` and `apply_torque()` calls. That is all it does.
It never writes linear velocity, angular velocity, position, or rotation to
produce motion.

**Layer 3 — Jolt.** Integrates queued forces and torques against mass and
moment of inertia, applies axis locks and damping, produces velocity and
position for the next frame.

The **only** exception to "never write velocity directly" is the Y = 0
backstop: if a collision somehow pushes `position.y` off the play plane before
Jolt's axis lock clamps it, `Ship.gd` zeroes it explicitly. This is defensive,
not motion control.

### 2.1 Physics-only motion rule (user, 2026-11-28; CLAUDE.md hard constraint)

Ships never move by anything other than physics, warp transitions included. No game code writes
a ship's position, rotation, basis, transform, linear or angular velocity, or applies an impulse,
to move or turn it. Ships move and turn only through the input interface (thrust, strafe, aim →
forces and torque). Allowed exceptions, each a single write:

| Exception | Where |
|---|---|
| Spawn state of a new body: position, heading and initial velocity, set once before the body enters the tree (`ShipFactory.spawn_ship(..., yaw, velocity)`; velocity only for the warp arrival exit speed **and the undock exit speed**, `system-stations/system-docking.md §9.2`) | `ShipFactory.spawn_ship`; callers in `LocationManager` (new game, starting escorts, peer join, warp arrival, through `ShipTransfer.rebuild`), `DockingService` (undock, through `ShipTransfer.rebuild`), `LocationSpawner` |
| Y = 0 backstop | `SpaceBody.enforce_play_plane` |
| Client replicas copy the server's physics state (frozen bodies) | `SnapshotClient._drive_replicas`; `LocationManager.client_spawn` (spawn yaw) |
| Visual stand-ins (not ships, own World3D) in the warp streak view | `WarpStreakView._update` |
| Station entity (S2, 2026-12-02): the static body of a station is placed once when it is built, before it enters the tree. Spin of a station part rotates a visual node only. Neither is a ship or a physics body that moves | `Station.build` (counted in `PhysicsOnlyCheck`) |
| Station parts (2026-12-02, user): the final snap of a towed station module or wreck cluster into its socket pose, once, when it passes the tolerance test. Spawn state of derelict wreck clusters (set once before they enter the tree). Not built. See `system-stations/system-stations.md §11` | Station weld function (to be written; one reviewed `PhysicsOnlyCheck` entry) |

Audit 2026-11-28 (R2): no other ship motion write exists in `gameplay/`, `core/`, `ui/`.
`SpaceBody.apply_impulse_at` has no caller. Warps are flown (2026-11-28,
`system-warp_transition.md` §2.5, §5): the fleet burns away on the travel heading before the
departure, and arrives at the warp exit speed on the travel heading, then brakes with thrust.
Tests may teleport ships (setup only).

**Guard:** `test/PhysicsOnlyCheck.tscn` (headless) scans `gameplay/`, `core/`, `ui/` for writes to
position, rotation, basis, transform, linear / angular velocity and impulse calls, and fails when
a file has more such writes than its reviewed count in the allow-list. A new write must be
reviewed against this table before the count goes up.

**Runtime guard:** `test/PhysicsMotionCheck.tscn` runs another test scene (`-- --target <scene>`,
`--max-sec <s>` for one that does not quit) and samples every simulated ship once per physics
frame. Between two samples the ship may only change by one physics step: position by
`v × dt`, yaw by `ω × dt`, velocity by at most `(thrust / mass + (drag + alignment drag) × |v|) × dt`,
spin by at most `(max_torque / I + angular_drag × |ω|) × dt` (25 % margin). Frames with contacts,
a ship's first sample, replicas, frozen ships, ships in a sleeping instance and test-driven ships
(meta `test_driven`, one-frame meta `test_teleport`) are skipped. It catches writes the source
scan cannot see (dynamic property names, aliases).

---

## 3. Entity Hierarchy

```
RigidBody3D
    └── SpaceBody.gd            (shared logical interface for all physics entities)
            ├── Ship.gd         (thruster budget, assisted steering, input interface)
            ├── Asteroid.gd     (Jolt-driven tumble, damage, loot — see ChunkStreamer spec)
            └── Debris.gd       (visual only — may use Node3D with scripted velocity
                                 instead of RigidBody3D; see Section 9)
```

Projectiles are **not** `SpaceBody` instances. They inherit `linear_velocity` from
the firing ship at spawn and are managed entirely by `ProjectileManager`. See the
Weapons spec.

---

## 4. RigidBody3D Configuration

Every ship is a `RigidBody3D` with play-plane enforcement: gravity disabled, Y
translation and X/Z rotation axes frozen via Jolt axis locks. Damping values are
read from `ShipStatsResource` per ship class. Mass is set from `ShipStatsResource`
plus resolved `PartStatsResource` deltas at spawn time. Moment of inertia is set
explicitly at spawn: `inertia = mass × gyration_radius²` on every axis
(`gyration_radius` is a ship stat, metres). It does not come from the collision
shapes, so hitbox art does not change handling (decision 2026-11-29). Centre of mass
stays automatic.

Full property values and spawn-time assignment order live in `phase-physics_forces.md`
(tier 3 — not yet written).

---

## 5. Resource Definitions

Physics stats live in the Ship System's Resource hierarchy. The physics system reads
them at spawn time through `Ship.gd`. `ShipStatsResource` defines base values (mass,
max speed, linear drag, alignment drag, thruster force, torque-thrust ratio).
`PartStatsResource` supplies deltas to all of these. Resolved final stats are the sum
of base values plus applicable deltas. See the Ship System spec for the full schema.

### Alignment Drag — Two Values

The most important physics concept to preserve:

- **`alignment_drag`** (base coefficient from `ShipStatsResource`) — low by default;
  ships feel near drag-free.
- **`alignment_drag_current`** — live runtime coefficient consumed each frame. Any
  system that wants elevated drag writes to this field for one frame only; the physics
  system resets it to base at the end of each frame. This prevents stuck-on effects.

Full field schema and algorithm live in `phase-physics_forces.md` (tier 3 — not yet
written).

---

## 6. Unified Input Interface

All ships — player and AI — are driven through identical fields. `Ship.gd` reads
these unconditionally. The physics system never checks which control mode is active.

| Field | Type | Description |
|---|---|---|
| `input_forward` | float | −1.0 to 1.0. Positive = forward thrust. |
| `input_strafe` | float | −1.0 to 1.0. Positive = strafe right. |
| `input_aim_target` | Vector3 | World-space aim point. Y = 0 always. |
| `input_fire` | Array[bool] | One bool per fire group. True = group is active. |

In Pilot mode, player keyboard and mouse populate these fields each frame. In Tactical
mode or AI control, `AIPilot.gd` populates them. `Ship.gd` reads
unconditionally.

This interface is the boundary between the input layer and the physics layer. Nothing
crosses this boundary in the other direction.

---

## 7. Key Behaviors

### Mouse-to-World

The player's aim target is produced by intersecting a camera ray with the Y = 0 plane.
This is the canonical mouse-to-world method for the entire project.

`get_global_mouse_position()` does not exist in 3D. Every system that needs a
world-space position from the mouse uses the ray-plane intersection approach:
project a ray from the camera through the mouse position and intersect it with
`Plane(Vector3.UP, 0.0)`.

### Heading and Heading Error

Ship forward direction is `-transform.basis.z`. Heading error is the signed yaw delta
between the ship's current heading and the direction to `input_aim_target`, wrapped to
±π. Y component is always zeroed before any direction calculation.

### Assisted Steering

A control-system behavior, not magic. Each frame `Ship.gd` decides whether to
accelerate toward the target heading or brake against the current angular velocity. The
decision is based on whether the ship's angular velocity is large enough that it will
overshoot the target before it can stop at maximum torque.

The controller follows the braking curve: target spin
`ω_target = sign(error) · min(√(2 · α_max · |error|), k · |error|)` (α_max = `max_torque` / I;
k = `GameplayBalance.steering_settle_gain`, the linear zone near the target). Torque is
`I · (ω_target − ω) / Δt`, clamped to ±`max_torque`. Far from the target this is full torque
(accelerate); past the curve it is full reverse torque (brake); near the target it falls
to zero, so the ship settles without frame-by-frame torque flips (decision 2026-11-29).
Fighters use low `angular_drag`, so the spin-up and slow-down are visible; high
`angular_drag` caps spin speed fast and reads as a constant turn rate.

This produces smooth deceleration that lands on the cursor heading without oscillation.
Heavier ships with higher moment of inertia simply take longer to turn — the lag is
physical, not artificial.

### Thruster Budget Allocation

The ship has one per-frame thrust budget (`thruster_force`). Turning gets priority;
translation gets the remainder.

Turning cost = `abs(torque_demand) × torque_thrust_ratio`. Translation force is scaled
by the remaining budget after turning cost is subtracted. Diagonal translation input is
clamped to unit magnitude so that holding forward and strafe simultaneously does not
produce extra thrust.

**Effect in play:** Corkscrewing around an enemy turns slower than straight-line
flight. No UI explains this; players feel it.

### Linear Drag and Top Speed (as built; B-6)

Jolt `linear_damp` (= the ship's `linear_drag` stat) removes speed in proportion to speed, so
it sets both values that define the feel:

- **Top speed** = `thruster_force / (mass × linear_drag)` (thrust equals drag). `Ship.gd` does not
  enforce `max_speed`; only the AIPilot caps its desired speed at `max_speed` and uses the lower
  of the two as cruise speed.
- **Coast time**: with thrust released speed halves every `ln 2 / linear_drag` seconds.

As built: fighter `linear_drag` 0.8 (speed halves in ≈ 0.9 s), corvette 1.2
(≈ 0.6 s). This contradicts the near drag-free target above. User decision B-6: a middle value so
ships coast for some seconds (speed halves in about 3–5 s) with top speeds kept playable
(through `max_speed` / thrust) and the AIPilot retuned. Not built yet: todo (`docs/todo.md`
"Physics").

### Partial Alignment Drag

The universe is nearly drag-free. Ships coast, and lateral momentum mostly persists
through turns. Alignment drag is a force that opposes only the **lateral** velocity
component — the component perpendicular to heading. The axial component (along
heading) is unaffected.

When active, alignment drag bleeds off sideways drift without abolishing forward
momentum. The ship's hull "bites into" its own slide to carve a tighter turn.

Applied as a force, not a direct velocity write. It stacks correctly with other forces
through Jolt integration.

**At base coefficient (low):**
- Gentle turn: essentially no bleed — ship keeps its momentum
- Hard turn: ship visibly slides sideways through the maneuver
- U-turn: lateral drift persists for several seconds

**At elevated coefficient (high):**
- Gentle turn: slight tightening
- Hard turn: noticeable grip, ship carves the turn
- U-turn: lateral drift scrubs quickly; re-acceleration required

### Per-Frame Pipeline

Each physics step computes assisted steering torque, allocates the thruster budget
(turning first, translation with the remainder), applies alignment drag as a force,
queues all forces and torques to Jolt, and asserts the Y = 0 backstop. Full
step-by-step order, exact formulas, and integration details live in
`phase-physics_forces.md` (tier 3 — not yet written).

---

## 8. Angular Inertia by Ship Class

These are tuning targets, not hard values. All fall out of mass, `gyration_radius`,
and thruster values interacting through Jolt.

| Ship Class | Feel |
|---|---|
| Fighter | Snappy — cursor tracking nearly immediate |
| Corvette | Responsive — small lag at high turn rates |
| Frigate | Deliberate — heading changes require planning |
| Destroyer+ | Sluggish — commit to your heading |

---

## 9. Momentum Inheritance (Projectiles)

Projectiles inherit the firing ship's `linear_velocity` at fire time. Y component is
explicitly zeroed — projectiles ride the play plane.

`Ship.gd` passes the firing velocity to `ProjectileManager` alongside muzzle position,
aim direction, and weapon data. `ProjectileManager` adds the inherited velocity to the
muzzle velocity to produce the projectile's world-space velocity.

**Effect in play:**
- Firing forward while fast: rounds travel faster relative to the world
- Firing laterally while strafing: rounds angle with travel direction
- Firing backward: rounds may slow, stop, or travel backward

---

## 10. Asteroids and Debris

### Asteroids

`RigidBody3D` with the same axis locks as ships — Y translation frozen, X/Z rotation
frozen. Asteroids yaw-tumble on the play plane. Jolt handles collision response and
tumbling entirely. HP, size tier, and loot table per instance — see ChunkStreamer spec.

### Debris

Visual only. `Node3D` (not `RigidBody3D`) with an initial velocity integrated manually
each frame. Yaw spin randomized at spawn. Short lifetime timer — freed when it
expires. No collision shape; debris never participates in hit detection.

If Debris requires physics interaction in the future, promote to `RigidBody3D` and
revisit at that point.

---

## 11. Signals

Physics does not emit cross-system signals directly. `Ship.gd` emits local signals to
its child components using Godot signals — these do not route through `GameEventBus`.

Relevant cross-system signals that involve physics output:

| Signal | Bus | Description |
|---|---|---|
| `ship_destroyed` | `GameEventBus` | Emitted by Ship when hull HP reaches zero — not a physics signal, but ships emit it immediately before `queue_free()` |

Physics state (velocity, position, heading) is read directly by systems in the same
scene branch via node reference. It is not broadcast.

---

## 12. Performance Instrumentation

| Metric | Canonical Name |
|---|---|
| Thrust and alignment drag computation | `Physics.thruster_allocation` |
| Active physics bodies (count) | `Physics.active_bodies` |

`Physics.thruster_allocation` wraps the full per-frame force and drag computation
inside `Ship.gd`'s physics step. `Physics.active_bodies` is set once per second by
`GameBootstrap` from the `"physics_bodies"` group (ships and asteroids of every instance; R1b B-14).

Only instrument operations expected to take > 0.1ms. Never instrument inside inner
loops — wrap the whole loop.

---

## 13. Files

```
/gameplay/
    /physics/
        SpaceBody.gd              ← shared logical interface for all physics entities
    /entities/
        Ship.tscn                 ← RigidBody3D — one scene for all ship types
        Ship.gd                   ← input interface, thruster budget, assisted steering
        Asteroid.gd               ← Jolt-driven tumble, HP, loot hook
        Debris.gd                 ← visual-only, manual velocity, short lifetime
```

---

## 14. Dependencies

- `PerformanceMonitor` registered before any `SpaceBody` enters the scene tree
- `ContentRegistry` loaded — ships read physics stats from `ShipClassResource`
  (via `ShipStatsResource` and resolved `PartStatsResource` deltas) at spawn time
- Jolt physics backend enabled in Godot project settings
- `ProjectileManager.cs` receives inherited velocity from `Ship.gd` at fire time
- `Camera3D` providing the ray source for mouse-to-world — player input requires a
  camera reference to produce the aim target; `Ship.gd` itself does not hold one

---

## 15. Assumptions

- `torque_thrust_ratio` starting values per ship class are placeholders — tune first
- `alignment_drag` defaults low — ships should feel near drag-free; tune so that
  coasting and hard-turn slide feel right before wiring any systems that elevate it
- Inertia is explicit (`mass × gyration_radius²`); Jolt's inertia-from-collision-shape
  is not used, because real part hulls made fighters turn 5–14× slower
- Asteroids using `RigidBody3D` is assumed to work cleanly with Jolt — fall back to
  kinematic `Node3D` with scripted tumble only if collision proves problematic
- Y-axis locks plus the backstop assertion is belt-and-suspenders — if Jolt axis locks
  prove reliable in practice, the backstop can be removed after validation

---

## 16. Success Criteria

- [ ] Fighter and Destroyer feel meaningfully different to pilot with no other changes
- [ ] Cursor tracking produces smooth deceleration with no oscillation or overshoot
- [ ] Strafing while turning is visibly slower than turning while stationary
- [ ] Hard 90° turn at max speed at base alignment drag produces visible lateral slide —
      ship carries its original momentum through the maneuver
- [ ] Raising `alignment_drag_current` mid-flight visibly tightens the turn arc;
      the one-frame reset prevents any persistent effect from getting stuck on
- [ ] Ships coast noticeably when thrust input is released — space feels near drag-free,
      not like molasses
- [ ] Projectiles visibly angle when fired laterally from a moving ship
- [ ] Debris inherits ship velocity on death and drifts convincingly
- [ ] All ships remain at Y = 0 under all conditions, including collisions
- [ ] Ships yaw only — no visible pitch or roll ever
- [ ] Mouse-to-world produces correct aim targets at all camera zoom levels
- [ ] `Physics.thruster_allocation` and `Physics.active_bodies` are visible in the
      performance overlay
- [ ] 50 simultaneous ships run within frame budget at 60fps
- [ ] All physics tuning values are editable in the Godot Inspector without opening a
      script
- [ ] No `CharacterBody2D`, `CharacterBody3D`, `RigidBody2D`, or direct velocity
      assignment anywhere in the physics code path
- [ ] AIPilot and player input write the same four fields — Ship.gd cannot tell
      the difference
