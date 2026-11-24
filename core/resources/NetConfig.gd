extends Resource
class_name NetConfig

## Network and command-path tunables (system-netcode.md §6). Referenced from
## data/world_config.tres as `net`.

@export_group("Snapshots")
## Snapshots per second sent to each peer.
@export_range(1, 60) var snapshot_hz: int = 20
## Client renders remote entities this far in the past (ms).
@export_range(0, 1000) var interp_delay_ms: int = 100
## Entities farther than this from the peer's controlled ship are sent less often.
@export var snapshot_far_distance: float = 25000.0
## Far entities go into every Nth snapshot.
@export_range(1, 20) var snapshot_far_divisor: int = 2

@export_group("Artificial network conditions (also in single player)")
## One-way latency added to every message, both directions (ms).
@export_range(0, 2000) var sim_latency_ms: int = 0
## Random extra latency 0..jitter (ms).
@export_range(0, 1000) var sim_jitter_ms: int = 0
## Percent of unreliable messages dropped.
@export_range(0.0, 100.0) var sim_loss_pct: float = 0.0

@export_group("Session")
@export var default_port: int = 7777
@export_range(1, 64) var max_peers: int = 4
## Seconds a leaving peer's ships stay (as AI) before they despawn (P6).
@export var disconnect_grace_sec: float = 30.0

@export_group("Commands")
## Physics ticks without a command before the server applies a neutral command.
@export_range(1, 600) var command_timeout_ticks: int = 10
