# System Review: AI, Fleet Command, Camera

**Review Date:** 2026-05-16  
**Scope:** `gameplay/ai/AIController.gd`, `gameplay/camera/GameCamera.gd`, `gameplay/camera/GameCamera.tscn`, `gameplay/fleet_command/TacticalInputHandler.gd`, `gameplay/fleet_command/SelectionState.gd`, `gameplay/fleet_command/FormationController.gd`, `gameplay/fleet_command/StanceController.gd`, `gameplay/fleet_command/EscortQueue.gd`, `gameplay/fleet_command/InputManager.gd`  
**Specs Reviewed:** `feature_spec-ai_patrol_behavior.md`, `feature_spec-ai_flight_refactor.md`, `feature_spec-fleet_command.md`, `feature_spec-camera_system.md`

---

## System Overview

### AI System (`AIController.gd`)
`AIController` is the unified flight + combat brain for every ship in the game. It absorbed the dissolved `NavigationController` and now owns:
- **Combat state machine:** IDLE (wander), PURSUE, ENGAGE, TACTICAL_ATTACK.
- **Flight override stack:** EMERGENCY_STOP > TACTICAL_ORDER > FORMATION > NONE.
- **Aim prediction:** Linear lead with tunable `aim_accuracy`.
- **Stance-aware firing:** Queries `StanceController` to respect HOLD_FIRE.
- **Detection:** `Area3D`-based trigger; fleet ships target `enemies`, enemy AI targets `player`.

Player ships skip combat-init and detection but still receive flight overrides (autopilot, formation, emergency stop) via `GameEventBus` signals.

### Fleet Command (7 files)
Translates player intent (clicks, key presses) into `GameEventBus` signals. No direct references to `AIController`, `Ship`, or camera internals.

| File | Responsibility |
|---|---|
| `InputManager.gd` | Tab key mode toggle (`pilot` / `tactical` / `galaxy_map`). Routes WASD + mouse to player ship in Pilot mode. Cancels autopilot on mode switch. |
| `TacticalInputHandler.gd` | Selection (click, shift-click, drag-box), right-click dispatch (move / attack / mine / context menu), Stop key, warp plot menu trigger. |
| `SelectionState.gd` | Tracks selected fleet-ship instance IDs. Clears on mode switch, prunes on `ship_destroyed`. |
| `EscortQueue.gd` | Ordered list of escort ship IDs. Queue-shared stance. Tracks "away on orders" flag. |
| `FormationController.gd` | ~4 Hz timer tick in Pilot mode. Reads escort queue and pushes slot destinations via `request_formation_destination`. |
| `StanceController.gd` | Per-ship stance for non-escort ships. Defensive fan-out: when an escort-queue member is damaged and queue stance is DEFENSIVE, every queue member gets an attack order on the aggressor. |

### Camera System (`GameCamera.gd` / `.tscn`)
An independent `Camera3D` sibling of the game world. Supports three runtime modes:
- **Pilot mode:** Critically damped spring follow behind the player ship. Zoom is camera height on Y.
- **Tactical mode:** Free pan with WASD + edge scroll. Zoom limits expand.
- **Galaxy map mode:** Free-flight camera with star focus/orbit, procedural starfield backdrop, and warp destination selection.

---

## Dead Code Analysis

| File | Symbol | Line(s) | Issue |
|---|---|---|---|
| `GameCamera.gd` | `get_follow_target()` | 172–173 | Defined in spec as public API but **never called anywhere** in the project (verified via grep). |
| `TacticalInputHandler.gd` | `_dragging` motion branch | 47–49 | `InputEventMouseMotion` branch does nothing except confirm the flag is set. The drag-box visual is deferred to UI, but the event handler itself is an empty `pass` — could be removed or used to update a live selection-box rect. |
| `AIController.gd` | `_apply_nav_inputs()` | — | **Does not exist** in the implementation (was in the original patrol spec, removed by the refactor). Not dead code, but noting the cleanup was thorough. |

