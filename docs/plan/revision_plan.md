# All Space — Revision Plan: Instanced Locations + Integrated Server

Status: **Approved** 2026-11-24 (audit items N-01 to N-17 decided). P0 and P1 done; P1 specs await user approval (P1 exit).
Audit companion: `docs/plan/audit_findings.md` (fixes made and items that need decisions).

This plan replaces the large, chunk-streamed solar system with small instanced
locations. It also makes the game run through a server from day one, so
multiplayer becomes a change of connection type, not a rewrite.

---

## 1. Locked Decisions

| # | Decision |
|---|---|
| D1 | A star system is a set of **locations**. Players warp between locations. Only occupied locations simulate. |
| D2 | No chunk streaming. `ChunkStreamer`, `OriginShifter` and the `Vector2i` chunk-grid rule are deleted. |
| D3 | **Integrated server** from day one. Single player runs the server in the same process through `OfflineMultiplayerPeer`. |
| D4 | **Hosted sessions first.** A player hosts with `ENetMultiplayerPeer`. A headless dedicated server is the same project, exported later. |
| D5 | **Authority Option A.** The host simulates every occupied location. Each location has its own physics space. |
| D6 | **Server authority.** Clients send commands. The server simulates. Own-ship prediction comes later. |
| D7 | **Projectiles replicate as fire events.** Clients simulate projectiles locally. The server alone decides hits. |
| D8 | **Budget per location:** 1000 physics entities, 250 active ships. These are targets. Phase P7 measures them. |

---

## 2. Vocabulary

| Term | Meaning |
|---|---|
| **Galaxy** | All star systems. Data only. Owned by `StarField`. |
| **System** | One star and its locations. Data only. No live physics. |
| **Location** | One place in a system where play happens: station, belt, planet orbit, gate, wreck site. Defined by a `LocationDefinition` resource. |
| **Instance** | One running copy of a location. It has a physics space, entities and players. |
| **System map** | The view of one system. The player selects a location here to warp. |
| **Galaxy map** | The view of all systems. The player selects a system here to jump. |
| **Arrival location** | The location where a ship appears after an interstellar jump. |
| **Warp transition** | Leaving one instance and entering another. Hidden by the warp effect. |
| **Session** | One game run. It owns all peers and all instances. |
| **Peer** | One connected client. Peer 1 is the server. In single player, the server and the only client are both peer 1. |
| **Command** | One tick of player intent: thrust, strafe, aim point, fire groups. Clients send commands. The server applies them. |
| **Snapshot** | The server's state of entities in one instance, sent to the clients in that instance. |
| **Net ID** | A stable integer ID for an entity. The same on every machine. Replaces `get_instance_id()` for cross-system references. |
| **Entity budget** | The maximum entity counts per instance (D8). |

---

## 3. Target Architecture

### 3.1 Layers

```
┌──────────────────────────────────────────────────────────────┐
│ CLIENT (every player, including the host)                    │
│   Camera, HUD, input → Command, EffectsService, StarField     │
│   Shows ONE instance: the one the local player is in         │
└───────────────▲───────────────────────────┬──────────────────┘
      snapshots, fire events, spawns   commands, warp requests
┌───────────────┴───────────────────────────▼──────────────────┐
│ SERVER (host or dedicated; same code)                        │
│   Session: peers, players, ship ownership                    │
│   LocationManager: create / sleep / free instances           │
│   N × LocationInstance: physics, AI, weapons, damage         │
└──────────────────────────────────────────────────────────────┘
┌──────────────────────────────────────────────────────────────┐
│ CONTENT (read-only, every machine)                           │
│   ContentRegistry, data/*.tres, galaxy catalog               │
└──────────────────────────────────────────────────────────────┘
```

In single player, the server and the client are in one process. The
transport is `OfflineMultiplayerPeer`. Commands and snapshots still go
through the same API. They are function calls, not packets.

### 3.2 Node tree (server side)

