# Weapons — Damage Resolution Pipeline
*Tier 3 · Implementation Spec*

## Overview

The damage resolution pipeline is the system that converts a raw projectile hit into
final HP changes on the target ship. It sits between projectile collision detection
(ProjectileManager.cs, GuidedProjectilePool.gd) and ship HP modification (Ship.gd).

**Status:** Implemented (`gameplay/weapons/DamageResolver.gd`). Rewritten as built 2026-11-28 (R3, D-6 / D-7).

**Design goals:**
- Damage type multipliers must visibly affect combat (energy strips shields, ballistic punches hull)
- Shield absorption happens before hull damage
- Hardpoint component damage splits hull damage when a hardpoint region is hit (not built yet, todo D-4)
- The pipeline is signal-driven — no direct cross-system calls
- All tunable values live in `.tres` Resources

---

## Architecture

```
ProjectileManager.cs          GuidedProjectilePool.gd
    │                                   │
    └─ projectile_impact (instance LocationEventBus)
              │
              ▼
    ┌──────────────────────────────┐
    │  DamageResolver.gd             │  ← one node per LocationInstance
    │  (per-instance service)        │
    └──────────────────────────────┘
              │
              ▼
    Ship.apply_damage()   →   ship_damaged / shield_hit / shield_depleted / ship_destroyed
                              (emitted by DamageResolver on the instance bus)
```

**Key design decision:** `DamageResolver` is a per-instance service node (under each
`LocationInstance`, `system-instance_isolation.md §5`; a scene with no instance gets one on first
use). It connects to its own instance bus (`LocationEventBus.of(self)`) and performs all damage
math. It holds no state. As the sole subscriber to `projectile_impact` in its instance, it must
be in the tree or no weapon damage resolves in that instance.

---

## Algorithm

> **As built, R1a 2026-11-28** (see `system-weapons_and_projectiles.md` §5, §6, §7):
> - Steps 2, 6, 9 (hardpoint lookup, component split, `hardpoint_destroyed`): **not built yet
>   (todo, D-4).** No hardpoint is found, so all hits are hull hits.
> - Beam (`damage` 0): `raw_damage = damage_per_second × physics tick` (one hit per tick, D-3).
> - Step 4: a hit the shield absorbs also resets the target's shield regen delay
>   (`time_since_last_hit = 0`, D-2); a hull hit resets it in `Ship.apply_damage`.
> - The whole handler is wrapped in `HitDetection.component_resolve` (D-26).

When `projectile_impact` fires (on the server, in one instance):

1. Skip a null / freed / queued-for-deletion target (it died earlier this frame).
2. `ContentRegistry.get_weapon(weapon_id)` → `WeaponDefinition` (null → return).
   `raw_damage = stats.damage`; a beam (`damage` 0) uses `stats.damage_per_second × physics tick`
   (one hit per tick, D-3).
3. Hardpoint region: **not built yet (todo, D-4).** The lookup searches direct children of the
   ship for a `HardpointComponent`; hardpoints are under `ShipVisual/...`, so it finds none and
   every hit is a hull hit. Steps 7 and 9 do not run in play.
4. Damage type: `ContentRegistry.get_damage_type(id)` → `DamageTypeData`
   (`data/damage_types/<id>.tres`); `id` = the weapon `archetype`, and every `missile*`
   archetype maps to `missile`. Missing → multipliers 1.0.
5. Shield absorption (no bleed-through, N-01): if shield > 0 and `vs_shields` > 0,
   `absorbed = min(raw × vs_shields, shield)`, `remaining = max(0, raw − absorbed / vs_shields)`,
   new shield = shield − absorbed; reset the target's shield regen delay
   (`time_since_last_hit = 0`, D-2; a hull hit also resets it in `Ship.apply_damage`); emit
   `shield_hit(target, hit_position_local)`; emit `shield_depleted(target)` when the shield
   reaches 0.
