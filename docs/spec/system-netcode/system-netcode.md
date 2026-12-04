# Netcode — Integrated Server and Hosted Sessions
*Tier 2 — System Spec. Status: written 2026-11-24 (revision P1). Implemented in P5
(integrated server) and P6 (hosted sessions); measured in P7. Source:
`docs/plan/revision_plan.md` §3, §6, decisions D3–D8.*

Related: `system-instance_isolation.md` (instances, `net_id`), `system-command_input.md`
(`ShipCommand`), `system-locations/system-warp_transition.md`.

---

## 1. Overview

The game always runs through a server. The server owns all simulation. Clients send commands
and requests, and receive snapshots and events.

| Mode | Server | Clients | Transport |
|---|---|---|---|
| Single player | Same process as the client | Peer 1 only | `OfflineMultiplayerPeer` |
| Hosted session | The host's process | Host (peer 1) + remote peers | `ENetMultiplayerPeer`, direct IP |
| Dedicated server (P7) | Headless export of the same project | Remote peers only | `ENetMultiplayerPeer` |

In single player, commands and snapshots use the same API as a hosted game. They are
function calls, not packets. Client code cannot tell the difference.

Out of scope: persistent universe, distributed authority, host migration, external
databases, matchmaking, NAT punch-through, lobby browser, save / load
(`revision_plan.md §10`). Own-ship prediction is planned after P6 (§7).

---

## 2. Layers

```
CLIENT (every player, including the host)
  GameCamera, HUD, InputManager → CommandSender, EffectsService, StarField skybox
  InstanceRelay: shows ONE instance (the local player's)
        ▲ snapshots, spawns, fire events          │ commands, requests
        │                                         ▼
SERVER (host or dedicated; same code)
  Session: peers, PlayerRecords, ship ownership
  RequestRouter: checks sender ownership, routes G→I requests
  LocationManager: N × LocationInstance (physics, AI, weapons, damage)

CONTENT (read-only, every machine)
  ContentRegistry, data/*.tres, galaxy catalog
```

A dedicated server does not create the client branch, `EffectsService`, `UITokens`, or the
StarField skybox. The editor MCP autoloads are excluded from release and server exports.

---

## 3. Session (P5)

| Node / record | Side | Owns |
|---|---|---|
| `Session` | Server (and a thin client view) | Peer list, `PlayerRecord` per peer, ship ownership, join / leave |
| `PlayerRecord` | Server | `peer_id`, display name, ship identity, controlled ship `net_id`, owned ship `net_id`s, fleet layer (escort queue, stances, formation; N-14), current instance bus |
| `PlayerState` | Client | The local player view: game mode (mode owner, N-13) and the controlled ship. Kept as an autoload (§3.1) |

- Peer 1 is the server. In single player, peer 1 is also the only player.
- `StanceController` is not a global singleton; it is a child of each `PlayerRecord` (N-14).
- `session_started(is_server)` and `session_ended(reason)` are emitted on `GameEventBus`.
  `peer_joined(peer_id)` / `peer_left(peer_id)` are emitted on the server (P6).
- On `peer_left`, the server keeps the peer's ships under their autopilot AI for
  `disconnect_grace_sec`, then frees them (§3.1.1 Leave).

### 3.1 As built in P5 (2026-11-24)

