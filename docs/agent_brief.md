# Deep March — Agent Brief
*Read this first. Every session. Every agent.*

---

## What This Project Is

A top-down 3D space combat game built in Godot 4.7 / GDScript (C# for ProjectileManager
only). Ships, projectiles, and debris are full 3D physics objects
constrained to the XZ plane (Y = 0). The camera is top-down perspective. There is no
2D physics layer anywhere.

Full design intent: `docs/spec/core_spec.md`

---

## Tech Stack

| Concern | Choice |
|---|---|
| Engine | Godot 4.7 |
| Primary language | GDScript |
| Performance-critical | C# — ProjectileManager only |
| Physics | Jolt (Godot 4.7 default) — `RigidBody3D` |
| Play plane | XZ (Y = 0) — all ships, projectiles, gameplay |
| Camera | `Camera3D`, perspective, top-down |
| Data / tuning | `.tres` Resource files under `/content/` and `/data/` (JSON only with stated justification — see `core_spec.md` §4) |
| Cross-system comms | Signals only: `GameEventBus` (global) and `LocationEventBus` (per instance) |
| Services | Autoloads (`project.godot`); per-instance services under each `LocationInstance` |

---

## Hard Constraints

Non-negotiable rules for every system, every session:

- No 2D nodes (`Node2D`, `CharacterBody2D`, `RigidBody2D`, `Area2D`, `Camera2D`, etc.) — banned entirely
- No `Vector2` / `Vector2i` for world-space or grid values — banned. `Vector2` OK only for screen-space UI coordinates (chunk-grid exception removed 2026-11-24)
- Y = 0 always — every entity position and velocity. Enforce explicitly after every physics update
- No hardcoded values — all tunables in `.tres` Resource files under `/content/` or `/data/` (JSON only with stated justification per `core_spec.md` §4)
- Cross-system comms via event-bus signals only — `GameEventBus` (global) or the instance's `LocationEventBus` per the scope table (`core_spec.md` §5.1). No direct cross-system calls or `get_node()` across boundaries
- Server authority, no gameplay `Input` reads, instance isolation — `core_spec.md` §3 rules 12–14 (rolled out in revision phases P2–P5)
- `Ship.gd` never writes velocity/position for motion — forces to Jolt only; only exception: zero `position.y` backstop
- C# only for `ProjectileManager` — everything else is GDScript
- `PerformanceMonitor` `begin()`/`end()` required on every system that does significant work

---

## Build Status

Update this table at the end of every session.

