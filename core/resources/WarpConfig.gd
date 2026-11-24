extends Resource
class_name WarpConfig

## Warp transition tunables (system-warp_transition.md §6). Referenced from
## world_config.tres as `warp`. Per-ship `warp` stats override the first three.

@export_group("Charge")
@export var charge_time: float = 2.5
@export var charge_energy_rate: float = 15.0
## A single hit above this cancels a charge.
@export var interrupt_damage: float = 20.0
## Taking or dealing damage within this many seconds blocks a warp request.
@export var combat_lock_sec: float = 5.0

@export_group("Travel")
@export var min_travel_sec: float = 5.0
@export var max_travel_sec: float = 30.0
@export var sec_per_map_unit: float = 0.001
@export var jump_min_sec: float = 8.0
@export var jump_max_sec: float = 30.0

@export_group("Arrival")
@export var entry_scatter: float = 300.0
@export var entry_clearance: float = 150.0
## Escort-queue ships this close to the owner at charge completion warp with it.
@export var escort_warp_radius: float = 3000.0
