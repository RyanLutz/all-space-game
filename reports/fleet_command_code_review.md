# Fleet Command / Tactical Mode — Code Review Report

**Scope:** `gameplay/fleet_command/` — `InputManager.gd`, `SelectionState.gd`, `TacticalInputHandler.gd`, `EscortQueue.gd`, `StanceController.gd`, `FormationController.gd`

**Review Date:** 2026-05-23
**Reviewer:** opencode-go/kimi-k2.6

---

## Summary Table

| File | ECS Remnants | Godot Compliance | Arch Violations | Editor Friendly | Severity |
|------|-------------|------------------|-----------------|-----------------|----------|
| `InputManager.gd` | N/A | ✅ | ⚠️ Direct AIController call | N/A | **HIGH** |
| `SelectionState.gd` | ❌ Instance IDs | ✅ | Clean | N/A | **HIGH** |
| `TacticalInputHandler.gd` | ❌ Instance IDs | ✅ Mostly | ❌ `Vector2` world-space + direct WarpDrive ref | ⚠️ Hardcoded threshold | **CRITICAL** |
| `EscortQueue.gd` | ❌ Instance IDs | ✅ | ⚠️ Hardcoded stance enum | ❌ Enum in code | **HIGH** |
| `StanceController.gd` | ❌ Instance IDs | ✅ | ⚠️ Hardcoded stance enum | ❌ Enum in code | **HIGH** |
| `FormationController.gd` | ⚠️ `instance_from_id()` | ✅ | ⚠️ Hardcoded tick interval + direct EscortQueue ref | ✅ Formation JSON | **MEDIUM** |

---

## Detailed Per-File Findings

### `InputManager.gd`

| Line(s) | Issue | Severity | Recommendation |
|---------|-------|----------|----------------|
| 14–15 | `_player_ship: Node`, `_camera` missing type hints | LOW | Use `RigidBody3D` / `Camera3D` type hints |
| 62–65 | **Direct cross-system reference:** reaches into ship scene tree to get `AIController` node and calls `cancel_flight_override()` directly | **HIGH** | Emit a `GameEventBus` signal (e.g., `request_pilot_control`) so AIController can listen and self-cancel |
| 54–59, 81–86, 139–145 | Directly mutates `_player_ship.input_forward`, `input_strafe`, `input_fire` | *Acceptable* | This follows the Unified Ship Input Interface pattern per spec; ship owns the input contract |
| 37–38 | `set_camera(camera)` setter takes untyped param | LOW | Add `camera: Camera3D` type hint |

**Verdict:** Uses `Input` singleton and `InputMap` actions correctly (`toggle_mode`, `toggle_galaxy_map`). `is_instance_valid()` guards on `_player_ship` are present and correct. No 2D physics nodes, no `Vector2` world-space usage.

---

### `SelectionState.gd`

| Line(s) | Issue | Severity | Recommendation |
|---------|-------|----------|----------------|
| 7 | **`_selected_ids: Array[int]`** — manual instance-ID tracking instead of `Array[Node3D]` references | **HIGH** | Store `Array[Node3D]` (or `Array[Node]`). Prune with `is_instance_valid()` on `ship_destroyed`. Godot groups + node references are the native pattern |
| 22, 25, 30, 34, 42 | All public API surface uses `int` (instance ID) instead of `Node` | **HIGH** | Refactor to `select_single(ship: Node3D)`, `toggle(ship: Node3D)`, etc. |
| 63 | `ship.get_instance_id()` in `_on_ship_destroyed` is unnecessary if holding node refs | LOW | With node refs, simply compare the destroyed node directly |

**Verdict:** Clean signal-based communication via `GameEventBus`. Correctly clears selection on mode change and prunes destroyed ships. The ECS-style ID tracking is the only significant issue.

---

### `TacticalInputHandler.gd`

