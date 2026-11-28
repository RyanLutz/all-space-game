# Weapons & Projectiles System
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

A data-driven weapon system built around hardpoints on ships, five weapon archetypes,
a dual heat/power resource model, and a high-performance projectile pipeline. Everything
that controls how a weapon behaves — damage, fire rate, heat, power draw, guidance mode
— lives in `.tres` Resource files. No weapon behavior is hardcoded.

The system operates fully in 3D. All positions and velocities are `Vector3` with Y = 0
enforced at all times. Projectiles inherit the firing ship's 3D velocity at spawn.
Detection and trigger volumes use `Area3D`.

**Design Goals:**
- Weapon archetypes feel meaningfully different to use
- Hardpoint type and fire group assignment create real tactical decisions
- Heat and power create interesting tradeoffs under sustained fire
- Damage types reward mixed loadouts and punish lazy ones
- All tunable values live in Resource files — no recompile for balance passes
- Weapon models are visually present on ships, positioned at hardpoint empties
- Each weapon is a self-contained folder — adding a new weapon requires no code changes

---

## 2. Architecture

```
Ship (RigidBody3D)
    └── ShipVisual (Node3D)
            ├── [hull part MeshInstance3D]
            │       └── HardpointEmpty_{part}_{id}_{size} (Node3D)   ← baked by artist
            │               ├── HardpointComponent.gd                ← type, arc, heat, damage state
            │               └── WeaponModel (MeshInstance3D)         ← from content folder
            │                       └── Muzzle (Marker3D)            ← projectile spawn point
            └── [other part MeshInstance3D]
                    └── HardpointEmpty_{part}_{id}_{size} (Node3D)

ProjectileManager.cs        ← C# — dumb pool for ballistic, pulse, dumb rocket, hitscan beam
GuidedProjectilePool.gd     ← GDScript — missile pool
```

`HardpointComponent.gd` is the behavioral owner of each hardpoint. It knows the type
(fixed, gimbal, partial turret, full turret), fire arc, current heat, damage state,
and which fire groups it belongs to. `WeaponComponent.gd` is attached to the weapon
model and owns the firing logic — it reads stats from the weapon's Resource and
coordinates with `ProjectileManager` or `GuidedProjectilePool` via its instance `LocationEventBus`.

The player ship and AI ships share identical hardpoint and weapon infrastructure. There
is no separate player weapon path or AI weapon path.

---

## 3. Content Structure

Each weapon lives in its own folder under `/content/weapons/`. The folder name is the
weapon's content ID. Four weapons exist:

```
/content/weapons/
    /autocannon-small/        weapon.tres (ballistic),     autocannon-small.glb (+ .blend)
    /beam_laser-small/        weapon.tres (energy_beam),   beam_laser-small.glb
    /pulse_laser-small/       weapon.tres (energy_pulse),  pulse_laser-small.glb
    /torpedo_launcher-small/  weapon.tres (missile_dumb),  torpedo_launcher-small.glb
```

There is no `missile_guided` weapon content; `test/GuidedHitCheck.tscn` spawns a guided
missile directly. `ContentRegistry.gd` scans `/content/weapons/` at startup and indexes
every folder with a `weapon.tres`. Weapon Resources and asset paths are always resolved
through `ContentRegistry` — no path is ever hardcoded in GDScript.

**Adding a new weapon requires only creating a new content folder with a `weapon.tres` file
and its model. No code changes.**

---

## 4. Resource Model

One Resource class for every archetype: `WeaponDefinition` (`core/resources/WeaponDefinition.gd`).

