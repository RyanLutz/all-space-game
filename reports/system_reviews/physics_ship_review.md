# Physics & Ship Systems — Code Review Report

**Review Date:** 2026-05-16  
**Systems Reviewed:** Physics & Movement, Ship System, NavigationController  
**Files Reviewed:** 7 implementation files + 2 sample content files + 3 spec files  

---

## System Overview

### SpaceBody.gd (`gameplay/physics/SpaceBody.gd`)
Base `RigidBody3D` class providing the shared physics contract for all world entities (ships, asteroids). Owns:
- **Heading helpers:** `get_heading()` and `get_heading_error()` (used by `Ship.gd` for assisted steering)
- **Y=0 enforcement:** `enforce_play_plane()` backstop called at end of `_physics_process`
- **Damage interface stub:** `apply_damage()` base implementation (overridden by `Ship.gd`)
- **Convenience getters:** `velocity_xz` and `yaw_rate` (currently unused by any caller)

### Ship.gd (`gameplay/entities/Ship.gd`)
The physics translation layer. Reads the unified input interface (`input_forward`, `input_strafe`, `input_aim_target`, `input_fire`) each frame and converts intent into Jolt force/torque commands. Never writes velocity or position to produce motion (except the Y=0 backstop). Also manages combat resources: hull HP, shield HP/regen, power pool/regen. Integrates `PerformanceMonitor` instrumentation for `Physics.thruster_allocation` and `Ships.active_count`.

### Ship.tscn (`gameplay/entities/Ship.tscn`)
A single shared `RigidBody3D` scene used for every ship type in the game. Contains a placeholder `BoxShape3D` collision shape and three placeholder `Marker3D` hardpoints under `ShipVisual`. `ShipFactory` clears the placeholder hardpoints and collision at assembly time when per-part assets are loaded.

### ShipFactory.gd (`gameplay/entities/ShipFactory.gd`)
Spawns ships entirely from JSON data. Flow: resolve stats → instantiate `Ship.tscn` → assemble GLB parts → discover hardpoints → attach weapons → resolve display name → apply color shader → initialize stats → attach AI/WarpDrive → add to scene tree. Supports player and AI ship spawning with faction-specific name resolution and colorization.

### Sample Content
- `content/ships/axum-fighter-1/ship.json` — Fighter-class ship with 4 variants, 1-based fire groups
- `content/ships/corvette_patrol/ship.json` — Corvette-class ship with 2 variants, **0-based fire groups (bug)**

---

## Dead Code Analysis

| File | Line | Item | Evidence |
|------|------|------|----------|
| `SpaceBody.gd` | 12 | `max_speed` var | Declared but **never read** in any gameplay code. The spec defines it as a "soft cap" but no enforcement logic exists. |
| `SpaceBody.gd` | 19–23 | `velocity_xz` property getter | Declared but **never referenced** anywhere in the codebase. |
| `SpaceBody.gd` | 26–28 | `yaw_rate` property getter | Declared but **never referenced** anywhere in the codebase. |
| `SpaceBody.gd` | 56–59 | `apply_impulse_at()` | **Never called** by any system. The `_position` parameter is prefixed with underscore (unused). |

**Note:** `shield_mesh` (Ship.gd:41) is written by `ShipFactory` and read by `ShieldEffectPlayer.gd`, so it is not dead. `time_since_last_hit` (Ship.gd:31) is used by shield regen logic.

---

## Spec Deviations

### 1. NavigationController.gd — File Missing
**Spec:** `feature_spec-nav_controller.md` §7 defines `/gameplay/ai/NavigationController.gd` as the flight computer translating destinations into thrust inputs.  
**Code:** The file **does not exist**. The spec header notes it was "dissolved and folded into `AIController`" (deprecated 2026-05-07). The flight logic lives in `AIController._flight_update()` (lines 141–178) instead.  
**Impact:** The standalone NavigationController abstraction is gone. Any future system expecting a pure flight-computer node will need to interact with the full AI state machine instead.

