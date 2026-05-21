# Weapons & VFX Systems — Code Review Report
*All Space Combat MVP*

**Review scope:** `gameplay/weapons/*`, `gameplay/vfx/*`, sample `content/weapons/*/weapon.json`  
**Specs reviewed:** `feature_spec-weapons_and_projectiles.md`, `feature_spec-combat_vfx.md`

---

## System Overview

### Weapons & Projectiles

- **`HardpointComponent.gd`** (attached to the hardpoint empty node)  
  Owns hardpoint metadata: type (`fixed`/`gimbal`/`partial_turret`/`full_turret`), fire-arc clamping, per-hardpoint heat/cooling, damage state (nominal → damaged → critical → destroyed), fire-group membership, and misfire chance. It also provides the aim-direction algorithm that steers gimbals/turrets toward `owner_ship.input_aim_target` while respecting arc limits.

- **`WeaponComponent.gd`** (attached to the weapon model)  
  Reads a weapon’s JSON stats and drives firing logic for the five archetypes (`ballistic`, `energy_beam`, `energy_pulse`, `missile_dumb`, `missile_guided`). It manages cooldowns, heat/power checks, hitscan/beam dispatch, and local VFX triggers (`MuzzleFlashPlayer`, `BeamRenderer`). All projectile spawning is delegated to `ProjectileManager` / `GuidedProjectilePool` via `GameEventBus` signals.

