# Weapons — Damage Resolution Pipeline
*Tier 3 · Implementation Spec*

## Overview

The damage resolution pipeline is the system that converts a raw projectile hit into
final HP changes on the target ship. It sits between projectile collision detection
(ProjectileManager.cs, GuidedProjectilePool.gd) and ship HP modification (Ship.gd).

**Status:** NOT YET IMPLEMENTED. The code review found that ProjectileManager.cs and
GuidedProjectilePool.gd call `target.call("apply_damage")` directly with raw damage,
bypassing the entire pipeline described below. This spec defines what must be built.

**Design goals:**
- Damage type multipliers must visibly affect combat (energy strips shields, ballistic punches hull)
- Shield absorption happens before hull damage
- Hardpoint component damage splits hull damage when a hardpoint region is hit
- The pipeline is signal-driven — no direct cross-system calls
- All tunable values live in `.tres` Resources

---

## Prerequisites

Before this pipeline can be built, the following must exist:
- `ProjectileManager.cs` — dumb pool with collision detection (Step 6 complete)
- `GuidedProjectilePool.gd` — guided missile pool with collision detection (Step 8 complete)
- `DamageTypeMatrixResource` loaded by `ContentRegistry` (Step 3 complete)
- `Ship.gd` with `apply_damage()` method (Step 4 complete)
- `HardpointComponent.gd` with damage state tracking (Step 7 complete)
- `GameEventBus.gd` with `projectile_impact`, `hardpoint_destroyed`, `ship_destroyed` signals (Phase 2 complete)

---

## Architecture

```
ProjectileManager.cs          GuidedProjectilePool.gd
    │                                   │
    └─ projectile_impact ───────────────┘
              │
              ▼
    ┌─────────────────────┐
    │  DamageResolver.gd    │  ← autoload (project.godot)
    │  registered after     │
    │  ContentRegistry      │
    └─────────────────────┘
              │
    ┌─────────┴─────────┐
    ▼                   ▼
Ship.gd          HardpointComponent.gd
apply_damage()   apply_damage()
    │                   │
    └─ hardpoint_state_changed ─┘
              │
              ▼
      GameEventBus.gd
```

**Key design decision:** `DamageResolver` is a dedicated GDScript autoload (registered
in `project.godot` after `ContentRegistry`, on which it depends) that listens to
`projectile_impact` and performs all damage math. It never holds state — it is a pure
function from `(hit_event, target)` to `(hp_changes, signals)`. This keeps the C#
ProjectileManager clean and avoids cross-language damage logic. As the sole subscriber
to `projectile_impact`, it must be in the tree or no weapon damage resolves at all.

---

## Algorithm

> **As built, R1a 2026-11-28** (see `system-weapons_and_projectiles.md` §5, §6, §7):
> - Steps 2, 6, 9 (hardpoint lookup, component split, `hardpoint_destroyed`): **not built yet
>   (todo, D-4).** No hardpoint is found, so all hits are hull hits.
> - Beam (`damage` 0): `raw_damage = damage_per_second × physics tick` (one hit per tick, D-3).
> - Step 4: a hit the shield absorbs also resets the target's shield regen delay
>   (`time_since_last_hit = 0`, D-2); a hull hit resets it in `Ship.apply_damage`.
> - The whole handler is wrapped in `HitDetection.component_resolve` (D-26).

When `projectile_impact` fires:

```gdscript
func _on_projectile_impact(position: Vector3, weapon_id: String, owner_id: int, target: Node):
    # 1. Resolve weapon data from ContentRegistry.
    # get_weapon() returns a typed WeaponDefinition resource (or null), NOT a Dictionary.
    # Numeric tunables live in its `stats` Dictionary; `archetype` is a direct property.
    var weapon_data: WeaponDefinition = ContentRegistry.get_weapon(weapon_id)
    if weapon_data == null:
        return
    var raw_damage: float = weapon_data.stats.get("damage", 0.0)
    var component_ratio: float = weapon_data.stats.get("component_damage_ratio", 0.1)
    
    # 2. Determine hit region
    var hardpoint := _query_hardpoint_at_position(target, position)
    
    # 3. Retrieve damage type multipliers
    var archetype: String = weapon_data.archetype  # "ballistic", "energy_beam", etc.
    var damage_type := DamageTypeMatrix.get(archetype)
    
    # 4. Shield absorption
    var shield_hp: float = target.shield_hp if target.has_method("get_shield_hp") else 0.0
    var shield_absorbed: float = 0.0
    var remaining_damage: float = raw_damage
    
    # No bleed-through (decision N-01, 2026-11-24): the hull takes damage only
    # from the raw damage that the shield could not absorb.
    if shield_hp > 0.0 and damage_type.vs_shields > 0.0:
        shield_absorbed = minf(shield_hp, raw_damage * damage_type.vs_shields)
        target.shield_hp = shield_hp - shield_absorbed
        remaining_damage = maxf(0.0, raw_damage - shield_absorbed / damage_type.vs_shields)
        
        # Emit shield_hit for VFX
        GameEventBus.shield_hit.emit(target, position)
    
    # 5. Hull damage multiplier
    var hull_damage: float = remaining_damage * damage_type.vs_hull
    
    # 6. Component split
    var hardpoint_damage: float = 0.0
    if hardpoint != null and component_ratio > 0.0:
        hardpoint_damage = hull_damage * component_ratio
        hull_damage = hull_damage * (1.0 - component_ratio)
    
    # 7-8. Apply damage
    target.apply_damage(hull_damage, owner_id)
    if hardpoint != null:
        hardpoint.apply_damage(hardpoint_damage)
    
    # 9. Hardpoint state check
    if hardpoint != null and hardpoint.hp_current <= 0.0:
        GameEventBus.hardpoint_destroyed.emit(target, hardpoint.hardpoint_id)
    
    # 10. Ship destruction check
    if target.hull_hp <= 0.0:
        GameEventBus.ship_destroyed.emit(target, target.global_position, target.faction)
```