```
Main
├── Session                      # peers, PlayerRecords, ship ownership
├── LocationManager              # instance lifecycle, warp routing
│   ├── LocationInstance "sol_start/station_1"
│   │   └── SubViewport (own_world_3d = true, render disabled on server)
│   │       └── World (Node3D)
│   │           ├── LocationEventBus      # instance-scoped gameplay signals
│   │           ├── EntityRegistry        # net_id → node, replaces global groups
│   │           ├── ProjectileManager     # one pool per instance
│   │           ├── DamageResolver
│   │           ├── Ships / Asteroids / Debris / Stations
│   │           └── Backdrop (star, planets: visual only)
│   └── LocationInstance "sol_start/belt_2"   # another occupied location
└── Client (absent on a dedicated server)
    ├── GameCamera, HUD, InputManager → CommandSender
    └── shows the local player's instance
```

**PROTOTYPE-VERIFY (P4):** Each `SubViewport` with `own_world_3d = true` has
its own `World3D`, so its own physics space. Jolt must step all spaces.
Rendering for unseen instances must be off
(`render_target_update_mode = DISABLED`). Verify that physics still runs
with rendering off, and measure the cost of 4 spaces.

Fallback if SubViewport fails: create spaces with `PhysicsServer3D.space_create()`
and assign them per body. This is more code. Use it only if needed.

### 3.3 Autoload audit

Current autoloads in `project.godot`, classified for the new model:

