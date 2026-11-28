# Instance Isolation
*Tier 2 — System Spec. Status: written 2026-11-24 (revision P1). `net_id` and
`EntityRegistry` in P2; physics spaces, buses and per-instance pools in P4. Source:
`docs/plan/revision_plan.md` §3.2–§3.4, §3.6, decision D5.*

---

## 1. Overview

The server can run several location instances in one process (D5). Each instance must be
fully isolated: its own physics space, its own signals, its own projectiles and damage, its
own entity lookup. Nothing in instance A can see, hit, or hear instance B.

---

## 2. Node Tree (server)

As built in P4 (2026-11-24). The P1 draft had a `LocationInstance` node that wraps the
`SubViewport`; the build makes the instance root itself the `LocationInstance` (same nodes,
one level less):

```
LocationManager
└── SubViewport "sol_start__station_1"           # world_3d = new World3D → own physics space
    └── LocationInstance (Node3D)                # instance root; lifecycle state; metas
        ├── EntityRegistry                       # net_id → node for this instance
        ├── LocationEventBus                     # instance-scoped signals + request routing
        ├── ProjectileManager (C#)               # one pool per instance
        ├── GuidedProjectilePool
        ├── DamageResolver
        ├── LocationBoundary
        ├── Backdrop (star, planets: visual only)
        └── Ships / Asteroids / Debris / Stations
```

- `ProjectileManager` and `DamageResolver` are not autoloads from P4.
- The instance root carries two metas: `entity_registry` and `location_event_bus`.
  `EntityRegistry.of(node)` and `LocationEventBus.of(node)` walk up to the first ancestor with
  the meta. No `/root` paths.
- `LocationInstance.install_services(root, registry)` creates the bus and the three combat
  services on an instance root. `LocationInstance.create()` uses it for real instances.
- **Default instance (test scenes):** when `of()` finds no instance root, it falls back to the
  current scene. The first call installs the services on the scene root and shows its bus
  through `InstanceRelay`. Single-scene test scenes (PilotLoopTest, CombatTest) therefore run
  as one instance with no extra setup.
- Nodes outside any instance (autoloads, fleet-command layer, camera, HUD) resolve the **shown**
  instance: `LocationManager` points the scene root's two metas at the shown instance
  (`system-locations.md §3.1`).

### 2.1 Rendering

- Every instance `SubViewport` has `render_target_update_mode = DISABLED`. It never renders.
- The client shows an instance by setting the root viewport's `world_3d` to that instance's
  `World3D` (`get_tree().root.world_3d = viewport.world_3d`). The main camera, effects, sky and
  environment under the root then live in the shown instance's world and render it. They also
  share its physics space, so camera picking (`TacticalInputHandler`, `GameCamera`) queries the
  shown instance.
- `GameCamera`'s celestial (backdrop) `SubViewport` has no `world_3d` of its own, but an
  inheriting SubViewport keeps the world it entered the tree with. So on each
  `shown_location_changed` `GameCamera` sets its `world_3d` to the root viewport's world
  explicitly (Q2).
- A dedicated server shows none and never touches the root world.

### 2.2 PROTOTYPE-VERIFY (first task of P4) — result 2026-11-24: PASS

Script: `test/InstancePrototypeCheck.gd`
(`Godot --headless --fixed-fps 60 --path . --script res://test/InstancePrototypeCheck.gd`).
Godot 4.7.2, Jolt. Four `SubViewport`s, each with `world_3d = World3D.new()` and
`render_target_update_mode = DISABLED`, 400 rigid bodies per space.