| Part | Implementation |
|---|---|
| `Session` | Autoload `gameplay/net/Session.gd` (replaces the `StanceController` autoload). `_ready` sets `multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()` (peer 1), creates the peer-1 `PlayerRecord` from `world_config.orchestrator` (new game), emits `session_started(true)`. Owns the transport (§3.2), the server half of the command path (`system-command_input.md §3`), and two children: `RequestRouter` and `SnapshotServer`, plus the client-side `SnapshotClient` (not created on a dedicated server, P7) |
| `PlayerRecord` | Node, child of `Session`. `peer_id`, `display_name`, ship identity (`ship_class`, `ship_variant`, `faction`, `loadout`), controlled ship (`net_id` + server node), owned ship ids, the instance bus the peer is in, `pilot` (latest command flag), and the fleet children `EscortQueue`, `StanceController`, `FormationController` (N-14) |
| Local player view | The `PlayerState` autoload keeps its name (every client file uses it). It holds the game mode (mode owner, N-13) and the controlled ship resolved from the `net_id` the server sends. The identity / loadout fields and `new_game()` moved to `PlayerRecord` |
| Ownership (P5) | When `ship_spawned` arrives from any instance, a ship spawned with `is_player` becomes the controlled ship of the local peer, and it and every ship in group `player_fleet` become owned by the local peer. P6 spawn requests carry the owner peer instead |
| Peer location | The peer is in the instance of its controlled ship (set at that ship's `ship_spawned`). Before it has one, the peer is put in the first instance that becomes ready. When the peer's instance changes, the server sends `ship_spawned` for every ship already there |

The server learns about instances through `instance_bus_ready(bus)` on `GameEventBus`
(scope G, server-only), emitted by each `LocationEventBus` in `_ready`. Server systems outside
instances (`Session`, `RequestRouter`, `SnapshotServer`) connect to the bus signals they need.

### 3.1.1 As built in P6 (2026-11-24)

| Part | Implementation |
|---|---|
| Modes | `Session.mode`: `OFFLINE` (single player, `OfflineMultiplayerPeer`), `HOST` (`ENetMultiplayerPeer` server, peer 1, the host is also a player), `CLIENT` (`ENetMultiplayerPeer` client). `host(port)` swaps the peer of a running single-player game to an ENet server; peer 1 and every record stay. `join(ip, port)` drops the local records, sets an ENet client peer and reloads the current scene in client mode. `leave(reason)` closes the peer, returns to `OFFLINE` with a fresh peer-1 record and reloads the current scene (a new single-player game); `reason` is kept in `Session.last_message` for the UI |
| Command line | After `--`: `--host` (host on `default_port`), `--join <ip>` (join at start, no reload), `--port <n>`, `--sim-latency <ms>`, `--sim-jitter <ms>`, `--sim-loss <pct>` (override the `NetConfig` test settings for this process). Test scenes may read more flags (`--bot`) |
| UI | `ui/net/NetPanel.gd` (in `Main.tscn`, UITokens styles): status line, Host, IP field + Join, Leave, last message. F2 shows / hides it |
| Join | Server: `peer_connected` → new `PlayerRecord` (identity from `world_config.orchestrator`, name "Player <id>") → `peer_joined(peer_id)`. A full session (`max_peers` players including the host) refuses the peer. `LocationManager` spawns the peer's ship (`Ship.owner_peer` = peer) at the entry point of the **host's current location** nearest the host ship |
| Ownership | `Ship.owner_peer` (0 = none). `Session` gives a spawned ship to the record of `owner_peer`; a ship with owner 0 that is `is_player` or in `player_fleet` belongs to the server's own peer (single player and test scenes). The warp transfer record carries `owner_peer` |
| Leave | Server: `peer_disconnected` → `peer_left(peer_id)`; the record stops receiving and commanding; its controlled ship gets a neutral command and stays under its autopilot AI for `disconnect_grace_sec`, then every ship it owns is freed and the record is removed. Client: `server_disconnected` → `leave("Host left the session")` |
| Occupied instances (Option A) | The server simulates every instance a peer is in (`PlayerRecord.bus`). `LocationManager` wakes an instance when a peer enters it and puts it to sleep when its last peer leaves (system-locations.md §5.4). Each player's view shows its own location |
| View switch | `SnapshotServer.on_peer_moved` sends `LocationManager.client_enter(location_id)` to the peer. On the host's own peer it renders that server instance (`_show`); on a remote client it builds a **replica instance** (§5.3) |

### 3.1.2 Dedicated server (P7, 2026-11-25)

| Part | Implementation |
|---|---|
| Start | `-- --server`: `Session.dedicated` = true, `mode` = `HOST`, no peer-1 `PlayerRecord` (no local player, no ship). ENet allows `max_peers` clients (a listen host allows `max_peers − 1`: it is a player itself) |
| World | `LocationManager._start` activates the start location (`world_config.orchestrator.start_location_id`, `sol_start/station_1`; else the start system's arrival location) asleep and spawns no ship. The first joining peer gets its ship there (entry point 0) and wakes it (Option A); empty instances sleep and are freed as before |
| Client nodes | The scene is the normal `Main.tscn` (or a test scene with `--scene`). Client-side nodes (camera, HUD, `SnapshotClient`) stay and idle: no instance is shown on the server. `SnapshotClient` is kept because its node path is the RPC target of the snapshots |
| `--scene <res://….tscn>` | Runs that scene instead of the main scene (exported release templates refuse Godot's own scene argument). Server and clients must run the **same** scene: RPC targets are node paths (§3.2) |
| Export | `export_presets.cfg` preset "macOS Dedicated Server": `dedicated_server` = true (visual resources stripped), universal binary, code signing off (the built-in ad-hoc signer with hardened runtime made macOS kill the .NET binary at start), output `build/server/DeepMarchServer.app` (git-ignored). `application/run/flush_stdout_on_print` = true so server logs reach a redirected stdout. Requires the 4.7.2 .NET export templates and `import_etc2_astc` (an arm64/universal macOS export needs it) |
| Content in exports (N-09) | Resource paths are listed and checked with `ResourceLoader.list_directory` / `ResourceLoader.exists`, never `DirAccess` / `FileAccess.file_exists`: in an export, `.tres` become `.remap` entries and imported files (`.glb`) exist only as `.import` |

### 3.2 Transport (P5)

All client ↔ server traffic goes through `Session`:

- `to_server(method, args, reliable)` — the server method is called with the sender peer id first.
- `to_peer(peer_id, callable, args, reliable)` — the client callable is called on that peer.

Single player calls the target directly when `sim_latency_ms`, `sim_jitter_ms` and
`sim_loss_pct` are 0, so zero-lag play has the same frame timing as before. Otherwise messages
wait in a queue: due time = now + `sim_latency_ms` + random(0, `sim_jitter_ms`); a reliable
message never overtakes an earlier reliable message of the same direction; an unreliable
message is dropped with probability `sim_loss_pct`. The queue is pumped at the start of
`Session._physics_process` (priority −10, before the commands apply). P6 replaces the delivery
with `rpc_id` on `ENetMultiplayerPeer`; the callers do not change.

**P6 delivery:** a message to the local peer (the host's own player) is a direct call (or the lag
queue). A message to a remote peer goes through two RPCs on `Session`, `_net_r` (reliable) and
`_net_u` (unreliable), carrying the target node path, method name and arguments; the lag queue
applies before the RPC (so the lag mode also works on the real link). Trust rule on receive:
the server runs only methods named `server_*`, with the real sender id
(`multiplayer.get_remote_sender_id()`) first; a client runs only `client_*` methods and only from
peer 1. Endpoints are therefore named `server_*` / `client_*`; signal re-emits go through
`Session.client_emit(signal, args)` and the event stream through `Session.client_event`. A
remote client's own test settings delay (and, unreliable, drop) what it receives as well as
what it sends, so one client process tests lag on the real link. A remote client also holds
every downstream message except snapshots and pongs for `interp_delay_ms` before it runs it, so spawns, despawns, events and fire events line up with the interpolated replicas.
On ENet, `Net.bytes_out_per_sec` / `Net.bytes_in_per_sec` are the real wire bytes of this
process (ENet host statistics); offline they stay the P5 server-view estimate. Message sizes feed
`Net.bytes_out_per_sec` / `Net.bytes_in_per_sec`; a 1 s ping through the same path gives
`Net.rtt_ms`.

---

## 4. Authority

- The server simulates everything: physics, AI, weapons, projectiles, damage, spawns, warp.
- Every simulation write is guarded by `multiplayer.is_server()` or lives in a server-only node
  (`core_spec.md` rule 12).
- AI writes `Ship.input_*` directly on the server.
- Player ships get `Ship.input_*` from the latest `ShipCommand` of their owner
  (`system-command_input.md`). `Ship.gd` does not change.
- Requests that name ships (tactical orders, warp) pass through `RequestRouter`. It
  rejects any request whose sender does not own every named ship (N-16).

**`RequestRouter` (P5, `gameplay/net/RequestRouter.gd`, child of `Session`):**

| Half | Work |
|---|---|
| Client | Listens to the `G→I` requests on `GameEventBus` (`request_tactical_move` / `_attack` / `_mine` / `_dock` / `_stop` / `_set_stance` / `_set_escort_stance` / `_add_to_escort` / `_remove_from_escort`, `request_warp`, `request_warp_retarget` (Q4)) and sends each to the server (reliable) |
| Server | Checks that the sender owns every named ship (order targets such as `target_id` are not checked). A failed check is logged and dropped; a rejected warp also sends `warp_request_rejected("not_owner")` to the sender. Orders are noted on the sender's `PlayerRecord` (escort away-on-orders, the controlled ship's pending order for N-20) and emitted on each instance bus with only the ids that bus's registry holds (the P4 per-bus routing moved here). Stance and escort requests go to the sender's `PlayerRecord`. `request_warp` becomes `warp_requested(peer_id, ship, location_id)` on `GameEventBus` (G, server-only) for `LocationManager`, with the sender's controlled ship. `request_warp_retarget` names no ship (the sender's ship is in transit, in no instance): it becomes `warp_retarget_requested(peer_id, location_id)`; `LocationManager` checks that the sender has a transit (system-warp_transition.md §4.1) |

Server systems that issue orders themselves (escort fan-out, escort add → stop, formation,
N-20 cancel) use the router's server-side emit, which skips the ownership check.
- Jolt is not deterministic across machines (risk R4). There is no lockstep and no rollback
  for physics.

---

## 5. Replication

| Concern | Approach |
|---|---|
| Client → server commands | One `ShipCommand` per physics tick, unreliable-ordered (`system-command_input.md`) |
| Client → server requests | Warp, warp retarget, tactical orders: reliable RPC to the server. In single player, the same functions are called directly. A loadout request is not built (station and loadout are planned) |
| Server → client snapshots | Per instance, `snapshot_hz` (default 20). Sent only to peers in that instance |
| Spawns / despawns | Reliable events: `net_id`, class id, variant id, faction, loadout, owner peer. The client builds the ship with `ShipFactory` as a visual-only replica (frozen body, no AI, no weapons logic) |
| Projectiles | Fire events (D7): `SnapshotServer` forwards each `request_spawn_dumb`, `request_spawn_guided` and `hitscan_resolved` of the instance to its remote peers as `[signal, args, server time ms, firing hardpoint index]` (unreliable; hardpoint −1 for `hitscan_resolved`, Q7). The client delays it to render time and re-emits it in the replica instance, which simulates the projectile visuals locally. The server alone resolves hits → `projectile_impact` → damage → state in the next snapshot |
| Instance events | `I+M` signals of the client's instance are sent as reliable events (or folded into the snapshot when per-frame) and re-emitted by `InstanceRelay` on `GameEventBus` |
| Interpolation | Clients render remote entities `interp_delay_ms` (default 100) in the past, interpolated between the two surrounding snapshots |

### 5.1 Snapshot entry (per entity, quantized)

| Field | Encoding |
|---|---|
| `net_id` | `u32` |
| position X, Z | `f32` each (at the 100 km location radius, float32 steps are below 1 cm) |
| yaw | `u16` (2π / 65536) |
| linear velocity X, Z | `f16` each |
| angular velocity (Y) | `f16` |
| hull, shield fraction | `u8` each (0–255) |
| power fraction | `u8`, controlled ships of the receiving peer only |

Bodies that are asleep in Jolt are sent once when they fall asleep and again when they wake.
Far entities (beyond `snapshot_far_distance` from the receiving player) may be sent at a lower
rate (`snapshot_far_divisor`). Hull, shield and power come from the snapshot (N-10); the
per-frame `ship_*_changed` signals were deleted (R1a, A-2).

Encoding (P5): one header (`u32` server time ms, `u16` entry count) and fixed 23-byte entries
in the order above. **P7:** each snapshot goes out in parts of at most `SnapshotServer.PART_ENTRIES`
(52) entries, each with its own copy of the header (same time, part count), so every part fits
one ENet MTU with the rpc overhead and a lost fragment loses one part, not the whole snapshot.
The client accepts parts with the same time as the newest (`t < last` is dropped). The power byte is 0 except for the receiving peer's controlled ship, so
the stride stays fixed. Ships and asteroids are sent. `snapshot_far_divisor` applies beyond
`snapshot_far_distance` from the peer's controlled ship.

### 5.1.1 Events (P5)

`SnapshotServer` connects to every instance bus (through `instance_bus_ready`) and forwards the
mirrored `I+M` signals of the instance a peer is in to that peer (reliable). `I+M owner`
signals (`location_boundary_warning`, `loadout_changed`) go only to the ship's
owner. Docking state goes to the owner as a per-player event, not through the instance stream: `dock_state_changed(ship_id, state, info)` (`GameEventBus`, reliable, `Session.to_peer` ... `client_emit`, like `escort_queue_changed`; `system-docking.md §8.3`). `dock_complete` was removed: its ship argument is freed at the dock. Node arguments are sent as `net_id`. The client (`InstanceRelay.receive`) resolves them
in the shown instance's registry and re-emits the signal on `GameEventBus` with the same name
and arguments. An event whose first node argument no longer resolves is dropped, except
`ship_destroyed`, which is re-emitted with a null ship; `InstanceRelay.event_net_ids` holds
the raw ids of the event being re-emitted (EffectsService keys its explosion cache by
`net_id`). `navigation_order_completed` is not mirrored (the HUD polls the local ship, N-10).

Per-player events go from the server to the owner peer and are re-emitted on `GameEventBus`:
`escort_queue_changed`, `escort_stance_changed`, the controlled ship (`PlayerState` then emits
`player_ship_changed`), `warp_request_rejected`, `warp_transition_started` (jumps).

Transit events (Q4) go from the server to **every** peer and are re-emitted on `GameEventBus`:
`warp_transit_changed(transit)` on an in-system transit's start and on each retarget, and
`warp_transit_ended(net_id)` on arrival. `transit` is `WarpTransit.to_dict()` (~250 bytes: ids,
system, destination, stand-in list, legs, `elapsed`); clients sample positions from it on their
own clock (start = receive time − `elapsed`), so a moving map marker costs no per-frame traffic.
A peer that joins during a transit gets the active ones on join. While its fleet is in transit a
player's `PlayerRecord.bus` is null (no snapshots, no instance); the arrival spawn places it again.

### 5.1.2 Single-player presentation (P5, risk R8)

The host's client draws the shown instance world itself (shared nodes, no replicas): camera,
picking and radar read those nodes, and the HUD polls the local ship (N-10). Events and
commands use the server path with the artificial lag. `SnapshotClient` decodes every
snapshot, keeps a per-entity buffer and offers `sample(net_id)` (pose at
render time − `interp_delay_ms`); in P5 it feeds the metrics and the lag test. Replicas built
from spawn events and driven by `SnapshotClient` come with the first remote client (P6).

### 5.1.3 Weapon state (Q7)

At each snapshot tick `SnapshotServer` also sends every **remote** peer one weapon-state message
(unreliable, `SnapshotClient.client_weapons`): a `u32` server time ms header, then per ship:

| Field | Encoding |
|---|---|
| `net_id` | `u32` |
| payload length | `u8` |
| turret yaw, per turning hardpoint (not `fixed`, with a weapon) | `s8`: yaw of the weapon model from the hardpoint's base forward, ±π → ±127 (1.4° steps) |
| heat, per hardpoint with a weapon (receiving peer's controlled ship only) | `u8`: `heat_current / heat_capacity` (0–255) |

Hardpoint order is `Ship.get_hardpoints()` (weaponed hardpoints sorted by `hardpoint_id`), the same
on server and client because both build the ship from the same content. A ship with an empty
payload (no turning hardpoint, not the peer's ship) is not sent. A ship whose payload is the same
as the last one sent to that peer is skipped, except on every `snapshot_hz`-th tick (1 s refresh,
covers a lost packet). Far ships follow the snapshot's `snapshot_far_divisor` rule. A message
starts a new part above `SnapshotServer.WEAPON_PART_BYTES` (1200). Older messages (`t` < newest)
are dropped. The client sets the replica's turret yaw and heat at once (no interpolation); a replica
hardpoint does not cool or aim by itself.

Replica speed: the snapshot's linear velocity (§5.1) is kept with each sample; `SnapshotClient`
sets `Ship.replica_velocity` from the newest sample. `Ship.get_display_velocity()` returns it on a
replica and `linear_velocity` otherwise; the HUD speed and the camera lead read it.

### 5.3 Remote clients (P6)

| Concern | As built |
|---|---|
| Replica instance | `LocationManager` on a client builds one `LocationInstance` (replica mode) for the location it is told to enter: own `World3D`, registry, bus, `ProjectileManager`, `GuidedProjectilePool`, backdrop and stations; **no** `DamageResolver`, no `LocationBoundary`, no spawn tables (asteroids and ships come from the server). The previous replica instance is freed |
| Spawn / despawn | `SnapshotServer` sends `LocationManager.client_spawn(kind, net_id, data)` to every remote peer in the instance: when the peer enters (all ships and asteroids) and at each `ship_spawned`; and `client_despawn(net_id)` when a sent entity leaves the tree (destroyed, warped out, mined). Ship data: class, variant, faction, `is_player`, `owner_peer`, loadout, enemy / fleet groups, position, yaw. Asteroid data: size tier, position. Asteroids created after a peer entered are not replicated (none are in this revision) |
| Replicas | `ShipFactory.spawn_ship(..., replica = true)`: same visual assembly and `net_id`, `Ship.replica` true, body frozen (kinematic), no AI, no detection volume, ship physics process off. Asteroids are built by `LocationSpawner.spawn_asteroid` with the server `net_id`, frozen |
| Driving | `SnapshotClient` sets every replica's transform to `sample(net_id)` each frame, and hull / shield (and power for the controlled ship) from the newest entry. The own ship is a replica too and is interpolated like the others (§7). **P7:** once render time has passed an entity's newest sample and that pose is set, the entity is held (skipped) until a new sample arrives, so sleeping asteroids cost nothing per frame (client apply 5 ms → 1.6 ms per physics frame at 1000 entities). A replica ship also turns its physics processing off in `Ship._ready` (READY turned it back on after `ShipFactory` turned it off) |
| Fire events (D7, as built) | `SnapshotServer` forwards `request_spawn_dumb`, `request_spawn_guided` and `hitscan_resolved` of the instance to its remote peers (unreliable) as `LocationManager.client_fire(signal, args)`. The client emits them on the replica instance bus: its own projectile pools fly the visual projectiles and the replica `WeaponComponent` draws the beam. Client-side impacts do nothing (no `DamageResolver`, and the client bus is not mirrored); hits, damage and impact effects come from the server (`projectile_impact` on the server, `projectile_hit` / `effect_requested` / `ship_destroyed` through the event stream). This replaces the planned "net_id, hardpoint id, tick, seed" form: the spawn request already holds the muzzle position and velocity, so no client weapon state is needed | **Q7:** `client_fire(signal, args, server_ms, hp_index)`. The client delays each fire event by `clamp(server_ms − render_time, 0, interp_delay_ms)` (local clock at receipt), so the projectile, beam and flash start where the replica is drawn (without it a shot started `interp_delay_ms` of ship motion ahead of the gun). `hp_index` (dumb and guided spawns; −1 otherwise) is the firing hardpoint in `Ship.get_hardpoints()` order, found on the server as the hardpoint whose muzzle is nearest the spawn position; the client plays that hardpoint's muzzle flash. Pulse and beam flashes play from `hitscan_resolved` in the replica `WeaponComponent` (it already matches the hardpoint id); a replica beam flash stops when its beam timer runs out |
| Local ids | A client's local-only entities (backdrop, stars) take ids from `EntityRegistry.CLIENT_LOCAL_ID_BASE` (2^30) up, so they never collide with server ids |
| Controlled ship | `PlayerState.client_set_controlled(net_id)` keeps the id and resolves it when the replica exists and is in the tree (it may arrive before the replica) |
| Host | The host's own player still draws the shared server world (§5.1.2). It gets no spawn, despawn or fire messages |

Known limits (P6), fixed in Q7: replica hardpoint heat and turret aim were not replicated; replica
bodies reported zero velocity (HUD speed read 0 on a client); muzzle flashes played only on the host.
Q7 adds the weapon-state message (§5.1.3), `Ship.replica_velocity` and the delayed fire events above.

### 5.2 `MultiplayerSynchronizer`

Allowed for the P5 prototype only. Expect to replace it with the custom snapshot of §5.1 for
the 250-ship budget (risk R2). The API seen by client systems does not change when it is
replaced.

---

## 6. Test Settings (P5)

`NetConfig` (`core/resources/NetConfig.gd`, data in `data/net_config.tres`, referenced from
`data/world_config.tres` as `net`). P2 created it with `command_timeout_ticks` only; the other
fields are added in P5:

| Property | Default | Meaning |
|---|---|---|
| `snapshot_hz` | 20 | Snapshot rate |
| `interp_delay_ms` | 100 | Client interpolation delay |
| `snapshot_far_distance` / `snapshot_far_divisor` | 25000 / 2 | Reduced rate for far entities |
| `sim_latency_ms` | 0 | Artificial one-way latency, applied in both directions, also in single player |
| `sim_jitter_ms` | 0 | Random extra latency |
| `sim_loss_pct` | 0 | Dropped unreliable packets |
| `default_port` | 7777 | ENet port |
| `max_peers` | 4 | Hosted session size for this revision |
| `disconnect_grace_sec` | 30 | Ships kept after a peer leaves |
| `command_timeout_ticks` | 10 | Ticks without a command before the server applies a neutral command (`system-command_input.md`) |

The artificial lag applies in single player too (risk R5). P5 exit: playable at
`sim_latency_ms` 150 with smooth remote ships.

---

## 7. Own-Ship Prediction (later)

Not in this revision's phases P5–P6. Until it exists, the own ship is interpolated like the
others. Acceptable for co-op at LAN or low ping. A separate spec covers it after P6.

---

## 8. Signals

| Signal | Args | Scope | Phase |
|---|---|---|---|
| `session_started` | `is_server: bool` | G | P5 |
| `instance_bus_ready` | `bus: Node` | G (server) | P5 |
| `warp_requested` | `peer_id: int, ship: Node, location_id: StringName` | G (server) | P5 |
| `warp_retarget_requested` | `peer_id: int, location_id: StringName` | G (server) | Q4 |
| `session_ended` | `reason: String` | G | P5 |
| `peer_joined` | `peer_id: int` | G (server) | P6 |
| `peer_left` | `peer_id: int` | G (server) | P6 |

Network messages (commands, snapshots, spawn events, fire events) are RPCs, not bus signals.

---

## 9. Performance Instrumentation

| Metric | Trigger |
|---|---|
| `Net.apply_commands` | Server: copy latest commands into ships, once per tick |
| `Net.snapshot_build` | Server: build and send all snapshots, once per send |
| `Net.snapshot_apply` | Client: apply snapshot and interpolate, once per frame |
| `Net.snapshot_bytes` | Size of the last snapshot sent (bytes) |
| `Net.bytes_out_per_sec` | Outgoing bytes per second |
| `Net.bytes_in_per_sec` | Incoming bytes per second |
| `Net.peer_count` | Connected peers |
| `Net.rtt_ms` | Client round-trip time to the server |

P7 records server ms, client ms and bandwidth per client at the D8 budget (§13).

---

## 10. Files

```
gameplay/net/Session.gd               new (P5)
gameplay/net/PlayerRecord.gd          new (P5)
gameplay/net/RequestRouter.gd         new (P5)
gameplay/net/SnapshotServer.gd        new (P5)
gameplay/net/SnapshotClient.gd        new (P5)
gameplay/net/InstanceRelay.gd         new (P4; source = server event stream in P5)
gameplay/net/CommandSender.gd         client half only from P5
core/resources/NetConfig.gd           P2; P5 fields added
core/services/PlayerState.gd          local player view from P5 (name kept)
gameplay/fleet_command/StanceController.gd, EscortQueue.gd, FormationController.gd
                                      per-player children of PlayerRecord (P5)
test/NetLagTest.tscn                  new (P5 exit run)
ui/net/NetPanel.gd                    new (P6 host / join UI)
test/HostedSessionTest.tscn / .gd     new (P6 exit run; client bot with --bot)
                                      P7: also the dedicated-server exit run (`--server`)
test/StressTest.tscn / .gd            new (P7 budget run: 250 AI ships + 1000 entities)
export_presets.cfg                    new (P7: macOS Dedicated Server preset)
```

---

## 11. Risks

| Risk | Mitigation |
|---|---|
| R2 bandwidth at 250 ships | Quantize (§5.1), send sleeping bodies once, lower rate for far entities, measure in P7 |
| R4 Jolt not deterministic | Server authority only |
| R5 zero latency hides bugs | `sim_latency_ms` from P5 |
| R8 listen-server host has zero ping | Accept for co-op; dedicated server for PvP |

---

## 12. Success Criteria

- [x] P5: single player runs only through the server API; playable at 150 ms artificial latency
      (`test/NetLagTest.tscn`, 2026-11-24: command delay ≈ 200 ms, remote-ship samples 0 pops in
      600 frames, render delay 247 ms = interp 100 + latency 150; host draws the shared world, §5.1.2).
- [x] P6: two players fight AI in one location; two players in different locations are both
      simulated by the host; one warps into the other's location and sees the same battle
      (`test/HostedSessionTest.tscn`, host in the editor + client process with `--join --bot`;
      2026-11-25, also with the client at 150 ms ±10, 1 % loss on the real ENet link: rtt ≈ 325 ms,
      same ship ids and positions within ~15 m on both sides; see decisions_log P6).
- [x] A client can never move or damage a ship it does not own (commands apply to the sender's controlled
      ship only; RequestRouter checks owners; the server runs only `server_*` methods from remote peers).
- [x] P7: dedicated server hosts a 4-player session; measured numbers logged (§13, decisions_log
      2026-11-25 P7).

---

## 13. Budget Measurement (P7, 2026-11-25)

`test/StressTest.tscn` (same scene in every process): the server fills the starting arrival location
to 250 AI ships (two sides, attack orders on each other, hull ×50 so counts stay) and 1000 physics
entities (750 asteroids), centred on the entry point where players join. Probe nodes at physics /
process priority ±10⁶ split each physics frame into scripts and the engine step;
`PerformanceMonitor.get_total_ms` gives per-frame sums. Apple M4 Pro, 14 cores. Means of 5 s windows,
t = 20–70 s (steady bandwidth: median, t = 30–70 s).

| Run | Server ms / physics frame (scripts + step) | AI | Thrust | Weapons | Proj. collisions | Snapshot build | Server out | Per client |
|---|---|---|---|---|---|---|---|---|
| Editor binary, 0 clients, before the detection fix | 14.4 (3.3 + 11.1), max 17.7 | 0.8 | 0.5 | 0.4 | — | — | — | — |
| Editor binary, 0 clients | 5.1 (4.5 + 0.6) | 1.1 | 0.6 | 0.5 | 0.5 | — | — | — |
| Editor binary, 1 client | 5.3 | 0.8 | 0.5 | 0.5 | 0.6 | 0.5 | 178 kB/s | 178 kB/s |
| Editor binary, 3 clients | 7.3 (max 14.7 at join) | 0.9 | 0.5 | 0.7 | 1.2 | 1.3 | 563 kB/s | 188 kB/s |
| **Exported release server, 1 client** | **4.2** (3.5 + 0.7), max 4.5 | 0.6 | 0.4 | 0.3 | 0.5 | 0.4 | 183 kB/s | 183 kB/s |
| **Exported release server, 3 clients** | **5.5** (4.6 + 0.9), max 5.8 | 0.6 | 0.4 | 0.5 | 0.6 | 1.0 | 543 kB/s | 181 kB/s |

Clients (editor binary, 1000 replicas, bot pilot): windowed 1280×720 with vsync off 115–118 fps;
physics-frame scripts 2.8–3.5 ms; `Net.snapshot_apply` 1.9–2.1 ms per physics frame (5 ms before
the held-replica change, §5.3); wire in 200–220 kB/s, out 7.5 kB/s (60 Hz commands). Snapshot:
5.8 kB per peer at 250 moving ships (sleeping asteroids sent once), in 5 MTU parts.
Opening volley: 250 ships firing together fill 3000–4000 dumb projectiles; collision sweeps then cost
13–16 ms per frame for a few seconds (≈ 4 µs per projectile) and the server drops to 45 Hz briefly.