| Field | Type | Content |
|---|---|---|
| `weapon_id`, `display_name`, `description` | String | Identity |
| `archetype` | String | `ballistic`, `energy_beam`, `energy_pulse`, `missile_dumb`, `missile_guided` |
| `stats` | Dictionary | Archetype stats: `damage` or `damage_per_second`, `fire_rate`, `muzzle_speed`, `range`, `heat_per_shot` / `heat_per_second`, `power_per_shot` / `power_per_second`, `projectile_lifetime`, `component_damage_ratio`, `ammo_capacity`, `blast_radius` (only the keys the archetype uses) |
| `assets` | Dictionary | `model` (GLB file in the folder), `icon` |
| `effects` | Dictionary | Effect ids, colours and scales (muzzle flash, trail, beam) |

**Damage tuning:** `DamageTypeData` (`vs_shields`, `vs_hull`), one file per damage type in
`/data/damage_types/` (`ballistic`, `energy_beam`, `energy_pulse`, `missile`), loaded by
`ContentRegistry.get_damage_type(id)` (§11).

Missile tunables `turn_rate`, `fuel`, `lock_cone_degrees`, `blast_radius` and the guidance
mode do not come from the weapon: `WeaponComponent` sends the `GameplayBalance` defaults
(`default_missile_*`) and `"auto_lock"` (§9).

---

## 5. Hardpoints

### What a Hardpoint Is

A hardpoint is a named empty node (`Node3D`) baked into a ship part mesh at authoring
time in Blender and exported with the GLB. Its name follows the convention defined in
the Ship spec:

```
HardpointEmpty_{part}_{id}_{size}
```

The empty's world transform defines both position and base muzzle facing direction.
Forward (`-transform.basis.z`) is the muzzle direction. No position or orientation data
belongs in any Resource — the artist bakes it into the node's transform.

### Hardpoint Types and Fire Arcs

| Type | Arc | Behavior |
|---|---|---|
| Fixed | 5° | Ship must aim. No rotation. |
| Gimbal | 25° | Auto-tracks aim point within arc. Compensates heading lag. |
| Partial Turret | 120° | Cannot fire directly behind. |
| Full Turret | 360° | Any direction. |

The hardpoint type comes from `ShipDefinition.hardpoint_types` (default `fixed`). The arc per
type is a literal in `ShipFactory` (kept per N-19, D-27).

Turret and gimbal tracking use the same algorithm — both rotate the weapon model in
local space toward `input_aim_target`, clamped to their respective arc limits. On heavy
ships, gimballed weapons can stay on target even when the ship's heading has not fully
caught up. AI ships benefit from gimbal tracking identically to the player.

As built (Q7): `HardpointComponent` (not on replicas) sets `aim_yaw` each physics tick for every
non-`fixed` hardpoint with a weapon = signed angle (about world up) from the hardpoint's base forward
to `get_aim_direction()`, and turns the weapon model by it about the hardpoint's local axis that
points to world up (rest basis kept from assembly). The model has no traverse speed limit yet (it
snaps to the arc-clamped aim). Replicas take `aim_yaw` from the weapon-state message
(system-netcode.md §5.1.3).

### Fire Groups

Weapons are organized into fire groups. The player fires an entire group simultaneously:

| Group | Index | Default Input |
|---|---|---|
| Primary | 0 | Left click |
| Secondary | 1 | Right click |
| Tertiary | 2 | TBD |

Hardpoints use a many-to-many mapping — a single hardpoint can belong to multiple
groups and fires when any of its assigned groups is active. Fire group assignment
belongs in the `fire_groups` map of `ShipDefinition.default_loadout` (merged with a loadout
override at spawn). It is not a field on any weapon Resource. See the Ship spec.

### Heat Ownership

Thermal infrastructure is split between the weapon and the hardpoint:

| Property | Owner | Source |
|---|---|---|
| `heat_per_shot` / `heat_per_second` | WeaponComponent (reads from weapon Resource) | Weapon Resource |
| `heat_capacity` | HardpointComponent | `GameplayBalance` default (D-27) |
| `passive_cooling` | HardpointComponent | `GameplayBalance` default (D-27) |
| `overheat_cooldown` | HardpointComponent | `GameplayBalance` default (D-27) |