| Check | Result |
|---|---|
| 1. Each `SubViewport` gets its own `World3D` and physics space (and none is the root's) | PASS |
| 2. Jolt steps every space while its viewport's rendering is disabled | PASS (bodies at 5 m/s moved 9 m in 120 frames) |
| 3. `Area3D` overlap and ray queries never see another space | PASS (own 5 bodies, foreign 0; a ray in space A hits only A) |
| 4. Cost of 4 active spaces × 400 bodies (whole physics frame, unpaced) | median 2.12 ms |
| 5. `PhysicsServer3D.space_set_active(space, false)` stops stepping a space | PASS (dz = 0) |
| 6. Setting `root.world_3d` to an instance world moves root nodes into that space | PASS |
| Sleeping cost: 1 active + 3 sleeping spaces, same bodies | median 0.51 ms (≈ one active space; sleeping ≈ 0) |

The fallback (`PhysicsServer3D.space_create()` per body) is not needed. `world_3d = World3D.new()`
is used instead of `own_world_3d = true`: same isolation, and the `World3D` is reachable
through `viewport.world_3d`, which the root-world swap (§2.1) needs.

## 3. `LocationEventBus`

- One per instance (`gameplay/world/LocationEventBus.gd`). Declares the instance signals of
  `SIGNAL_CATALOG.md` Block B.
- Systems inside the instance get it with `LocationEventBus.of(self)` in `_ready()`.
- `InstanceRelay` (client, `gameplay/net/InstanceRelay.gd`, static). **P4:** connects to the shown
  instance's bus and re-emits the `I+M` signals on `GameEventBus` (`core_spec.md §5.1`).
  **P5:** it no longer connects to any bus. Its source is the server event stream:
  `SnapshotServer` forwards the events of the peer's instance and `InstanceRelay.receive()`
  re-emits them (`system-netcode.md §5.1.1`). The P4 text below describes the P4 form. It
  disconnects from the old bus before switching. After it connects, it re-emits `ship_spawned`
  for every ship already in the shown instance, so client systems learn about ships that spawned
  while the instance was not shown (`EffectsService` caches are idempotent).
- **Request routing (P4 form of `RequestRouter`; replaced in P5 by `RequestRouter`, `system-netcode.md §4`):** each `LocationEventBus` connects to the
  `G→I` requests on `GameEventBus` that name ships (`request_tactical_move`, `_attack`, `_mine`,
  `_dock`, `_stop`, `request_formation_destination`) and re-emits them on itself with only the
  ship ids that its own registry holds (nothing if none). The ownership check and the single
  server-side `RequestRouter` come in P5. Requests that name no instance ships
  (`set_stance`, escort-queue requests) are heard by the global fleet-command layer on
  `GameEventBus` and are not routed.
- **Fleet-command layer from P5:** `EscortQueue`, `StanceController` and `FormationController`
  are per-player children of the server `PlayerRecord`. They hear ship events from every
  instance bus (through `Session`) and send orders through `RequestRouter`, so they work for
  ships in any instance. AI stance is pushed to the ship as `ship_stance_changed(ship_id,
  stance)` on its instance bus (`AIController` keeps its own copy; no global lookup).
  `SelectionState` is client UI and stays in the fleet-command scene.
- **Fleet-command layer in P4:** `EscortQueue`, `FormationController`, `SelectionState` and the
  `StanceController` autoload stay outside instances (per-player data, moved server-side in P5).
  They listen to the client mirror and emit `G→I` requests and `escort_*` signals on
  `GameEventBus`. In single player the player's fleet is in the shown instance.

---

## 4. `net_id` and `EntityRegistry`

### 4.1 `net_id`

- Every networked entity (ship, asteroid, debris, station, guided projectile) gets a `net_id`
  at spawn: a positive `int`, unique for the whole session, never reused.
- The server assigns ids from one session counter. A ship keeps its `net_id` through warp
  transfers.
- Clients receive the `net_id` in the spawn event and use the same value.
- `net_id` replaces `get_instance_id()` / `instance_from_id()` for every cross-system entity
  reference: signal arguments, orders, AI targets, escort queues, stance tables, projectile
  owners. Known uses to replace: `DamageResolver`, `AIController`, `FormationController`,
  `EscortPanel`, `GuidedProjectilePool`, `StanceController`.

### 4.2 `EntityRegistry`

One per instance. API (names are contract):

| Method | Meaning |
|---|---|
| `register(node, kind: StringName) -> int` | Assign (server) or record (client) a `net_id`; returns it |
| `unregister(net_id)` | Called on `tree_exiting` |
| `get_entity(net_id) -> Node` | `null` if gone. Callers must null-check. (Named `get_node` until 2026-11-24; renamed because `Node.get_node()` cannot be overridden in GDScript — decisions_log P2) |
| `query(kind: StringName) -> Array` | All live entities of a kind: `ship`, `asteroid`, `station`, `backdrop` (debris is not registered) |
| `query_radius(kind, center: Vector3, radius: float) -> Array` | Kind within an XZ distance |
| `static of(context: Node) -> EntityRegistry` | The registry of the instance that holds `context` (the instance-root helper) |
| `static id_of(node) -> int` | The node's `net_id`, or 0 |

The registry lives on the instance root as the meta `entity_registry` (and as a child node
named `EntityRegistry`). `of()` walks up from `context` to the first ancestor with that meta.
Before P4 there is one instance: `of()` falls back to the current scene and creates its
registry on first use. Nodes outside the instance (autoloads such as `ProjectileManager`)
get the same registry. `SpaceBody` (ships, asteroids) stores `net_id` as a property; other
registered nodes store it as the `net_id` meta.

Extra kind: `backdrop` (the instance `LocationBackdrop` root, registered by `LocationInstance`;
`GameCamera` hides it and fades its star lights while the galaxy map is open). The `star` and
`solar_system` kinds are gone (Q2, P3).
From P3 several instances exist; see `system-locations.md §3.1` for how `of()` resolves the
shown instance for nodes outside any instance.

`EntityRegistry` replaces global group queries (`"ships"`, `"stars"`, `"world"`, `"player"`).
Known uses: `Radar.gd`, `GuidedProjectilePool.gd`, `WarpDrive.gd`,
`GameCamera.gd` (4 places), `ShipFactory.gd`, `TacticalInputHandler.gd`,
`GameOrchestrator.gd` (plan §3.4). Client systems query the shown instance's registry through
`InstanceRelay`.

The local player is found through the local player view (`system-netcode.md §3`), not the
`"player"` group.

---

## 5. Per-Instance Services

| Service | Before | After (P4) |
|---|---|---|
| `ProjectileManager` (C#) | Autoload | One node per instance; pools sized from config |
| `GuidedProjectilePool` | Node under the autoload | One per instance |
| `DamageResolver` | Autoload | One per instance; sole listener of its bus's `projectile_impact` |
| Metrics | `ProjectileManager.active_count` written by two pools | `ProjectileManager.dumb_active_count` and `ProjectileManager.guided_active_count` (N-07), summed over instances |

- Counts are summed with `PerformanceMonitor.add_count(metric, delta)`: each pool adds the
  change of its own count and removes its share when it leaves the tree.
- Timings (`ProjectileManager.dumb_update`, `.guided_update`, `.collision_checks`) are per
  call, so with several active instances they are the average per instance, not the frame sum.
- **Lost radius (deferred from P3):** each pool gets `lost_radius = radius + lost_margin` from
  its instance. A dumb or guided projectile past that XZ distance from the location centre is
  despawned. `0` (default instance) disables the check.
- `GuidedProjectilePool` had no instance anywhere before P4 (missiles were requested but never
  spawned); it is now created per instance.

`EffectsService` stays a client autoload. It hears only the mirror on `GameEventBus`, so it
shows only the shown instance. On `shown_location_changed` it stops its warp-field effects;
engine plumes belong to their ships and pooled one-shot atoms expire within their lifetime.

---

## 6. Signals

No new bus signals. This spec moves existing signals to `LocationEventBus` per the scope
table in `system-game_event_bus/system-game_event_bus.md`.

---

## 7. Performance Instrumentation

Existing count metrics keep their names and are summed over instances; timings are per call
(§5). `LocationManager.*` metrics are defined in `system-locations/system-locations.md §9`.
Exit target: a sleeping instance costs about 0 ms per frame. A sleeping instance has its
`SubViewport` process-disabled and its physics space inactive
(`PhysicsServer3D.space_set_active(space, false)`), so none of its nodes or bodies run.

---

## 8. Files

```
gameplay/world/LocationInstance.gd         P3; own SubViewport/World3D + services in P4
gameplay/world/LocationEventBus.gd         new (P4)
gameplay/world/EntityRegistry.gd           new (P2; per instance from P4)
gameplay/net/InstanceRelay.gd              new (P4)
gameplay/weapons/ProjectileManager.cs      no longer an autoload (P4)
gameplay/weapons/DamageResolver.gd         no longer an autoload (P4)
project.godot                              autoload entries removed (P4)
test/InstanceIsolationTest.tscn            new (P4 exit test)
test/InstancePrototypeCheck.gd             new (P4 PROTOTYPE-VERIFY, headless)
```

---

## 9. Success Criteria

- [x] P2: no gameplay script uses `instance_from_id` for entity references or global groups for entity queries.
  (Not converted, deleted in P3: `ChunkStreamer` and `OriginShifter` group loops. Kept: `is_in_group()`
  tags on a node already in hand, such as `player_fleet` / `enemies`, and the client-only
  `game_camera` lookup in `GalaxyContainer`.)
- [x] P4: an AI battle runs in location B while the player flies in location A (`test/InstanceIsolationTest.tscn`).
- [x] P4: no signal, projectile, ray, or area overlap crosses instances (battle placed on the player's
  coordinates in B: 288 shots, 4 impacts / shield hits in B; 0 events on A's bus, 0 mirrored B events,
  player hull+shield unchanged; ray/area checks in `InstancePrototypeCheck`).
- [x] P4: a sleeping instance costs about 0 ms per frame (median frame cost B sleeping 11.55 ms vs
  B freed 11.82 ms; B active 14.46 ms; 0 B bus events while asleep).
- [x] P4: two projectile count metrics, no shared writer (`add_count` per pool).