| Line(s) | Issue | Severity | Recommendation |
|---------|-------|----------|----------------|
| 11 | `var _drag_threshold: float = 8.0` — hardcoded pixel threshold | MEDIUM | Move to `ui_config.json` or a `TacticalSettings.tres` Resource |
| 91–106 | `_on_drag_select` uses `Array[int]` for selected ship IDs | **HIGH** | Use `Array[Node3D]`; populate from `get_nodes_in_group("player_fleet")` directly |
| 129–141 | Right-click dispatch uses `node.get_instance_id()` for orders | **HIGH** | Pass `Node` references through signals where possible, or at least use node paths. `request_tactical_attack` signal currently takes `target_id: int`; consider `target: Node` |
| 143–144 | `_ray_plane_intersect(..., 0.0)` — Y=0 enforced correctly | ✅ | — |
| 147–153 | **Direct cross-system reference:** `player_ship.get_node_or_null("WarpDrive") as WarpDrive` reads `warp_drive.min_distance` | **CRITICAL** | Fleet Command must not reach into ship internals. Warp parameters should be exposed via `GameEventBus` (e.g., `warp_capability_requested`) or queried through a data service |
| 149 | `var warp_min_dist := 5000.0` — hardcoded magic number | MEDIUM | Load from `WarpDrive` config JSON or ship data |
| 155–157 | **`Vector2` used for world-space distance calculation:** `Vector2(destination.x - ..., destination.z - ...).length()` | **CRITICAL** | Use `Vector3(destination.x - player_ship.global_position.x, 0.0, destination.z - player_ship.global_position.z).length()` or `Vector3(...).distance_to(...)` with Y=0 |
| 232–236 | `WarpPlotMenu.new()` instantiated directly; anonymous lambda connected to `popup_hide` | LOW | Hardcodes UI class. Use a factory or signal-driven spawn. Lambda closure over `menu` is safe because owner is queued free, but consider explicit `Callable` with `bind()` for clarity |
| 27–28 | `set_selection_state(state: SelectionState)` — direct reference to sibling fleet component | *Acceptable* | Within same system boundary; however, adding `is_instance_valid(_selection_state)` guard before use would improve safety |

**Verdict:** Uses `Camera3D`, `PhysicsRayQueryParameters3D`, and `get_nodes_in_group("player_fleet")` correctly. Drag-box selection logic is sound. PerformanceMonitor `begin/end` pairs are balanced on all return paths. The `Vector2` world-space usage and direct `WarpDrive` access are the two most severe violations.

---

### `EscortQueue.gd`

| Line(s) | Issue | Severity | Recommendation |
|---------|-------|----------|----------------|
| 10 | `enum Stance { HOLD_FIRE, DEFENSIVE, AGGRESSIVE }` — hardcoded enum | **HIGH** | Move stance definitions to `data/stance_definitions.json` or a `StanceSet.tres` Resource. Load at startup |
| 13–15 | Instance-ID tracking (`Array[int]`, `Dictionary` with int keys) | **HIGH** | Use `Array[Node3D]` and `Dictionary[Node3D, bool]` |
| 82 | Magic number `-1` for "clear stance" | MEDIUM | Define `const STANCE_CLEAR := -1` or use an enum value |
| 97 | Hardcoded `Stance.DEFENSIVE` emitted as default | MEDIUM | Read default from stance config Resource |
| 112, 118 | Order signal handlers take `ship_ids: Array` (untyped) — actually receives `Array[int]` from `GameEventBus` | LOW | If keeping IDs, type as `Array[int]` for safety |

**Verdict:** Excellent signal hygiene — all external communication goes through `GameEventBus`. Cleanup on `ship_destroyed` is correct. The hardcoded stance enum is duplicated in `StanceController.gd`, creating a maintenance liability.

---

### `StanceController.gd`

| Line(s) | Issue | Severity | Recommendation |
|---------|-------|----------|----------------|
| 11 | `enum Stance { HOLD_FIRE, DEFENSIVE, AGGRESSIVE }` — **duplicated** hardcoded enum (same as `EscortQueue.gd`) | **HIGH** | Centralize in a single Resource/JSON so `EscortQueue`, `StanceController`, and AI all read the same source |
| 13 | `const DEFAULT_STANCE := Stance.DEFENSIVE` — hardcoded default | MEDIUM | Load from config |
| 16, 19–20 | Instance-ID tracking (`Dictionary` with int keys, `Array[int]`) | **HIGH** | Use `Node3D` references |
| 49 | `get_effective_stance(ship_id: int) -> int` — public API uses instance ID | **HIGH** | Accept `Node3D` parameter |
| 107–109 | `_on_ship_destroyed` only erases from `_stances`; does not touch `_escort_ship_ids` | *Acceptable* | `_escort_ship_ids` is maintained via `escort_queue_changed` signal, so no leak here |