`WeaponComponent` reports how much heat each firing event generates. `HardpointComponent`
owns the thermal state, applies the heat, and manages lockout. The weapon is unaware of
the hardpoint's thermal capacity.

### Hardpoint Damage States

> **Not built yet (todo, user 2026-11-28, review D-4).** All hits are hull hits now:
> `DamageResolver` finds no hardpoint at the hit position, so no hardpoint takes damage,
> no damage state changes and `hardpoint_destroyed` is never emitted. The rules below are the
> design for the later item (`docs/todo.md`). The code paths stay in place for it.

Hardpoints are damageable components with their own HP. When a hit position falls within
a hardpoint's collision region, `component_damage_ratio` (from the weapon Resource) splits
damage between hull HP and hardpoint HP.

| State | HP% | Effect |
|---|---|---|
| Nominal | 100–60% | Full performance |
| Damaged | 59–25% | Reduced fire rate; increased heat generation |
| Critical | 24–1% | Chance to misfire per shot |
| Destroyed | 0% | Weapon non-functional until repaired |

`hardpoint_destroyed` is emitted on the instance `LocationEventBus` when HP reaches 0.

### Weapon Model Assembly

`ShipFactory.gd` assembles the weapon layer at spawn time: it discovers hardpoint
empties in the part tree, attaches `HardpointComponent` and `WeaponComponent` nodes,
and instances the weapon model from the loadout's `weapon_id`. Full assembly steps,
node naming convention, and `Muzzle` marker requirements live in the Ship spec.

### Weapon Colorization

Weapon models use the same shared material instance as the ship hull. The weapon
artist paints vertex colors using the same four-channel convention (R = primary hull,
G = accent, B = faction marking, A = glow / energy conduits). When the ship's faction
color scheme is applied, weapons inherit it automatically.

---

## 6. Weapon Archetypes

### Ballistic

Physical projectiles with travel time. Momentum inherited from the firing ship.

- **Damage profile:** Low vs shields; high vs hull. Kinetic energy dissipates on shield
  surfaces but punches through unshielded armor.
- High ammo count; low power draw; moderate heat per shot
- Subtype — Autocannon: high fire rate, moderate damage per shot
- Subtype — Mass Driver: low fire rate, very high damage, armor penetration (deferred)
- Projectiles managed by `ProjectileManager.cs` dumb pool
- Y component of velocity is always 0

### Energy — Continuous Beam

Instant hitscan raycast, active while fire input is held.

- **Damage profile:** Very high vs shields; low vs hull. Heat absorbed by armor plating.
- High power draw per second and heat per second — the primary limiting factors
- Ray cast from `Muzzle` marker in the weapon's forward direction, once per physics tick
  while the trigger is held. Damage per hit = `damage_per_second` × physics tick
  (`DamageResolver`, D-3 2026-11-28), so 1 s of beam deals `damage_per_second` before the
  damage type multipliers
- Beam visual endpoint from `hitscan_resolved` → `WeaponComponent` → its local `BeamRenderer`
- Stops firing automatically when `power_current` reaches zero (brownout)

### Energy — Rapid Pulse

High-rate discrete hitscan shots. Not a continuous beam — each shot is independent.

- **Damage profile:** High vs shields; moderate vs hull. Less extreme than beam.
- Moderate power draw and heat per shot
- Managed by `ProjectileManager.cs` hitscan path (not pooled structs)

### Missile — Dumb Rocket

Travels in a straight line after launch. No guidance.

- **Damage profile:** Moderate vs shields; high vs hull. Full explosion damage only
  reaches hull after shields are stripped.
- No area damage, no `missile_detonated` and no explosion effect on impact: the rocket hits
  like a ballistic round (area damage is out of scope, docs/todo.md, D-11). Ammo is not
  tracked; no power draw
- Managed by `ProjectileManager.cs` dumb pool (same struct as ballistic; no steering)

### Missile — Guided

Steered after launch by its defined guidance mode. See Section 9.

