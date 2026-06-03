# Combat VFX System
*Tier 2 — System Spec. No code. No internal variable names.*

> ⚠️ **SUPERSEDED (2026-06-01) by [`system-effects.md`](system-effects.md).** The
> combat-VFX behaviors here (muzzle flashes, beams, impacts, shield ripples,
> explosions) are now composite effects in the general Effects System. `VFXManager`,
> `EffectDefinition`, and the per-category `effect.tres` files have been removed and
> replaced by `EffectsService` + the atom/compositor model. This document remains for
> historical reference only — do not treat it as authoritative.

---

## 1. Overview

A data-driven visual effects system that delivers muzzle flashes, beam rendering, impact
sparks, shield ripples, and explosions across all combat. Every visual parameter — color,
lifetime, particle count, explosion layer timing — lives in `.tres` Resource files. No
VFX value is hardcoded.

The system uses a **distributed ownership model**: effects that belong to a specific
weapon or ship live locally on that node (muzzle flashes, beams, shield hits), while
world-space one-shot effects (impacts, explosions) are managed centrally by
`VFXManager.gd`. This keeps per-weapon authoring self-contained while avoiding the
overhead of a central system that must track every live weapon on every ship.

**Design Goals:**
- Each weapon archetype has a visually distinct firing signature
- Explosions read differently by hull size — a small fighter and a cruiser do not die
  the same way
- Effects are authored per content folder — adding a new weapon or ship explosion
  requires no code changes
- All VFX can be disabled by setting `pool_size` to `0` on any `ParticleBurstEffectResource`
  without errors — critical for isolated performance testing
- Y = 0 is enforced on all world-space effect spawns; no effect floats or sinks
- Effect Resources live alongside the content they describe — a weapon's muzzle flash
  is a typed field on its weapon Resource, not a string key in a separate data file

---

## 2. Architecture

```
GameEventBus
    ├── projectile_hit  ──────────────────────────────► VFXManager.gd
    ├── shield_hit  ──────────────────────────────────► VFXManager.gd → ShieldEffectPlayer
    ├── ship_destroyed  ──────────────────────────────► VFXManager.gd
    └── missile_detonated  ───────────────────────────► VFXManager.gd

WeaponComponent.gd (fires)
    ├── → MuzzleFlashPlayer.play()           (direct call — same node tree)
    └── → BeamRenderer.update(from, to)      (direct call — same node tree)

Ship (RigidBody3D)
    └── ShipVisual (Node3D)
            ├── [hull part MeshInstance3D]
            │       └── HardpointEmpty_{part}_{id}_{size} (Node3D)
            │               ├── HardpointComponent.gd
            │               └── WeaponModel (MeshInstance3D)
            │                       ├── Muzzle (Marker3D)
            │                       ├── MuzzleFlashPlayer.gd    ◄ local; no bus
            │                       └── BeamRenderer.gd         ◄ local; no bus
            └── ShieldMesh (MeshInstance3D)
                    └── ShieldEffectPlayer.gd                   ◄ resolved by VFXManager on shield_hit

VFXManager.gd (autoload)
    └── EffectPool.gd   ← generic ring-buffer pool; one instance per pooled effect type
```

`VFXManager` subscribes to `GameEventBus` signals at `_ready()`. It holds no references
to ships or weapons — it receives world-space positions and resolves effect Resources
from `ContentRegistry`, then spawns from the appropriate pool.

`MuzzleFlashPlayer` and `BeamRenderer` are called directly by `WeaponComponent` because
they are siblings in the same scene subtree. Routing local, per-frame weapon visuals
through the bus would add unnecessary indirection at potentially high call frequency.

---

## 3. Resource Definitions

All VFX Resource scripts live in `/core/resources/vfx/`. Effect content lives in
`/content/effects/` — one folder per effect, one `.tres` file per effect.

### EffectResource

Abstract base class. All effect-type Resources extend this.

### ParticleBurstEffectResource

