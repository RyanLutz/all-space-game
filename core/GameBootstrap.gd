extends Node

## Slim startup script. All core services are now Godot autoloads (registered in
## project.godot). This script only registers custom Performance monitors.


func _ready() -> void:
	_register_custom_monitors()
	print("[GameBootstrap] Custom monitors registered.")


## All Godot debugger custom monitors are registered here, once, to avoid
## duplicate-registration errors when systems with multiple instances each try
## to register their own monitor in _ready(). Per-call instrumentation
## (PerformanceMonitor.begin/end/set_count) still happens per-instance in the
## owning system.
func _register_custom_monitors() -> void:
	Performance.add_custom_monitor("AllSpace/projectiles_active",
		func(): return PerformanceMonitor.get_count("ProjectileManager.active_count"))
	Performance.add_custom_monitor("AllSpace/ai_ships_active",
		func(): return PerformanceMonitor.get_count("AIController.active_count"))
	Performance.add_custom_monitor("AllSpace/ships_active",
		func(): return PerformanceMonitor.get_count("Ships.active_count"))
	Performance.add_custom_monitor("AllSpace/chunks_loaded",
		func(): return PerformanceMonitor.get_count("ChunkStreamer.loaded_chunks"))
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
	Performance.add_custom_monitor("AllSpace/solar_planet_count",
		func(): return PerformanceMonitor.get_count("SolarSystem.planet_count"))
	Performance.add_custom_monitor("AllSpace/solar_belt_count",
		func(): return PerformanceMonitor.get_count("SolarSystem.belt_count"))
	Performance.add_custom_monitor("AllSpace/solar_station_count",
		func(): return PerformanceMonitor.get_count("SolarSystem.station_count"))
	Performance.add_custom_monitor("AllSpace/solar_orbit_update_ms",
		func(): return PerformanceMonitor.get_avg_ms("SolarSystem.orbit_update"))
	Performance.add_custom_monitor("AllSpace/solar_origin_shift_ms",
		func(): return PerformanceMonitor.get_avg_ms("SolarSystem.origin_shift"))
