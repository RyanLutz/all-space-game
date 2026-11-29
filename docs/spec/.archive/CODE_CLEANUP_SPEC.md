# Code Cleanup Spec — Critical Issues
*Temporary build session guide. Fixes all code-review blockers and Godot anti-patterns.*

**Status:** Ready for implementation  
**Scope:** All systems  
**Success gate:** Game runs, all tests pass, no critical warnings in debug output.

---

## 1. Goal

Fix every critical code issue found in the comprehensive code review. All changes must be
Godot-idiomatic, avoid anti-patterns, and be verified by running the game.

**What "Godot-friendly" means:**
- No direct velocity/position writes to physics bodies (forces only)
- No `_process` for gameplay logic that affects physics or simulation state
- No direct node-tree traversal across system boundaries (`get_node()`, `find_child()` on external nodes)
- No polling every frame when signals/events suffice
- No hardcoded tunables that should be Resources
- No `call("method_name")` string dispatch when typed interfaces exist
- No `Vector2` for world-space math
- Y = 0 enforced everywhere for world-space positions

---

## 2. Critical Issues (Fix in Order)

### Issue 1: Damage Pipeline Completely Missing
**Severity:** CRITICAL — combat is non-functional as designed

**Problem:** `ProjectileManager.cs` and `GuidedProjectilePool.gd` call `target.call("apply_damage")`
directly with raw damage values, bypassing the entire damage resolution pipeline
(`DamageTypeMatrix`, shield absorption, hardpoint split, armor mitigation).

**Fix:**
1. Implement `DamageResolver.gd` (autoload or static utility) that all damage sources call.
2. `DamageResolver.resolve()` takes: raw damage, damage_type, target Ship, hit_position, optional component_ratio.
3. Pipeline steps (in order):
   - Look up damage type multiplier from `DamageTypeMatrix`
   - If target has active shields: absorb portion into shields, emit `shield_hit`
   - Remaining damage splits across hardpoints using `component_ratio`
   - Apply armor mitigation per hardpoint
   - Emit `ship_damaged(victim, attacker, final_damage)` on `GameEventBus`
   - If hull reaches zero: emit `ship_destroyed`, spawn explosion VFX
4. Replace all `target.call("apply_damage")` calls with `DamageResolver.resolve()`.
5. Remove raw-damage `apply_damage()` methods from `Ship.gd` and `Asteroid.gd`.

**Test:**
- [ ] Projectile hits ship with shields: shield HP drops, hull untouched, `shield_hit` VFX plays
- [ ] Projectile hits ship without shields: hull drops directly
- [ ] Damage type multipliers are applied (e.g., energy vs ballistic vs explosive)
- [ ] Asteroid destruction spawns debris and emits `explosion_triggered`
- [ ] No `call("apply_damage")` remains anywhere in the codebase

---

### Issue 2: Framerate-Dependent Weapon Logic
**Severity:** CRITICAL — fire rates, heat, and cooling vary with FPS

**Problem:** `WeaponComponent.gd` and `HardpointComponent.gd` use `_process(delta)` for:
- Firing cooldown checks
- Heat accumulation
- Cooling decay
- Beam tick updates

This makes all weapon timing framerate-dependent.

**Fix:**
1. Move all weapon timing logic from `_process` to `_physics_process`.
2. Fire cooldown: track `last_fire_time` in seconds (from `Time.get_time_dict_from_system()` or frame count), compare against `fire_interval`.
3. Heat: accumulate `heat += heat_per_shot` on fire; decay `heat -= cooling_rate * delta` each physics tick. Clamp to `[0, max_heat]`.
4. Beam tick: update beam renderer and hitscan in `_physics_process` only.
5. Ensure `delta` is the `_physics_process` delta (consistent ~16.6ms at 60fps).

