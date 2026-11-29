## Weapons System
[ ] Allow weapon mussel to exist outside of 2D plane
[ ] Develop the weapon system further: torpedo / dumb rocket area damage with falloff and explosion effect (spec review D-11, 2026-11-28)
[ ] Hardpoint and part damage: hits damage the hardpoint they strike (states, destroyed hardpoints, component_damage_ratio); today all hits are hull hits (spec review D-4)
[ ] Guided weapon content and guidance modes track_cursor / click_lock (spec review D-10)

## Fleet Command
[ ] Order queue per ship: Shift+right-click appends an order behind the current ones (spec review B-8, 2026-11-28)

## UI
[ ] Tactical HUD panels: fleet selection, sector info, fleet roster, order toolbar (spec review D-15, 2026-11-28)
[ ] Corner-clip panel shape (spec review D-20)
[ ] Target lock panel (spec review D-21)

## Physics (core principle: only physics moves ships)
[x] Warp departure flown with thrust: fleet burns away on the travel heading before the cut to the streak view (spec review B-6 follow-up, 2026-11-28)
[x] Warp and fold arrival flown with physics: fleet enters at the entry point at warp exit speed on the travel heading, in its slots, then brakes to a stop in formation (no spawn at rest, no snapped heading)
[x] Transfer records: no saved-yaw snap on arrival (LocationManager ~216, 223, 591)
[ ] Middle base drag: speed halves in about 3-5 s after thrust stops (today fighter 0.8, corvette 1.2); retune AIPilot braking, arrival, formation, orbit, group speed (user decision B-6)
[x] PhysicsOnlyCheck: headless guard that fails on new writes to ship position/rotation/velocity outside an allow-list (spawn placement, position.y = 0, client replicas)
[ ] StressTest AI cost after the drag retune

## Cleanup
[ ] ProjectileManager `!is_inside_tree` errors at the end of a running battle: suspect GetWorld3D() in ProcessDumbCollisions / ProcessHitscanQueue (R2, 2026-11-28)
[ ] SpaceBody.apply_impulse_at has no caller: delete or use
[ ] Headless runs exit with signal 11 / code 134 at quit (engine crash, since before the polish series)
[ ] Ship default loadouts name modules that do not exist (powerplant_standard, armor_light); only engine_standard and shield_standard exist (R3)
[ ] Hardcoded values to data: SolarSystemGenerator star light_energy / light_range, Radar.radar_range 1000, GalaxyStar size/alpha, PilotHUD font sizes and separations (R3)
[ ] GalaxyMapCameraConfig: delete unused free_flight_*, focus_*, cluster_view_*, pan_speed, camera_rotation_speed fields; delete empty GalaxyMap.crossfade_update metric pair (R3)
[ ] WeaponComponent sends guidance "auto_lock" and balance missile values; use the weapon's own stats (R3, with guided weapon work)
[ ] Stale doc refs: physics spec phase-physics_forces.md / ChunkStreamer; system-locations.md:5 supersedes chunk_streamer; GameCamera.gd:104 comment names system-solar_system.md §4 (R3)
