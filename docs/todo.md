## Weapons System
[ ] Weapon builder and test tool: build, test and tune weapons and weapon effects (user, 2026-12-02)
[ ] Allow weapon mussel to exist outside of 2D plane
[ ] Develop the weapon system further: torpedo / dumb rocket area damage with falloff and explosion effect (spec review D-11, 2026-11-28)
[ ] Hardpoint and part damage: hits damage the hardpoint they strike (states, destroyed hardpoints, component_damage_ratio); today all hits are hull hits (spec review D-4)
[ ] Guided weapon content and guidance modes track_cursor / click_lock (spec review D-10)

## Data Structure
[ ] Audit and research the data structure of ships, ship parts, weapons and projectiles. Consider separating weapons and projectiles. Check for triggers and events, build them in if missing (user, 2026-12-02)

## Fleet Command
[ ] Order queue per ship: Shift+right-click appends an order behind the current ones (spec review B-8, 2026-11-28)

## UI
[ ] Tune the UI: slightly larger text, antialiasing (user, 2026-12-02)
[x] Figma component library: communicate UI ideas to agents and keep the UI of every game system consistent (user, 2026-12-02). Built 2026-12-04: https://www.figma.com/design/CdR82mRLW4ISNrFBiZQ3FS (foundations, atoms, one page per module)
[x] UI code matches the Figma design system: general tokens in UITokens, one amber and one red, shared panel / button / field / menu styles (built 2026-12-04)
[ ] Tactical HUD panels: fleet selection, sector info, fleet roster, order toolbar (spec review D-15, 2026-11-28)
[ ] Corner-clip panel shape (spec review D-20)
[ ] Target lock panel (spec review D-21)

## Galaxy Map
User 2026-12-02: the galaxy map is a mess and needs improvements.
[ ] Tune scale and camera: stars look too close together or the camera moves too fast
[ ] Free the map camera rotation (today locked facing straight down)
[ ] Redesign the map interface
[ ] Redesign the selected star indicators
[ ] Indicate where the player can travel
[ ] List of nearby stars
[ ] List of recently visited stars

## System Map
User 2026-12-02.
[ ] Location names: show a name only on hover over its map location or its list item (today names always show and block each other)
[ ] Travel with a button, not with a single click on a location
[ ] Location list: a warp button appears on item hover, one click warps
[ ] Location hover popover: location name and important discovered things there (for example stations)

## Discovery
User 2026-12-02. Design is open: how discovery works is not decided.
[ ] Locations in a system must be discovered
[ ] Objects within a site must be discovered after arrival (feeds the System Map location popover)

## Visuals
[ ] Asteroid belts and asteroid generation need work; improve visual fidelity (user, 2026-12-02)
[ ] In-system stars look really bad: research star rendering and propose visual ideas, then fix (user, 2026-12-02)

## Tooling
User 2026-12-02.
[ ] Celestial body authoring tool: planets, stars, black holes and other background objects (user, 2026-12-02)
[ ] Research how an agent can model game assets
[ ] Build a skill for asset modelling: the modelling style the user wants and the markers each asset needs

## Physics (core principle: only physics moves ships)
[x] Warp departure flown with thrust: fleet burns away on the travel heading before the cut to the streak view (spec review B-6 follow-up, 2026-11-28)
[x] Warp and fold arrival flown with physics: fleet enters at the entry point at warp exit speed on the travel heading, in its slots, then brakes to a stop in formation (no spawn at rest, no snapped heading)
[x] Transfer records: no saved-yaw snap on arrival (LocationManager ~216, 223, 591)
[ ] Middle base drag: speed halves in about 3-5 s after thrust stops (today fighter 0.8, corvette 1.2); retune AIPilot braking, arrival, formation, orbit, group speed (user decision B-6)
[x] PhysicsOnlyCheck: headless guard that fails on new writes to ship position/rotation/velocity outside an allow-list (spawn placement, position.y = 0, client replicas)
[ ] StressTest AI cost after the drag retune