**Not dead but suspiciously wasteful:**
- `GameCamera._update_procedural_field()` (lines 153–158) sets the same constant shader parameters every frame. The values never change after `_create_procedural_field()`. Should be called once after config load, not per-frame.

---

## Spec Deviations

### AIController

| Spec | What the spec says | What the code does | Severity |
|---|---|---|---|
| `ai_patrol_behavior.md` § Transition Table | Transitions defined as data in a `TRANSITIONS: Dictionary`. | No `TRANSITIONS` dictionary exists. All transitions are hardcoded `if` chains inside `_idle_process`, `_pursue_process`, `_engage_process`. | Medium — extensibility goal violated; adding a state requires editing every process function. |
| `ai_patrol_behavior.md` § Detection | `body_exited` → clear `_player_detected` ("only matters in IDLE"). | Code clears `_target_detected` and unconditionally emits `ai_target_lost` on any exit. | Low — behaviorally similar, just noisier. |
| `ai_flight_refactor.md` § 4.1 | `_flight_update(delta: float)` takes `delta`. | `_flight_update()` takes no parameters. | Low — `delta` is unused in the braking math anyway. |
| `ai_flight_refactor.md` § 4.6 | `_emergency_stop_update(_delta: float)` takes `delta`. | `_emergency_stop_update()` takes no parameters. | Low — same reason. |
| `ai_flight_refactor.md` § 4.1 | Braking uses `owner.thruster_force / owner.mass`. | Code uses `(ship.thruster_force * _thrust_fraction) / maxf(ship.mass, 0.001)`. | Medium — braking distance is scaled by current thrust fraction, making braking weaker at low-thrust overrides. May cause overshoot on formation/tactical modes. |
| `ai_patrol_behavior.md` § Detection signals | `ai_target_acquired` / `ai_target_lost` payloads use `ship_id`, `target_id`. | Code emits with positional args matching signature, but uses `emit_signal` with individual args rather than the spec's dictionary payload. | Low — signature matches, just not a dictionary. |

### GameCamera

| Spec | What the spec says | What the code does | Severity |
|---|---|---|---|
| `camera_system.md` § Core Properties | `@export var camera_angle: float = 25.0` (degrees from straight down). | **Missing export entirely.** Replaced by `_get_tilt_for_height()` which dynamically maps height 50→2000 to tilt 45°→90° (horizontal). | Medium — spec's fixed-angle feel is gone; camera becomes top-down at wide zoom. |
| `camera_system.md` § Core Properties | `@export var max_cursor_offset: float = 120.0` | **Missing export entirely.** | High — success criterion "Camera offset visibly leads toward the cursor" is unmet. `_compute_desired_position()` places camera directly behind target with zero cursor lead. |
| `camera_system.md` § Desired Position | Cursor offset scales with zoom: `effective_offset = offset_magnitude * (height_default / _current_height)`. | No cursor offset logic exists. | High — camera does not lead the view toward the aim point. |
| `camera_system.md` § Files | `GameCamera.tscn` is a sibling of the game world. | Confirmed correct in scene file. | — |
| `camera_system.md` § Performance | `Camera.update` metric reserved but not instrumented by default. | No instrumentation at all. | Low — compliant with spec (optional), but no visibility if camera ever becomes expensive. |

**Scope creep note:** Galaxy map mode is a major feature not mentioned in the camera spec. It works, but it is outside the reviewed spec's scope.

### Fleet Command