| Step | System | Status |
|---|---|---|
| 1 | PerformanceMonitor | Implemented |
| 2 | GameEventBus + GameBootstrap (no ServiceLocator; autoloads instead) | Implemented |
| 3 | ContentRegistry | Implemented |
| 4 | SpaceBody + Ship (physics only, no weapons) | Implemented |
| 5 | ~~NavigationController~~ | Dissolved — folded into AIController (see step 11) |
| 6 | ProjectileManager (C#, dumb pool) | Implemented |
| 7 | WeaponComponent + HardpointComponent | Implemented |
| 8 | GuidedProjectilePool | Implemented |
| 9 | ShipFactory + ship assembly (GLB parts + `-colonly` → RigidBody3D collision) | Implemented |
| 10 | GameCamera — Pilot mode | Implemented |
| 11 | AIController (flight + state machine, post-refactor) | Implemented |
| 12 | Test scene: player vs AI, full Pilot mode loop | Implemented |
| 13 | Tactical mode camera + input layer | Implemented |
| 14 | Fleet Command — selection, orders, stance, escort queue | Implemented |
| 15 | ~~ChunkStreamer~~ (deleted P3) + Asteroid + Debris | Asteroid + Debris implemented; ChunkStreamer replaced by location spawn tables |
| 16 | GameEventBus signal audit | Implemented |
| 17 | Effects System (atoms + compositor; supersedes Combat VFX — EffectsService, atom/composite Resources, generated content, VFXManager retired) | Implemented — needs in-editor visual verification |
| 18 | UI Foundation (UITokens, StatBar, SegBar, HeatBar, WeaponSlot, RosterRow, ModeSwitch) | Implemented; general tokens and shared styles mirror the Figma design system (2026-12-04, https://www.figma.com/design/CdR82mRLW4ISNrFBiZQ3FS) |
| 19 | Pilot HUD (PilotHUD, Radar — five panels, hit flash, event subscriptions) | Implemented |
| 20–24 | Star System phases 1–5 (StarRegistry) | Superseded — code deleted (`core/stars/`); spec in `docs/spec/.archive/` |
| 25 | StarField S1–S4 complete: galaxy catalog, galactic map UI, galaxy sky shader, nebula map zoom wiring. All four PerformanceMonitor metrics in overlay. | Implemented |
| 26 | SolarSystem A–D | Superseded — `SolarSystem` / `OriginShifter` deleted in P3; `SolarSystemGenerator` and the backdrop remain |
| 27 | Main Scene Integration — `Main.tscn`, `GameOrchestrator.gd`, hand-authored `sol_start` system (its warp transitions replaced in P3) | Implemented |
| 28 | Performance: removed superseded `StarRegistry` autoload, fixed `star_point.gdshader` `INSTANCE_CUSTOM` → `INSTANCE_CUSTOM_DATA`. | Implemented |
| — | Galaxy Map — pilot↔map transition rework (`feature_spec-pilot_galaxy_transition.md`): world-pinned pilot offset + per-system tilt, container state machine (PILOT_LOCK/TRANSITION/MAP_FREE), delta-ride ascent + sun↔star crossfade, fixed top-down map camera with player-driven container drag/rotate/zoom + momentum. Focus-orbit nav removed; selection/warp deferred. | Implemented — needs in-editor visual verification |
| — | Scene camera (celestial SubViewport, Layer 2 backdrop) + star rework (corona haze + proximity wall of fire, SDF removed) | Implemented — needs in-editor visual verification (backdrop blend_mix fix applied 2026-06-02) |
| — | Star VFX enhancement (layered animated corona, domain-warped fire wall + white-hot core, proximity-gated ember GPUParticles3D) | Implemented — needs in-editor visual verification |

### Revision: Instanced Locations + Integrated Server (`docs/plan/revision_plan.md`)

| Phase | Scope | Status |
|---|---|---|
| P0 | Housekeeping and upgrade (net10.0, addons, stray files) | Implemented — godot_ai addon update and N-09 export check left for the user (see decisions_log 2026-11-24) |
| P1 | Specs (bus scoping, locations, warp, netcode, instance isolation, command input) | Implemented — specs approved by user |
| P2 | Simulation / presentation split (ShipCommand path, PlayerState mode owner, net_id + EntityRegistry, N-01, N-08, light-culler fix) | Implemented — N-11 done in the P3 session |
| P3 | Locations (single player): LocationDefinition, generator output, LocationManager/Instance/Boundary, system map, in-system warp + interstellar jump, escort warp, 100 km boundary (camera hold, loss at 110 km), budget counters, instance sleep/free; chunk/origin-shift/SolarSystem code deleted. Also N-11 and N-18 (uniform_set spam) fixed | Implemented — exit run in test/LocationWarpTest.tscn; see decisions_log 2026-11-24 P3 |
| P4 | Instance isolation: own World3D per instance (SubViewport), LocationEventBus + request routing, InstanceRelay mirror, per-instance ProjectileManager / GuidedProjectilePool / DamageResolver (autoloads removed), lifecycle sleep = process off + space inactive, lost-radius projectile despawn, N-06/N-07; also N-19 | Implemented — exit run in test/InstanceIsolationTest.tscn; see decisions_log 2026-11-24 P4 |
| P5 | Integrated server: `Session` autoload (OfflineMultiplayerPeer, transport with artificial lag/jitter/loss), `PlayerRecord` per peer with per-player fleet layer, `CommandSender` client half + server half in Session, `RequestRouter` ownership check, `SnapshotServer` / `SnapshotClient` (quantized snapshots, event stream → `InstanceRelay`), HUD polls (N-10); also user decisions: map view switch, N-20, authored-location seed check | Implemented — exit run in test/NetLagTest.tscn; see decisions_log 2026-11-24 P5 |
| P6 | Hosted sessions: ENet host/join by IP (session panel F2, `-- --host` / `--join`), rpc transport with trust rule, replica instance + spawn/despawn, snapshot-driven replicas, fire events, owner_peer ownership, peer join/leave with grace, host simulates every occupied location (Option A) | Implemented — exit run in test/HostedSessionTest.tscn (host in editor + client bot process, also at 150 ms lag); see decisions_log 2026-11-25 P6 |
| P7 | Budget validation and dedicated server: StressTest (250 AI ships + 1000 entities), D8 confirmed (release server 4.2–5.5 ms per physics frame, ≈ 180 kB/s per client), AI detection layer fix, snapshot MTU parts, held replicas, `-- --server` dedicated mode + `--scene`, macOS dedicated-server export preset, N-09 fixed (ContentRegistry, ShipFactory, FormationController) | Implemented — exit run: exported server + 4 client bots (test/HostedSessionTest.tscn); see decisions_log 2026-11-25 P7 |

### Pre-merge polish (`docs/plan/pre_merge_polish.md`)

| Phase | Scope | Status |
|---|---|---|
| Q0 | `independent` faction (player, escorts, Station 1), new game at `sol_start/station_1` (`start_location_id`), `LocationDefinition.faction`, guided missile mask + weapon_id fix, StarSystemTest deleted, addons out of the server export, edge scroll only inside a focused window | Implemented — checks: test/GuidedHitCheck.tscn PASS, LocationSeedCheck PASS, exported server 0 errors + client join; see decisions_log 2026-11-26 Q0 |
| Q1 | Location kinds as data: `LocationKind` resource (`content/location_kinds/<id>/kind.tres`: order, placement strategy + parameters, id/name formats, count, chance, spawn tables, background layer schema, lighting override), 5 kinds migrated, generator iterates kinds (strategies near_star / at_planet / at_station / along_belt / random), kind fields removed from `LocationsConfig` | Implemented — checks: test/LocationKindCheck.tscn PASS (334 locations in 21 systems identical to pre-Q1, throwaway random kind), LocationSeedCheck PASS; see decisions_log 2026-11-26 Q1 |
| Q2 | Backgrounds and star light: `LocationBackdrop` per instance (one DirectionalLight per star, yaw to the star, 35° elevation clamp with kind override, inverse-square falloff with 0.25 floor, star-type colour), kind `background_layers` strategies nebula (per system) / star_body (inside first planet orbit) / planet (anchor planet) / asteroid_field (parallax, belt); `Star.gd` + fire wall deleted; celestial pass now renders the shown world (bug since P4) | Implemented — checks: test/BackdropCheck.tscn PASS (437 locations, 31 systems, 69 binary-star locations), LocationKindCheck PASS (golden regenerated: backdrop.planet), LocationSeedCheck PASS, live: station, planet orbit, belt, arrival; see decisions_log 2026-11-26 Q2 |
| Q3 | Galaxy map open / close instant (camera fly, crossfade tween, container TRANSITION state and `transition_duration` / `crossfade_duration` removed); system map window 80 % on its own CanvasLayer, `SystemMapView` (star(s), planet orbits, belt rings, clickable location dots with hover, current ring, overlay API for Q4/Q5), `LocationDirectory.bodies_of` | Implemented — live: Y opens instantly, dot hover + click warps, M / GALAXY / SYSTEM instant, galaxy jump confirm warps, reopen repopulates stars (bug fixed), Tab ease kept; LocationKindCheck, BackdropCheck, LocationSeedCheck PASS; see decisions_log 2026-11-26 Q3 |
| Q4 | In-system flip-and-burn: `WarpTransit` legs (burn / brake), T = 5 s × sqrt(d / 10,000 map units) (min 2 s, no cap), flip at T/2, retarget (`request_warp_retarget`: brake to a stop, then a new burn; going back allowed), transit state sent to every peer on start / retarget only (`warp_transit_changed` / `_ended`), owner `PlayerRecord.bus` null in transit; `WarpStreakView` (own World3D, `ShipFactory.build_visual` stand-ins, streaks follow sqrt speed, no flip (2026-11-28: ships face travel; galaxy stars, system nebula and star light at the map position shown; 2026-11-29: departure / destination planet and star bodies slide out / in on transit time, `sky_approach_sec`), camera frames the formation); `WarpEffect` controller (streak view + jump tunnel until Q5), warp layer 6 / map layer 7; Tactical locked in warp, maps open; system map transit markers (ETA, path, flip point, other players) | Implemented — checks: test/WarpTransitCheck.tscn PASS, LocationWarpTest (sqrt time ok ×3, flip at T/2, retarget before / after flip, going back, jump), HostedSessionTest (client sees host transit on its map, client warp ok), LocationKindCheck, BackdropCheck, LocationSeedCheck PASS; see decisions_log 2026-11-26 Q4 |
| Q5 | Interstellar fold: jump charge lerp(4, 10 s) by galaxy distance / warp_range (the only distance effect), white flash 0.4 s + fixed dark 2.5 s, arrival ring; `warp_charge_started(ship, charge_time, jump)` [I+M]; `FoldCharge` (glow halo + light + screen-space distortion on the lead and the owner's fleet within 3 km, every peer in the instance; pop on departure, fade on interrupt; arrival ring); tunnel shader removed; `jump_min_sec` / `jump_max_sec` removed; galaxy map route line to the selected reachable star | Implemented — LocationWarpTest (charge by distance ok, flash+dark fixed ok, interrupt by damage stops the glow ok, escort in formation after the jump ok), HostedSessionTest (see decisions_log), WarpTransitCheck, LocationKindCheck, BackdropCheck, LocationSeedCheck PASS; see decisions_log 2026-11-26 Q5 |
| Q6 | Arrival banner (`ArrivalBanner`: location name + `SYSTEM · kind`, top centre, fade 0.6 s / hold 3 s / fade 1 s, waits for the warp view to end via `cinematic_active_changed`); pip selected ring (`ShipPips` keeps a local id set from `tactical_selection_changed`); drag-select box and preview rings (`tactical_drag_box_changed` [G] from `TacticalInputHandler`; Shift preview keeps the current selection); tokens in UITokens | Implemented — live: banner at start (STATION 1 / SOL_START · station), after a warp (BELT 2 / SOL_START · belt), after a jump (ARRIVAL / SYS_70634 · arrival, read from the node); drag box drawn under the cursor mid-drag, preview rings on the 4 fleet ships, selected rings after release, Shift-drag keeps selection and previews the new ship; WarpTransitCheck, LocationKindCheck, BackdropCheck, LocationSeedCheck PASS; see decisions_log 2026-11-27 Q6 |
| Q7 | Remote replica polish: replica speed from snapshot velocity (`Ship.replica_velocity`, `get_display_velocity`), weapon models turn to the aim (gimbal / turret, all peers), weapon-state message (s8 turret yaw per turning hardpoint, u8 heat per weapon for the own ship, changed-only + 1 s refresh), fire events carry server time + firing hardpoint (client delays them to render time; replica muzzle flashes, pulse/beam flash from `hitscan_resolved`) | Implemented — HostedSessionTest: client speed / heat / turret yaw match the host lines, flashes = fire events (306/306), 0 errors; NetLagTest, WarpTransitCheck, LocationKindCheck, BackdropCheck, LocationSeedCheck, GuidedHitCheck PASS; see decisions_log 2026-11-27 Q7 |
| Q8 | Warp fixes: zoom per mode kept across warps / jumps / galaxy map (Tactical returns after the cinematic); fleet forms up before a warp (`WarpFormUp`, `WarpDrive.hold`, data slots / tolerance / align / 8 s timeout in `warp_config.tres`, `request_formation_destination` facing arg, `warp_forming_changed` [I+M], HUD `WARP: FORMING UP`, warp panel moved top left); same slot offsets in streak view and arrival | Implemented — LocationWarpTest: forming up 3.3–4.5 s 4/4 in slot each warp, arrival formation ≤ 30 m from departure slots, camera pilot 420 / tactical 3000 kept, jump waits for forming up; HostedSessionTest (host forms up + jumps, client warp), WarpTransitCheck, LocationKindCheck, BackdropCheck, LocationSeedCheck PASS; see decisions_log 2026-11-27 pre-merge warp fixes |
| F3 | AI flight per `system-ai_pilot.md`: new `AIPilot` node on every simulated ship (goal stack EMERGENCY_BRAKE > tactical move > HOLD_FORMATION > behavior goal; desired-velocity steering with physics-honest braking curve + critically damped approach + drag feed-forward; nose toward target, main thrust, reverse / strafe only to cancel relative motion; free strafe only for station keeping and combat orbit); `AIController` = behavior node (goals: REACH_POSITION / MAINTAIN_DISTANCE), attack-only on the player ship (attack orders fly + aim + fire with the queue stance); FormationController sends the leader heading as facing; `AIProfile` gets `arrival_speed`, `velocity_response_sec`, `station_keep_distance` | Implemented — test/FlightCheck.tscn PASS (fighter 3 km: cruise lateral ≤ 1 m/s, overshoot 0, arrives at 2.8 m/s / 1 m; formation mean slot error 3 m, lateral 0.3 m/s; player attack order fires), LocationWarpTest, InstanceIsolationTest, HostedSessionTest (host + client bot processes), NetLagTest (N-20 ok), WarpTransitCheck, LocationKindCheck, BackdropCheck, LocationSeedCheck, GuidedHitCheck PASS; StressTest AI 0.95 → 1.22 ms/frame; see decisions_log 2026-11-27 F3 |
| F4 | Group move as a unit: server `GroupMove` after the ownership check builds leader (player ship > first escort in the order > first ship) + follower slots (escort formation slots, extra rows) + speed (0.9 × slowest cruise speed) → new [I] `request_group_move`; `AIPilot` leader flies a path around asteroids / stations (`GroupPath`: tangent-crossing waypoints, re-plan when blocked), followers hold slots in the leader path-heading frame with own local avoidance; arrival / early end per ship (`navigation_order_completed`); [I+M owner] `group_path_changed` → ShipPips Tactical path line; formation also ticks in Tactical while the player ship has a move order. Fixes: player ship never moved under tactical orders in a running game (Session copied the neutral Tactical command over the order), V-wing slots mirrored ahead of the player, stale formation slot after an order, fleet ships wandering back to spawn | Implemented — GroupMoveCheck PASS (speed limit held 92.6/92.7 m/s, cruise slot error 0.1 m, path around a 150 m circle 15 m clear, blocked follower dodges 22 m and returns to 0.1 m, player-only order escorts follow, stop ends followers); live belt run (path line + waypoint, 154 m/s cap, 4/4 arrive within 0.6 s); LocationWarpTest 33 ok / 0 FAIL DONE; FlightCheck, WarpInterruptCheck, WarpTransitCheck, LocationKindCheck, LocationSeedCheck, GuidedHitCheck, NetLagTest (N-20), HostedSessionTest PASS; StressTest AI 1.18–1.20 → 1.18–1.26 ms; see decisions_log 2026-11-27 F4 |
| F5 | Warp interrupt = damage summed since the charge started (charge + forming-up hold, `WarpDrive._damage_taken`, reset on `begin_charge`); `ship_damaged` also fires for shield-absorbed hits (amount = shield + hull); PilotHUD warp header `WARP INTERRUPTED: <reason>` / `WARP REJECTED: <reason>` (UITokens reason texts); LocationWarpTest ends (SUMMARY, DONE, quit) and tests 8-damage hits in the hold and in the jump charge | Implemented — WarpInterruptCheck PASS (2 × 8 keep, 3rd interrupts, reset, hold, shield hit); LocationWarpTest 33 ok / 0 FAIL, DONE, quits by itself; HUD screenshot shows WARP INTERRUPTED: DAMAGE; FlightCheck, WarpTransitCheck, LocationKindCheck, BackdropCheck, LocationSeedCheck, GuidedHitCheck PASS; see decisions_log 2026-11-27 F5 |
| R1a | Spec review fixes (weapons, core, world, UI): heat cools during the overheat lockout (D-1), any hit resets the shield regen delay (D-2), beam damage = dps × tick (D-3), hardpoint damage deferred and marked not built (D-4), per-frame `ship_*_changed` signals deleted (A-2), `HitDetection.component_resolve` + `Camera.update` instrumented, StarField owns `current_system` (C-13), cleanups A-5..A-8, C-16, C-19, C-21, C-22, C-24, D-13, D-16, D-25 | Implemented — test/CombatRulesCheck.tscn PASS (D-1/D-2/D-3; fails on the old heat code); LocationWarpTest 33 ok / 0 FAIL; GuidedHitCheck, WarpInterruptCheck, FlightCheck, WarpTransitCheck, LocationKindCheck, BackdropCheck, LocationSeedCheck PASS; see decisions_log 2026-11-28 R1a |
| R1b | Spec review fixes (AI, fleet, input): stance rules (Hold Fire never engages; Defensive self-defence + escort fan-out when the player ship is hit; Aggressive engages en route / in formation and resumes; idle fleet ships too), `AIProfile.detection_groups`, `ShipDefinition.default_stance`, repeat attack ignored, contact lost ends engage, removed escort drops formation, mine not away, own-ship selection, neutral command with the system map open, no Shift-append, FleetCommand / Physics.active_bodies metrics, B-19 deviation logged, spec text B-7..B-32 | Implemented — test/StanceCheck.tscn PASS (6 cases); FlightCheck, GroupMoveCheck, WarpInterruptCheck, GuidedHitCheck PASS; LocationWarpTest 33 ok / 0 FAIL DONE; NetLagTest (N-20 ok); InstanceIsolationTest (fleet set Aggressive); HostedSessionTest host + client bot; live Main: W with system map open = 0 m/s, context menu on own escort; see decisions_log 2026-11-28 R1b |
| R2 | Physics-only audit (reduced scope): rule + exception table in physics spec §2.1; spawn heading through `ShipFactory.spawn_ship(..., yaw)`, starting escorts not turned after spawn; explicit attack order overrides Hold Fire; SnapshotServer tree guard; NetLagTest quits; shield radius to GameplayBalance; spec drift C-2/5/6/11/15/26, B-6 text. Not built (todo "Physics"): flown warp departure / arrival, middle drag, PhysicsOnlyCheck | Implemented — StanceCheck, FlightCheck, GroupMoveCheck, CombatRulesCheck, WarpInterruptCheck PASS; LocationWarpTest 33 ok 0 FAIL; NetLagTest DONE + quit |
| R3 | Spec drift pass (documentation only): core / bus / perf / camera / galaxy map / transition / solar system / netcode / isolation / weapons / effects / UI / ship specs rewritten as built; `core_spec.md §7` the one metric table; CODE_CLEANUP_SPEC, TIER3_BREAKDOWN_PLAN, system-combat_vfx archived; empty chunk_streamer folder removed | Implemented — docs only; see decisions_log 2026-11-28 R3 and spec_review "R3 results" |
| R4 | Flown warp: departure burn (`departure_burn_sec`, `PlayerRecord.warp_thrust`) before the hold releases; arrival spawns on the travel heading at the fleet exit speed (spawn velocity, `ShipFactory.top_speed`) and brakes with reverse thrust in its slots; `test/PhysicsOnlyCheck.tscn` motion-write guard. Not built: middle drag retune, StressTest after it | Implemented — LocationWarpTest 46 ok / 0 FAIL (burn 140–144 m/s, arrival 150 m/s, < 3.2 m/s after 1 s); PhysicsOnlyCheck PASS (and FAIL on a planted write); WarpTransitCheck, WarpInterruptCheck, FlightCheck, GroupMoveCheck, StanceCheck, GuidedHitCheck PASS; HostedSessionTest not run; see decisions_log 2026-11-28 flown warp |
| R4b | `test/PhysicsMotionCheck.tscn` runtime guard (wraps a test; per-frame one-step check of position, yaw, velocity, spin) | Implemented — PASS over FlightCheck, GroupMoveCheck, StanceCheck, WarpInterruptCheck, CombatRulesCheck, LocationWarpTest, InstanceIsolationTest; planted AIPilot writes caught; see decisions_log 2026-11-28 PhysicsMotionCheck |
| S0 | Stations spec (`docs/spec/system-stations/system-stations.md`): modular grid stations, sockets, layout operation, damage, derelict wreckage, construction (in place / tow + weld), growth and atrophy, berth data | Spec written 2026-12-02; build order S1–S7 in the spec |
| S1 | Station data and layout rules: `StationSocket`, `BerthDefinition`, `StationModuleDefinition`, `StationDefinition`, `StationConfig` (`data/station_config.tres`), pure `StationLayout` (`gameplay/world/`), ContentRegistry `station_modules` / `stations`, Independent kit (Blender `parts.blend` / `parts.glb`, 14 `station_module.tres`) | Implemented — `test/StationLayoutCheck.tscn` PASS (kit data, sockets match parts.glb, rules, rotation, remove, round trip); LocationSeedCheck, LocationKindCheck PASS. Opus review done, its bugs fixed (y = 0, two-way berth lanes, layout faction, extent from the core box) |
| S2 | Station entity (`gameplay/world/Station.gd`, a `StaticBody3D`): module visuals from the parts file with faction colours (`FactionMaterial`, shared with `ShipFactory`), collision from the hitboxes (server and replica), spin as a visual node, spawn entry in `LocationSpawner` (`station_id`, default `StationConfig.default_station_id`), authored `independent_station_a`, `entry_ring_m` on the `station` kind (ships arrive outside the station); `StationPlacement` stub removed | Implemented — StationEntityCheck, StationLayoutCheck, LocationSeedCheck, LocationKindCheck (golden: 109 station locations, entry points only), GroupMoveCheck, FlightCheck, CombatRulesCheck, GuidedHitCheck PASS; LocationWarpTest 46 ok × 6 runs. Opus review done, findings fixed. Not seen live in the editor yet. Old failures, not from S2: StanceCheck (hold fire, 34.3 m), PhysicsOnlyCheck (LocationDirectory.gd, SystemSky.gd) |
| S3 | Station builder (authoring tool): `StationBuilderModel` (pure rules: snap to open sockets, auto-turn, place / remove / select, capacity preview, save / load), `StationBuilder` UI (`ui/`, 3D top-down plan view with the real modules, panels as the mock-up), save to `content/stations/<id>/station.tres` (`user://stations/` in an export), `test/StationBuilderTest.tscn` | Implemented — StationBuilderModelCheck, StationBuilderUICheck, StationLayoutCheck, StationEntityCheck, LocationSeedCheck, LocationKindCheck PASS. Opus review done, findings fixed. Looked at in movie-mode screenshots; real mouse, zoom, pan and the editor save path not exercised |
| S6 | Role-based generated stations, several per site: `StationRoleDefinition` + 6 roles (outpost, mining, manufacturing, shipyard, trade hub, garrison), `functions` on modules, pure `StationGenerator` (deterministic, own seeded RNG, sorted inputs), `LocationSpawner` generates a station entry without `station_id` (1–3 per site, cluster with gaps, key `<location id>#<n>`), `entry_ring_m` 6000 for the station kind (golden rewritten), `test/StationRolesViewTest.tscn` (one station per role, screenshot view) | Implemented — StationGenerationCheck (all roles, 200 seeds each; determinism; sites; ring), StationLayoutCheck, StationEntityCheck, StationBuilder checks, LocationSeedCheck, LocationKindCheck, GroupMoveCheck, LocationWarpTest PASS. Opus review done, fixed. Unmet requirements until the modules exist: survey, market, refuel, repair. Old failures: StanceCheck, PhysicsOnlyCheck (LocationDirectory.gd, SystemSky.gd) |
| S6b | Second module wave (Opus modelled, Haiku `.tres`): 12 new Independent modules in the same `parts.blend` (outpost core 2×2 cap 24, citadel core 5×5 cap 160, ore processor, refinery, factory, storage depot, market hub, survey array with spin dish, repair bay, fuel depot, landing pad, slipway); `BerthDefinition.kind` (landing / construction); one parts file per faction rule; role core choices use the three core sizes; generator script `tools/blender/independent_station_wave2.py` | Implemented — StationLayoutCheck now covers all 26 modules and their sockets in parts.glb; StationGenerationCheck (no unmet requirements, largest radius 892 m, largest site extent 3281 m of 4500 allowed), StationEntityCheck, LocationSeedCheck, LocationKindCheck PASS |
| S8-D1 | Docking server core (`system-docking.md` D1): `ShipDefinition.size_class`, StationConfig Docking group, `Station.landing_berths/module_working/services`, `ShipTransfer` (warp transfer helpers moved out of LocationManager, pure move), per-instance `DockingService` (berth choice smallest fit, single-ship lanes, hold test, store / rebuild with the same net_id, timeouts, procession columns, peer grace), router `request_dock` / `request_undock` / `request_tactical_dock` (station key), warp refused while docked, instances with stored ships of a connected player are not freed | Implemented — DockingCheck PASS; reachable landing berth 95–100 % per role; LocationWarpTest 46 ok ×2; StationGeneration, StationEntity, StationLayout, LocationSeed, LocationKind, GroupMove, Flight, WarpInterrupt PASS; PhysicsOnlyCheck only the old two. Reviewed by me (Opus). No flight yet (D2) |
| S8-D2 | Docking AI flight and procession: AIPilot DOCK_APPROACH goal (wait / lane: path to the runway, then drive in within the speed bands / leave), no autonomous engage while docking, player ship always autopilot (only thrust or strafe input cancels, N-20), dock orders mark escorts away, Tactical right click on a station = dock order | Implemented — DockingFlightCheck PASS (4 ships incl. a corvette on the landing pad, 142 s, stop ~9 m / 2.9 m/s; player dock 19 s; thrust cancels at once); DockingCheck, FlightCheck, GroupMoveCheck, WarpInterruptCheck, LocationWarpTest 46 ok, NetLagTest N-20 ok, StationEntityCheck PASS. PhysicsMotionCheck fails, but it also fails on HEAD over FlightCheck (old, todo). StanceCheck old failure unchanged |
| S8-D3 | Docking keys and approach HUD: InputMap `dock` (G), `ui/pilot/DockPanel.gd` (dock / cancel / undock per state, nearest station in range, text panel and lane / ring / wait point drawn on screen), `PlayerState.docked_at`, UITokens DOCK_* | Implemented — DockingUICheck, DockingCheck, DockingFlightCheck, StationBuilderUICheck, FlightCheck PASS; LocationWarpTest 46 ok; NetLagTest N-20 ok; PhysicsOnlyCheck old two only. Movie-mode run reached requested, approaching, docked and undocking at sol_start/station_1 |

**Status values:** `Not started` / `In progress` / `Implemented` / `Tested ✓`

---

## Graphify-First Protocol

**Mandatory before any codebase exploration — no exceptions.**

1. Check if `graphify-out/` exists.
2. If yes, read `graphify-out/GRAPH_REPORT.md` first — god nodes and community structure tell you where things live.
3. If `graphify-out/wiki/index.md` exists, use it to navigate rather than reading raw files.
4. Only fall back to glob/grep/read if the graph is missing, stale, or doesn't answer the question.

**After modifying code files, run `graphify update .` before ending the session.**
This is AST-only — no API cost. It keeps the graph current for the next agent.

---

## Living Spec Protocol

**Any decision that affects a system's behavior, data format, signals, or algorithms requires a spec update in the same session.**

The spec update and the code change are one atomic unit — commit them together.

- If you change how a signal is emitted or what parameters it carries → update `docs/spec/system-game_event_bus/system-game_event_bus.md`
- If you change a Resource (`.tres`) or JSON schema → update the owning spec (see `docs/SYSTEMS.md` data ownership column)
- If you change physics behavior → update `docs/spec/system-physics/system-physics_and_movement.md`
- If you add or remove a PerformanceMonitor metric → update `docs/spec/core_spec.md §7` (canonical table) and `docs/SYSTEMS.md`

`Spec updated: no` in `decisions_log.md` is acceptable only for implementation details that are genuinely internal and invisible to other systems. When in doubt, update the spec.

---

## Spec-Before-Code Protocol

If you are working on a spec and make a decision that changes behavior, data format, signals, or algorithms — **update the spec BEFORE writing code.**

- A spec change is not "done" until the markdown is updated and saved
- Development on that feature cannot continue until the spec reflects the new reality
- If a session ends mid-spec-update, note `Spec updated: pending` in decisions_log.md and complete it at the start of the next session

---

## Deviation Protocol

If you encounter a situation where following a spec as written is not possible — a
Godot API limitation, a logical conflict, a missing dependency, a discovered error —
**stop before writing any code that deviates from the spec.**

Write a deviation report in this format and wait for confirmation:

```
[DEVIATION REQUIRED]
Spec:     <filename> §<section>
Problem:  <what the spec says and exactly why it cannot be followed>
Options:
  A. <description> — <tradeoffs>
  B. <description> — <tradeoffs>
Recommendation: A because <reason>
```

Do not implement until the user confirms an option. Once confirmed:
1. Implement the confirmed approach
2. Update the spec to reflect the decision
3. Append an entry to `docs/decisions_log.md`
4. Update the build status table above

---

## Clean Code Protocol

Unused legacy code wastes tokens and causes confusion. Every session:

- Before reading code, check if the file is actively referenced (imported, instantiated, or autoloaded)
- If you encounter dead code (unreferenced files, commented-out legacy, superseded implementations), note it in the session summary — do not leave it silently
- If you delete a file as part of cleanup, remove all references to it (imports, autoloads, scene dependencies) in the same commit
- Superseded specs move to `docs/spec/.archive/` and are never treated as authoritative

---

## Session End Checklist

Before ending any session, in order:

1. **Run `graphify update .`** — keeps the knowledge graph current (AST-only, no API cost)
2. **Update build status** — update the table above to reflect what was completed
3. **Append to `docs/decisions_log.md`** — every decision made this session, with `Spec updated: yes/no/pending`
4. **If `Spec updated: pending`** — create a follow-up task note in the decisions entry so it isn't forgotten

---

## Agent Tiers

Not all tasks require the same agent. Match the task to the tool.

| Task type | Examples | Use |
|---|---|---|
| Architecture / spec changes | Redesigning a system, resolving conflicts | Claude Opus (Claude Code) |
| System implementation | Building Ship.gd, ProjectileManager.cs | Claude Sonnet (Cursor or Claude Code) |
| Mechanical / repetitive | Generating weapon JSON files, content stubs | Lighter agent / scripting |
| Doc updates | Updating build status, logging decisions | Any agent |

If a task feels architectural — it changes how systems relate, introduces a new pattern, or requires updating a spec — flag it rather than deciding yourself.

---

## Key Files

| File | Purpose |
|---|---|
| `docs/spec/core_spec.md` | Philosophy, architecture, cross-cutting rules |
| `docs/agent_brief.md` | This file — build status, protocols, deviation handling |
| `docs/decisions_log.md` | Full history of decisions and spec deviations |
| `docs/spec/system-*/system-*.md` | Per-system specifications (authoritative) |
| `docs/SYSTEMS.md` | Systems lookup — build step → spec, data ownership, PerformanceMonitor metrics |
| `data/` | Global config `.tres` files (damage types, AI profiles, world config, factions) |
| `content/` | Per-item content folders (ships, weapons, modules, effects) — `.tres` files with `@export` properties, inspector-editable |
| `core/` | Bootstrap, GameEventBus, services (PerformanceMonitor, ContentRegistry, PlayerState), resources, StarField |
| `gameplay/` | All game systems |

---

## Recent Decisions

The most recent decisions are summarised here for quick context. Full history in
`docs/decisions_log.md`.

<!-- RECENT-DECISIONS-START -->
-3. **2026-12-04** — Game renamed to Deep March. System map: names on hover, travel by the WARP button. Dead code and stale refs removed. See decisions_log.md.
-2. **2026-11-24 … 2026-11-28 — P4–P7, Q0–Q8, F3–F5, R1a, R1b, R3** — see the Build Status rows above and `docs/decisions_log.md`.
-1. **2026-11-24 — Revision P3** — Locations in a shared world (one active instance, others process-disabled), LocationDirectory definition cache, LocationManager warp transfer by ShipFactory rebuild (same net_id, escorts in formation), system map (Y), galaxy-map jump confirm (second click), boundary hold + loss, budget counters. ChunkStreamer, OriginShifter, SolarSystem, plotted warp deleted. N-11 thresholds and N-18 uniform_set spam fixed. See decisions_log.md.
0. **2026-11-24 — Revision P0 + P1** — net10.0, dotnet MCP addon 1.3.0, audit N-01..N-17 approved. Specs written: bus scoping (`core_spec` §5.1), locations, warp transition, netcode, instance isolation, command input; chunk streamer superseded. Awaiting user approval of specs before P2. See decisions_log.md.
1. **2026-06-06 — Pilot ↔ Galaxy Map transition (modify-and-extend) implemented** — World-pinned pilot offset + per-system tilt; GalaxyContainer PILOT_LOCK/TRANSITION/MAP_FREE state machine; delta-ride ascent with sun↔galaxy-star crossfade (`StarBody.set_fade_alpha`); fixed top-down map camera with container drag/rotate/zoom + momentum; focus-orbit removed, selection/warp deferred. Two spec refinements (exit interpolates container→pilot pose; ascent slerps orientation). Parses clean in live editor; needs desktop visual run. See decisions_log.md.
2. **2026-06-02 — Pilot/solar system bug fixes (6 issues)** — Fixed ShieldMesh colorize override, camera bounce on origin shift, missing militia faction, camera wobble + cursor blend, warp full-stop requirement, planet visibility (backdrop blend_mix + initial position). See decisions_log.md.
3. **2026-06-01 — Effects System migration (atoms + compositor) replaces Combat VFX** — Full migration to `system-vfx/system-effects.md`. Retired `VFXManager`, `EffectDefinition`, legacy `content/effects/*/effect.tres`, `gameplay/vfx/`. Boots clean headless. See decisions_log.md.
<!-- RECENT-DECISIONS-END -->