## Stations
Spec: docs/spec/system-stations/system-stations.md. Built: S1 layout rules and data, S2 station entity, S3 builder. Research report: https://claude.ai/artifact/6riCxBM7kQTATxKasfr24c
Next (decided 2026-12-02): stations in the world generation (S6).
[x] S6 (built 2026-12-02): several stations per site (count_min/max on the `station` entry, cluster placement with site_gap_m / site_cluster_radius_m, `max_per_site` per role, bigger `entry_ring_m` for the station kind, golden rewrite, unique Station node names and the station key). Also roles and role-based generated stations (§13.7): StationRoleDefinition + role.tres files (outpost, mining, manufacturing, shipyard, trade hub, garrison), `functions` on modules, generator, `StationDefinition.role`, StationGenerationCheck
[x] New station modules for the roles (Independent kit, wave 2): built 2026-12-02. Next waves: more variety per role (a second dock type, a small habitat, a trade-hub market ring, mining drill rigs), module variants per faction
[ ] S8: docking, first iteration — spec ready: docs/spec/system-stations/system-docking.md (phases D1 server core, D2 AI and procession, D3 key G and approach HUD, D4 services screen, undock, hosted test). Owner decisions: dock anywhere, no combat lock, always autopilot (thrust interrupts), instances with stored ships of connected players are not freed, key G. Old summary: (§10.1, §10.2): request (smallest berth that fits), approach by thrust with HUD guidance, docked = the ship leaves the world and is stored in the station (ShipTransferRecord), escorts follow in a procession, services list from module functions, undock rebuilds the ship at the exit point. Berth `kind` landing / construction; `size_class` on ShipDefinition and `StationConfig.ship_size_order`; station key `<location id>#<n>`
[ ] More faction module sets (each faction has its own modules)
[ ] Planet-type weights on station roles (mining near belts, trade hubs near planets). `spawn_zone_max_offset` 3000 m is smaller than a station cluster (3.1 km): raise or place zones outside clusters before adding spawn zones to station locations
Deferred (later):
[ ] S4: module damage (damaged = not working), core destroyed = derelict, persistent wreck clusters, salvage and repair
[ ] S5: construction sites, build in place or tow and weld; only the weld snap may write position (PhysicsOnlyCheck allow-list, CLAUDE.md note)
[ ] S7: growth and atrophy with system wealth and economy (needs an economy spec)
[ ] Station energy: power output, distance to the star, brownouts (postponed by the user)
[ ] Core upgrades by swapping the core module
[ ] Builder: in-game entry with ownership, load a built station into a running location, undo; shared server clock for spin; derive a shared net_id for stations before station events are sent; try the builder with a real mouse (zoom, pan, right-click remove, keys)
[ ] Tactical and map display: station icon, selectable, dock order for escorts

## Settings
[ ] Game settings menu with key remapping (later; today the key map is fixed in project.godot)

## Project docs
[ ] Rename the game from "All Space" (placeholder) to "Deep March" (user, 2026-12-02)
[ ] Review CLAUDE.md scope: it should point to the spec index and state the working contract for agents. It should not hold spec details (architecture, directory map, hard constraints, test list, commands). Move details to the specs or docs/agent_brief.md. The weld-snap exception to the physics-only rule lives in the physics spec only (user, 2026-12-02)

## Cleanup
[ ] PhysicsMotionCheck fails on HEAD: over FlightCheck 320 small position-bound hits (0.01–0.13 m) when ships start from rest; re-derive the one-step bound for the explicit-inertia / braking-curve steering (commit f37514e). Docking adds 15 hits of the same kind
[ ] Formation flight has no obstacle avoidance: an escort that undocks on the far side of a station cannot reach its slot (seen in DockingFlightCheck, corvette 914 m)
[ ] StressTest AI time after docking D2 (not measured)
[ ] EngineStreamer.gd:41 `is_visible_in_tree` on a null marker: seen 4× in one LocationWarpTest run (2026-12-02), not reproduced; probably a ship freed while its streamer still runs
[ ] StanceCheck fails on HEAD: "hold fire" max slot error 34.3 m (limit 15 m). Found 2026-12-02 on a clean worktree; suspect commit f37514e (explicit inertia and braking-curve steering)
[ ] PhysicsOnlyCheck fails on HEAD: LocationDirectory.gd (1 write, push_out) and SystemSky.gd (6 writes) from commit 9bb8828 need reviewed counts or removal
[ ] Stations: shared server clock for the spin angle; derive a shared net_id for stations before S3 sends station events
[ ] ProjectileManager `!is_inside_tree` errors at the end of a running battle: suspect GetWorld3D() in ProcessDumbCollisions / ProcessHitscanQueue (R2, 2026-11-28)
[ ] SpaceBody.apply_impulse_at has no caller: delete or use
[ ] Headless runs exit with signal 11 / code 134 at quit (engine crash, since before the polish series)
[ ] Ship default loadouts name modules that do not exist (powerplant_standard, armor_light); only engine_standard and shield_standard exist (R3)
[ ] Hardcoded values to data: SolarSystemGenerator star light_energy / light_range, Radar.radar_range 1000, GalaxyStar size/alpha, PilotHUD font sizes and separations (R3)
[ ] GalaxyMapCameraConfig: delete unused free_flight_*, focus_*, cluster_view_*, pan_speed, camera_rotation_speed fields; delete empty GalaxyMap.crossfade_update metric pair (R3)
[ ] WeaponComponent sends guidance "auto_lock" and balance missile values; use the weapon's own stats (R3, with guided weapon work)
[ ] Stale doc refs: physics spec phase-physics_forces.md / ChunkStreamer; system-locations.md:5 supersedes chunk_streamer; GameCamera.gd:104 comment names system-solar_system.md §4 (R3)