Drives `GPUParticles3D` one-shot bursts. Used for muzzle flashes, hull impact sparks,
and as sub-effects within explosion layers. Fields include pool size, lifetime, colors,
particle count, speed range, scale, and emission direction. Setting `pool_size = 0`
disables the effect silently.

### BeamEffectResource

Defines visual parameters for continuous energy beams. Not pooled — `BeamRenderer`
is a local node on the weapon model. Fields include core/glow colors, widths, flicker
frequency, and impact flash parameters.

### ExplosionLayerResource

One entry per timed layer in an explosion. Holds a typed reference to a
`ParticleBurstEffectResource` sub-effect, a delay, and a scale multiplier.

### ExplosionEffectResource

Holds an ordered list of `ExplosionLayerResource` entries that fire in sequence to
produce a multi-stage explosion. Not pooled directly — its layers delegate to their
sub-effect pools.

### ShieldRippleEffectResource

Defines shader parameters for a hit ripple on a ship's shield mesh. Not pooled —
`ShieldEffectPlayer` is local on the shield mesh. Fields include color, ripple speed,
falloff, and flash duration.

### Additions to Weapon and Ship Resources

- **`WeaponResource`** gains `muzzle_flash_effect`
- **`BallisticWeaponResource`** gains `projectile_trail_effect`
- **`EnergyBeamWeaponResource`** gains `beam_effect`
- **`MissileWeaponResource`** gains `projectile_trail_effect` and `detonation_effect`
- **`ShipClassResource`** gains `explosion_effect` and `shield_hit_effect`

Full field schemas for all Resources live in `phase-vfx_pools.md` and
`phase-local_effect_players.md` (tier 3 — not yet written).

## 4. Effect Categories

### Particle Burst

Used for muzzle flashes, hull impact sparks, and as the building blocks of multi-layer
explosions. Rendered as `GPUParticles3D` one-shot bursts managed by `EffectPool`.

`VFXManager` builds one `EffectPool` per `ParticleBurstEffectResource` with `pool_size > 0`
at startup. Pool allocation is ring-buffer — the oldest active instance is silently
recycled if the pool is exhausted. This is correct behavior for impacts and muzzle
flashes: a missed spawn on pool exhaustion is visually undetectable at the fire rates
involved.

All particle spawn positions enforce `position.y = 0` before the instance is activated.

### Beam

Continuous hitscan beams are rendered locally on the weapon model by `BeamRenderer.gd`.
The renderer stretches a mesh along the line from the `Muzzle` marker to the beam's
current hit point, updated every physics frame while the weapon is firing.

**Mesh primitive Y-axis trap:** `CapsuleMesh` and `CylinderMesh` length runs along the
local Y axis by default. A beam mesh placed along local Z without correction will render
sideways. `BeamRenderer` corrects for this internally by rotating the mesh primitive so
its length aligns with local Z.

`BeamRenderer` is present only on weapon models whose archetype is `energy_beam`.
`WeaponComponent` checks for its presence at `_ready()` and caches the reference. Its
absence on other archetypes is not an error.

### Explosion (Multi-Layer)

Explosions are coroutine-driven sequences of `ParticleBurstEffectResource` layers.
Each layer fires from its own pool with a per-layer delay and scale. Multiple
explosions sequence concurrently without blocking.

Sub-effects (`explosion_flash`, `explosion_fireball`, `explosion_shockwave`,
`explosion_debris`) are independent `ParticleBurstEffectResource` entries with their
own pools. They are reused across explosion tiers of different sizes — a large
explosion and a medium explosion can share the same `explosion_flash` sub-effect at
different scales.

Explosion tier assignment belongs on `ShipClassResource.explosion_effect`. Convention:
`explosion_small` for fighters and interceptors, `explosion_medium` for frigates and
freighters, `explosion_large` for capital ships.

### Shield Ripple