- **Damage profile:** Same as dumb rocket
- Slower than dumb rockets; higher damage; longer range
- Heat generated at launch only, not during flight
- Managed by `GuidedProjectilePool.gd`

---

## 7. Resource Systems

### Heat System

Heat is tracked per hardpoint — not per ship. `HardpointComponent` is the owner of all
thermal state. The behavioral model:

- Each firing event (or each second for beams) applies heat to the hardpoint's current
  level, scaled by the hardpoint's damage state modifier — damaged hardpoints run hotter
  (damage states not built yet, §5: the modifier is always 1)
- When heat reaches capacity, the hardpoint enters overheat lockout for `overheat_cooldown`
  seconds
- Passive cooling drains heat at all times, also during the lockout (D-1, 2026-11-28). At
  the end of the lockout the heat is below capacity, so the weapon fires again with the
  trigger held
- A critical-state hardpoint can trigger spontaneous overheat mid-burst (not built yet, §5)

Heat capacity, passive cooling rate, and overheat cooldown are properties of
`HardpointComponent.gd`, set from `GameplayBalance` (`default_heat_capacity`,
`default_passive_cooling`, `default_overheat_cooldown`) for every hardpoint (D-27). They are
not weapon properties. There is no per-hardpoint-type heat resource.

**Timing implementation:** See `phase-heat_power_timing.md` for the framerate-independent
`_physics_process` integration of heat, power, cooldowns, and beam damage ticks.

### Power System

Power is tracked per ship via a shared pool in `Ship.gd`. All energy draws compete
against the same pool:

| Consumer | Draw Type |
|---|---|
| Energy beam weapons | Continuous per second while active |
| Energy pulse weapons | Per-shot draw |
| Shield regen | Continuous per second while regenerating |
| Engine boost (deferred) | Spike draw |

**Brownout behavior:** When the ship's power pool reaches zero, energy weapons cannot
fire and shield regen pauses. Ballistic weapons and missiles are unaffected. This is the
natural consequence of an all-energy loadout under sustained fire — no explicit brownout
flag is needed. `WeaponComponent` checks available power before firing and suppresses
the shot if the draw cannot be satisfied.

### Shield System

Shields are owned by `Ship.gd` as part of the ship's stat block. Their behavior:

- Shield HP absorbs incoming damage before hull takes any
- After taking any hit, on the shield or on the hull, the delay timer resets before regen
  can begin (D-2, user 2026-11-28: `DamageResolver` resets it for a shield hit, `Ship.apply_damage`
  for a hull hit)
- Regen draws from the ship's power pool per second; if power is insufficient,
  regen pauses
- Continuous incoming damage keeps the delay timer reset, preventing recovery
- Energy weapons are the ideal suppression tool — high shield damage keeps regen
  permanently interrupted

Shield stats (`shield_max`, `shield_regen_rate`, `shield_regen_delay`,
`shield_regen_power_draw`) are in `ShipDefinition.base_stats` / `part_stats` and the shield
module (Ship spec). They are not weapon properties.

---

## 8. Projectile Management

### ProjectileManager (C#)

Handles all non-guided projectiles: ballistic rounds, pulse shots, dumb rockets, and
hitscan beams. C# is used here for the tight update loops over large projectile counts.

**Dumb Pool — Ballistic and Dumb Rocket**

Pre-allocated pool of projectile structs updated in a tight loop per frame. Each struct
tracks position, velocity, lifetime, weapon Resource reference, and owner ship ID.
Collision detection per projectile uses a sweep raycast from last position to current
position — catches fast projectiles that would tunnel through targets between frames.
All Y components of position and velocity are always 0.

`WeaponComponent.gd` requests a spawn via the instance bus signal `request_spawn_dumb`,
providing muzzle position, aim direction, inherited ship velocity, lifetime, weapon ID,
and owner ID. `ProjectileManager.cs` subscribes to this signal and populates a slot in
the pool.