6. Hull damage = `remaining × vs_hull`.
7. (Not built) component split: `hardpoint_damage = hull × component_damage_ratio` (default 0.1).
8. `target.apply_damage(hull_damage, owner_id)` when > 0. The attacker is resolved from
   `owner_id` (`net_id`) through the instance `EntityRegistry`. Emit
   `ship_damaged(target, attacker, shield_absorbed + hull_damage)` when the sum > 0 (also for a
   hit the shield absorbs fully, F5).
9. (Not built) `hardpoint_destroyed` when the hardpoint HP reaches 0.
10. If the target hull ≤ 0, emit `ship_destroyed(target, position, faction)`.

The whole handler is wrapped in `HitDetection.component_resolve` (D-26).

**Shield bleed-through (N-01, decided 2026-11-24):** there is no bleed-through. While shields
hold, the hull takes no damage. A hit that strips the shield passes only its unabsorbed raw
damage to the hull. A per-weapon bleed stat may be added later.

---

## Resource Schema

No new Resources are required for the pipeline itself. It reads existing Resources:

| Resource | Path | Fields Used |
|---|---|---|
| `DamageTypeData` | `/data/damage_types/<id>.tres` (`ballistic`, `energy_beam`, `energy_pulse`, `missile`) | `vs_shields`, `vs_hull` |
| `WeaponDefinition` | `/content/weapons/<id>/weapon.tres` | `archetype`, `stats.damage`, `stats.damage_per_second`, `stats.component_damage_ratio` |

---

## Signal Wiring

All on the instance `LocationEventBus`.

| Emitter | Signal | Listener |
|---|---|---|
| ProjectileManager.cs, GuidedProjectilePool.gd | `projectile_impact` | DamageResolver |
| DamageResolver | `shield_hit` | ShieldEffectPlayer, EffectsService (client, through the mirror) |
| DamageResolver | `shield_depleted` | Reserved: no listener |
| DamageResolver | `ship_damaged` | AIController, Session (fleet layer), WarpDrive, LocationManager, PilotHUD (mirror) |
| DamageResolver | `ship_destroyed` | SelectionState, Session (fleet layer), EffectsService (mirror) |
| DamageResolver | `hardpoint_destroyed` | Not emitted in play (D-4) |

---

## Files

| Path | Description |
|---|---|
| `gameplay/weapons/DamageResolver.gd` | Per-instance node; owns all damage math |
| `gameplay/world/LocationInstance.gd` | Installs the per-instance services, `DamageResolver` among them |

---

## Performance Instrumentation

| Metric | Name | Where |
|---|---|---|
| Damage resolution total | `HitDetection.component_resolve` | Wrap entire `_on_projectile_impact` |
| Damage type matrix lookup | *(internal, skip)* | Too fast to instrument |
| Hardpoint region query | *(internal, skip)* | Too fast to instrument |

---

## Dependencies

| Dependency | Why |
|---|---|
| `ContentRegistry.gd` | `get_weapon(id)`, `get_damage_type(id)` |
| `LocationEventBus` | `projectile_impact`, `shield_hit`, `shield_depleted`, `ship_damaged`, `ship_destroyed` |
| `EntityRegistry` | Resolves the attacker `net_id` |
| `Ship.gd` | `get_shield` / `set_shield`, `get_hull`, `time_since_last_hit`, `faction`, `apply_damage()` |

---

## Assumptions

- `component_damage_ratio` is conservative (default ~0.1). Increase if hardpoint destruction feels too rare.
- All damage values are placeholder starting points. Tune after first combat playtest.
- Area explosion damage is not built (docs/todo.md, D-11).
- The pipeline does not handle armor penetration (deferred to post-MVP).

---

## Success Criteria

- [x] `ProjectileManager.cs` and `GuidedProjectilePool.gd` emit `projectile_impact`; they do not call `apply_damage`
- [ ] Ballistic weapons deal more hull damage than shield damage
- [ ] Energy beams strip shields faster than they damage hull
- [x] `shield_hit` fires when damage is absorbed by an active shield
- [x] Any hit (shield or hull) resets the shield regen delay (CombatRulesCheck)
- [ ] (Not built, D-4) a hardpoint hit splits damage between hull and hardpoint HP; `hardpoint_destroyed` fires at 0 HP
- [ ] The pipeline runs within 0.1ms per hit on target hardware
