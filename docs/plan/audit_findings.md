# Audit Findings — Revision Plan Pass

Date: 2026-11-24. Companion to `docs/plan/revision_plan.md`.

Method: headless `--check-only` on all 104 GDScript files (all clean before
and after edits), signal producer/consumer cross-check on `GameEventBus`,
metric producer/consumer cross-check, and a read of the systems the plan
touches. Code that the plan deletes (`ChunkStreamer`, `OriginShifter`,
`GameOrchestrator._execute_transition`) was not fixed — only noted.

No commits were made.

---

## Fixed

| # | File | What | Why |
|---|---|---|---|
| F-01 | `gameplay/weapons/DamageResolver.gd:41-46` | Damage multipliers now come from `data/damage_types/*.tres` through `ContentRegistry.get_damage_type()`. Missile archetypes map to `missile` (same rule as `ProjectileManager.cs`). | Code hardcoded its own values, which differed from the data and from `system-weapons_and_projectiles.md §11`. Example: ballistic was 0.6/1.2 in code, 0.4/1.5 in data and spec. Also broke the "no hardcoded values" rule. **Combat balance changes to match the spec.** Decided: keep the data-driven multipliers (user approved 2026-11-24). |
| F-02 | `gameplay/weapons/DamageResolver.gd:19` | Skip targets already queued for deletion. | Two impacts in the same frame on a dying ship emitted `ship_destroyed` twice (double explosion, double cleanup). |
| F-03 | `gameplay/entities/ShipFactory.gd:142` | Missing AI profile falls back to `AIProfile.new()`. | The warning said "using empty profile", but the next line read `profile_data.detection_range` on null and crashed. |
| F-04 | `gameplay/ai/AIController.gd` | `AIController.active_count` metric is now produced (static counter, `_ready` / `_exit_tree`, non-player only). | Canonical metric in `core_spec §7`. `GameBootstrap` and `PerformanceOverlay` read it, but nothing wrote it. |
| F-05 | `core/GameBootstrap.gd:47`, `ui/debug/PerformanceOverlay.gd:35` | Read `StarField.system_count` instead of `StarField.star_count`. | `StarField` writes `system_count`. The monitor always showed 0. Added the name to `core_spec §7`. |
| F-06 | `gameplay/world/GameOrchestrator.gd` | Removed empty `_setup_input()`, empty `_input()`, and unused `_in_galaxy_map`. | Dead code. The empty `_input()` ran on every input event. |
| F-07 | `.gitignore` | Ignore `.DS_Store` and `*.csproj.old*`. | Untracked noise in `git status`. |

---

## Needs Decision

Ordered by the phase they block. All items N-01 to N-17 were decided on 2026-11-24:
the user approved every recommendation. See `docs/decisions_log.md`.

### N-01 — Shield bleed-through formula (affects P1, combat balance)
**Problem:** `phase-damage_resolution.md` (linked from `system-weapons_and_projectiles.md §10`) says `remaining = raw - raw × vs_shields`. With ballistic
(`vs_shields` 0.4), 60 % of damage reaches the hull while shields are full.
The §11 table says for missiles "full hull damage only after shields are
stripped", which contradicts the formula.
**Options:**
A. Keep the formula. Ballistic "punches through" shields by design.
B. No bleed: `remaining = raw - absorbed / vs_shields`. Hull takes damage only after shields are gone.
**Recommendation:** B. It matches the spec prose and the older ship spec. Bleed can be a per-weapon stat later.
**Decided:** B — no bleed-through; hull takes damage only after shields are gone (`remaining = raw - absorbed / vs_shields`). Bleed may become a per-weapon stat later (user approved 2026-11-24).

### N-02 — Location size and boundary (affects P1, P3)
**Problem:** Systems today are about 250 km wide. A location needs a radius.
**Options:** A. 15–20 km radius, soft push-back at the edge. B. Larger radius with `OriginShifter` kept.
C. Hard wall. **Recommendation:** A. It stays inside float32 precision and needs no origin shifting.
**Decided:** A — 15–20 km location radius with soft push-back at the edge; no origin shifting (user approved 2026-11-24).
**Revised (user, 2026-11-24):** 100 km radius, no push-back. Past 100 km the camera holds on the edge; past 110 km the ship is lost (destroyed). No origin shifting.