**Hitscan — Beam and Pulse**

Not pooled — resolved immediately on fire. A raycast is fired from the `Muzzle` marker
position in the weapon's forward direction, up to the weapon's range. A hit emits
`projectile_impact` (damage by `DamageResolver`) and `projectile_hit`. Every hitscan emits
`hitscan_resolved(origin, end, hit, weapon_id, owner_id, hardpoint_id)`; the firing
`WeaponComponent` uses it for the beam / pulse visual endpoint.

Hitscan is requested via the instance bus signal `request_fire_hitscan`.

### GuidedProjectilePool (GDScript)

Smaller pool of guided missile objects managed in GDScript — missiles are far less
numerous than bullets, so per-object overhead is acceptable. Each active missile
updates its steering per frame toward its resolved target position, clamped to
`turn_rate`. Velocity Y is zeroed after every update. Fuel decreases each frame;
the missile self-destructs at zero.

Hits use a swept ray per physics frame and blast damage a sphere query, both with
`collision_layer_mask` = all layers, the same as dumb projectiles (ships and asteroids are on
layer 1; ray and shape queries skip Areas). The earlier `0b1110` mask missed every ship
(fixed 2026-11-26 Q0).

Guided missiles are spawned via the instance bus signal `request_spawn_guided`.

---

## 9. Missile Guidance Modes

The pool knows three modes. As built, `WeaponComponent` always sends `"auto_lock"` (D-10);
the mode is not read from the weapon.

### `auto_lock` (built)

At launch, the missile scans for the nearest enemy within a forward cone
(`lock_cone_degrees`, `GameplayBalance.default_missile_lock_cone_degrees`). It locks that
target and tracks it until impact, self-destruct, or target destruction.

**No-target fallback:** when a missile has no valid target, it steers at a point
`GameplayBalance.missile_fallback_lead_distance` (default 1000) ahead along its velocity
(dumb-fire continuation).

### `track_cursor` (not built yet)

Planned: the missile steers toward the owner's aim point each frame. As built it uses the
no-target fallback. See docs/todo.md.

### `click_lock` (not built yet)

Planned: the player designates a lock target before firing; the missile tracks it. As built it
behaves as `auto_lock` without the launch scan (fallback only). The lock panel is not built
either (UI spec). See docs/todo.md.

---

## 10. Damage Resolution Pipeline

When a projectile or hitscan hit registers on a ship, damage flows through a
resolution pipeline: shield absorption → hull multiplier → hardpoint component split
(not built yet, §5: all hits are hull hits) → HP application. The pipeline is signal-driven — `ProjectileManager` emits
`projectile_impact`, and a `DamageResolver` listens and performs all math.

**Implementation detail:** See `phase-damage_resolution.md` for the full algorithm,
file structure, signal wiring, and success criteria.

---

## 11. Damage Type Matrix

All values are placeholder starting points. Tune after first combat playtest. Each row is
a `DamageTypeData` file in `/data/damage_types/`.

| Archetype | vs Shields | vs Hull | Design Intent |
|---|---|---|---|
| Ballistic | 0.4× | 1.5× | Kinetic energy dissipates on shield surfaces |
| Energy beam | 1.8× | 0.5× | Heat absorbed by armor plating |
| Energy pulse | 1.5× | 0.6× | Slightly less extreme than continuous beam |
| Missile (explosion) | 0.6× | 1.4× | Full hull damage only after shields are stripped |

---

## 12. Signals

All weapon signals are on the instance `LocationEventBus` (`system-game_event_bus.md`).