**Verdict:** Defensive fan-out logic (lines 77–102) is well-isolated and uses `GameEventBus` exclusively. PerformanceMonitor instrumentation is present. The duplicated stance enum and ID-based tracking are the main issues.

---

### `FormationController.gd`

| Line(s) | Issue | Severity | Recommendation |
|---------|-------|----------|----------------|
| 19 | `const TICK_INTERVAL: float = 0.25` — hardcoded timer interval | MEDIUM | Move to `data/fleet_command_config.json` or formation JSON |
| 25 | `var _escort_queue: EscortQueue` — direct reference to sibling fleet component | *Acceptable* | Within same system; however, no `is_instance_valid()` guard before using it in `_formation_tick()` |
| 58–80 | Formation loaded from JSON — correct data-driven approach | ✅ | — |
| 99–101 | `_player_state.get_active_ship() as Node3D` — accesses player ship via ServiceLocator | ✅ | Follows service registry pattern |
| 104 | `_escort_queue.get_queue()` returns `Array[int]` | **HIGH** | Propagates ECS-style ID tracking. Should receive node references or signal-based slot data |
| 127–129 | `instance_from_id(ship_id) as Node3D` — **resolves node from integer ID, bypassing scene tree** | **HIGH** | This is functionally equivalent to caching stale pointers. Use `get_tree().get_nodes_in_group("player_fleet")` filtered by queue membership, or hold `Node3D` refs directly |
| 109–113 | Player yaw computed from `-transform.basis.z` with Y flattened | ✅ | Correct 3D heading extraction |
| 116–117 | `right := Vector3.UP.cross(forward).normalized()` — orthonormal basis construction | ✅ | Correct |
| 132–133 | Slot offset loaded from JSON; Y forced to `0.0` | ✅ | Data-driven + Y=0 enforced |
| 137–139 | `destination.y = 0.0` — Y=0 enforced on output | ✅ | — |
| 141 | Emits `request_formation_destination` via `GameEventBus` | ✅ | No direct ship manipulation |

**Verdict:** Good separation of concerns — does not manipulate ships directly. Formation data is properly externalized. `instance_from_id()` is the most dangerous pattern here; it can return null, freed objects, or wrong nodes if IDs wrap.

---

## Cross-Cutting Issues

### 1. ECS-Style Instance ID Tracking (Severity: **HIGH**)
**Files:** `SelectionState.gd`, `EscortQueue.gd`, `StanceController.gd`, `TacticalInputHandler.gd`, `FormationController.gd`

All fleet command systems track ships by `get_instance_id()` (`int`) instead of `Node3D` references. Godot's native model favors node references with `is_instance_valid()` guards. Integer IDs:
- Bypass the scene tree
- Require `instance_from_id()` resolution (fragile)
- Obscure type safety (`Array[int]` vs `Array[Node3D]`)
- Make debugging harder (IDs are not human-readable in logs)

**Recommendation:** Refactor the entire fleet command layer to use `Array[Node3D]` and `Dictionary[Node3D, ...]`. Prune destroyed nodes via `ship_destroyed` signal. If `GameEventBus` signals must remain ID-based for remote consumers, translate at the system boundary.

---

### 2. Hardcoded Stance Enum (Severity: **HIGH**)
**Files:** `EscortQueue.gd:10`, `StanceController.gd:11`

The `Stance` enum is defined identically in two files. Adding a new stance requires editing multiple source files, violating the "no hardcoded tunable values" rule.

**Recommendation:** Create `data/stance_definitions.json`:
```json
{
  "stances": [
    { "id": "hold_fire", "display_name": "Hold Fire" },
    { "id": "defensive", "display_name": "Defensive" },
    { "id": "aggressive", "display_name": "Aggressive" }
  ],
  "default": "defensive"
}
```
Load at startup into a shared `StanceRegistry` resource or dictionary. Replace enum usage with string IDs or a loaded enum.

---

