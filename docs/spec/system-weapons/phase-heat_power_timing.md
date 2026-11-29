# Weapons — Heat, Power & Framerate Independence
*Tier 3 · Implementation Spec*

## Overview

WeaponComponent and HardpointComponent run all gameplay timing in `_physics_process()`:
fire cooldowns, heat generation, passive cooling, the overheat lockout, beam hitscans and power
draw. This spec records that integration.

**Status:** Implemented (rewritten as built 2026-11-28, R3, D-5). On a client replica ship
(`owner_ship.replica`) `HardpointComponent._physics_process` returns early: heat and aim come
from the server weapon-state message (`system-netcode.md §5.1.3`).

Heat tunables are per hardpoint from `GameplayBalance` (`core/resources/default_balance.tres`):
`default_heat_capacity`, `default_passive_cooling`, `default_overheat_cooldown`, and the
damage-state heat multipliers `damaged_heat_multiplier` / `critical_heat_multiplier` (D-27).
`heat_per_shot` is copied from the weapon at assembly.

**Design goals:**
- Fire rate, heat, and power are deterministic at any framerate
- `_physics_process` is the single source of weapon timing truth
- `_process` is used only for visual interpolation (beam width, heat bar pulse)
- No behavior change at 60fps — the fix only stabilizes low/high framerates

---

## Prerequisites

- `WeaponComponent.gd` (Step 7 complete)
- `HardpointComponent.gd` (Step 7 complete)
- `ProjectileManager.cs` (Step 6 complete)
- `GuidedProjectilePool.gd` (Step 8 complete)

---

## Architecture

```
WeaponComponent._physics_process (wrapped in Weapons.update)
    ├── fire cooldown -= delta
    └── fire (per archetype): power draw, heat (HardpointComponent.apply_heat), request_* signal
HardpointComponent._physics_process
    ├── turret / gimbal aim
    ├── passive cooling (always, also during the lockout)
    └── overheat timer
```

**Key design decision:** Move all game-state-mutating logic to `_physics_process`.
Visual-only state (muzzle flash particles, beam mesh scaling, heat bar pulse) may
remain in `_process` for smoothness, but must never affect gameplay state.

---

## Algorithm

### Cooldown Integration

```gdscript
# In WeaponComponent._physics_process(delta)
if _fire_cooldown > 0.0:
    _fire_cooldown -= delta
# a shot is allowed when _fire_cooldown <= 0; firing sets _fire_cooldown = cooldown
```

### Heat Integration

```gdscript
# In HardpointComponent._physics_process(delta)
func _update_cooling(delta: float) -> void:
    # Cools always, also during the overheat lockout (weapons spec §7; D-1 2026-11-28:
    # the old `and not _overheat_locked` left heat at capacity, so the weapon overheated
    # again on its first shot after the lockout and never fired with the trigger held).
    heat_current = maxf(0.0, heat_current - passive_cooling * delta)

# HardpointComponent.apply_heat(amount) — called by WeaponComponent when it fires
func apply_heat(amount: float) -> void:
    heat_current += amount * _get_damage_state_heat_multiplier()
    if heat_current >= heat_capacity:
        heat_current = heat_capacity
        trigger_overheat()   # is_overheated = true; _overheat_timer = overheat_cooldown
```

### Beam Integration

As built (D-3, 2026-11-28): there is no accumulator. While the beam fires, `WeaponComponent`
draws `power_per_second × delta`, adds `heat_per_second × delta`, and sends one hitscan per
physics tick; `DamageResolver` deals `damage_per_second × physics tick` per hit. So beam DPS does
not depend on the frame rate.

### Overheat Lockout

```gdscript
# In HardpointComponent._physics_process(delta)
if is_overheated:
    _overheat_timer -= delta
    if _overheat_timer <= 0.0:
        is_overheated = false
```

While `is_overheated`, the hardpoint refuses to fire.

---

## Files

| Path | Description |
|---|---|
| `gameplay/weapons/WeaponComponent.gd` | Fire timing, power, heat, beam hitscans in `_physics_process` |
| `gameplay/weapons/HardpointComponent.gd` | Cooling, overheat timer, aim in `_physics_process` |
| `gameplay/effects/BeamRenderer.gd` | Visual only (`_process`) |
| `gameplay/effects/MuzzleFlashPlayer.gd` | Visual only |

---

## Signal Wiring

No new signals. Existing signal emission stays the same — only the frame function
that calls them changes.

---

## Performance Instrumentation

| Metric | Name | Where |
|---|---|---|
| Weapon update, per weapon | `Weapons.update` | Wraps `WeaponComponent._physics_process` |

`HardpointComponent` has no metric of its own (small per-hardpoint work).

---

## Dependencies

| Dependency | Why |
|---|---|
| `Ship.gd` | Must call `_physics_process` on children (already true) |
| `ProjectileManager.cs` | Hitscan queue must be processed in `_physics_process` (already true) |

---

## Assumptions

- Physics timestep is 60fps (Godot default). If physics timestep changes, heat/cool
  rates scale naturally with `delta`.
- Discrete firing (ballistic, pulse, missile) does not need an accumulator — one shot
  per `_physics_process` call when the cooldown is 0 and fire input is active.

---

## Success Criteria

- [ ] Weapon fire rate is identical at 30fps, 60fps, and 120fps
- [ ] Beam DPS is identical at 30fps, 60fps, and 120fps
- [ ] Heat generation and cooling rates are identical at any framerate
- [ ] Overheat lockout duration is exact (e.g., 2.0s = 120 physics ticks at 60fps)
- [x] Heat cools during the lockout (CombatRulesCheck, D-1)
- [ ] No `_process` function in WeaponComponent or HardpointComponent mutates gameplay state
- [ ] Visual effects (muzzle flash, beam mesh) remain smooth at high framerates