| Signal | Payload | Description |
|---|---|---|
| `request_spawn_dumb` | position, velocity, lifetime, weapon_id, owner_id | `WeaponComponent` → `ProjectileManager.cs`. Spawns a ballistic round or dumb rocket |
| `request_fire_hitscan` | origin, direction, range_val, weapon_id, owner_id, hardpoint_id | `WeaponComponent` → `ProjectileManager.cs`. Resolves beam or pulse immediately |
| `hitscan_resolved` | origin, end, hit, weapon_id, owner_id, hardpoint_id | `ProjectileManager.cs` → `WeaponComponent` (visual endpoint), `SnapshotServer` (fire event) |
| `request_spawn_guided` | position, velocity, guidance_mode, weapon_data, owner_id | `WeaponComponent` → `GuidedProjectilePool` |
| `weapon_fired` | ship, weapon_id, position | `WeaponComponent` on each shot (beam: on start). No listener yet |
| `projectile_impact` | position, weapon_id, owner_id, target | Pools → `DamageResolver`. Hit confirmed |
| `projectile_hit` | position, normal, surface_type | Pools → `EffectsService` (impact VFX) |
| `missile_detonated` | position, explosion_id | `GuidedProjectilePool` → `EffectsService` |
| `hardpoint_destroyed` | ship node, hardpoint_id | Not emitted in play (hardpoint damage not built, §5) |

Local signals within a ship scene (between `Ship.gd` and its components) use Godot
signals directly and do not route through the bus.

---

## 13. Performance Instrumentation

| Metric | Name |
|---|---|
| Dumb projectile pool update | `ProjectileManager.dumb_update` |
| Guided projectile pool update | `ProjectileManager.guided_update` |
| Projectile collision checks | `ProjectileManager.collision_checks` |
| Active dumb projectiles (count, summed over instances) | `ProjectileManager.dumb_active_count` |
| Active guided projectiles (count, summed over instances) | `ProjectileManager.guided_active_count` |
| Hit detection / component resolve | `HitDetection.component_resolve` |
| Weapon component update (per weapon, P7) | `Weapons.update` |

`HitDetection.component_resolve` wraps `DamageResolver._on_projectile_impact` (one call per
hit; summed per frame, R1a 2026-11-28).

`Weapons.update` wraps `WeaponComponent._physics_process` (cooldown, beam visuals, fire
decision); summed per frame through `PerformanceMonitor.get_total_ms` (P7).
The dumb pool holds `DumbPoolCapacity` = 4096 projectiles per instance (P7: 250 ships opening
fire together overflowed 1024). An exhausted pool drops the projectile and warns once per
instance. Collision sweeps cost about 4 µs per active projectile (P7 measure).

`ProjectileManager.dumb_update` wraps the full dumb pool update loop.
`ProjectileManager.guided_update` wraps the full guided pool update loop.
`ProjectileManager.collision_checks` wraps the collision sweep pass.
`ProjectileManager.dumb_active_count` and `ProjectileManager.guided_active_count` are kept by
each pool with `add_count` (each instance adds its share, N-07).

---

## 14. Files

```
/core/resources/
    WeaponDefinition.gd
    DamageTypeData.gd
    GameplayBalance.gd, default_balance.tres   ← heat, missile and fallback defaults

/gameplay/weapons/
    ProjectileManager.cs                ← C# only; per-instance service
    GuidedProjectilePool.gd             ← per-instance service
    DamageResolver.gd                   ← per-instance service (phase-damage_resolution.md)
    WeaponComponent.gd                  ← firing logic; attached to the weapon model node
    HardpointComponent.gd               ← type, arc, heat, damage state, fire groups

/gameplay/effects/
    BeamRenderer.gd, MuzzleFlashPlayer.gd   ← local weapon visuals

/content/weapons/<id>/weapon.tres + model GLB   (§3)

/data/damage_types/<id>.tres            ← DamageTypeData
```

---

## 15. Dependencies

- `PerformanceMonitor` registered before any weapon system initializes
- `ContentRegistry` loaded before any ship spawns — indexes weapon Resources and
  provides lookup by weapon ID
- `Ship.gd` from the Physics spec — exposes `linear_velocity`, `power_current`,
  and the unified input interface (`input_fire`)