### 3. `Vector2` for World-Space (Severity: **CRITICAL**)
**File:** `TacticalInputHandler.gd:155–157`

```gdscript
var dist := Vector2(destination.x - player_ship.global_position.x,
                destination.z - player_ship.global_position.z).length()
```

This is an explicit violation of the hard constraint: *"Never use Vector2 for world-space positions or velocities."*

**Recommendation:**
```gdscript
var dist := Vector3(destination.x - player_ship.global_position.x,
                    0.0,
                    destination.z - player_ship.global_position.z).length()
```

---

### 4. Direct Cross-System References (Severity: **CRITICAL**)
**Files:** `TacticalInputHandler.gd:151–153` (WarpDrive), `InputManager.gd:62–65` (AIController)

Fleet Command reaches into the ship scene tree to access `WarpDrive` and `AIController` nodes directly. The architecture rule is clear: *"Cross-system calls go through GameEventBus only — no direct references between systems."*

**Recommendations:**
- **WarpDrive:** Expose `min_distance` and `max_distance` through a query signal or data service. Fleet Command should not know that `WarpDrive` is a child node.
- **AIController:** Replace `ai.cancel_flight_override()` with a `GameEventBus` signal such as `request_pilot_control_takeover.emit(ship)` or `request_ai_override_cancel.emit(ship)`.

---

### 5. Hardcoded Tunables (Severity: MEDIUM)
**Files & Values:**
- `TacticalInputHandler.gd:11` — `_drag_threshold = 8.0` pixels
- `FormationController.gd:19` — `TICK_INTERVAL = 0.25` seconds
- `TacticalInputHandler.gd:149` — `warp_min_dist = 5000.0` units

**Recommendation:** Extract to `data/fleet_command_config.json` or `.tres` Resources:
```json
{
  "tactical_input": {
    "drag_threshold_px": 8.0,
    "warp_min_distance": 5000.0
  },
  "formation": {
    "tick_interval_sec": 0.25
  }
}
```

---

### 6. `instance_from_id()` Node Resolution (Severity: **HIGH**)
**File:** `FormationController.gd:127–129`

```gdscript
var ship := instance_from_id(ship_id) as Node3D
```

`instance_from_id()` is not a robust scene-tree pattern. It can return:
- `null` if the object was freed
- An unrelated object if the instance ID has been recycled
- A valid but wrong-typed node

**Recommendation:** Store `Node3D` references directly in the escort queue, or iterate `get_tree().get_nodes_in_group("player_fleet")` and match by reference identity.

---

### 7. Missing `is_instance_valid()` on Cached System References (Severity: LOW)
**Files:** `TacticalInputHandler.gd` (`_selection_state`), `FormationController.gd` (`_escort_queue`)

Setters cache sibling nodes but neither file validates them before use.

**Recommendation:** Add `if _escort_queue == null or not is_instance_valid(_escort_queue): return` at the top of `_formation_tick()`.

---

### 8. Magic Number `-1` for Stance Clear (Severity: MEDIUM)
**File:** `EscortQueue.gd:82`

```gdscript
_event_bus.request_tactical_set_stance.emit(ship_id, -1)  # -1 = clear
```

**Recommendation:** Define a named constant: `const STANCE_CLEAR := -1`

---

## Recommendations Summary (Priority Order)

1. **CRITICAL — Fix `Vector2` world-space usage** (`TacticalInputHandler.gd:155–157`) and **eliminate direct node tree access** to `WarpDrive` and `AIController`.
2. **HIGH — Replace instance-ID tracking with `Node3D` references** across all six files. This is the largest refactor but removes the ECS remnant pattern entirely.
3. **HIGH — Centralize stance definitions** in JSON/Resource to eliminate duplicated enum and hardcoded default.
4. **MEDIUM — Extract tunable values** (drag threshold, tick interval, warp min distance) to JSON config.
5. **MEDIUM — Replace `instance_from_id()`** in `FormationController` with direct node references or group iteration.
6. **LOW — Add type hints** to untyped variables (`_camera`, `_player_ship`, setter parameters).
7. **LOW — Add `is_instance_valid()` guards** on `_escort_queue` and `_selection_state` before dereferencing.

---

*End of Report*