| Spec | What the spec says | What the code does | Severity |
|---|---|---|---|
| `fleet_command.md` § 4.2 | `_filter_capable(selection, order_type)` filters selection before emitting attack/mine orders. | **Missing entirely.** `_dispatch_order` sends the order to the full selection without checking `ship.can_attack()` or `ship.can_mine()`. | Medium — non-combat ships could receive attack orders; non-mining ships could receive mine orders. |
| `fleet_command.md` § 4.9 | Mouse-to-world uses ray-plane intersection; all world-space destinations are `Vector3` with Y = 0. | Correct for move orders. | — |
| `fleet_command.md` § 2 | `InputManager` only handles `pilot` / `tactical`. | `InputManager` added `galaxy_map` mode handling (lines 69–87). Extension beyond spec. | Low — does not break tactical/pilot behavior. |
| `fleet_command.md` § 4.7 | Stop key / Esc emits `request_tactical_stop`. | Only `"tactical_stop"` action is handled. Esc key is not explicitly mapped here. | Low — depends on InputMap bindings. |
| Hard rule (project skill) | `Vector2` banned for world-space positions / velocities. | `TacticalInputHandler._on_right_click` lines 156–157 use `Vector2` to compute `dist` for warp check: `Vector2(destination.x - player_ship.global_position.x, destination.z - player_ship.global_position.z).length()`. | Medium — violates project hard constraint. Should use `Vector3` with `y = 0` then `.length()`. |

### FormationController

| Spec | What the spec says | What the code does | Severity |
|---|---|---|---|
| `fleet_command.md` § 4.6 | Slot destination = player ship position + offset rotated by player ship's yaw. | Code computes `forward` and a `right` vector via `Vector3.UP.cross(forward)`. | **High (bug)** — `Vector3.UP.cross(forward)` produces the **left** vector, not right. This mirrors the formation horizontally: `wingman_port` appears on starboard and vice-versa. Fix: use `forward.cross(Vector3.UP)` or `player_ship.transform.basis.x`. |

---

## Opportunities for Improvement

### Code Quality
1. **AIController `_should_hold_fire` hardcodes stance enum value.**
   - Line 436: `return _stance_controller.get_effective_stance(ship_id) == 0`
   - Should be: `== StanceController.Stance.HOLD_FIRE` (or the local enum if synced). Using `0` is fragile if enum order changes.

2. **AIController `_cache_primary_muzzle_speed` reaches into private field.**
   - Line 524: `_primary_muzzle_speed = hp._weapon_component.muzzle_speed`
   - Accesses a field prefixed with underscore (`_weapon_component`). Should use a public getter like `hp.get_weapon_muzzle_speed()`.

3. **AIController `_find_hardpoints_recursive` allocates an array every call.**
   - The `result: Array` parameter is passed by reference, but the function is called once per ship at spawn. Low impact, but could be simplified with a class-level accumulator.

4. **TacticalInputHandler `_get_player_ship` queries ServiceLocator on every right-click.**
   - Could cache `_player_state` in `_ready` or store the active ship reference when `player_ship_changed` fires.

5. **GameCamera `_update_procedural_field` does redundant work every frame.**
   - Sets shader parameters that are static after load. Move to `_create_procedural_field` or call only on config reload.

### Error Handling
1. **AIController `profile` is never validated.**
   - If `profile` is empty (e.g., `ai_profiles.json` missing or malformed), `_idle_process` and other states will still run using hardcoded defaults. This is defensive, but `_load_profile` is not in this file — consider adding a guard: `if profile.is_empty(): push_warning(...)`.

2. **FormationController `instance_from_id` may return freed objects.**
   - Line 127: `var ship := instance_from_id(ship_id) as Node3D`
   - Checks `is_instance_valid(ship)` on the next line, which is good. However, if the ship was freed, its slot is silently skipped. Consider logging a warning so stale queue IDs are visible.

3. **GameCamera `_compute_desired_position` falls back to `global_position` when no follow target.**
   - Line 556: `return global_position`
   - If called before `_ready` or after `release()`, this is fine. But in galaxy map mode, `_follow_target` is null and the function is never called. No issue.

### Performance
1. **AIController `_physics_process` wraps the entire body in `PerformanceMonitor.begin/end`.**
   - This is spec-compliant. However, with many AI ships, the metric accumulates per-ship cost. The custom monitor `AllSpace/ai_ms` reads `AIController.state_updates` average. This is correct per spec.