**Shield bleed-through (N-01, decided 2026-11-24):** there is no bleed-through. While shields
hold, the hull takes no damage. A hit that strips the shield passes only its unabsorbed raw
damage to the hull (`remaining = raw - absorbed / vs_shields`). A per-weapon bleed stat may be
added later. Code status: `DamageResolver.gd` still uses the old formula. The change is a
pending code task (see `docs/decisions_log.md`, 2026-11-24 P1 entry).

---

## Resource Schema

No new Resources are required for the pipeline itself. It reads existing Resources:

| Resource | Path | Fields Used |
|---|---|---|
| `DamageTypeMatrixResource` | `/data/damage_types.tres` | `vs_shields`, `vs_hull` per archetype |
| `WeaponResource` (archetypes) | `/content/weapons/*/*.tres` | `damage`, `component_damage_ratio`, `archetype` |

---

## Signal Wiring

| Emitter | Signal | Listener | Handler |
|---|---|---|---|
| ProjectileManager.cs | `projectile_impact` | DamageResolver | `_on_projectile_impact()` |
| GuidedProjectilePool.gd | `projectile_impact` | DamageResolver | `_on_projectile_impact()` |
| DamageResolver | `shield_hit` | VFXManager | `_on_shield_hit()` |
| DamageResolver | `hardpoint_destroyed` | UI, Audio | (future listeners) |
| DamageResolver | `ship_destroyed` | SelectionState, EscortQueue, VFXManager | (existing listeners) |

---

## Files

| Path | Action | Description |
|---|---|---|
| `gameplay/weapons/DamageResolver.gd` | **Create** | New autoload or manager node; owns all damage math |
| `gameplay/weapons/ProjectileManager.cs` | **Modify** | Replace direct `target.Call("apply_damage")` with `projectile_impact.emit(...)` |
| `gameplay/weapons/GuidedProjectilePool.gd` | **Modify** | Replace direct `target.call("apply_damage")` with `projectile_impact.emit(...)` |
| `gameplay/entities/Ship.gd` | **Modify** | Ensure `apply_damage(amount, attacker_id)` signature accepts the attacker ID for `ship_damaged` emission |
| `gameplay/weapons/HardpointComponent.gd` | **Modify** | Ensure `apply_damage(amount)` method exists and updates `hp_current` / `damage_state` |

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
| `ContentRegistry.gd` | Looks up weapon data by `weapon_id` |
| `DamageTypeMatrixResource` | Provides `vs_shields` and `vs_hull` multipliers |
| `GameEventBus.gd` | Must define `projectile_impact`, `shield_hit`, `hardpoint_destroyed` |
| `Ship.gd` | Must expose `shield_hp`, `hull_hp`, `faction`, and `apply_damage()` |
| `HardpointComponent.gd` | Must expose `hp_current`, `hardpoint_id`, and `apply_damage()` |

---

## Assumptions

- `component_damage_ratio` is conservative (default ~0.1). Increase if hardpoint destruction feels too rare.
- All damage values are placeholder starting points. Tune after first combat playtest.
- Area explosion damage falloff over `blast_radius` is deferred — flat damage within radius for MVP.
- The pipeline does not handle armor penetration (deferred to post-MVP).

---

## Success Criteria

- [ ] `ProjectileManager.cs` no longer calls `target.Call("apply_damage")` directly
- [ ] `GuidedProjectilePool.gd` no longer calls `target.call("apply_damage")` directly
- [ ] Ballistic weapons deal more hull damage than shield damage
- [ ] Energy beams strip shields faster than they damage hull
- [ ] A hardpoint hit splits damage between hull and hardpoint HP
- [ ] `shield_hit` signal fires when damage is absorbed by an active shield
- [ ] `hardpoint_destroyed` signal fires when hardpoint HP reaches 0
- [ ] The pipeline runs within 0.1ms per hit on target hardware