**Test:**
- [ ] Fire rate is identical at 30fps, 60fps, and 120fps
- [ ] Heat accumulation and cooling are identical across framerates
- [ ] Beam damage tick rate is consistent across framerates
- [ ] No `_process` weapon logic remains

---

### Issue 3: Vector2 Used for World-Space Distance
**Severity:** HIGH — violates project's 3D-only spatial math rule

**Problem:** `TacticalInputHandler.gd` line 155-157 uses `Vector2(x, z).length()` for
world-space distance calculation. The project forbids `Vector2` for world-space math.

**Fix:**
1. Find all uses of `Vector2` in world-space math across the codebase.
2. Replace with `Vector3(x, 0, z).length()` or `Vector3(x, 0, z).distance_to(other)`.
3. Add a project linter rule or CI check that flags `Vector2` outside UI code.

**Known locations to check:**
- `TacticalInputHandler.gd` — drag-box selection distance check
- `AIPilot.gd` — any 2D distance checks for arrival or engage distance
- `AIBehavior.gd` — detection or leash range checks
- `FormationController.gd` — slot position checks

**Test:**
- [ ] `grep -r "Vector2" gameplay/ ui/` returns only UI-related usages
- [ ] All world-space distance calculations use `Vector3` with Y=0

---

### Issue 4: GameOrchestrator Writes Physics State Directly
**Severity:** CRITICAL — violates forces-only motion contract

**Problem:** `OriginShifter._apply_shift()` modifies `Ship.linear_velocity` and
`angular_velocity` directly to reposition bodies after an origin shift. This is a direct
velocity write, which the physics spec forbids.

**Fix:**
1. Instead of zeroing and restoring velocity, use `apply_central_impulse()` and
   `apply_torque_impulse()` to preserve momentum through the shift.
2. Alternative: after repositioning the body, do not touch velocity at all — Jolt
   preserves velocity across position changes. Verify that Jolt maintains velocity
   when `global_position` is modified.
3. If velocity must be preserved manually, calculate the momentum vector and re-apply
   it as an impulse after the position change.

**Test:**
- [ ] Ship velocity is preserved across origin shifts (ship does not stop or change speed)
- [ ] No direct `linear_velocity =` or `angular_velocity =` assignments in `OriginShifter` or `GameOrchestrator`
- [ ] Ship angular momentum is preserved across shifts

---

### Issue 5: VFX Spawns Above Y = 0
**Severity:** HIGH — violates play-plane enforcement

**Problem:** `VFXManager.gd` line 91 spawns effects at `position.y = 0.5` instead of `y = 0`.

**Fix:**
1. Change `position.y = 0.5` to `position.y = 0.0`.
2. If visual clipping requires a slight offset, handle it in the effect shader or mesh,
   not in the spawn position.
3. Audit all VFX spawn positions: `grep -r "position.y" gameplay/vfx/` and ensure
   they are all `0.0`.

**Test:**
- [ ] All VFX effect instances have `position.y == 0` at spawn time
- [ ] No visual artifacts from spawning at Y=0 (test with camera at various angles)

---

### Issue 6: Direct Cross-System Node Traversal
**Severity:** HIGH — creates tight coupling, breaks when node trees change

**Problem:** Multiple systems directly traverse node trees they don't own:
- `VFXManager.gd` uses `find_child()` on Ship nodes to locate `ShieldEffectPlayer`
- `InputManager.gd` calls `AIController.cancel_flight_override()` directly
- `TacticalInputHandler.gd` accesses `player_ship.get_node_or_null("WarpDrive")`

**Fix:**
1. **VFXManager → ShieldEffectPlayer:**
   - Emit `shield_hit(ship_id, hit_position_local)` on `GameEventBus`.
   - Each ship's `ShieldEffectPlayer` subscribes to the bus and filters by its own ship_id.
   - Or: have `Ship.gd` own a `shield_hit_local()` method that VFXManager calls on the ship node directly.