- **`ProjectileManager.cs`** (C# autoload)  
  High-performance dumb-projectile pool (ballistic rounds, dumb rockets) using a flat struct array with frame-by-frame sweep raycasts. Also resolves hitscan requests (beams & pulses) immediately in `_PhysicsProcess`. Applies raw damage, emits `projectile_hit` / `shield_hit` for VFX, and renders active projectiles with a `MultiMeshInstance3D`.

- **`GuidedProjectilePool.gd`** (autoload)  
  Manages a smaller pool of steerable missiles. Implements `auto_lock` target acquisition, guidance-mode steering with slerp-clamped turn rates, sweep collision, direct + area damage, and explosion VFX events.

### Combat VFX

- **`VFXManager.gd`** (autoload)  
  Owns world-space effect pools. Subscribes to `GameEventBus` combat signals (`projectile_hit`, `shield_hit`, `ship_destroyed`, `missile_detonated`, `ship_spawned`) and spawns/recycles `GPUParticles3D` via `EffectPool`. Handles multi-layer explosion sequencing.

- **`EffectPool.gd`**  
  Generic ring-buffer pool for a single `effect_id`. Pre-loads `GPUParticles3D` instances and silently recycles the oldest when exhausted.

- **`MuzzleFlashPlayer.gd`** (local to weapon model)  
  Directly called by `WeaponComponent`. Builds a one-shot `GPUParticles3D` at `_ready()` and `restart()`s it on each shot.

- **`BeamRenderer.gd`** (local to weapon model)  
  Directly called by `WeaponComponent`. Stretches a dual-mesh (core + glow) along the beam line each frame, with optional linger fade and hit-flash.

- **`ShieldEffectPlayer.gd`** (local to shield mesh)  
  Called by `VFXManager` on `shield_hit`. Sets shader uniforms (`u_hit_origin`, `u_hit_time`) to drive a ripple on the shield mesh material.

---

## Dead Code Analysis

| File | Symbol / Line | Notes |
|------|---------------|-------|
| `WeaponComponent.gd` | `_perf: Node` (l. 35) | Assigned via `ServiceLocator` but **never used** — no `PerformanceMonitor` instrumentation in this file. |
| `WeaponComponent.gd` | `_fire_hitscan_beam(_delta: float)` (l. 351) | Parameter `_delta` is **unused**. The method signature accepts it but never references it. |
| `WeaponComponent.gd` | `damage_per_second` property (l. 13, 412) | Read from JSON in `initialize_from_data`, but **never referenced** elsewhere in the file. Beam DPS is looked up by `ProjectileManager` via weapon ID instead. |
| `VFXManager.gd` | `_ship_shield_cache: Dictionary` (l. 19) | Populated in `_on_ship_spawned` (ll. 177–179) and erased in `_on_ship_destroyed` (l. 154), but **never read**. `_on_shield_hit` does a runtime `find_child` lookup instead. The entire dictionary and its maintenance are dead. |
| `ShieldEffectPlayer.gd` | `_flash_duration: float` (l. 10) | Loaded from JSON (l. 27) but **never read** in `play_hit()`. The shader time is set unconditionally; no duration-based cutoff exists. |
| `BeamRenderer.gd` | `set_visual_params(alpha, linger_duration)` (l. 115) | **Public method never called** by any reviewed code. The `visual` block in `weapon.json` (present in beam & pulse samples) is likewise **never consumed** by `WeaponComponent`. |

---

## Spec Deviations

### Weapons & Projectiles Spec

| # | Spec Requirement | What the code does | Severity |
|---|------------------|--------------------|----------|
| 1 | **Signal name:** emit `hardpoint_destroyed` on `GameEventBus` when HP reaches 0 (§4.5) | `HardpointComponent` emits `hardpoint_state_changed` with argument `"destroyed"` (l. 150). | Medium |
| 2 | **Guided missile JSON stats:** `turn_rate`, `fuel`, `guidance`, `lock_cone_degrees`, `blast_radius` should be read from `weapon.json` (§11 Guided Missile example) | `WeaponComponent._get_weapon_stats()` **hardcodes** these values (`turn_rate: 90.0`, `fuel: 4.0`, `guidance: "auto_lock"`, `lock_cone_degrees: 60.0`, `blast_radius: 80.0`) regardless of JSON content (ll. 323–327). | **High** |
| 3 | **Guidance mode `track_cursor`:** should query `PlayerState.get_active_ship().get_aim_world_pos()` (§8.1) | `GuidedProjectilePool._resolve_target_position()` falls back to a **dumb-fire continuation** (l. 127). The `PlayerState` query is commented out (ll. 122–123). | High |
| 4 | **Guidance mode `click_lock`:** should track the player’s locked target from `PlayerState` (§8.3) | `click_lock` is treated identically to `auto_lock` (ll. 113–118). No `PlayerState` lock lookup exists. | High |
| 5 | **Auto-lock group:** spec uses `get_tree().get_nodes_in_group("ai_ships")` (§8.2) | `GuidedProjectilePool._acquire_auto_lock()` queries group `"ships"` (l. 301). | Low |
| 6 | **Damage type matrix:** multipliers live in `/data/damage_types.json` and require no recompile (§10, §11) | `ProjectileManager.cs` maps archetype → damage-type string **in code** (`ArchetypeToDamageType`, l. 450) and never reads `damage_types.json`. | Medium |
| 7 | **Damage resolution pipeline:** should query `HitDetection` for hardpoint region and split damage via `component_damage_ratio` (§9, step 2 & 5) | `ProjectileManager.ApplyDamage()` and `GuidedProjectilePool._apply_damage()` simply call `target.apply_damage(...)` with the raw damage and ratio. No `HitDetection` query or split logic is present. | Medium |
| 8 | **Area explosion falloff:** spec explicitly defers falloff to post-MVP; MVP uses **flat damage at impact point only** (§15) | `GuidedProjectilePool._trigger_explosion()` implements **full distance-based falloff** (`clampf(1.0 - dist / blast_radius)`) and applies it to all nearby bodies (ll. 229–234). | Low |
| 9 | **Beam DPS scaling:** continuous beam should apply `damage_per_second`; because hitscan fires every frame the value must be scaled by `delta` | `WeaponComponent._fire_hitscan_beam()` emits `request_fire_hitscan` with no `delta`. `ProjectileManager` stores `weaponData.Damage` (the per-second value) and passes it unscaled to `ApplyDamage()` each physics frame. If the target does not internally scale by delta, the **actual DPS will be ~60× the intended value** at 60 fps. | **High** |
| 10 | **Performance custom monitors:** register `AllSpace/projectiles_active`, `AllSpace/projectile_dumb_ms`, etc. in `_ready()` (§12) | No custom monitor registration exists in any reviewed file. | Medium |
| 11 | **Heat capacity defaults by type:** should be `@export` vars in `HardpointComponent` (§15) | `HardpointComponent` uses hardcoded constants (`heat_capacity = 100.0`, `passive_cooling = 15.0`) that are not `@export`. | Low |

### Combat VFX Spec

| # | Spec Requirement | What the code does | Severity |
|---|------------------|--------------------|----------|
| 1 | **World-space Y enforcement:** all effect spawn positions must enforce `y = 0` (§1, §5) | `VFXManager.spawn_effect()` sets `position.y = 0.5` (l. 91) — explicitly lifting impacts above the play plane. | Medium |
| 2 | **BeamRenderer flicker:** should set shader uniform `u_time_offset` to `randf() * TAU` in `update()` (§4.4) | `BeamRenderer.update()` never sets `u_time_offset`. | Low |
| 3 | **ShieldEffectPlayer `flash_duration`:** should drive the ripple lifetime (§3.4) | Read from JSON but **not applied** (see Dead Code). | Low |
| 4 | **`ship_destroyed` signal signature:** `ship_destroyed(ship: Node3D, explosion_id: String)` (§8) | `VFXManager._on_ship_destroyed` signature is `(ship: Node, position: Vector3, _faction: String)` (l. 150). It relies on its internal cache for the explosion ID rather than receiving it from the signal. | Low |
| 5 | **Performance custom monitors:** register `AllSpace/vfx_active`, `AllSpace/vfx_pool_reclaim_ms`, etc. in `VFXManager._ready()` (§6) | No custom monitor registration exists. | Medium |
| 6 | **No hardcoded asset paths in GDScript** (Weapons §3, VFX §9) | `BeamRenderer._build_beam()` hardcodes `preload("res://assets/shaders/beam_core.gdshader")` (l. 143). | Low |

---

## Opportunities for Improvement

### Bugs / Functional Issues

1. **Beam damage is not frame-rate independent** (see Spec Deviation #9). Either `WeaponComponent` should compute `damage_per_second * delta` and pass it as the damage amount, or `ProjectileManager` should accept a per-second value and scale it internally.

2. **Guided missile stats are ignored from JSON** (Spec Deviation #2). `WeaponComponent.initialize_from_data` should parse `turn_rate`, `fuel`, `guidance`, `lock_cone_degrees`, and `blast_radius` into properties, and `_get_weapon_stats` should export them.

3. **`track_cursor` and `click_lock` guidance are non-functional** without `PlayerState` integration. At minimum, add a `TODO` comment or stub that references the planned `PlayerState` API so future implementers know the expected contract.

4. **`VFXManager._ship_shield_cache` is dead** — remove the dictionary, its writes, and its erasures to reduce memory overhead and maintenance burden.

5. **Shield ripple `flash_duration` is a no-op** — either wire it into the shader (e.g., by setting a `u_flash_duration` uniform) or remove the field from `effect.json` and the player to avoid misleading content authors.

### Code Quality / Maintainability

6. **Hardcoded shader path in `BeamRenderer`** (l. 143). Consider resolving the shader through `ContentRegistry` or accepting it as an assembly-time parameter so the VFX system remains fully data-driven.

7. **`WeaponComponent` does not configure its own local VFX players.** The `effects` block in `weapon.json` (`muzzle_flash`, `beam`, `projectile_trail`) is present in every sample but never read by `WeaponComponent`. `ShipFactory` (not reviewed) must be setting `effect_id` externally. Moving this responsibility into `WeaponComponent.initialize_from_data()` would make the weapon self-contained and reduce coupling with the factory.

8. **`ProjectileManager` damage pipeline is incomplete.** It should either query `HitDetection` for hardpoint regions (as spec’d) or document clearly that `target.apply_damage()` is expected to perform shield absorption, damage-type multiplication, and component splitting.

9. **`ProjectileManager.ProcessDumbCollisions()` calls `GetPhysicsProcessDeltaTime()` inside the loop** (l. 229). Since `_PhysicsProcess` already receives `delta`, passing it down avoids the extra native call per collision check.

10. **`GuidedProjectilePool._trigger_explosion()` creates a new `SphereShape3D` every explosion** (l. 211). For a high-frequency event this allocates GC pressure. Pre-allocating one shape and reusing it (or using a shape query without allocation) would be cleaner.

11. **`HardpointComponent` uses string literals for damage states** (`"nominal"`, `"damaged"`, `"critical"`, `"destroyed"`). Refactoring to an `enum` would give compile-time safety and autocompletion.

12. **`HardpointComponent` does not validate weapon size against hardpoint size.** Adding a warning (or assertion) when `ShipFactory` mounts a `medium` weapon on a `small` hardpoint would catch content errors early.

### Performance

13. **EffectPool `count_active()` iterates all instances every frame** to count `emitting`. For large pools this is O(n) in `_process`. If the count is only needed for the overlay, consider sampling it every N frames or tracking an increment/decrement counter.

14. **GuidedProjectilePool iterates the full `_projectiles` array every physics frame.** With capacity 128 this is trivial, but if the capacity grows, maintaining an `active_indices` list would reduce cache pressure.

15. **`VFXManager._sequence_explosion()` connects a new callable to `timer.timeout` for every delayed layer.** This works, but using `await` (as shown in the spec) is more readable and avoids accumulating signal connections on short-lived timers.

---

## Missing Implementations

| Feature | Spec Reference | Status |
|---------|----------------|--------|
| **`track_cursor` missile guidance** (query `PlayerState` aim point) | Weapons §8.1 | **Missing** — falls back to forward projection. |
| **`click_lock` missile guidance** (query `PlayerState` lock target) | Weapons §8.3 | **Missing** — treated same as `auto_lock`. |
| **Damage type multiplier JSON** (`/data/damage_types.json`) | Weapons §10, §11 | **Missing** — `ProjectileManager` hardcodes archetype→type mapping. |
| **`HitDetection` integration** (hardpoint region lookup & damage split) | Weapons §9 | **Missing** — damage is delegated raw to the target. |
| **Performance custom monitors** (`AllSpace/projectiles_active`, `AllSpace/vfx_active`, etc.) | Weapons §12, VFX §6 | **Missing** — `PerformanceMonitor` is used for begin/end but no custom monitors are registered. |
| **Beam shader `u_time_offset` flicker** | VFX §4.4 | **Missing** — `BeamRenderer.update()` does not set it. |
| **Shield ripple `flash_duration` wiring** | VFX §3.4 | **Missing** — JSON field is ignored by `ShieldEffectPlayer`. |
| **Projectile trails** (`trail_ballistic`, `trail_missile_exhaust`) | VFX §9 (assumption) | **Missing** — `ProjectileManager` does not attach trail effects to projectiles. |
| **Hardcoded `hardpoint_destroyed` signal** | Weapons §4.5 | **Missing** — `hardpoint_state_changed` is emitted instead. |
| **Weapon model vertex-color faction inheritance** | Weapons §4.7 | **Missing** — not implemented in reviewed files. |

---

## File Inventory

| File | Role | Status |
|------|------|--------|
| `docs/spec/feature_spec-weapons_and_projectiles.md` | Specification | Reference |
| `docs/spec/feature_spec-combat_vfx.md` | Specification | Reference |
| `gameplay/weapons/WeaponComponent.gd` | Firing logic, archetype dispatch | **Implemented** (partial — guided stats ignored, beam DPS unscaled, `_perf` dead) |
| `gameplay/weapons/HardpointComponent.gd` | Hardpoint metadata, heat, damage state | **Implemented** (partial — missing `@export` tuning, signal name mismatch) |
| `gameplay/weapons/ProjectileManager.cs` | Dumb pool, hitscan, damage | **Implemented** (partial — missing damage-type JSON, HitDetection, custom monitors) |
| `gameplay/weapons/GuidedProjectilePool.gd` | Guided missile pool & steering | **Implemented** (partial — `track_cursor`/`click_lock` non-functional, area falloff beyond spec) |
| `gameplay/vfx/VFXManager.gd` | World-space VFX pool owner | **Implemented** (partial — `_ship_shield_cache` dead, Y=0.5 deviation, no custom monitors) |
| `gameplay/vfx/ShieldEffectPlayer.gd` | Shield mesh ripple shader driver | **Implemented** (partial — `flash_duration` unused) |
| `gameplay/vfx/MuzzleFlashPlayer.gd` | Local muzzle-flash particle player | **Implemented** |
| `gameplay/vfx/EffectPool.gd` | Generic GPUParticles3D ring buffer | **Implemented** |
| `gameplay/vfx/BeamRenderer.gd` | Local beam mesh stretch & fade | **Implemented** (partial — `set_visual_params` dead, `u_time_offset` missing, hardcoded shader) |
| `content/weapons/autocannon-small/weapon.json` | Ballistic weapon data | **Implemented** (partial — missing `size` field) |
| `content/weapons/beam_laser-small/weapon.json` | Beam weapon data | **Implemented** (partial — `visual` block unused by code) |
| `content/weapons/pulse_laser-small/weapon.json` | Pulse weapon data | **Implemented** (partial — `visual` block unused by code) |
| `content/weapons/torpedo_launcher-small/weapon.json` | Dumb rocket data | **Implemented** (partial — `weapon_id` does not match folder name) |

---

*Report generated by code-review agent.*