### 2. Fire Group Indexing — Data/Code Mismatch (Bug)
**Spec:** `feature_spec-ship_system.md` §5 and §6 show fire groups in `ship.json` examples. The `input_fire` array is 0-based internally (`[group0, group1, group2]`).  
**Code:** `ShipFactory.gd:291` explicitly subtracts 1 from JSON values, treating them as **1-based**:
```gdscript
# Fire groups: convert from 1-based JSON to 0-based internal
var groups_1based: Array = group_map.get(hp_id, [1])
for g in groups_1based:
    component.fire_groups.append(int(g) - 1)
```
**Data:** `axum-fighter-1/ship.json` uses `[1]` (correct for 1→0 conversion). `corvette_patrol/ship.json` uses `[0]` and `[1]` — after conversion these become `[-1]` and `[0]`. `[-1]` is an **invalid array index** that will cause `HardpointComponent.should_fire()` to silently skip (it checks `group_idx < input_fire.size()`), meaning the corvette's fore hardpoints will **never fire**.  
**Impact:** The corvette_patrol default loadout is broken out-of-the-box.

### 3. `max_angular_accel` — Not Derived
**Spec:** `feature_spec-ship_system.md` §3 lists `max_angular_accel` as a "Maximum angular acceleration (derived at init)" property on `Ship.gd`.  
**Code:** Property is **absent** from `Ship.gd` entirely.  
**Impact:** The spec's deferred tuning target ("validate that Fighter feels snappy and Destroyer feels sluggish") cannot be verified against this derived value.

### 4. `velocity` / `yaw_rate` Getter Naming
**Spec:** `feature_spec-ship_system.md` §3 says `Ship.gd` should expose:
- `velocity` getter → `linear_velocity` (Y=0)
- `yaw_rate` getter → `angular_velocity.y`
**Code:** `SpaceBody.gd` exposes `velocity_xz` and `yaw_rate`, but `Ship.gd` does **not** alias them to `velocity`. Callers that expect a `velocity` property on Ship will not find it.

### 5. `max_speed` Soft Cap — Not Enforced
**Spec:** `feature_spec-physics_and_movement.md` §129 defines `max_speed` as a "Soft cap — drag scales up above this."  
**Code:** `max_speed` is set on `SpaceBody` but **never read** in any physics code. Ships have no speed limit enforcement; `linear_drag` is constant.  
**Impact:** Ships can theoretically exceed their design speed indefinitely given enough thrust input.

### 6. `linear_velocity.y` Backstop Missing
**Spec:** `feature_spec-ship_system.md` §73: "All velocities: `Vector3` with `linear_velocity.y = 0` at all times — enforced explicitly as a backstop each physics step."  
**Code:** `enforce_play_plane()` (SpaceBody.gd:64) zeros `position.y` but **does not zero `linear_velocity.y`**. The Jolt axis lock handles this, but the spec requires an explicit backstop.

### 7. `Physics.active_bodies` Performance Metric — Not Set
**Spec:** `feature_spec-physics_and_movement.md` §436:
```gdscript
PerformanceMonitor.set_count("Physics.active_bodies",
    get_tree().get_nodes_in_group("space_bodies").size())
```
**Code:** Ships are added to `"physics_bodies"` group (Ship.gd:55, ShipFactory.gd:118), not `"space_bodies"`. No code sets the `Physics.active_bodies` count.  
**Impact:** The canonical performance metric is permanently 0.

### 8. Damage `component_ratio` — Hardpoint Damage Not Applied
**Spec:** `feature_spec-ship_system.md` §807:
```gdscript
hull_hp -= amount * (1.0 - component_ratio)
_apply_hardpoint_damage_at(hit_pos, amount * component_ratio, damage_type)
```
**Code:** `Ship.gd:240` applies hull damage with `(1.0 - component_ratio)`, but the `_apply_hardpoint_damage_at()` call is **missing**. The `component_ratio` portion of damage is **silently discarded**.  
**Impact:** Hardpoints are effectively invulnerable to component-targeted damage.

### 9. AIController Attached to Player Ship
**Spec:** `feature_spec-ship_system.md` §897–903 says player ships are added to `"player"` group and `PlayerState.set_active_ship(ship)` is called. It does **not** mention attaching `AIController` to the player ship.  
**Code:** `ShipFactory.gd:112` calls `_attach_ai_components(ship, ai_profile_id, true)` for player ships. The AIController runs in "autopilot-only" mode for tactical move orders, formation following, and warp emergency-stop.  
**Impact:** This is an extension beyond the spec, not necessarily wrong, but it means player ships carry AI logic overhead even in Pilot mode.

### 10. WarpDrive Attached to All Ships
**Spec:** Ship System spec does not mention WarpDrive at all.  
**Code:** `ShipFactory.gd:121–124` attaches a `WarpDrive` node to **every** spawned ship (player and AI).  
**Impact:** Unspecced extension. Works if WarpDrive is lightweight, but not documented in the system contract.