2. **InputManager → AIController:**
   - InputManager should emit a signal (e.g., `player_input_interrupted`) on `GameEventBus`.
   - AIController subscribes and handles its own state.
   - Or: if this is player-only input cancellation, have the player's `AIPilot` handle it.

3. **TacticalInputHandler → WarpDrive:**
   - TacticalInputHandler should not know WarpDrive exists.
   - Emit `warp_destination_plotted(destination)` on `GameEventBus`.
   - The ship's WarpDrive component subscribes and handles its own activation.

**Test:**
- [ ] Rename any node in a ship scene — no cross-system references break
- [ ] `grep -r "find_child" gameplay/` returns only intra-system usages
- [ ] `grep -r "get_node_or_null" gameplay/` returns only parent-child usages within the same system

---

### Issue 7: PilotHUD Polls Ship State Every Frame
**Severity:** MEDIUM — unnecessary CPU cost, anti-pattern

**Problem:** `PilotHUD.gd` reads ship state (hull, shield, power, position, speed)
directly from the player ship every frame in `_process` instead of listening to signals.

**Fix:**
1. Ship systems emit `ship_hull_changed`, `ship_shield_changed`, `ship_power_changed`,
   `ship_position_changed` on `GameEventBus` when values change.
2. `PilotHUD.gd` subscribes to these signals and updates display only when data changes.
3. For smooth bars (shields, hull), throttle updates to a reasonable rate (e.g., 10Hz)
   or interpolate in `_process` without querying the ship.

**Test:**
- [ ] HUD updates correctly when ship takes damage
- [ ] HUD updates correctly when shields recharge
- [ ] No `get_node()` or direct property access on the player ship from `PilotHUD.gd`
- [ ] HUD remains responsive with 50+ ships in combat

---

### Issue 8: Hardcoded Tunable Values
**Severity:** MEDIUM — blocks content tuning without recompile

**Problem:** Various scripts contain hardcoded magic numbers that should be Resources:
- Weapon fire rates, heat generation, cooling rates
- AI detection ranges, leash distances, engage thresholds
- Camera smoothing values, zoom speeds
- ChunkStreamer chunk size, load radius
- VFX particle counts, lifetimes

**Fix:**
1. Audit all GDScript files for magic numbers: `grep -r "[0-9]\+\.[0-9]\+" gameplay/ core/`.
2. Any value that affects gameplay feel or balance must move to a `.tres` Resource.
3. Add a project convention note: "No literal numbers in gameplay scripts except `0`, `1`,
   `-1`, and obvious mathematical constants like `PI` or `TAU`.

**Test:**
- [ ] Changing a `.tres` value in the Inspector takes effect without restart
- [ ] No gameplay-affecting literals remain in GDScript (allow math constants)

---

### Issue 9: `call("method_name")` String Dispatch
**Severity:** MEDIUM — bypasses type checking, fragile

**Problem:** `ProjectileManager.cs` uses `target.call("apply_damage", ...)` instead of a
typed interface call. This bypasses Godot's type system and breaks silently if the method
signature changes.

**Fix:**
1. Define a `Damageable` interface (GDScript: a base class or virtual method contract).
2. Have `Ship` and `Asteroid` implement `take_damage(resolved_damage: DamageEvent)`.
3. Call `target.take_damage(event)` directly — no string dispatch.
4. Remove all `call("...")` usages for damage or gameplay-critical paths.

**Test:**
- [ ] `grep -r '\.call("' gameplay/ core/` returns only legitimate dynamic dispatch (e.g., callback systems)
- [ ] Changing `take_damage` signature causes a compile-time/type error, not a runtime silent failure

---

## 3. Additional Godot Anti-Patterns to Fix