- `ShipFactory.gd` from the Ship spec — handles hardpoint empty discovery and
  `WeaponComponent` attachment
- `GameplayBalance` (`default_balance.tres`) — heat and missile defaults
- `HitDetection` system (deferred spec, not built; todo) — provides component region lookup at
  hit position for step 2 of the damage pipeline
- Effects system (`system-vfx/system-effects.md`) — impact, muzzle and explosion effects
- `LocationEventBus` defines all signals in Section 12

---

## 16. Assumptions

- All damage values and multipliers are placeholder starting points; tune after first
  combat playtest
- Heat values are one set of `GameplayBalance` defaults for every hardpoint; tune in-editor
- `component_damage_ratio` values are conservative defaults — increase if hardpoint
  destruction feels too rare (unused until hardpoint damage is built, §5)
- Missile `turn_rate` of 90°/s is an initial estimate — too high makes missiles
  unavoidable, too low makes them useless; treat as the primary missile difficulty knob
- `lock_cone_degrees` for `auto_lock` defaults to 60°; tune per missile type
- Ammo capacity is defined in Resources but assumed unlimited during development;
  ammo tracking and reload are deferred to a later phase
- Area explosion damage is not built (docs/todo.md, D-11) — every missile hit is a point hit
- Weapon model GLBs are placeholder geometry until the art pass; `Muzzle` marker
  placement is what matters for correct projectile origin
- AI lead prediction lives in AI profiles (AI spec), not in weapon Resources
- `HitDetection` region mapping is stubbed during development — treat all hits as
  hull hits until that spec is implemented

---

## 17. Success Criteria

- [ ] Ballistic, beam, pulse and dumb rocket weapons fire and deal damage; a guided missile hits
      and damages a ship (`test/GuidedHitCheck.tscn`)
- [ ] Weapon models appear positioned correctly at hardpoint empties on assembled ships
- [ ] Gimbal, fixed, partial turret, and full turret hardpoints correctly constrain
      fire arc
- [ ] Fire groups work correctly — left click fires group 0, right click fires group 1
- [ ] A hardpoint in multiple groups fires when any of its groups is activated
- [ ] Damage type matrix visibly affects combat — energy strips shields faster,
      ballistic chews hull
- [ ] Continuous beam drains power — an all-energy loadout is starved under sustained
      fire
- [ ] Overheat lockout occurs and is visible to the player
- [ ] Shield regen starts after delay, pauses when taking hits, competes for power
- [ ] Guided missile tracks its target (`auto_lock`; `track_cursor` / `click_lock` not built)
- [ ] `auto_lock` missile acquires the nearest enemy in its forward cone at launch
- [ ] A hardpoint in damaged state exhibits reduced fire rate and increased heat (not built yet, §5)
- [ ] A destroyed hardpoint is non-functional; `hardpoint_destroyed` emitted (not built yet, §5)
- [x] Heat cools during the overheat lockout; the weapon fires again after it with the trigger
      held (`test/CombatRulesCheck.tscn`, D-1)
- [x] A shield-only hit resets the shield regen delay (`test/CombatRulesCheck.tscn`, D-2)
- [x] 1 s of beam deals `damage_per_second` × vs_hull within 5 % (`test/CombatRulesCheck.tscn`, D-3)
- [ ] All projectile positions and velocities maintain Y = 0 at all times
- [ ] Projectiles inherit firing ship velocity at spawn
- [ ] 200+ simultaneous dumb projectiles run within frame budget at 60 fps
- [ ] All weapon stats are editable in the Godot Inspector without opening a script
- [ ] A new weapon can be added by creating a `/content/weapons/<id>/` folder with a
      `weapon.tres` and its model — no code changes required
- [ ] Weapon Resources loaded via `ContentRegistry` — no hardcoded asset paths in
      GDScript
- [ ] `ProjectileManager.dumb_update`, `guided_update`, `collision_checks`,
      `dumb_active_count` and `guided_active_count` are visible in the performance overlay
