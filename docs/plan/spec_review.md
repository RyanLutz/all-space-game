# Spec conflict review — 2026-11-28

Read-only review of all active specs against the code (branch revision/instanced-multiplayer, HEAD ccefdd7).
112 findings: A 26, B 32, C 27, D 27. Tags: ASK = user decision; code = change code; spec = change spec; delete = remove/archive.
Duplicates: A-1 = D-4 (hardpoint), A-9 ~ D-26 / B-14 (metrics), A-21/B-26/C-20 (chunk streamer refs).

# Review A (core, bus, perf) — 26 findings (0H 13M 13L). All 73 signals match catalog; no rule violations of 2D/JSON/velocity/bus.
A-1 M code: hardpoint_state_changed only "destroyed"; hardpoint_destroyed re-emitted each hit (DamageResolver.gd:102) [dup D-4]
A-2 M code: ship_hull/shield/power_changed emitted per frame, 0 listeners (Ship.gd:231-259) -> remove
A-3 M spec: signals emitted, no listeners (system_map_toggled, location_boundary_warning, session_started/ended, peer_left, galactic_map_toggled, ai_target_*, shield_depleted, hull_critical, explosion_triggered, debug_toggled) -> mark reserved
A-4 L spec: dock/mine signals reserved; EscortQueue via RequestRouter.note_order
A-5 L code: LocationManager.gd:113 server emits client request for starting escorts -> rec.escort.add
A-6 L code: GalaxyContainer.gd:82/89 get_node /root/Main/GameCamera + group; ShipPips.gd:88 group "ships"
A-7 L code: Vector2 world-space SnapshotServer.gd:73, FoldCharge.gd:218
A-8 L code: hardcoded HardpointComponent.gd:207-210 thresholds, GroupPath.gd:11 TANGENT_SLACK, Asteroid.gd:34 spin
A-9 M: metrics Physics.active_bodies, HitDetection.component_resolve, Camera.update never written; overlay rows read 0 [~D-26]
A-10 L spec: add EffectsService.*, FleetCommand.*, GalaxyMap.*, StarField.generate, UI.pilot_hud_update to core_spec §7
A-11 M spec: perf spec + SYSTEMS.md point to core_spec §7; remove duplicate table
A-12 L spec: perf spec 9 monitors vs 18; phase-performance_overlay unwritten
A-13 M spec: ServiceLocator (C#) mentioned everywhere, does not exist
A-14 M spec: catalog "auto-generated" vs hand edited; add LocationEventBus to files
A-15 M delete: rows for deleted signals in bus spec
A-16 M spec: bus spec emitter/listener tables out of date (F3/F4/P5)
A-17 M spec: instance_from_id references -> EntityRegistry
A-18 L spec: ship_damaged amount note (F5)
A-19 L spec: warp states/reasons
A-20 L spec: ship_shield/power_changed scope [I]
A-21 M spec: core_spec §1/§2/§3/§6 tree/§8 stale
A-22 M spec: agent_brief build rows 20-28 deleted systems, §19 ref, recent decisions end P3, Godot 4.6
A-23 L spec: SYSTEMS.md JSON column -> .tres; metrics
A-24 M delete: archive CODE_CLEANUP_SPEC.md
A-25 L ASK: TIER3_BREAKDOWN_PLAN.md archive or re-scope
A-26 L spec: CLAUDE.md dir map (vfx gone; effects/net), MCP autoloads; Asteroid.gd comments

# Review B (AI, ship, fleet, physics, input) — 32 findings (2H 16M 14L)
B-1 H ASK: stances: AGGRESSIVE never read (=DEFENSIVE); no engage en route; idle fleet attack any stance; HOLD_FIRE still pursues; escorts never defend player ship
B-2 H code: StanceController re-sends attack on every ship_damaged; circle dir re-randomized each hit -> ignore repeat same target
B-3 M code: ENGAGE never ends on contact lost (AIController.gd:307)
B-4 M code: removed escort keeps formation goal forever (AIPilot.gd:163/473) -> clear on remove
B-5 M code: mine order marks away forever -> do not mark until mining exists
B-6 M ASK: physics drag 0.8/1.2, speed halves 0.9 s vs spec near drag-free coasting
B-7 M ASK: context menu in pilot vs right-click secondary fire
B-8 M ASK: Shift append queue: build or delete from spec
B-9 M code: client selects other players' ships (player_fleet group); router rejects silently -> filter by owner
B-10 L ASK: group speed 0.9 x slowest (agent) vs user "slowest"
B-11 L ASK: WASD flies while system map open; spec says neutral command
B-12 M code: default_stance field missing on ShipDefinition (or delete from spec)
B-13 L spec: capability filter defer
B-14 M code: metrics FleetCommand.mode_switch/selection_size/escort_queue_size, Physics.active_bodies missing; group name physics_bodies
B-15 M ASK: warp interrupt brake ship? request_emergency_stop no caller
B-16 M spec: "AI overrides neutral command" sentences wrong (F4 fix 4); note AI inputs 1 frame late
B-17 L spec: tactical formation/InputManager checkboxes
B-18 L spec: facing ZERO meaning
B-19 M spec: fleet command direct reads (AIPilot, Session.router) -> log deviation
B-20 M code: AIProfile missing detection_groups, flee_*, faction, personality (tres set them, dropped) -> add or cut
B-21 M spec: AIBehavior names -> AIController; one AIProfile
B-22 M spec: bus names, ship_damaged amount, ship_destroyed emitter
B-23 M spec: ship resource tree -> ShipDefinition; factions
B-24 L spec: FormationResource -> FormationData; v_wing path hardcoded
B-25 L spec: FleetCommand tree -> FleetCommandLayer
B-26 L spec: dead phase-*.md / ChunkStreamer refs
B-27 L spec: command_input "today" list; N-20 mine/dock
B-28 L content: corvette_patrol has no parts.glb -> add or mark test-only
B-29 L spec: checkboxes use content that does not exist
B-30 L spec: stance submenu disabled not hidden
B-31 L spec: stance push vs lookup; AIPilot reads physics
B-32 L grouped: transition table, ai_target_acquired timing, unused balance fields, hardcoded arcs/drag threshold/shield radius, drag projection wording

# Review C (world, net, camera) — 27 findings (3H 10M 14L), 0 ask user. Core rules match Q0-Q7/F1-F5.
C-1 H spec: galaxy_map spec free-flight/orbit/WASD vs container nav + instant (Q3)
C-2 H spec: warp_transition §2.4 keeps camera fly (Q3 removed) -> delete
C-3 H spec: pilot_galaxy_transition body: ascent, crossfade, Star.gd -> rewrite/supersede
C-4 M spec: camera spec fixed 25°, CameraSettingsResource vs tilt curve, @exports
C-5 M spec: locations §4.5 elevation_deg vs offset_deg
C-6 M spec: warp §5 entry wording opposite code/§2.1
C-7 M spec: solar_system resources/JSON/moons stale
C-8 M spec: netcode dedicated server start arrival vs station_1
C-9 M spec: pilot_galaxy_transition selection deferred vs built
C-10 M spec: galaxy_map layers, payloads, configs, tree stale
C-11 M spec: locations §3.1 disable_mode REMOVE not used
C-12 M spec: isolation §2.1 celestial SubViewport world set explicitly
C-13 M spec+code: shown_location_changed emitter LocationManager; LocationManager writes StarField.current_system directly -> StarField should listen
C-14 L spec: isolation registry kind star, ascent
C-15 L spec: warp spec internal (warp_transition_started jump only, PlayerRecord.loadout)
C-16 L code comments: WarpConfig.gd:10/32, FoldCharge.gd:116
C-17 L spec: netcode fire event fields, 20 km radius, loadout request
C-18 L spec: net_id kinds (no debris/guided)
C-19 L code: SnapshotServer.gd:194-202 far sleeping body never sent asleep
C-20 L delete empty docs/spec/system-chunk_streamer/; fix links
C-21 L code: Asteroid.gd chunk comments; dead manifest keys (golden)
C-22 L code: LocationsConfig.gd:31 default 0.5 -> 0.05
C-23 L spec: CurrentSystemMarker layer, camera far
C-24 L code: hardcoded WarpStreakView.gd:54/63/67, LocationDirectory.gd:61, LocationManager.gd:676-680
C-25 L delete: solar_system §12/§4/§8 stale; move layer convention to camera spec
C-26 L spec: tick passed acceptance boxes locations/warp
C-27 L spec: netcode §3 P1 text superseded

# Review D (weapons, VFX, UI) — 27 findings (4H 12M 11L)
D-1 H code: overheat lockout never cools (HardpointComponent.gd:61-68); weapons §7 says cools; phase-heat spec pseudo-code has same bug -> fix code + phase spec
D-2 H ASK: shield-only hits do not reset shield regen delay (Ship.gd:266, DamageResolver.gd:91); spec says any hit resets
D-3 H code: beam does full dps per tick (~60x) WeaponComponent.gd:235,377; ProjectileManager.cs:458; scale by delta (no loadout uses beam)
D-4 H: hardpoint damage lookup always null (DamageResolver.gd:126-134, comps under ShipVisual/...); hardpoint_destroyed re-emit bug l.103-107 -> spec mark deferred or fix lookup
D-5 M stale phase-heat_power_timing: "not implemented", paths, metric names
D-6 M stale phase-damage_resolution: autoload, old formula
D-7 M phase-damage_resolution: GameEventBus/VFXManager -> LocationEventBus, DamageResolver emits ship_damaged
D-8 M stale weapons §3/4/14/17: per-archetype resources, file names, 5 weapons; real: WeaponDefinition + weapon.tres, 4 weapons, DamageTypeData
D-9 M stale weapons §12 signals: LocationEventBus, hardpoint_id, hitscan_resolved, weapon_fired
D-10 M weapons §9 guidance: always auto_lock, balance values; track_cursor/click_lock not built -> mark not built
D-11 M ASK: dumb rocket/torpedo no area damage, no missile_detonated, no explosion VFX (ProjectileManager.cs:349); guided falloff unused
D-12 M effects spec signals payloads, warp field only CHARGING, Q4/Q5 warp visuals missing -> spec
D-13 M UITokens is const autoload not .tres; hardcoded colours PilotHUD.gd:626, Radar.gd:51/76, GalaxyStar.gd:14/16/146/164 -> spec + code
D-14 M ui spec consumed events: 12 signals nonexistent; HUD polls (N-10) -> spec
D-15 M ASK: Tactical HUD 5 panels / WarpPlotMenu / roster bottom-left not built; real UILayer set differs
D-16 M UITheme.tres unused -> spec or delete file
D-17 L ui spec no UI_SCALE 2x -> spec
D-18 L ASK: HUD always 4 weapon slots vs one per hardpoint
D-19 L hit flash now on shield hits too -> spec
D-20 L ASK: corner-clip panel shape not built (square StyleBoxFlat)
D-21 L target lock panel not built -> spec mark
D-22 L effects editor tool not built -> spec mark
D-23 L effects counts 17/16, explosion composite scale, ShieldEffectPlayer self-subscribes, BeamRenderer metric -> spec
D-24 L system-combat_vfx.md superseded -> archive; fix refs in phase-damage
D-25 L old ui/pilot/PilotHUD.gd only used by PilotHudTest -> delete, move test
D-26 L metric names dumb/guided_active_count; HitDetection.component_resolve unwritten -> spec + add resolver metric
D-27 L heat params from default_balance not HardpointTypeResource; arc literals ShipFactory.gd:339 (N-19 kept) -> spec


---

# User decisions 2026-11-28
- B-1 Stances: build the spec. Hold Fire never engages. Defensive engages only an attacker of the group or the player ship. Aggressive engages enemies in detection range, also en route.
- D-2 Shields: any hit (shield or hull) resets the shield regen delay.
- B-6 Physics: base drag = a middle value (ships coast for some seconds; tune value and AI). User rule: ships never move by anything other than physics, warp transitions included. Audit every place where game code sets ship position/velocity/rotation outside forces (warp arrival placement, form-up, transfer, stand-ins, edge/loss, spawn) and replace with physics where the ship is visible.
- D-11 Torpedo area damage: out of scope, added to docs/todo.md.
- B-7 Context menu: tactical only; right-click in pilot = secondary fire. Fix spec.
- B-8 Shift queue: out of scope, docs/todo.md; remove from spec.
- B-10 Group speed: keep 0.9 x slowest (data).
- B-11 System map open: player input stops (neutral command) while the system map is open.
- B-15 Warp interrupt: no brake; fix spec.
- D-15 Tactical HUD: spec as built; other panels to docs/todo.md.
- D-18/D-20 HUD: one slot per hardpoint, square panels; corner-clip to docs/todo.md.
- D-4 / A-1 Hardpoints: deferred (user revised 2026-11-28). Hardpoint/part damage stays a future feature (docs/todo.md). Specs mark it "not built yet"; all hits are hull hits for now; code is left as is.

# Claude decisions (technical)
- All other findings: follow each finding's "Recommend" (spec / code / delete).
- A-25 TIER3_BREAKDOWN_PLAN.md and A-24 CODE_CLEANUP_SPEC.md: move to docs/spec/.archive/. C-20: remove the empty system-chunk_streamer folder and fix links.
- B-9: a client can select and order only its own ships.
- B-12: add default_stance to ShipDefinition. B-20: add detection_groups (needed for stances); cut the unbuilt reserved fields from spec and data.
- B-28: mark corvette_patrol test-only in the spec (no parts.glb).

---

# R1a results (weapons, core, world, UI) — 2026-11-28
- D-1 done (2e31ea4): heat cools during lockout; phase-heat pseudo-code fixed
- D-2 done (2e31ea4): shield-only hit resets regen delay
- D-3 done (2e31ea4): beam damage per hit = dps × physics tick
- D-4 / A-1 deferred (user 2026-11-28): specs mark hardpoint damage "not built yet (todo)", code unchanged; hardpoint_destroyed re-emit left (dead path, not a one-line guard)
- A-2 done (2e31ea4): ship_hull/shield/power_changed deleted
- A-5 done (7180196)
- A-6 done (7180196)
- A-7 done (7180196)
- A-8 done (7180196): TANGENT_SLACK and asteroid spin to GameplayBalance; HardpointComponent thresholds skipped (part of deferred D-4)
- A-9 done (7180196, 2e31ea4): HitDetection.component_resolve, Camera.update instrumented; Physics.active_bodies done in R1b (GameBootstrap)
- D-26 done (2e31ea4): resolver metric + weapons spec metric names
- C-13 done (7180196)
- C-16 done (7180196)
- C-19 done (7180196)
- C-21 done (7180196): comments only, manifest keys kept
- C-22 done (7180196)
- C-24 done (7180196)
- D-13 done (7180196)
- D-16 done (7180196): UITheme.tres deleted (only CombatTest applied it)
- D-25 done (7180196)

# R1b results (AI, fleet, input) — 2026-11-28
- B-1 done (d526695): stance rules (system-ai_behavior.md §4.1); StanceCheck PASS
- B-2 done (d526695): repeat attack on the same target ignored
- B-3 done (d526695): PURSUE / ENGAGE end on contact lost
- B-4 done (d526695): removal sends stop; stop clears formation; anchor at the stop point
- B-5 done (d526695): mine orders not away
- B-7 done (d526695): spec, context menu Tactical only (code already Tactical only)
- B-8 done (d526695): spec + code, every order "replace"
- B-9 done (d526695): own ships only (owner_peer) for click, drag, context menu
- B-10 done (d526695): spec note, 0.9 x slowest kept
- B-11 done (d526695): neutral command while the system map is open (UI spec line reported, not edited)
- B-12 done (d526695): ShipDefinition.default_stance
- B-13 done (d526695): spec, capability filter deferred
- B-14 done (d526695): FleetCommand.mode_switch / selection_size / escort_queue_size, Physics.active_bodies
- B-15 done (d526695): spec, no brake on warp interrupt
- B-16, B-17, B-18 done (d526695): spec
- B-19 done (d526695): deviation logged (fleet spec §2, decisions_log)
- B-20 done (d526695): detection_groups added; flee_*, faction, personality cut
- B-21, B-22, B-24, B-25, B-27, B-29, B-30, B-31 done (d526695): spec
- B-28 done (d526695): ship spec, corvette_patrol test-only
- B-32 done (d526695): transition table, ai_target_* timing, drag threshold to data, wording; skipped: unused GameplayBalance AI fields (listed in the ai_behavior spec, not deleted), fire arcs (kept per N-19), shield radius (combat side)
- B-6, B-23, B-26: not in R1b scope (physics / ship / dead-ref cleanup)

# R2 results (physics-only audit, reduced scope) — 2026-11-28
Scope cut by the user: tasks 2, 3, 6, 8 (flown warp departure / arrival, middle drag, PhysicsOnlyCheck) are in docs/todo.md "Physics".
- Audit, ship motion writes (gameplay, core, ui):
  - ShipFactory.spawn_ship position + yaw: allowed (spawn placement, before tree entry)
  - LocationManager new game / peer join heading: allowed (now via spawn_ship yaw, 771cf47)
  - LocationManager starting escorts `w.rotation.y = player.rotation.y`: fixed (spawn yaw, 771cf47)
  - LocationManager client_spawn yaw: allowed (replica)
  - LocationManager warp arrival heading (at rest, facing entry heading): spawn placement, but a gap against the rule (fleet appears pre-turned at rest); todo "Physics"
  - LocationManager departure (ships freed with no burn): gap; todo "Physics"
  - SnapshotClient replica global_transform: allowed (replicas)
  - SpaceBody.enforce_play_plane: allowed (Y = 0)
  - SpaceBody.apply_impulse_at: no caller (dead, left)
  - WarpStreakView stand-in position / flip: allowed (visual stand-ins, not ships)
  - Asteroid spin at spawn, asteroid replica yaw: not ships
  - Tests teleport ships (setup only)
- Task 4 done (771cf47): starting escorts spawn with the player heading
- Task 7 done (771cf47): explicit attack order overrides Hold Fire; StanceCheck PASS
- Task 9 (771cf47): SnapshotServer tree guard (FlightCheck 0 errors); NetLagTest quits; shield radius to GameplayBalance; ProjectileManager errors not reproduced (0 errors in the R2 run), no change
- B-6 spec (771cf47): physics spec says drag sets top speed and coast time; middle drag is a todo
- C-2, C-5, C-6, C-11, C-15, C-26 done (fa2bd08)
- Checks: StanceCheck, FlightCheck, GroupMoveCheck, CombatRulesCheck PASS; WarpInterruptCheck PASS (0 failures); LocationWarpTest 33 ok, 0 FAIL, DONE; NetLagTest DONE and quits, pops 0

# R3 results (spec drift, documentation only) — 2026-11-28
- A-3 done (42c3bab): no-listener / no-emitter signals marked Reserved in the bus spec
- A-4 done (42c3bab): dock / mine reserved; escort away-on-orders through `PlayerRecord.note_order`
- A-10 done (42c3bab): core_spec §7 metrics added
- A-11 done (42c3bab): core_spec §7 canonical; perf spec and SYSTEMS.md point to it
- A-12 done (42c3bab): 21 monitors listed; phase-performance_overlay refs removed
- A-13 done (42c3bab): ServiceLocator removed from perf spec and agent_brief
- A-14 done (42c3bab): catalog hand-maintained; LocationEventBus, InstanceRelay, RequestRouter in Files
- A-15 done (42c3bab): deleted-signal rows removed (list kept in the audit log)
- A-16 done (42c3bab): emitter / listener tables from the code
- A-17 done (42c3bab): instance_from_id → EntityRegistry
- A-18 done (42c3bab): ship_damaged amount = shield + hull
- A-19 done (42c3bab): warp states IDLE / CHARGING / IN_TRANSIT; reasons damage / power / input
- A-20 done (42c3bab): the ship_*_changed signals are deleted; rows removed
- A-21 done (42c3bab): core_spec §1, §2, §3 rollout, §6 tree, §8 table
- A-22 done (42c3bab): agent_brief ServiceLocator, star rows 20–28, §19 ref, Jolt 4.7, recent-decisions pointer
- A-23 done (42c3bab): SYSTEMS.md data column (.tres) and metrics
- A-24 done (42c3bab): CODE_CLEANUP_SPEC.md archived
- A-25 done (42c3bab): TIER3_BREAKDOWN_PLAN.md archived
- A-26 done (42c3bab): CLAUDE.md directory map + addon autoloads; Asteroid.gd comments skipped (code; C-21 did them in R1a)
- B-23 done (36c33b7): ship spec resource model = ShipDefinition / ModuleDefinition / FactionData
- B-26 done (36c33b7, 42c3bab, 767d72a, 4b63841, a9e8b7e) in R3 files; physics spec refs R2-owned
- C-1 done (767d72a)
- C-3 done (767d72a)
- C-4 done (42c3bab)
- C-7 done (767d72a)
- C-8 done (767d72a)
- C-9 done (767d72a)
- C-10 done (767d72a)
- C-12 done (767d72a)
- C-14 done (767d72a)
- C-17 done (767d72a)
- C-18 skipped: not in the R3 list
- C-20 done (42c3bab): folder removed; links fixed in core_spec, SYSTEMS.md; system-locations.md "Supersedes" line R2-owned
- C-23 done (42c3bab, 767d72a): marker on layer 2; Main.tscn camera far (4000, default) noted
- C-25 done (42c3bab, 767d72a): layer convention in system-camera.md; solar §4/§8/§12 removed
- C-27 done (767d72a)
- C-2, C-5, C-6, C-11, C-15, C-26: R2-owned
- D-5 done (4b63841)
- D-6 done (4b63841)
- D-7 done (4b63841)
- D-8 done (4b63841)
- D-9 done (4b63841)
- D-10 done (4b63841)
- D-12 done (51dc53b)
- D-14 done (a9e8b7e)
- D-15 done (a9e8b7e): tactical HUD as built; other panels already in docs/todo.md
- D-17 done (a9e8b7e)
- D-18 done (a9e8b7e): one slot per hardpoint
- D-19 done (a9e8b7e)
- D-20 done (a9e8b7e): square panels; corner-clip already in docs/todo.md
- D-21 done (a9e8b7e)
- D-22 done (51dc53b)
- D-23 done (51dc53b)
- D-24 done (42c3bab, 4b63841): system-combat_vfx.md archived; refs fixed in phase-damage and effects
- D-27 done (4b63841)
- Extra B-11 UI line done (a9e8b7e)
