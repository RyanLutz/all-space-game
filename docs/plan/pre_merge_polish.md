# Pre-merge polish — decisions and plan

Branch `revision/instanced-multiplayer`. User decisions 2026-11-26. Plan to be written after all items are cleared.

## 1. Star light and backgrounds
- System star is not a location. It only lights locations, from its direction relative to the location.
- Each star gives its own light (binary = 2 lights), star colour, inverse-square falloff with a floor (~25%).
- Light yaw = true star direction; elevation clamped ≥ ~35° above the play plane so props stay readable.
  A location kind may override the clamp (opt-in silhouette, e.g. a future corona-skim kind).
- Backgrounds are deterministic from system + location kind:
  galaxy catalog stars (unchanged, static), system-level nebula (static), star body only when the
  location is inside the first planet orbit (static), planet on planet locations (static),
  derelict construct / asteroid field backdrop (slight parallax).
- Location kinds move to data: `content/location_kinds/<id>/kind.tres` (generation rules, background
  layers, spawn tables, lighting override). Existing kinds (arrival, planet_orbit, station, belt, site)
  migrate. No derelict kind this series, but a new kind must need no code change.

## 2. Map transitions
- Galaxy map and system map open/close instantly (remove galaxy camera fly). Pilot ↔ tactical keeps its transition.
- System map stays a window, ~80% of screen, clickable location dots, planet orbits and belt rings, star(s) at
  centre, current location marked.

## 3. In-system warp
- Hide everything except the warping ship and its escorts; bright streaks pass in the travel direction.
- Camera zoom frames the formation (fleet size).
- Flip and burn: accelerate half the trip, all ships flip 180° at midpoint, decelerate; streaks follow speed;
  new location fades in as streaks stop.
- Travel time ∝ sqrt(distance), 1 AU = 5 s; 1 AU = 10,000 system-map units.
- During travel: system map shows the fleet marker moving, ETA and flip point. Destination can change on the
  map: fleet decelerates to a stop, then a new flip-and-burn from that point (going back = same rule).
  Tactical and weapons stay locked. Session players see transiting fleets on their system map.

## 4. Interstellar jump
- Fold transition: charge with growing glow and space distortion, white flash, fixed 2–3 s dark pause,
  arrival with an expanding light ring at the arrival location. Distance changes only the charge time.
- Escorts within 3 km jump with the owner (same rule as in-system warp).
- The galaxy map shows routes when selecting a destination. No route animation during the jump: only the fold.

## 5. Start location and neutral faction
- A new game starts at "Station 1" in `sol_start` (not the arrival location).
- New neutral faction `independent`. Station 1 belongs to it. The player and the starting escorts are
  `independent` (no specific faction at start). Ship classes stay as they are (a hull maker is not a faction).

Player death and respawn: out of scope for this series (the game continues with no control after death).
Design recorded in `docs/plan/future_design.md`.

## 6. Arrival banner
- On arrival (also game start and after a jump): location name + system and kind, top centre, fade in,
  ~3 s, fade out.

## 7. Pips and selection
- Pips get a selected state (ring around the pip for selected ships).
- Tactical drag-select draws a visible box; ships inside the box show a preview state before release.

## 8. Arrival rule
- Kept as is: 4 entry points on a ring at 5 km, chosen by the side the ship came from, 300 m scatter,
  facing the centre (user confirmed 2026-11-26).

## 9. Technical items (Claude decides)
- Guided missile collision mask (0b1110 excludes layer 1): verify, fix if broken.
- `test/StarSystemTest.gd` parse error (StarRecord removed): repair or delete.
- Exclude editor add-ons (`addons/godot_ai`, `addons/godot_dotnet_mcp`) from the dedicated server export.
- Tactical edge scroll must not run when the mouse is outside the window.
- Remote clients: replicas show speed (HUD), turret aim, weapon heat, and muzzle flashes.

---

# Build plan

One phase per delegated agent, in order. Each phase: spec update before code, live test through godot-ai,
one commit (or a few) on `revision/instanced-multiplayer`, decisions logged, no push.

| Phase | Content | Sections |
|---|---|---|
| Q0 | Technical cleanup; `independent` faction; start at Station 1 | 5, 9 (not replicas) |
| Q1 | Location kinds as data (`content/location_kinds/<id>/kind.tres`): generation rules, background layer list, spawn tables, lighting override; migrate the 5 kinds; generation output unchanged (LocationSeedCheck) | 1 |
| Q2 | Backgrounds from system + kind (nebula per system, planet, star body near star, parallax layers); star lights per star with falloff floor and elevation clamp | 1 |
| Q3 | Instant galaxy/system map open and close; system map window ~80%, clickable dots, orbits, belt rings, star(s), current location | 2 |
| Q4 | In-system flip-and-burn: sqrt travel time (1 AU = 5 s, 1 AU = 10,000 map units), transit map position, retarget mid-flight (stop then re-burn), streak effect with only the warping ships shown, flip at midpoint, camera frames the formation, system map transit marker with ETA and flip point, session players see transit markers | 3 |
| Q5 | Interstellar fold transition; galaxy map route display; escorts within 3 km jump | 4 |
| Q6 | Arrival banner; pip selected state; drag-select box with preview | 6, 7 |
| Q7 | Remote replica polish (speed, turret aim, heat, muzzle flashes) | 9 |

---

# Pre-merge fixes (user report 2026-11-27)

| Item | Content | Status |
|---|---|---|
| F1 | Camera zoom stays the same after an in-system warp and a fold jump | done (5f72208) |
| F2 | Escorts form up in warp formation before the warp starts (timeout from data) | done (5f72208) |
| F3 | AI flight per `docs/spec/system-ai/system-ai_pilot.md`: no sideways slide | done (AIPilot, see decisions_log 2026-11-27 F3) |
| F4 | Group movement as a unit (below) | done (a69de82) |
| F5 | Warp interrupt by summed damage (charge + forming-up hold, shield hits count); HUD shows `WARP INTERRUPTED: <reason>` / `WARP REJECTED: <reason>`; LocationWarpTest ends with SUMMARY + DONE; WarpInterruptCheck | done (cae349d) |

Finding for F3: `system-ai_pilot.md` (AIPilot) was specified but never built on any branch.
`AIController._flight_update` on `main` and on this branch thrusts with strafe straight at the
destination, so ships slide sideways. This is not a regression of this branch.

## F4 group movement (user decisions 2026-11-27)
- A move order to a selection moves it as a unit: one path for a leader, the other ships hold
  formation offsets around it. Leader = the player ship if selected, else the first selected ship
  in the escort queue.
- A move order to the player ship alone in tactical mode: escorts in the queue follow it in
  formation (as in pilot mode). Escorts with their own orders keep those orders.
- Group speed = speed of the slowest ship.
- Obstacles (asteroids, stations): the leader's path goes around large obstacles. A ship whose
  slot is blocked dodges by itself, then goes back to its slot. Only that ship computes avoidance.
- The player ship stays orderable like any fleet ship (fleet command spec §5.9, N-20 unchanged).