### 11. `_dominant_part_category` Heuristic Simplified
**Spec:** `feature_spec-ship_system.md` §675–677 describes inspecting "part stat deltas" and returning a category based on "thresholds tuned during content development."  
**Code:** `ShipFactory.gd:399–410` only scans part **names** for substring keywords (`"heavy"`, `"fast"`, `"overdriven"`). It never looks at stat deltas.  
**Impact:** Name-based heuristic is fragile; a part called `"reinforced_hull"` would return `"standard"` instead of `"heavy_hull"`.

### 12. Color Scheme Key Mapping Deviation
**Spec:** `feature_spec-ship_system.md` §972–977 shows direct mapping from `faction_data.color_scheme` to shader parameters (`primary`, `trim`, `accent`, `glow`).  
**Code:** `ShipFactory.gd:439–444` remaps keys:
```gdscript
"primary": scheme.get("primary", ...)
"trim":  scheme.get("secondary", ...)   # ← spec says "trim"
"accent": scheme.get("accent", ...)
"glow":  scheme.get("primary", ...)      # ← falls back to primary, not "glow"
```
**Impact:** If a faction JSON defines `"trim"` directly, it is ignored in favor of `"secondary"`.

### 13. `arrival_distance` / `brake_safety_margin` Absent from Ship JSON
**Spec:** `feature_spec-nav_controller.md` §5 says these tuning values live in the ship's `hull` block in `ship.json`.  
**Code:** Neither `axum-fighter-1/ship.json` nor `corvette_patrol/ship.json` includes these fields. `AIController` reads them from `profile` data with hardcoded defaults (25.0 and 1.25).  
**Impact:** Navigation tuning is per-AI-profile rather than per-ship-class as specced.

---

## Opportunities for Improvement

### Code Quality
1. **Inconsistent signal emission style** (`Ship.gd:225` vs `:234`): `_event_bus.ship_damaged.emit(...)` uses typed signal access, while `_event_bus.emit_signal("shield_depleted", ...)` uses string names. Standardize on typed access for compile-time safety.

2. **`instance_from_id` without `is_instance_valid`** (`Ship.gd:224`): The ternary handles `attacker_id == 0`, but if the instance was freed, `instance_from_id` may return an invalid `Node`. Wrap in `is_instance_valid`:
   ```gdscript
   var attacker_node := instance_from_id(attacker_id) if attacker_id != 0 else null
   if attacker_node and is_instance_valid(attacker_node):
   ```

3. **`draw_power` / `drain_power` allow underflow** (`Ship.gd:200–213`): Both methods subtract from `power_current` without clamping to 0. Floating-point drift could push `power_current` slightly negative. Add `maxf(0.0, ...)` clamp.

4. **`_compute_steering_torque` recomputes inertia every frame** (`Ship.gd:124–126`): `get_inverse_inertia_tensor()` and its inverse are calculated every `_physics_process`. Moment of inertia for a rigid body does not change unless mass or collision shape changes. Cache `I_yy` in `initialize_stats()`.

5. **`input_forward` / `input_strafe` not clamped on entry to physics** (`Ship.gd:138–161`): The clamping logic only normalizes diagonal input vectors. If `AIController` or a future system writes a scalar > 1.0 directly, it passes through unclamped. Add `clampf(fwd, -1.0, 1.0)` and `clampf(strafe, -1.0, 1.0)`.

### Architectural Concerns
6. **ShipFactory adds to `get_tree().get_root()` directly** (`ShipFactory.gd:127`): Ships are parented to the root viewport rather than the current scene or a dedicated world node. If the game transitions scenes, orphaned ships may leak or behave unpredictably. Use the current scene or a `WorldManager` node.

7. **Placeholder collision + hardpoints in `Ship.tscn` create a fragile cleanup pattern**: `ShipFactory` must `free()` placeholder children before assembling parts. If the base scene is edited and new placeholder nodes are added, the `free()` loop will delete them silently, causing hard-to-debug issues. Consider making the base scene empty (no placeholders) and spawning everything from data.

8. **`ShipFactory` mixes many responsibilities**: Stats resolution, part assembly, hardpoint configuration, weapon attachment, name resolution, color material, shield mesh, AI attachment, warp drive, scene tree insertion, and event emission all live in one 504-line file. Consider splitting into `ShipAssembler` (visuals) and `ShipSpawner` (world entry).