### N-03 — Warp travel time between locations (affects P3)
**Options:** A. Fixed short tunnel (3–5 s). B. Time scales with system-map distance (5–30 s).
C. Instant fade. **Recommendation:** B, with a cap. It keeps distance meaningful and gives load time.
**Decided:** B — warp time scales with system-map distance (5–30 s), with a cap (user approved 2026-11-24).

### N-04 — Empty location retention (affects P3, P4)
**Options:** A. Sleep in memory for N minutes, then free. B. Free at once and regenerate.
C. Keep forever. **Recommendation:** A, with N in `world_config.tres`. Player-owned objects need save logic later.
**Decided:** A — empty locations sleep in memory for N minutes, then free; N lives in `world_config.tres` (user approved 2026-11-24).

### N-05 — Planets: orbit or static (affects P3)
**Problem:** Planets orbit today (`orbit_speed`). Locations have fixed system-map positions.
**Options:** A. Static positions. B. Orbit on the system map only; backdrop matches the time.
**Recommendation:** A for this revision. Less state to replicate.
**Decided:** A — static planet positions for this revision (user approved 2026-11-24).

### N-06 — Dead GameEventBus signals (affects P1 catalog rewrite)
**Problem:** 10 signals have no emitter and no listener: `beam_fired`, `projectile_spawned`,
`power_depleted`, `star_exclusion_entered`, `request_tactical_dock`, `dock_requested`,
`dock_complete`, `undock_requested`, `loadout_changed`, `system_transition_started`.
15 more are emitted but have no listener (for example `ai_state_changed`, `hull_critical`, `warp_interrupted`).
**Options:** A. Delete the 10 dead signals during the P1 bus split. B. Keep as planned API.
**Recommendation:** A for signals with no planned feature. Keep the docking group if docking is still planned.
**Decided:** A — delete the 10 dead signals during the bus split; keep the docking group (docking is still planned) (user approved 2026-11-24).

### N-07 — `ProjectileManager.active_count` has two writers (affects P4)
**Problem:** `ProjectileManager.cs:157` writes the dumb count. `GuidedProjectilePool.gd:63` writes the guided count
to the same name. The last writer wins.
**Options:** A. Two metrics (`dumb_active_count`, `guided_active_count`). B. One writer sums both.
**Recommendation:** A. Do it when the pools become per-instance in P4.
**Decided:** A — two metrics, `ProjectileManager.dumb_active_count` and `ProjectileManager.guided_active_count`, done in P4 (user approved 2026-11-24).

### N-08 — Player-ship signal before the ship is in the tree (affects P2)
**Problem:** `ShipFactory.gd:107` calls `set_active_ship()`, which emits `player_ship_changed`.
The ship is added to the tree later, deferred (`ShipFactory.gd:129`). Listeners get a node outside the tree.
**Options:** A. Emit after the deferred `add_child`. B. Listeners wait for `tree_entered`.
**Recommendation:** A. Folded into the P2 spawn rework.
**Decided:** A — emit `player_ship_changed` after the deferred `add_child`, in the P2 spawn rework (user approved 2026-11-24).

### N-09 — Exported builds may not find content (affects P0 check, P7)
**Problem:** `ContentRegistry.gd:52` uses `FileAccess.file_exists("...tres")` and a `DirAccess`
scan for `.tres` files. In an export with binary resource conversion, files become `.remap` entries,
so the scan can find nothing. **Not verified.**
**Options:** A. Test an export in P0, then use `ResourceLoader.exists()` and strip `.remap` in the scan.
B. Turn off binary conversion. **Recommendation:** A.
**Decided:** A — test an export in P0, then use `ResourceLoader.exists()` and strip `.remap` in the scan (user approved 2026-11-24).
**Done (P7, 2026-11-25):** the first export (macOS dedicated server) found the same fault in three more places:
`ShipFactory` (`parts.glb`, weapon models: imported files exist only as `.import` in an export, so ships
had no parts and no weapons) and `FormationController` (`formation.tres`). All use `ResourceLoader.exists()`;
`ContentRegistry` scans with `ResourceLoader.list_directory()` (editor names, `.remap` handled). The exported
server loads 2 ships, 8 weapons, … like the editor and its ships fire and kill AI (decisions_log P7).

