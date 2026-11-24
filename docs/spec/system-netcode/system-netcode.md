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
| `PlayerRecord` | Server | `peer_id`, display name, controlled ship `net_id`, owned ship `net_id`s, fleet data (escort queue, stances; N-14), current location id |
| Local player view | Client | The local peer id and controlled ship `net_id`. Replaces `PlayerState` |

- Peer 1 is the server. In single player, peer 1 is also the only player.
- `PlayerState` and `StanceController` stop being global singletons. Their data moves into the
  `PlayerRecord` (plan §3.3, N-14).
- `session_started(is_server)` and `session_ended(reason)` are emitted on `GameEventBus`.
  `peer_joined(peer_id)` / `peer_left(peer_id)` are emitted on the server (P6).
- On `peer_left`, the server keeps the peer's ships as AI-controlled for `disconnect_grace_sec`,
  then despawns them.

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
with `rpc_id` on `ENetMultiplayerPeer`; the callers do not change. Message sizes feed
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
- Requests that name ships (tactical orders, warp, loadout) pass through `RequestRouter`. It
  rejects any request whose sender does not own every named ship (N-16).

**`RequestRouter` (P5, `gameplay/net/RequestRouter.gd`, child of `Session`):**

| Half | Work |
|---|---|
| Client | Listens to the `G→I` requests on `GameEventBus` (`request_tactical_move` / `_attack` / `_mine` / `_dock` / `_stop` / `_set_stance` / `_set_escort_stance` / `_add_to_escort` / `_remove_from_escort`, `request_warp`) and sends each to the server (reliable) |
| Server | Checks that the sender owns every named ship (order targets such as `target_id` are not checked). A failed check is logged and dropped; a rejected warp also sends `warp_request_rejected("not_owner")` to the sender. Orders are noted on the sender's `PlayerRecord` (escort away-on-orders, the controlled ship's pending order for N-20) and emitted on each instance bus with only the ids that bus's registry holds (the P4 per-bus routing moved here). Stance and escort requests go to the sender's `PlayerRecord`. `request_warp` becomes `warp_requested(peer_id, ship, location_id)` on `GameEventBus` (G, server-only) for `LocationManager`, with the sender's controlled ship |

Server systems that issue orders themselves (escort fan-out, escort add → stop, formation,
N-20 cancel) use the router's server-side emit, which skips the ownership check.
- Jolt is not deterministic across machines (risk R4). There is no lockstep and no rollback
  for physics.

---

## 5. Replication

| Concern | Approach |
|---|---|
| Client → server commands | One `ShipCommand` per physics tick, unreliable-ordered (`system-command_input.md`) |
| Client → server requests | Warp, tactical orders, loadout: reliable RPC to the server. In single player, the same functions are called directly |
| Server → client snapshots | Per instance, `snapshot_hz` (default 20). Sent only to peers in that instance |
| Spawns / despawns | Reliable events: `net_id`, class id, variant id, faction, loadout, owner peer. The client builds the ship with `ShipFactory` as a visual-only replica (frozen body, no AI, no weapons logic) |
| Projectiles | Fire events (D7): `weapon_fired` + `net_id`, hardpoint id, server tick, seed. Clients simulate projectile visuals locally. The server alone resolves hits → `projectile_impact` → damage → state in the next snapshot |
| Instance events | `I+M` signals of the client's instance are sent as reliable events (or folded into the snapshot when per-frame) and re-emitted by `InstanceRelay` on `GameEventBus` |
| Interpolation | Clients render remote entities `interp_delay_ms` (default 100) in the past, interpolated between the two surrounding snapshots |

### 5.1 Snapshot entry (per entity, quantized)

| Field | Encoding |
|---|---|
| `net_id` | `u32` |
| position X, Z | `f32` each (location radius ≤ 20 km keeps float32 precise) |
| yaw | `u16` (2π / 65536) |
| linear velocity X, Z | `f16` each |
| angular velocity (Y) | `f16` |
| hull, shield fraction | `u8` each (0–255) |
| power fraction | `u8`, controlled ships of the receiving peer only |

Bodies that are asleep in Jolt are sent once when they fall asleep and again when they wake.
Far entities (beyond `snapshot_far_distance` from the receiving player) may be sent at a lower
rate (`snapshot_far_divisor`). Per-frame state signals (`ship_*_changed`) are not sent; their
values come from the snapshot (N-10).

Encoding (P5): one header (`u32` server time ms, `u16` entry count) and fixed 23-byte entries
in the order above. The power byte is 0 except for the receiving peer's controlled ship, so
the stride stays fixed. Ships and asteroids are sent. `snapshot_far_divisor` applies beyond
`snapshot_far_distance` from the peer's controlled ship.

### 5.1.1 Events (P5)

`SnapshotServer` connects to every instance bus (through `instance_bus_ready`) and forwards the
mirrored `I+M` signals of the instance a peer is in to that peer (reliable). `I+M owner`
signals (`location_boundary_warning`, `dock_complete`, `loadout_changed`) go only to the ship's
owner. Node arguments are sent as `net_id`. The client (`InstanceRelay.receive`) resolves them
in the shown instance's registry and re-emits the signal on `GameEventBus` with the same name
and arguments. An event whose first node argument no longer resolves is dropped, except
`ship_destroyed`, which is re-emitted with a null ship; `InstanceRelay.event_net_ids` holds
the raw ids of the event being re-emitted (EffectsService keys its explosion cache by
`net_id`). `ship_hull_changed` / `_shield_` / `_power_` and `navigation_order_completed` are no
longer mirrored (N-10; the HUD polls the local ship).

Per-player events go from the server to the owner peer and are re-emitted on `GameEventBus`:
`escort_queue_changed`, `escort_stance_changed`, the controlled ship (`PlayerState` then emits
`player_ship_changed`), `warp_request_rejected`, `warp_transition_started`.

### 5.1.2 Single-player presentation (P5, risk R8)

The host's client draws the shown instance world itself (shared nodes, no replicas): camera,
picking and radar read those nodes, and the HUD polls the local ship (N-10). Events and
commands use the server path with the artificial lag. `SnapshotClient` decodes every
snapshot, keeps a per-entity buffer and offers `sample(net_id)` (pose at
render time − `interp_delay_ms`); in P5 it feeds the metrics and the lag test. Replicas built
from spawn events and driven by `SnapshotClient` come with the first remote client (P6).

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

P7 records server ms, client ms and bandwidth per client at the D8 budget.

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
- [ ] P6: two players fight AI in one location; two players in different locations are both
      simulated by the host; one warps into the other's location and sees the same battle.
- [ ] A client can never move or damage a ship it does not own.
- [ ] P7: dedicated server hosts a 4-player session; measured numbers logged.