| Autoload | Class | Change |
|---|---|---|
| `PerformanceMonitor` | Global | Keep. Add an instance label to metrics later if needed. |
| `GameEventBus` | **Split** | Keep for client/UI and session signals. Move gameplay signals to a per-instance `LocationEventBus`. See §3.4. |
| `ContentRegistry` | Global / content | Keep. Read-only. Fix export-build scan risk (audit N-09). |
| `PlayerState` | **Per-player** | Replace with `Session` + one `PlayerRecord` per peer. Client keeps a thin "local player" view. **Done P5:** `Session` autoload + `PlayerRecord`; `PlayerState` kept by name as the local player view. |
| `EffectsService` | Client-only | Keep. Do not create on a dedicated server. Subscribe only to the shown instance. |
| `StanceController` | **Per-player** | Move into the player's fleet data on the server. One escort queue per player. **Done P5:** autoload removed; child of `PlayerRecord`. |
| `ProjectileManager` (C#) | **Per-instance** | Stop being an autoload. One node per `LocationInstance`. |
| `DamageResolver` | **Per-instance** | Stop being an autoload. One node per `LocationInstance`. |
| `GameBootstrap` | Global | Keep. |
| `UITokens` | Client-only | Keep. |
| `StarField` | Global data + client visuals | Split: catalog (data, every machine) and skybox (client only). |
| `MCPRuntimeBridge`, `_mcp_game_helper` | Editor tooling | Keep for development. Exclude from release and server exports. |

### 3.4 GameEventBus scoping — **amends core_spec §5**

Today, every system talks through one global bus. With two instances in one
process, a `projectile_impact` in location A would reach the damage resolver
of location B. This breaks D5.

New rule (to be written into `core_spec.md §5` **before** any code — spec-before-code):

- **`LocationEventBus`** — one per instance. Carries all combat, ship, AI,
  weapon, and tactical signals. Systems inside an instance find it through
  their instance root, not through `/root`.
- **`GameEventBus`** (global) — carries session, UI, mode, galaxy-map, and
  "local player" signals only.
- The client forwards signals of the **shown** instance to client systems
  (HUD, effects, radar). It does this through one relay, not through direct references.

The rule "signals are the only channel between systems" stays.
Only the scope of the bus changes.

Global group queries (`"ships"`, `"stars"`, `"world"`, `"player"`) have the
same problem. They are replaced by `EntityRegistry` queries per instance.
Found uses: `Radar.gd:91`, `GuidedProjectilePool.gd:300`, `Star.gd:248`,
`WarpDrive.gd:319`, `GameCamera.gd:146,428,485,653`, `ShipFactory.gd:127`,
`TacticalInputHandler.gd:90`, `GameOrchestrator.gd:314`.

### 3.5 Input → Command refactor

Today, input writes directly into the ship:

- `InputManager._route_pilot_input()` writes `input_forward`, `input_strafe`, `input_aim_target`.
- `InputManager._unhandled_input()` writes `input_fire[]`.
- `GameCamera.gd:823` and `TacticalInputHandler.gd` read `Input` directly.
- `GameOrchestrator._execute_transition()` writes ship inputs for the warp cinematic.

Target:

1. New `ShipCommand` (thrust, strafe, aim point, fire mask, tick number).
2. `InputManager` builds one `ShipCommand` per physics tick and sends it to the server.
3. The server stores the latest command per owned ship and copies it into
   `Ship.input_*` before the physics step. `Ship.gd` does not change.
4. AI keeps writing `Ship.input_*` directly on the server. AI is server-side.
5. Tactical orders already travel as `request_tactical_*` signals. They become
   server requests with a sender peer check (a player can only order its own ships).
6. Camera input stays client-only. It never touches the simulation.

### 3.6 Entity identity

`get_instance_id()` and `instance_from_id()` are used as entity IDs today
(`DamageResolver`, `AIController`, `FormationController`, `EscortPanel`,
`GuidedProjectilePool`, `StanceController`). These IDs differ on every machine.

Target: every networked entity gets a `net_id` from `EntityRegistry` at spawn.
Signals and orders carry `net_id`. Each machine resolves `net_id → node` locally.

---

## 4. Location Model

### 4.1 `LocationDefinition` (.tres)

```
class_name LocationDefinition extends Resource
@export var id: StringName              # "sol_start/station_1"
@export var system_id: StringName
@export var kind: StringName            # station, belt, planet_orbit, gate, arrival, site
@export var display_name: String
@export var system_position: Vector3    # position on the system map (Y = 0)
@export var radius: float               # playable radius; see audit N-02
@export var backdrop: Dictionary        # star/planet visual placement, no physics
@export var spawn_tables: Array         # enemy, asteroid, debris spawns
@export var entry_points: Array         # where warping ships appear
@export var entity_budget_override: int = 0
```

### 4.2 Generation

`SolarSystemGenerator.generate()` already outputs a manifest of stars,
planets, belts and stations. It changes to output a list of
`LocationDefinition` records:

- Each station → one `station` location.
- Each belt → one or more `belt` locations.
- Each planet → one `planet_orbit` location (planet as backdrop).
- One `arrival` location per system (near the star, outside the exclusion radius).
- Optional `site` locations from archetype weights (wrecks, anomalies).

Generation is deterministic from `galaxy_seed + system_id`, as it is now.
Hand-authored locations are `.tres` files under `content/locations/<id>/location.tres`.
They override generated ones with the same id. No code change is needed to add one.

### 4.3 What a location contains

- Physics entities: ships, asteroids, debris, station collision. Max 1000.
- Backdrop: star, planets, nebula. Visual only, client only. No physics.
- A soft boundary at `radius`. Behavior is a decision (audit N-02).

### 4.4 Instance lifecycle

```
DORMANT ──first player warps in──▶ ACTIVE ──last player leaves──▶ SLEEPING
   ▲                                                              │
   └──────────────── timeout (decision N-04) ◀────────────────────┘
```

- **ACTIVE:** physics and AI run.
- **SLEEPING:** physics paused (`SubViewport` process mode disabled). State kept in memory.
- **DORMANT:** freed. Next activation regenerates from the definition.

---

## 5. Warp Transition Flow

### 5.1 In-system warp (location → location)

1. Player opens the system map and selects a location.
2. Client sends `request_warp(location_id)` to the server.
3. Server checks: not in combat lock, warp drive charged, location valid.
4. Ship charges (`WarpDrive` charge/interrupt logic is kept).
5. Server removes the ship from instance A and activates instance B if needed.
6. Server spawns the ship at an entry point of B. It keeps hull, shield, power, loadout.
7. Client plays the warp effect, swaps the shown instance, and plays the arrival.
8. If A has no players left, A goes to SLEEPING.

Travel time is a decision (audit N-03).

### 5.2 Interstellar jump (system → system)

1. Player opens the galaxy map and selects a reachable system (existing `warp_range` rule).
2. Same flow as 5.1. The destination is the **arrival location** of the target system.
3. The existing galaxy-map camera transition stays a client visual.

### 5.3 What is removed

- `WarpDrive` ACTIVE / DECELERATING high-speed travel inside a location.
  Charge, interrupt and the state machine for charging stay.
- `GameOrchestrator._execute_transition()` cinematic that flies the ship
  15 000 units and teleports it. Replaced by 5.1.

---

## 6. Netcode Architecture (hosted sessions)

| Concern | Approach |
|---|---|
| Transport | Godot high-level multiplayer. `OfflineMultiplayerPeer` (single player), `ENetMultiplayerPeer` (hosted). |
| Authority | Server (peer 1) owns all simulation. `multiplayer.is_server()` guards every simulation write. |
| Client → server | `ShipCommand` each tick, unreliable-ordered. Warp, tactical orders, loadout: reliable RPC. |
| Server → client | Per-instance snapshot at 20 Hz: net_id, position XZ, yaw, velocity XZ, angular velocity, hull/shield. Quantized. Only to peers in that instance. |
| Spawns / despawns | Reliable events with net_id, class, variant, faction, loadout. Client builds the ship with `ShipFactory` (visual only, frozen body). |
| Projectiles | `weapon_fired` event (net_id, hardpoint, tick, seed). Clients simulate visuals. Server alone resolves hits → `projectile_impact` → damage → state in snapshot. |
| Interpolation | Clients render remote entities 100 ms in the past, interpolated between snapshots. |
| Own-ship prediction | **Later** (after P6). Until then the own ship is interpolated like others. Acceptable for co-op at LAN / low ping. |
| Testing | Artificial lag and loss setting from day one (P5). |

`MultiplayerSynchronizer` is acceptable for the prototype. Expect to
replace it with a custom snapshot for the 250-ship budget (audit risk R2).

---

## 7. Engine and Dependency Upgrade

| Item | Now | Target | Note |
|---|---|---|---|
| Godot | 4.7.2 stable (`Godot.NET.Sdk/4.7.2`) | Stay on 4.7.2 | 4.8 is in beta 4 (2026-11-18). Upgrade in its own step after 4.8 stable. Re-check before P0 ends. |
| .NET target | `net8.0` | `net10.0` | .NET 8 LTS support ended 2026-11-10. .NET SDK 10.0.301 is installed. Verify Godot 4.7 builds with `net10.0` (P0). |
| `addons/godot_ai` | 2.6.1 | Latest | Editor tooling. Check its release notes for 4.7 support. |
| `addons/godot_dotnet_mcp` | 1.1.2 | Latest | Same. |
| `All Space.csproj.old.1` | Stray Godot backup | Delete | Now ignored by `.gitignore`. Delete needs user approval. |
| `assets/blender/axum-light-craft_backup_pre_rules.blend` | Untracked backup | User decides | Not touched. |

---

## 8. Phases

Each phase ends with a working game. Each phase starts with its spec update
(spec-before-code). Do not start a phase until the previous exit criteria pass.

### P0 — Housekeeping and upgrade
- Commit the current audit fixes.
- Retarget to `net10.0`. Update both MCP addons. Delete stray backups (user approval).
- Re-check Godot 4.8 status. Do not upgrade to a beta.
- **Exit:** project opens and builds with no errors. All test scenes in `CLAUDE.md` run.

### P1 — Specs
- `core_spec.md §5` bus scoping (§3.4). §2 / Hard Constraints: remove the `Vector2i` chunk-grid permission.
- New `docs/spec/system-locations/system-locations.md` (§4, §5).
- New `docs/spec/system-netcode/system-netcode.md` (§3, §6).
- Update `SIGNAL_CATALOG.md`: mark each signal as instance or global.
- Add new metric names to `core_spec.md §7` (`LocationManager.*`, `Net.*`).
- Resolve decision items N-01 to N-06 in `audit_findings.md`.
- **Exit:** user approves the specs.

### P2 — Simulation / presentation split (single player, no network)
- `ShipCommand` + command path (§3.5).
- Mode state in one owner (audit N-13).
- `net_id` + `EntityRegistry` (§3.6). Replace global group queries.
- **Exit:** `PilotLoopTest` plays the same as before. No gameplay script reads `Input`.
  No gameplay script uses `instance_from_id` for entity references.

### P3 — Locations (single player)
- `LocationDefinition`, generator output (§4.2), system map UI, warp flow (§5.1, §5.2).
- Delete `ChunkStreamer`, `OriginShifter`, chunk signals, chunk config, `system-chunk_streamer` spec (archive it).
- Planets and stars become backdrop only.
- **Exit:** player warps between at least 3 locations in one system and jumps to a second system.
  No chunk code remains. Budget counters visible in `PerformanceOverlay`.

### P4 — Instance isolation
- `LocationInstance` with its own physics space (§3.2). PROTOTYPE-VERIFY first.
- `LocationEventBus`, per-instance `ProjectileManager` and `DamageResolver`.
- Instance lifecycle (§4.4).
- **Exit:** a test scene runs an AI battle in location B while the player flies in location A.
  No signal or projectile crosses instances. Sleeping instance costs ~0 ms.

### P5 — Integrated server
- `Session`, `PlayerRecord`, peer 1 = local player, `OfflineMultiplayerPeer`.
- Client receives state only through the snapshot/event API, even in single player.
- Artificial lag/loss setting.
- **Exit:** single player runs fully through the server API.
  With 150 ms artificial lag, the game is playable (remote ships smooth).

### P6 — Hosted sessions
- `ENetMultiplayerPeer` host/join (direct IP first). Spawn/despawn replication.
  Snapshots per instance. Fire events. Warp between instances for remote players.
- **Exit:** 2 players in the same location fight AI together.
  2 players in different locations, both simulated by the host.
  A player warps into the other's location and sees the same battle.

### P7 — Budget validation and dedicated server
- Stress scene: 1000 entities, 250 AI ships in one location. Measure server ms, client ms, bandwidth per client.
- Headless export of the server. Fix export issues (audit N-09).
- **Exit:** measured numbers recorded in `docs/decisions_log.md`.
  D8 confirmed or changed. Dedicated server hosts a 4-player session.

---

## 9. Risks

| # | Risk | Mitigation |
|---|---|---|
| R1 | SubViewport worlds do not give isolated physics with rendering off. | Prototype first in P4. Fallback: `PhysicsServer3D.space_create()`. |
| R2 | Bandwidth for 250 moving ships exceeds a home upload (≈ 10 Mbps for 4 clients at 1000 entities). | Quantize. Send sleeping bodies once. Lower snapshot rate for far entities. Measure in P7. |
| R3 | GDScript AI cost at 250 ships. | Stagger AI updates across ticks. `AIController.state_updates` already measured. |
| R4 | Jolt is not deterministic across machines. | Server authority only. No lockstep, no rollback for physics. |
| R5 | Zero latency in single player hides netcode bugs. | Artificial lag setting in P5. Test with it on. |
| R6 | Bus split touches almost every system. | Do it once in P4, after P2 removed global groups and instance IDs. |
| R7 | Exported builds may not find `.tres` content (binary conversion / `.remap`). | Verify in P0 with a test export. Audit N-09. |
| R8 | Listen-server host has zero ping. | Accept for co-op. Use dedicated servers for PvP. |

---

## 10. Out of Scope (this revision)

- Persistent shared universe (world exists with no players online).
- Distributed authority (each player simulates their own location).
- Host migration.
- SpacetimeDB or any external database.
- Matchmaking, NAT punch-through, lobby browser. Direct IP only.
- Own-ship client prediction (planned after P6).
- Save / load of a session (needs its own spec; depends on P5 `Session`).
