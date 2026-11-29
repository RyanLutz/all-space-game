extends Node
class_name LocationBoundary

## Per-instance boundary rule (system-locations.md §6). Past `radius`: warning
## signal at most once per warning_interval per ship. Past radius + lost_margin:
## the ship is lost through the normal death path.

var radius: float = 100000.0
var lost_margin: float = 10000.0
var warning_interval: float = 1.0

var _last_warn: Dictionary = {}   # net_id → msec
var _bus: LocationEventBus


func _ready() -> void:
	_bus = LocationEventBus.of(self)


func _physics_process(_delta: float) -> void:
	var reg := EntityRegistry.of(self)
	var lost_r := radius + lost_margin
	var now := Time.get_ticks_msec()
	for ship: Node3D in reg.query(&"ship"):
		if ship.is_queued_for_deletion():
			continue
		var p := ship.position
		var d := sqrt(p.x * p.x + p.z * p.z)
		if d <= radius:
			continue
		if d > lost_r:
			_lose(ship as Ship, p)
			continue
		var id: int = ship.net_id
		if now - int(_last_warn.get(id, -100000)) >= int(warning_interval * 1000.0):
			_last_warn[id] = now
			_bus.location_boundary_warning.emit(ship, d - radius)


func _lose(ship: Ship, pos: Vector3) -> void:
	print("[LocationBoundary] %s lost past %.0f m (cause=lost)" % [ship.display_name, radius + lost_margin])
	ship.set_meta(&"death_cause", "lost")
	ship.apply_damage(ship.hull_hp + ship.shield_hp)
	_last_warn.erase(ship.net_id)
	_bus.ship_destroyed.emit(ship, pos, ship.faction)