| Anti-Pattern | Fix | Test |
|---|---|---|
| `preload()` inside `_ready()` or hot paths | Move all `preload()` calls to top-level constants | `grep -r "preload("` only at file scope |
| Large `_ready()` doing heavy work | Defer heavy init to first frame or lazy-load | `_ready()` < 1ms per node |
| `set_process(false)` toggling in tight loops | Use state machine or pause mode instead | No process toggles inside `_physics_process` |
| Singletons holding scene node references | Autoloads hold only data/service state, never Node refs | No `get_tree().get_root().find_child()` in autoloads |
| `get_tree().call_group()` every frame | Cache group results or use signals | Group calls only on events, not per frame |
| Nested `get_node()` chains | Use exported `NodePath` or `@onready` cached refs | No chains longer than 2 `get_node()` calls |

---

## 4. Test Plan — Run the Game

After every batch of fixes, run the game and verify:

### Smoke Tests
- [ ] Game launches without errors in the debug console
- [ ] Player ship spawns and responds to WASD input
- [ ] Camera follows smoothly with no jitter
- [ ] Tab switches between Pilot and Tactical modes
- [ ] No yellow/orange warnings in the Godot debugger output

### Combat Tests
- [ ] Fire weapon: projectile spawns, travels, impacts
- [ ] Hit a ship with shields: shield VFX plays, shield bar drops
- [ ] Deplete shields: subsequent hits damage hull
- [ ] Destroy a ship: explosion VFX plays, debris spawns, ship is freed
- [ ] Fire rates feel identical at different FPS caps (test 30, 60, 120)

### Physics Tests
- [ ] Fly at max speed, release thrust: ship coasts (near drag-free)
- [ ] Hard 90° turn at speed: visible lateral slide
- [ ] Origin shift occurs seamlessly with no position/velocity pop
- [ ] All ships and asteroids remain at Y = 0 (no vertical drift)

### Tactical Tests
- [ ] Drag-box selects fleet ships
- [ ] Right-click issues move order; ship navigates to destination
- [ ] Right-click on enemy issues attack order
- [ ] Escort queue add/remove works
- [ ] Formation holds in Pilot mode
- [ ] Defensive fan-out triggers on escort member damage

### Chunk Streamer Tests
- [ ] Fly in one direction continuously: chunks load at edges, no void
- [ ] Cross chunk boundary: no frame drop
- [ ] Revisit same chunk: identical asteroid layout

### Performance Tests
- [ ] F3 overlay shows all metrics, no missing entries
- [ ] 25 loaded chunks + 10 AI ships + combat = stable 60fps
- [ ] `Physics.thruster_allocation` < 1ms
- [ ] `AIController.state_updates` < 2ms
- [ ] `ChunkStreamer.load` < 5ms on boundary crossing

---

## 5. Build Order

Recommended fix order to minimize merge conflicts and test incrementally:

1. **Fix Issue 3** (Vector2 → Vector3) — mechanical, low risk
2. **Fix Issue 5** (VFX Y=0) — one-line change, test immediately
3. **Fix Issue 6** (cross-system node traversal) — refactor signals
4. **Fix Issue 2** (framerate-dependent weapons) — move to `_physics_process`
5. **Fix Issue 4** (physics state writes) — careful, test origin shifts
6. **Fix Issue 9** (string dispatch) + **Issue 1** (damage pipeline) — coupled, do together
7. **Fix Issue 7** (HUD polling) + **Issue 8** (hardcoded values) — polish pass
8. **Anti-pattern sweep** — final pass

---

## 6. Definition of Done

- [ ] All 9 critical issues are fixed and individually tested
- [ ] All anti-patterns from Section 3 are resolved
- [ ] Game runs without errors or warnings in the debug output
- [ ] Smoke, combat, physics, tactical, chunk streamer, and performance tests all pass
- [ ] `grep` checks from individual issues return clean results
- [ ] No new hardcoded values introduced during fixes
- [ ] Changes are committed with descriptive messages

---

*This spec is temporary. Once all issues are resolved and the game is verified, this file
can be archived or deleted. The permanent record of the fixes lives in the code and in
`docs/decisions_log.md`.*
