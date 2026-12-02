extends Resource
class_name SystemSkyConfig

## System backdrop tunables (system-locations.md §4.7). Referenced from LocationsConfig.system_sky.
## Backdrop units = map units. Defaults; tune later.

@export_group("Bodies")
## Body top below the Site Plane (Option 1, fixed). About 3000 km at planet scale.
@export var offset: float = 450.0
## Option 2 test: seeded per body when offset_min != offset_max (else `offset`).
@export var offset_min: float = 450.0
@export var offset_max: float = 450.0
## "fixed" or "proportional" (offset × R / planet_radius_max). Test switch.
@export_enum("fixed", "proportional") var offset_mode: String = "fixed"
## Planet display radius range; the generator's visual_radius maps linearly into it.
@export var planet_radius_min: float = 600.0
@export var planet_radius_max: float = 2000.0
## Source (generator visual_radius) range mapped onto the planet range (gas giants at the top).
@export var planet_source_min: float = 300.0
@export var planet_source_max: float = 2000.0
@export var moon_radius_min: float = 150.0
@export var moon_radius_max: float = 450.0
@export var moon_source_min: float = 60.0
@export var moon_source_max: float = 220.0
## Star corona size factor (× 2 × visual_radius) and star centre depth (× star radius).
@export var star_scale: float = 1.0
@export var star_depth: float = 1.5

@export_group("Sites")
## Site Band, × owner display radius.
@export var inner_ratio: float = 0.5
@export var outer_ratio: float = 1.5
## Free-site Exclusion Zone, × body display radius.
@export var exclusion_ratio: float = 10.0
## Free-site Exclusion Zone and warp clearance, × star radius.
@export var star_exclusion_ratio: float = 2.0
## Free room between two neighbouring zones (belts live there).
@export var belt_room: float = 10000.0
## Free-site reroll tries before the site is pushed out of the zone.
@export var free_site_tries: int = 32

@export_group("Camera")
## Backdrop units per play metre of camera motion.
@export var play_parallax: float = 0.00015
## near = offset × near_ratio; far = near × 1e6 (system-camera.md).
@export var near_ratio: float = 0.1

@export_group("Nebula")
## The system nebula (same rule as the former `nebula` kind layer, LocationBackdrop.build_nebula).
@export var nebula_params: Dictionary = {
	"angular_radius_deg": 40.0, "chance": 1.0, "distance": 400000.0, "offset_deg": 25.0,
	"opacity_max": 0.55, "opacity_min": 0.3,
}
@export_range(0.0, 1.0) var nebula_tilt_follow: float = 0.5
