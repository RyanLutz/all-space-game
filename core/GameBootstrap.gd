extends Node

## Slim startup script. All core services are now Godot autoloads (registered in
## project.godot). This script only registers custom Performance monitors.


func _ready() -> void:
	_register_custom_monitors()
	print("[GameBootstrap] Custom monitors registered.")


var _bodies_t := 0.0

## Physics.active_bodies (core_spec §7): nodes in group physics_bodies, all instances, 1 Hz.
func _process(delta: float) -> void:
	_bodies_t -= delta
	if _bodies_t <= 0.0:
		_bodies_t = 1.0
		PerformanceMonitor.set_count("Physics.active_bodies", get_tree().get_nodes_in_group("physics_bodies").size())


## All Godot debugger custom monitors are registered here, once, to avoid
## duplicate-registration errors when systems with multiple instances each try
## to register their own monitor in _ready(). Per-call instrumentation
## (PerformanceMonitor.begin/end/set_count) still happens per-instance in the
## owning system.
func _register_custom_monitors() -> void:
	Performance.add_custom_monitor("AllSpace/projectiles_active",
		func(): return PerformanceMonitor.get_count("ProjectileManager.dumb_active_count") \
			+ PerformanceMonitor.get_count("ProjectileManager.guided_active_count"))
	Performance.add_custom_monitor("AllSpace/ai_ships_active",
		func(): return PerformanceMonitor.get_count("AIController.active_count"))
	Performance.add_custom_monitor("AllSpace/ships_active",
		func(): return PerformanceMonitor.get_count("Ships.active_count"))
	Performance.add_custom_monitor("AllSpace/location_entities",
		func(): return PerformanceMonitor.get_count("LocationManager.entity_count"))
	Performance.add_custom_monitor("AllSpace/location_ships",
		func(): return PerformanceMonitor.get_count("LocationManager.ship_count"))
	Performance.add_custom_monitor("AllSpace/docked_ships",
		func(): return PerformanceMonitor.get_count("Docking.stored_count"))
	Performance.add_custom_monitor("AllSpace/projectile_ms",
		func(): return PerformanceMonitor.get_avg_ms("ProjectileManager.dumb_update"))
	Performance.add_custom_monitor("AllSpace/ai_ms",
		func(): return PerformanceMonitor.get_avg_ms("AIController.state_updates"))
	Performance.add_custom_monitor("AllSpace/physics_ms",
		func(): return PerformanceMonitor.get_avg_ms("Physics.thruster_allocation"))
	Performance.add_custom_monitor("AllSpace/ship_assembly_ms",
		func(): return PerformanceMonitor.get_avg_ms("ShipFactory.assemble"))
	Performance.add_custom_monitor("AllSpace/content_load_ms",
		func(): return PerformanceMonitor.get_avg_ms("ContentRegistry.load"))
	Performance.add_custom_monitor("AllSpace/fx_active_atoms",
		func(): return PerformanceMonitor.get_count("EffectsService.active_atoms"))
	Performance.add_custom_monitor("AllSpace/fx_active_sustained",
		func(): return PerformanceMonitor.get_count("EffectsService.active_sustained"))
	Performance.add_custom_monitor("AllSpace/fx_pool_build_ms",
		func(): return PerformanceMonitor.get_avg_ms("EffectsService.pool_build"))
	Performance.add_custom_monitor("AllSpace/fx_pool_reclaim_ms",
		func(): return PerformanceMonitor.get_avg_ms("EffectsService.pool_reclaim"))
	Performance.add_custom_monitor("AllSpace/fx_composite_spawn_ms",
		func(): return PerformanceMonitor.get_avg_ms("EffectsService.composite_spawn"))
	Performance.add_custom_monitor("AllSpace/star_count",
		func(): return PerformanceMonitor.get_count("StarField.system_count"))
	Performance.add_custom_monitor("AllSpace/location_instances_active",
		func(): return PerformanceMonitor.get_count("LocationManager.active_instances"))
	Performance.add_custom_monitor("AllSpace/location_activate_ms",
		func(): return PerformanceMonitor.get_avg_ms("LocationManager.activate"))