2. **GameCamera spring math is frame-rate independent but not instrumented.**
   - As noted, no `Camera.update` metric. If the galaxy map's procedural field or star raycasts ever become heavy, there will be no F3 visibility.

### Architectural Smells
1. **AIController knows about `WarpDrive` directly.**
   - Line 376–378: `var warp: WarpDrive = get_parent().get_node_or_null("WarpDrive")`
   - This breaks the "no direct cross-system references" rule. The refactor spec explicitly shows this pattern, so it's a sanctioned deviation, but it couples AI to warp internals.

2. **TacticalInputHandler instantiates `WarpPlotMenu` directly.**
   - Line 232: `var menu := WarpPlotMenu.new()`
   - Hardcodes a UI class in gameplay logic. Could be a signal or factory instead.

---

## Missing Implementations

| Spec Reference | Missing Item | Impact |
|---|---|---|
| `camera_system.md` | `@export var camera_angle` and `@export var max_cursor_offset` | Camera lacks fixed-angle and cursor-lead behavior; does not meet camera spec success criteria. |
| `camera_system.md` | Cursor-offset follow logic in `_compute_desired_position` | Camera is fixed behind target; no visual lead toward mouse position. |
| `fleet_command.md` § 4.2 | `_filter_capable(selection, order_type)` | Orders dispatched to all selected ships regardless of capability. |
| `ai_patrol_behavior.md` § Transition Table | `TRANSITIONS: Dictionary` data-driven transitions | Adding new states requires manual `if` chain edits in every process function. |
| `ai_patrol_behavior.md` § Performance | `PerformanceMonitor.set_count("AIController.active_count", ...)` | Not set in reviewed files; spawner/scene manager must set it or the `AllSpace/ai_ships_active` custom monitor will read 0. |
| `fleet_command.md` § 6 | `FleetCommand.selection_size`, `FleetCommand.escort_queue_size`, `FleetCommand.orders_dispatched_per_sec` counters | Not implemented in reviewed files. |

---

## File Inventory

| File | Path | Status | Notes |
|---|---|---|---|
| `AIController.gd` | `gameplay/ai/AIController.gd` | **Implemented** | Absorbed NavigationController. Minor deviations from patrol spec (no TRANSITIONS dict, hardcoded transitions). |
| `GameCamera.gd` | `gameplay/camera/GameCamera.gd` | **Partial** | Missing `camera_angle` and `max_cursor_offset` exports. No cursor offset follow. Galaxy map mode is scope creep beyond spec. |
| `GameCamera.tscn` | `gameplay/camera/GameCamera.tscn` | **Implemented** | Correctly a sibling node, not child of ship. |
| `InputManager.gd` | `gameplay/fleet_command/InputManager.gd` | **Implemented** | Extended with `galaxy_map` mode handling beyond spec. |
| `TacticalInputHandler.gd` | `gameplay/fleet_command/TacticalInputHandler.gd` | **Partial** | Missing capability filtering (`_filter_capable`). Uses `Vector2` for world-space distance (hard-rule violation). |
| `SelectionState.gd` | `gameplay/fleet_command/SelectionState.gd` | **Implemented** | Clean, matches spec. |
| `EscortQueue.gd` | `gameplay/fleet_command/EscortQueue.gd` | **Implemented** | Clean, matches spec. |
| `FormationController.gd` | `gameplay/fleet_command/FormationController.gd` | **Implemented (buggy)** | Formation is horizontally mirrored due to incorrect right-vector cross product. |
| `StanceController.gd` | `gameplay/fleet_command/StanceController.gd` | **Implemented** | Clean, matches spec. |
| `NavigationController.gd` | *(was `gameplay/ai/`)* | **Deleted** | Correctly removed per refactor spec. No code references remain. |
| `ai_profiles.json` | `data/ai_profiles.json` | **Implemented** | Contains all required fields: `arrival_distance`, `brake_safety_margin`, thrust fractions, accuracy. |
| `formation.json` | `content/formations/v_wing/formation.json` | **Implemented** | Default formation with 4 slots. |

---

*End of review.*