Shield hits are handled locally on the ship's `ShieldMesh` node by `ShieldEffectPlayer.gd`.
When `VFXManager` receives a `shield_hit` event, it resolves the correct ship node and
calls `ShieldEffectPlayer.play_hit(hit_position_local)`. The player sets shader uniforms
from `ShieldRippleEffectResource` to drive a ripple animation originating at the
approximate hit location in local shield mesh space.

The `ShieldMesh` node is present on all ships, including those with minimal shield stats.
Visual presence is independent of shield HP value.

---

## 5. Key Behaviors

### Pool Construction

At startup, `VFXManager` builds an `EffectPool` for each `ParticleBurstEffectResource`
with `pool_size > 0`. `pool_size = 0` silently disables that effect — the mechanism
for disabling effects without code changes. `ExplosionEffectResource` is not pooled
directly; its layers reference sub-effect pools.

### Impact Spawn

On `projectile_hit`, `VFXManager` spawns the appropriate effect from the corresponding
pool. Shield hits additionally trigger the ship's `ShieldEffectPlayer` with the local
hit position. Full spawn logic and surface-type routing live in `phase-vfx_pools.md`
(tier 3 — not yet written).

### Explosion Sequencing

On `ship_destroyed` or `missile_detonated`, `VFXManager` resolves the correct
`ExplosionEffectResource` and fires its layers in sequence with per-layer delays.
All world-space spawns enforce `position.y = 0`.

### Muzzle Flash

`WeaponComponent` calls `MuzzleFlashPlayer.play()` directly after every firing event.
The player is local to the weapon model; no bus signal is used. If the weapon has no
muzzle flash effect or its pool size is zero, the call is a no-op.

### Beam Rendering

`WeaponComponent` calls `BeamRenderer.update(from, to)` each frame while a beam weapon
is firing. `BeamRenderer` stretches a mesh between the muzzle marker and the hit point,
updating color, width, and flicker from the weapon's `beam_effect`. The beam disappears
the same frame fire input ceases or the weapon overheats.

### Projectile Trails

`ProjectileManager` attaches trail effects to projectiles at spawn time and manages
their lifetimes. `VFXManager` has no involvement in trail management.

---

## 6. Signals

All signals route through `GameEventBus`. VFXManager subscribes to the following.

| Signal | Payload | Source | Description |
|---|---|---|---|
| `projectile_hit` | `position: Vector3, normal: Vector3, surface_type: String` | Damage pipeline | Fired after hit resolution. `surface_type` is `"hull"` or `"shield"`. Drives impact spark and shield ripple spawns. |
| `shield_hit` | `ship: Node3D, hit_position_local: Vector3` | Damage pipeline | Fired when damage is absorbed by an active shield. `VFXManager` routes this to the ship's `ShieldEffectPlayer`. |
| `ship_destroyed` | `ship: Node3D, position: Vector3, faction: String` | Ship damage pipeline | Existing signal (Ship spec). VFXManager reads `explosion_effect` from the ship node's `ShipClassResource` before `queue_free`. |
| `missile_detonated` | `position: Vector3, weapon_id: String` | `ProjectileManager` | New signal. Emitted when any missile (dumb or guided) detonates. `weapon_id` lets VFXManager resolve `detonation_effect`. |

`projectile_hit` and `shield_hit` are new signals. They must be added to `GameEventBus.gd`
and documented in `system-game_event_bus.md`.

`ship_destroyed` already exists. `missile_detonated` is new and must be added alongside it.

Local signals between `WeaponComponent` and its sibling VFX nodes (`MuzzleFlashPlayer`,
`BeamRenderer`) are direct calls, not bus signals.

---

## 7. Performance Instrumentation

| Metric | Name |
|---|---|
| Pool construction at startup | `VFXManager.pool_build` |
| Active VFX effect instances (count) | `VFXManager.active_effects` |
| Pool reclaim pass | `VFXManager.pool_reclaim` |
| Explosion spawn (per event) | `VFXManager.explosion_spawn` |
| Beam renderer update (all active beams) | `BeamRenderer.update` |

