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

```
LocationManager
└── LocationInstance "sol_start/station_1"       # Node; holds lifecycle state
    └── SubViewport (own_world_3d = true)        # own World3D → own physics space
        └── World (Node3D)                       # the instance root
            ├── LocationEventBus                 # instance-scoped signals
            ├── EntityRegistry                   # net_id → node for this instance
            ├── ProjectileManager (C#)           # one pool per instance
            ├── GuidedProjectilePool
            ├── DamageResolver
            ├── LocationBoundary
            ├── Ships / Asteroids / Debris / Stations
            └── Backdrop anchor (client builds visuals here for the shown instance)
```

- `ProjectileManager` and `DamageResolver` stop being autoloads in P4.
- A server-side system finds its instance services through the instance root: it walks up to
  the nearest `World` that is an instance root, then reads its `LocationEventBus` and
  `EntityRegistry`. A small helper does this lookup once in `_ready()`. No `/root` paths.
- Before P4 there is one instance: the main world. The helper returns the main world's
  services, so P2/P3 code is written the same way.

### 2.1 Rendering

- On the server, `render_target_update_mode = DISABLED` for every instance viewport that is
  not the shown instance on this machine. A dedicated server shows none.
- On a client, the shown instance renders through the main camera.

### 2.2 PROTOTYPE-VERIFY (first task of P4)

Verify before building on it:

1. Each `SubViewport` with `own_world_3d = true` gets its own `World3D` and physics space.
2. Jolt steps every space while its viewport's rendering is disabled.
3. Bodies, `Area3D`s and ray queries in one space never see another space.
4. Cost of 4 active spaces, measured with the PerformanceMonitor.

If any check fails, use the fallback: create spaces with `PhysicsServer3D.space_create()` and
assign them per body. The rest of this spec does not change. Report the result with the
deviation protocol before continuing P4.

---

## 3. `LocationEventBus`

- One per instance. Declares the instance signals of `SIGNAL_CATALOG.md` Block B.
- Systems inside the instance connect to it in `_ready()` through the instance-root helper.
- `InstanceRelay` (client) connects to the shown instance's bus and re-emits `I+M` signals on
  `GameEventBus` (`core_spec.md §5.1`). It disconnects before switching.
- `RequestRouter` (server) re-emits `G→I` requests on the bus of the instance that holds the
  named ships.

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
| `query(kind: StringName) -> Array` | All live entities of a kind: `ship`, `asteroid`, `debris`, `station` |
| `query_radius(kind, center: Vector3, radius: float) -> Array` | Kind within an XZ distance |
| `static of(context: Node) -> EntityRegistry` | The registry of the instance that holds `context` (the instance-root helper) |
| `static id_of(node) -> int` | The node's `net_id`, or 0 |

The registry lives on the instance root as the meta `entity_registry` (and as a child node
named `EntityRegistry`). `of()` walks up from `context` to the first ancestor with that meta.
Before P4 there is one instance: `of()` falls back to the current scene and creates its
registry on first use. Nodes outside the instance (autoloads such as `ProjectileManager`)
get the same registry. `SpaceBody` (ships, asteroids) stores `net_id` as a property; other
registered nodes store it as the `net_id` meta.

Extra kinds: `star` (backdrop star, faded by `GameCamera` during the galaxy-map transition) and
`backdrop` (the instance backdrop root, hidden by `GameCamera` at the top of the ascent). From P3
`solar_system` is gone; these two are client visuals and move to the client side in P5.
From P3 several instances exist; see `system-locations.md §3.1` for how `of()` resolves the
shown instance for nodes outside any instance.

`EntityRegistry` replaces global group queries (`"ships"`, `"stars"`, `"world"`, `"player"`).
Known uses: `Radar.gd`, `GuidedProjectilePool.gd`, `Star.gd`, `WarpDrive.gd`,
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

`EffectsService` stays a client autoload. It hears only the mirror on `GameEventBus`, so it
shows only the shown instance. On `shown_location_changed` it clears active effects.

---

## 6. Signals

No new bus signals. This spec moves existing signals to `LocationEventBus` per the scope
table in `system-game_event_bus/system-game_event_bus.md`.

---

## 7. Performance Instrumentation

Existing metrics keep their names and are summed over instances. `LocationManager.*` metrics
are defined in `system-locations/system-locations.md §9`. Exit target: a sleeping instance
costs about 0 ms per frame.

---

## 8. Files

```
gameplay/world/LocationInstance.gd/.tscn   new (P4)
gameplay/world/LocationEventBus.gd         new (P4)
gameplay/world/EntityRegistry.gd           new (P2; per instance from P4)
gameplay/net/InstanceRelay.gd              new (P4)
gameplay/weapons/ProjectileManager.cs      no longer an autoload (P4)
gameplay/weapons/DamageResolver.gd         no longer an autoload (P4)
project.godot                              autoload entries removed (P4)
test/InstanceIsolationTest.tscn            new (P4 exit test)
```

---

## 9. Success Criteria

- [x] P2: no gameplay script uses `instance_from_id` for entity references or global groups for entity queries.
  (Not converted, deleted in P3: `ChunkStreamer` and `OriginShifter` group loops. Kept: `is_in_group()`
  tags on a node already in hand, such as `player_fleet` / `enemies`, and the client-only
  `game_camera` lookup in `GalaxyContainer`.)
- [ ] P4: an AI battle runs in location B while the player flies in location A (test scene).
- [ ] P4: no signal, projectile, ray, or area overlap crosses instances.
- [ ] P4: a sleeping instance costs about 0 ms per frame.
- [ ] P4: two projectile count metrics, no shared writer.