### N-10 — Power and shield signals every frame (affects P5, R2)
**Problem:** `Ship._update_power_regen()` emits `ship_power_changed` every physics frame for every ship
that is not full. At 250 ships this is about 15 000 emits per second. Over the network it must not be per-frame.
**Options:** A. UI polls the local ship. B. Emit only on change > threshold. C. Put values in the snapshot only.
**Recommendation:** C for remote ships, A for the HUD.
**Decided:** C for remote ships (values in the snapshot only), A for the HUD (polls the local ship) (user approved 2026-11-24).

### N-11 — Hardcoded thresholds (affects P2)
`Ship.gd:245` hull-critical 0.25. `GuidedProjectilePool.gd:124` fallback 1000.0.
`GameOrchestrator` default literals (2800.0, 500.0, 5000.0). Spec says all tunables go in `.tres`.
**Recommendation:** Move to `GameplayBalance` / ship stats during P2. Not fixed now, because the new field location is a choice.
**Decided:** move the literals to `GameplayBalance` / ship stats during P2 (user approved 2026-11-24).
**Done (P3 session, 2026-11-24):** `GameplayBalance.hull_critical_fraction` (0.25; `hull_critical` now emits once per crossing, as the bus spec says) and `GameplayBalance.missile_fallback_lead_distance` (1000). The `GameOrchestrator` literals belong to the spawn and warp-cinematic code that P3 deletes; the replacement values live in `LocationsConfig` / `WarpConfig`.

### N-12 — Warp cinematic momentum cancel does not work (deleted in P3)
`GameOrchestrator.gd:350` multiplies angular velocity by `inertia`. With automatic inertia this property
is zero, so angular momentum is never cancelled. The function also teleports with `global_position`.
**Recommendation:** No fix. The plan replaces this flow.
**Decided:** no fix; the P3 warp flow replaces this code (user approved 2026-11-24).

### N-13 — Game mode has three owners (affects P2)
`InputManager._current_mode`, `GameCamera`, and `ModeSwitch` each track the mode and react to
`game_mode_changed`. `GameCamera._close_galaxy_map()` emits a mode change but does not run the exit sequence.
**Recommendation:** One mode owner on the client. Others listen only.
**Decided:** one mode owner on the client; other systems listen only (P2) (user approved 2026-11-24).

### N-14 — One global escort queue and stance table (affects P5)
`StanceController` and `EscortQueue` assume one player. `StanceController._stances` is cleaned only on
`ship_destroyed`, so ships freed by a warp leak entries.
**Recommendation:** Per-player fleet data in `PlayerRecord` (plan §3.3).
**Decided:** per-player fleet data in `PlayerRecord` (P5) (user approved 2026-11-24).
**Done (P5, 2026-11-24):** `EscortQueue`, `StanceController`, `FormationController` are children of each `PlayerRecord`; stances are erased on `ship_destroyed` and survive warp (keyed by `net_id`, re-pushed on `ship_spawned`).

### N-15 — Per-ship instrumentation (affects P7)
`AIController` and `Ship` call `begin()/end()` inside each node's `_physics_process`. With 250 ships that
is 500+ calls per tick, against the "never instrument inner loops" rule.
**Options:** A. Keep (simple). B. Batch AI updates in one manager and instrument once.
**Recommendation:** B, together with AI staggering (risk R3).
**Decided:** B — batch AI updates in one manager and instrument once, together with AI staggering (R3) (user approved 2026-11-24).
**Deferred (P7, 2026-11-25, with numbers):** at 250 AI ships + 1000 entities the per-frame sums are AI
0.8–1.2 ms, ship thrust 0.5–0.6 ms, weapons 0.5–0.7 ms, of a 5–7 ms server frame (budget 16.7 ms). The
cost was the AI detection `Area3D` mask (Jolt step 11–14 ms, fixed by a player-ship layer). Batching and
staggering are not needed for D8; the per-frame sums come from `PerformanceMonitor.get_total_ms`.

