# Command Input
*Tier 2 — System Spec. Status: written 2026-11-24 (revision P1). Implemented in P2 (local
path), carried over the network in P5. Source: `docs/plan/revision_plan.md` §3.5.*

---

## 1. Overview

Player input never writes into a ship. The client turns input into one `ShipCommand` per
physics tick and sends it to the server. The server copies the latest command of each
owned ship into that ship's input fields before the physics step. `Ship.gd` does not change.

(The pre-P2 direct writes listed here in P1 are gone; R1b B-27.)

---

## 2. `ShipCommand`

`gameplay/net/ShipCommand.gd`, a `RefCounted` value object (not a `.tres`; it is runtime data).

| Field | Type | Meaning |
|---|---|---|
| `tick` | `int` | Client physics tick number when built |
| `thrust` | `float` | −1..1, forward / back (`Ship.input_forward`) |
| `strafe` | `float` | −1..1 (`Ship.input_strafe`) |
| `aim_point` | `Vector3` | World point on Y = 0 in the ship's instance (`Ship.input_aim_target`) |
| `fire_mask` | `int` | Bit per fire group (`Ship.input_fire[]`) |
| `pilot` | `bool` | The command was built in Pilot mode with input not locked: the player has direct control (N-20) |

**Neutral command:** thrust 0, strafe 0, fire 0, `pilot` false. (`warp_held` existed in P2 only; P3 replaced it with `request_warp`.) The aim point keeps the last
value, so the ship holds its heading instead of turning toward the world origin.

Wire size target: 16 bytes (quantized in P5: `tick` u32, `thrust`/`strafe` s8, `aim_point` 2 × f32 XZ, `fire_mask` u8, flags u8 with bit 0 = `pilot`).

---

## 3. Flow

1. `InputManager` (client) reads devices in pilot mode and builds one `ShipCommand` per
   physics tick. If input is locked (`cinematic_active_changed(true)`, the galaxy map mode,
   the system map open (`system_map_toggled(true)`, R1b B-11, user decision 2026-11-28), Tactical
   mode, or no controlled ship), it sends a neutral command (all zero, no fire).
2. `CommandSender` delivers it: a direct call in single player (P2–P4); from P5 it encodes
   the 16-byte wire form and sends it unreliable through the `Session` transport
   (`system-netcode.md §3.2`). The command names no ship: the server applies it to the
   sender's controlled ship (a client cannot drive a ship it does not control). Older ticks
   than the last received are dropped by the server. In P2–P4 the server half (store + apply)
   lived in `CommandSender`; from P5 it is in `Session`.
3. The server stores the latest command per controlled ship (keyed by `net_id`). Each physics
   tick, `Net.apply_commands` copies the fields into `Ship.input_*` before ships and AI run
   (`process_physics_priority`: `InputManager` −20 builds, `Session` −10 applies (P2–P4:
   `CommandSender`), ships and AI 0). The order of writes alone does **not** let the AI override
   the command (R1b, B-16): `Ship._physics_process` (the parent) applies its forces before its
   `AIPilot` / `AIController` children write their inputs, so AI inputs act one physics frame
   late and a copied command would replace them. Hence the rule below.
   **F4 fix (2026-11-27):** a command with `pilot` false is not copied while the ship has a
   tactical order (`AIController.has_tactical_order()`: move or attack) and is not forming up
   for a warp. Reason: the ship's own `_physics_process` (priority 0, parent) applies its forces
   before its `AIPilot` / `AIController` children write their inputs, so a copied neutral
   Tactical command replaced the order's inputs every frame and the player ship never moved
   under a tactical order in a running game (headless checks have no command stream).
4. If no command arrives for `command_timeout_ticks`, the server applies a neutral command.
5. AI keeps writing `Ship.input_*` directly on the server.
6. **Direct control cancels own orders (N-20, user decision 2026-11-24).** When the server
   applies a command with `pilot` true to a ship that has a pending tactical order (move or
   attack, or a dock goal: `AIController.has_tactical_order()`; mine orders have no receiver yet, so
   there is nothing to cancel, R1b B-27), it emits `request_tactical_stop([ship])` on that ship's instance bus
   once. Every command built in Pilot mode counts as direct control, so no tactical order of
   the player's own ship survives in Pilot mode. **Dock goals (D2, `system-docking.md` §11.3):** docking is
   always autopilot. A Pilot command with no thrust and no strafe is not copied while the ship has a dock goal
   (`Session._has_dock_goal(ship)`; aim and fire are not copied either) and does not cancel it. A Pilot command
   with thrust or strafe is copied and cancels the dock (N-20 as above). Orders issued in Tactical mode run there
   (Tactical commands have `pilot` false). This replaces the AI's old listen to the client
   `game_mode_changed` signal (a server system must not hear client mode).

---

## 4. Other Input

| Input | Path |
|---|---|
| Tactical orders | `request_tactical_*` signals (`G→I`), checked by `RequestRouter` (sender must own the ships) |
| Warp | `request_warp` (`system-warp_transition.md`) |
| Mode switch | One client mode owner (N-13): `PlayerState` (becomes the local player view in P5). It handles the Tab and galaxy-map keys, offers `request_mode()`, and is the only emitter of `game_mode_changed`. `InputManager`, `GameCamera` and `ModeSwitch` listen only |
| Camera (zoom, pan, map drag) | Client only. May read `Input`. Never touches the simulation |
| UI | Client only. May read `Input` |

Rule (`core_spec.md` rule 13): no gameplay script reads `Input`.

---

## 5. Data

`command_timeout_ticks` lives in `NetConfig` (`system-netcode.md §6`).

---

## 6. Performance Instrumentation

`Net.apply_commands` (server, once per tick). Building one command is too small to instrument.

---

## 7. Files

```
gameplay/net/ShipCommand.gd         new (P2)
gameplay/net/CommandSender.gd       new (P2; client half only from P5)
gameplay/net/Session.gd             server half from P5
gameplay/fleet_command/InputManager.gd   builds commands; no ship writes (P2)
gameplay/fleet_command/TacticalInputHandler.gd   no simulation writes; Input reads allowed (UI) (P2)
gameplay/camera/GameCamera.gd       camera-only Input reads (P2)
```

---

## 8. Success Criteria

- [x] P2: `PilotLoopTest` plays the same as before.
- [x] P2: no gameplay script reads `Input` or writes `Ship.input_*` except the command applier and AI.
  (The P2 exception for the `GameOrchestrator` warp cinematic is gone: deleted in P3.)
- [x] P2: one mode owner; `game_mode_changed` has one emitter.
- [x] P5: commands arrive over the network path; stale ticks are dropped; a silent client's ship coasts with neutral input
  (`test/NetLagTest.tscn`: input applied ≈ 200 ms after the key at 150 ms lag; silent 0.6 s → `input_forward` 0).