`VFXManager.pool_build` wraps the full pool construction in `_ready()`.
`VFXManager.pool_reclaim` wraps the periodic pass that marks expired instances as
available. `VFXManager.explosion_spawn` wraps each explosion dispatch call.
`BeamRenderer.update` wraps the full beam position and shader update per physics frame.
`VFXManager.active_effects` is set each frame to the total count of active instances
across all pools.

---

## 8. Files

```
/core/
    /resources/
        /vfx/
            EffectResource.gd                       ← abstract base
            ParticleBurstEffectResource.gd
            BeamEffectResource.gd
            ExplosionLayerResource.gd
            ExplosionEffectResource.gd
            ShieldRippleEffectResource.gd

/gameplay/
    /vfx/
        VFXManager.gd                               ← autoload; subscribes to bus; owns pools
        EffectPool.gd                               ← generic ring-buffer pool
        MuzzleFlashPlayer.gd                        ← local to WeaponModel; no bus
        BeamRenderer.gd                             ← local to WeaponModel; no bus
        ShieldEffectPlayer.gd                       ← local to ShieldMesh; called by VFXManager

/content/
    /effects/
        /muzzle_autocannon/
            muzzle_autocannon.tres              ← ParticleBurstEffectResource
        /muzzle_pulse_laser/
            muzzle_pulse_laser.tres
        /muzzle_beam_ignite/
            muzzle_beam_ignite.tres             ← brief flash at beam weapon startup
        /muzzle_missile_launch/
            muzzle_missile_launch.tres
        /trail_ballistic/
            trail_ballistic.tres                ← tracer visual for autocannon rounds
        /trail_missile_exhaust/
            trail_missile_exhaust.tres
        /beam_laser_blue/
            beam_laser_blue.tres                ← BeamEffectResource
        /beam_laser_red/
            beam_laser_red.tres
        /impact_hull/
            impact_hull.tres                    ← ParticleBurstEffectResource
        /impact_shield/
            impact_shield.tres
        /shield_ripple_light/
            shield_ripple_light.tres            ← ShieldRippleEffectResource
        /shield_ripple_heavy/
            shield_ripple_heavy.tres
        /explosion_flash/
            explosion_flash.tres                ← ParticleBurstEffectResource; used as sub-effect
        /explosion_fireball/
            explosion_fireball.tres
        /explosion_shockwave/
            explosion_shockwave.tres
        /explosion_debris/
            explosion_debris.tres
        /explosion_small/
            explosion_small.tres                ← ExplosionEffectResource; fighter/interceptor
        /explosion_medium/
            explosion_medium.tres
        /explosion_large/
            explosion_large.tres
```

**Files modified by this system:**

- `/core/resources/weapons/WeaponResource.gd` — add `muzzle_flash_effect` field
- `/core/resources/weapons/BallisticWeaponResource.gd` — add `projectile_trail_effect`
- `/core/resources/weapons/EnergyBeamWeaponResource.gd` — add `beam_effect`
- `/core/resources/weapons/MissileDumbWeaponResource.gd` — add `projectile_trail_effect`, `detonation_effect`
- `/core/resources/weapons/MissileGuidedWeaponResource.gd` — add `projectile_trail_effect`, `detonation_effect`
- `/core/resources/ships/ShipClassResource.gd` — add `explosion_effect`, `shield_hit_effect`
- `/core/GameEventBus.gd` — add `projectile_hit`, `shield_hit`, `missile_detonated` signals
- `../system-game_event_bus/system-game_event_bus.md` — document new signals
- All existing weapon `.tres` files — add the new effect Resource references in the Inspector

---

## 9. Dependencies

- `PerformanceMonitor` registered before `VFXManager` initializes
- `ContentRegistry` loaded before `VFXManager._ready()` — pools are built from
  registered effect Resources; `ContentRegistry` must scan `/content/effects/` at startup