### N-16 — Tactical orders are broadcast to every AI (affects P5)
Every `AIController` connects `request_tactical_move` and filters by id. Cost is O(ships) per order.
Acceptable at 250 ships. In multiplayer, the server must also check that the sender owns the ships.
**Recommendation:** Route orders by `net_id` through `EntityRegistry` in P5.
**Decided:** route orders by `net_id` through `EntityRegistry` in P5, with a sender ownership check (user approved 2026-11-24).
**Done (P5, 2026-11-24):** `RequestRouter` checks ownership and emits each order only on the buses whose registry holds the ships. Inside one instance every `AIController` still filters by id (O(ships) per order); acceptable until P7 measures it.
**P7:** the stress run emits one attack order per target for up to 250 ships every 2 s with no visible
frame cost; no change.

### N-17 — Stray files (affects P0)
`All Space.csproj.old.1` (Godot SDK backup) and `assets/blender/axum-light-craft_backup_pre_rules.blend`
(untracked). `*.blend1` is in `.gitignore` but `axum-light-craft.blend1` is tracked.
**Recommendation:** Delete the csproj backup. User decides on the `.blend` files.
**Decided:** delete `All Space.csproj.old.1`; the user decides on the `.blend` files (user approved 2026-11-24).

---

## Found during P3 (2026-11-24)

### N-18 — `Parameter "uniform_set" is null` spam (fixed)
**Symptom:** ~45 errors/s from `rendering_device.cpp draw_list_bind_uniform_set` once combat starts
(ShipFactoryTest, PilotLoopTest; Main had no combat, so it stayed clean).
**Root cause:** `ParticleAtomNode._apply_particle_params()` replaced the node's `process_material` with
`pm.duplicate()` on every `play()` (every muzzle flash / impact). Swapping a `GPUParticles3D` process
material every spawn left the GPU particle uniform set null for the next draws. Bisect evidence: with
`play()` disabled → 0 errors; with only the colour override skipped → errors; with only the params step
skipped → 0 errors over 25 s.
**Fix:** each pooled node builds its own process-material copy once in `configure()` and edits it in place
per spawn (`_reset_process_material()` restores the fields the params touch from the authored source).
The per-spawn `GradientTexture1D` (colour ramp) and `CurveTexture` (end size) are also reused and edited in
place instead of recreated. Verified: ShipFactoryTest 45 s and PilotLoopTest 45 s with combat, 0 errors.

### N-19 — Hardpoint fire arcs are overwritten (fixed in P4 session)
`ShipFactory._configure_hardpoints()` sets `fire_arc_degrees` by hardpoint type before the component is in
the tree; `HardpointComponent._ready()` then resets it to `GameplayBalance.default_fire_arc_degrees` (5°).
Every turret / gimbal therefore has a 5° arc. Needs a decision on which value wins (likely: `_ready` keeps
an already-set value).
**Fix:** `_ready` keeps a value above 0 (the factory's per-type arc) and uses the balance default only when
none was set. The ShipFactory value wins.

### N-20 — Player ship ignores tactical move orders in Pilot mode (noted)
`request_tactical_move` for the player's own net_id does not move it while Pilot mode is active (seen in
the P3 boundary test, which pushes the ship instead). Probably by design (pilot input owns the ship);
confirm against `system-fleet_command.md`.
**Decided (user, 2026-11-24):** direct control in Pilot mode always cancels the player ship's own pending orders.
**Done:** the server applies it when it applies a Pilot-mode command (`system-command_input.md §3` step 6); verified in
`test/NetLagTest.tscn` (order active in Tactical, cancelled after returning to Pilot, log line `[Session] N-20 ...`).
