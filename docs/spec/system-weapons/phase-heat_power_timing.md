# Weapons — Heat, Power & Framerate Independence
*Tier 3 · Implementation Spec*

## Overview

WeaponComponent and HardpointComponent currently run all per-frame logic in
`_process()` (render frame), which makes fire rates, cooldowns, heat generation,
and passive cooling **framerate-dependent**. A player at 30fps fires half as fast
as one at 60fps. This spec defines the migration to `_physics_process()` and the
proper delta-based integration for all weapon timing.

**Status:** NOT YET IMPLEMENTED. Code review found `_process` used for:
- Weapon firing logic (all archetypes)
- Beam duration and hitscan ticks
- Heat generation and passive cooling
- Overheat lockout timers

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
Ship.gd _physics_process
    └── WeaponComponent._physics_process
            ├── _update_cooldown(delta)       ← was in _process
            ├── _update_heat(delta)           ← was in _process
            ├── _update_beam(delta)           ← was in _process
            └── _try_fire()                    ← was in _process
    └── HardpointComponent._physics_process
            ├── _update_cooling(delta)        ← was in _process
            └── _update_overheat_timer(delta)  ← was in _process
```

**Key design decision:** Move all game-state-mutating logic to `_physics_process`.
Visual-only state (muzzle flash particles, beam mesh scaling, heat bar pulse) may
remain in `_process` for smoothness, but must never affect gameplay state.

---

## Algorithm

### Cooldown Integration

```gdscript
# In WeaponComponent._physics_process(delta)
func _update_cooldown(delta: float) -> void:
    if _cooldown_remaining > 0.0:
        _cooldown_remaining -= delta
        if _cooldown_remaining <= 0.0:
            _cooldown_remaining = 0.0
            _ready_to_fire = true
```

**Was:** `_cooldown_remaining -= delta` in `_process(delta)` where `delta` is frame time.
**Now:** Same math, but `delta` is physics timestep (constant at 60fps unless time scaling).

### Heat Integration

```gdscript
# In HardpointComponent._physics_process(delta)
func _update_cooling(delta: float) -> void:
    # Cools always, also during the overheat lockout (weapons spec §7; D-1 2026-11-28:
    # the old `and not _overheat_locked` left heat at capacity, so the weapon overheated
    # again on its first shot after the lockout and never fired with the trigger held).
    heat_current = maxf(0.0, heat_current - passive_cooling * delta)

# In WeaponComponent._physics_process(delta) — when firing
func _apply_heat(amount: float) -> void:
    hardpoint.heat_current += amount
    if hardpoint.heat_current >= hardpoint.heat_capacity:
        hardpoint.heat_current = hardpoint.heat_capacity
        _enter_overheat()
```

**Was:** Heat added per render frame (inconsistent at different framerates).
**Now:** Heat added per physics tick. `heat_per_shot` stays the same — the shot
happens in `_physics_process`, so the heat is applied at the same tick.

### Beam Integration

> **As built (D-3, 2026-11-28):** no accumulator. The beam sends one hitscan per physics tick
> while it fires; `DamageResolver` deals `damage_per_second × physics tick` per hit. The
> pseudo-code below is the earlier plan, kept for reference.

```gdscript
# In WeaponComponent._physics_process(delta)
func _update_beam(delta: float) -> void:
    if not _beam_active:
        return
    
    # Damage tick accumulator
    _beam_damage_accumulator += damage_per_second * delta
    
    if _beam_damage_accumulator >= 1.0:
        var ticks := floori(_beam_damage_accumulator)
        _beam_damage_accumulator -= ticks
        for i in ticks:
            _fire_hitscan()  # one hitscan per accumulated unit
    
    # Heat and power per second
    hardpoint.heat_current += heat_per_second * delta
    _draw_power(power_per_second * delta)
    
    # Visual update (can stay in _process for smoothness)
    _update_beam_visuals()
```

**Was:** `_fire_hitscan()` called every `_process` frame. At 144fps = 144 hits/sec.
**Now:** Damage accumulates in `_physics_process` and fires discrete hitscans when
the accumulator crosses integer thresholds. At 60fps physics tick = consistent
damage regardless of render framerate.

### Overheat Lockout

```gdscript
# In HardpointComponent._physics_process(delta)
func _update_overheat_timer(delta: float) -> void:
    if _overheat_locked:
        _overheat_timer -= delta
        if _overheat_timer <= 0.0:
            _overheat_locked = false
            _overheat_timer = 0.0
```

**Was:** Timer decremented by render `delta`. Lockout duration varies with framerate.
**Now:** Timer decremented by physics `delta`. Lockout duration is exact.

---

## Files

| Path | Action | Description |
|---|---|---|
| `gameplay/weapons/WeaponComponent.gd` | **Modify** | Move all gameplay logic from `_process` to `_physics_process` |
| `gameplay/weapons/HardpointComponent.gd` | **Modify** | Move heat cooling and overheat timer from `_process` to `_physics_process` |
| `gameplay/weapons/BeamRenderer.gd` | **No change** | Visual-only; may stay in `_process` |
| `gameplay/weapons/MuzzleFlashPlayer.gd` | **No change** | Visual-only; may stay in `_process` |

---

## Signal Wiring

No new signals. Existing signal emission stays the same — only the frame function
that calls them changes.

---

## Performance Instrumentation

| Metric | Name | Where |
|---|---|---|
| Weapon update total | `WeaponComponent.update` | Wrap `_physics_process` body |
| Hardpoint update total | `HardpointComponent.update` | Wrap `_physics_process` body |

*(Note: these metrics do not yet exist in the canonical table. Add them to
`system-performance_monitor.md` before implementing.)*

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
- Beam damage accumulator starts at 0.0 and carries over between frames.
- Discrete firing (ballistic, pulse, missile) does not need an accumulator — one shot
  per `_physics_process` call where `_ready_to_fire` is true and fire input is active.

---

## Success Criteria

- [ ] Weapon fire rate is identical at 30fps, 60fps, and 120fps
- [ ] Beam DPS is identical at 30fps, 60fps, and 120fps
- [ ] Heat generation and cooling rates are identical at any framerate
- [ ] Overheat lockout duration is exact (e.g., 2.0s = 120 physics ticks at 60fps)
- [ ] No `_process` function in WeaponComponent or HardpointComponent mutates gameplay state
- [ ] Visual effects (muzzle flash, beam mesh) remain smooth at high framerates