### Performance
9. **`ShipFactory.assemble` metric wraps only part of spawn logic**: The `PerformanceMonitor.begin/end` (lines 40 and 102) excludes scene-tree addition, signal emission, and `print()`. For accurate spawn-cost measurement, wrap the entire function or move tree addition inside.

10. **`_apply_color_material` uses `material_override`** (`ShipFactory.gd:447–451`): This is correct for the MVP, but `material_override` on every `MeshInstance3D` means each mesh carries a full material reference. If 50 ships share the same faction color, they still each create a unique `ShaderMaterial` instance. Consider a shared material cache keyed by faction + scheme hash.

---

## Missing Implementations

| Item | Spec Reference | Status |
|------|---------------|--------|
| `NavigationController.gd` standalone file | `feature_spec-nav_controller.md` §7 | **Missing** — dissolved into AIController |
| `_apply_hardpoint_damage_at()` | `feature_spec-ship_system.md` §807 | **Missing** — `component_ratio` damage discarded |
| `max_angular_accel` derivation | `feature_spec-ship_system.md` §3 | **Missing** — property absent |
| `max_speed` soft-cap enforcement | `feature_spec-physics_and_movement.md` §129 | **Missing** — property present, logic absent |
| `linear_velocity.y = 0` backstop | `feature_spec-ship_system.md` §73 | **Missing** — only `position.y` enforced |
| `Physics.active_bodies` count | `feature_spec-physics_and_movement.md` §436 | **Missing** — ships in wrong group |
| Hardpoint damage states | `feature_spec-ship_system.md` §209–215 | **Partial** — states defined but no runtime logic |
| Module slot runtime processing | `feature_spec-ship_system.md` §221–229 | **Missing** — slots stored but unused |
| ContentRegistry validation of `default_loadout` | `feature_spec-ship_system.md` §1217 | **Missing** — weapons silently skipped if unknown |
| Ship naming vocabulary fallback thresholds | `feature_spec-ship_system.md` §675 | **Missing** — simple name-keyword heuristic used |

---

## File Inventory

| File | Path | Status | Notes |
|------|------|--------|-------|
| Physics & Movement Spec | `docs/spec/feature_spec-physics_and_movement.md` | ✅ Complete | Authoritative; well-defined three-layer architecture |
| Ship System Spec | `docs/spec/feature_spec-ship_system.md` | ✅ Complete | Minor internal inconsistency (`alignment_drag` vs `alignment_drag_base` in example) |
| NavigationController Spec | `docs/spec/feature_spec-nav_controller.md` | ⚠️ Deprecated | Header clearly marks deprecated; do not implement against |
| SpaceBody.gd | `gameplay/physics/SpaceBody.gd` | ✅ Implemented | Contains 4 items of dead code |
| Ship.gd | `gameplay/entities/Ship.gd` | ⚠️ Partial | Core physics loop complete; missing `max_angular_accel`, `max_speed` enforcement, hardpoint damage, velocity backstop |
| Ship.tscn | `gameplay/entities/Ship.tscn` | ✅ Implemented | Placeholder hardpoints/collision require careful factory cleanup |
| ShipFactory.gd | `gameplay/entities/ShipFactory.gd` | ⚠️ Partial | Core assembly complete; extended beyond spec with AI/WarpDrive on player ships; corvette fire-group bug |
| axum-fighter-1 ship.json | `content/ships/axum-fighter-1/ship.json` | ✅ Implemented | Fire groups correctly 1-based for factory conversion |
| corvette_patrol ship.json | `content/ships/corvette_patrol/ship.json` | ⚠️ Partial | **Fire groups 0-based — produces invalid -1 indices after factory conversion** |

---

## Priority Recommendations

1. **Fix corvette_patrol fire groups** — Change `[0]` to `[1]` in `default_loadout.fire_groups` to match the 1-based convention `ShipFactory` expects, OR change `ShipFactory` to stop subtracting 1 and document 0-based JSON.
2. **Implement `_apply_hardpoint_damage_at()`** or remove `component_ratio` from the damage API to avoid silently discarding damage.
3. **Add `linear_velocity.y = 0.0` enforcement** to `enforce_play_plane()` as a defensive backstop.
4. **Standardize the signal emission API** across `Ship.gd` to use typed signal access consistently.
5. **Decide on NavigationController status** — either remove the deprecated spec from the review set, or create a note in `docs/decisions_log.md` confirming the AIController absorbs its responsibilities permanently.
