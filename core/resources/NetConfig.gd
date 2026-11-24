extends Resource
class_name NetConfig

## Network and command-path tunables (system-netcode.md §6). Referenced from
## data/world_config.tres as `net`. P2 needs only the command timeout; the
## snapshot, latency and session fields are added in P5.

## Physics ticks without a command before the server applies a neutral command.
@export_range(1, 600) var command_timeout_ticks: int = 10