- `WeaponComponent.gd` — calls `MuzzleFlashPlayer.play()` and `BeamRenderer.update()`
  directly; caches references at `_ready()`
- `ShipFactory.gd` — resolves `ShieldMesh` node path during ship assembly and attaches
  `ShieldEffectPlayer.gd`; initializes `ShieldEffectPlayer` from `ShipClassResource.shield_hit_effect`
- `ProjectileManager.cs` — reads `projectile_trail_effect` from weapon Resources at
  projectile spawn time; manages trail lifetimes; emits `missile_detonated`
- `GameEventBus.gd` — must define `projectile_hit`, `shield_hit`, `ship_destroyed`, and
  `missile_detonated` before `VFXManager` enters the scene tree
- `BeamRenderer.gd` — handles beam mesh Y-axis correction internally
- `GPUParticles3D` process material — authored as a `.tres` resource and referenced
  from the scene side; `ParticleBurstEffectResource` defines tunable parameters;
  the raw process material `.tres` lives alongside the GDScript files, not in the
  content folder

---

## 10. Assumptions

- `GPUParticles3D` is the particle renderer throughout; `CPUParticles3D` is not used
- Beam mesh type (`CapsuleMesh`, `BoxMesh`, `QuadMesh`) is deferred to the implementing
  agent — the spec requires only that it scales along the local Z axis
- Explosion debris is purely visual; no `RigidBody3D` fragments are spawned — debris is
  particle emission only
- All world-space VFX spawn positions enforce `position.y = 0` — no 3D vertical scatter
  even for explosion debris particles
- Effect color values in all `.tres` files are placeholder starting points; an art pass
  will tune them once combat feels correct mechanically
- `ShieldMesh` is present on all ships, even those with minimal shield capacity —
  visual presence is decoupled from shield HP value
- `ContentRegistry` extension to scan `/content/effects/` is a minor addition;
  it follows the same folder-per-item pattern already established for ships and weapons
- Explosion tier convention (`_small`, `_medium`, `_large`) is by author agreement;
  nothing in code enforces naming — the tier is whatever `ShipClassResource.explosion_effect`
  references

---

## 11. Success Criteria

- [ ] Muzzle flash plays at the correct world position for each weapon archetype when fired
- [ ] Autocannon produces a brief bright flash; pulse laser produces a softer pop
- [ ] Beam laser renders a continuous line from `Muzzle` marker to hit point, updated every frame
- [ ] Beam disappears the same frame fire input is released or the weapon overheats
- [ ] Hull impact sparks appear at the correct world position, oriented to the surface normal
- [ ] Shield ripple shader activates on the correct ship's shield mesh when that ship takes a shielded hit
- [ ] Ship destruction spawns the explosion tier defined by that ship class's `explosion_effect`
- [ ] Missile detonation spawns an explosion at the world position of detonation
- [ ] Multi-layer explosion fires each layer in sequence with delays matching its `ExplosionLayerResource` entries
- [ ] `explosion_small`, `_medium`, and `_large` read visually distinct at gameplay distance
- [ ] All world-space effect spawn positions enforce `position.y = 0`
- [ ] Setting `pool_size = 0` on any `ParticleBurstEffectResource` disables that effect with no errors
- [ ] A new effect is added by creating a new `/content/effects/<id>/` folder with a `.tres` — no code changes
- [ ] A weapon's muzzle flash and trail are driven entirely by fields on its weapon Resource — no string keys, no separate data file
- [ ] A ship's explosion tier and shield ripple are driven entirely by fields on its `ShipClassResource`
- [ ] 50+ simultaneous active effect instances run within frame budget at 60fps
- [ ] `VFXManager.active_effects` count is visible in the PerformanceOverlay
- [ ] All VFX parameters are editable in the Godot Inspector without opening a script
- [ ] `ProjectileManager` attaches and manages projectile trail lifetimes — `VFXManager` has no involvement in trail management
