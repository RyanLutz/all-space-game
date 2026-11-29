extends Resource
class_name GalaxyDataConfig

## Typed configuration for the galaxy data model.
## Controls procedural generation: star positions, types, nebulae, warp ranges.
## Every star in the catalog is a visitable system — there are no "backdrop" stars.

# ─── Generation ───────────────────────────────────────────────────────────────
@export var galaxy_seed: int = 8675309
@export var system_count: int = 400
@export var galaxy_radius: float = 100000.0

# ─── Zones ────────────────────────────────────────────────────────────────────
@export var zone_core_center: Dictionary = {
	"radius_pct": 10.0,
	"height_pct": 8.0,
	"density": 1.0,
}
@export var zone_core_outer: Dictionary = {
	"radius_pct": 42.0,
	"height_pct": 24.0,
	"density": 0.3,
	"falloff_curve": 1.2,
}
@export var zone_arms: Dictionary = {
	"start_radius_pct": 10.0,
	"end_radius_pct": 90.0,
	"arm_count": 2,
	"arm_tightness_start": 2.5,
	"arm_tightness_end": 0.7,
	"arm_width_start": 0.35,
	"arm_width_end": 0.45,
	"density": 0.8,
}
@export var zone_disc: Dictionary = {
	"radius_pct": 100.0,
	"height_min_pct": 2.0,
	"height_max_pct": 16.0,
	"density": 0.2,
	"falloff_curve": 2.0,
}
@export var zone_overlap_pct: float = 15.0

# ─── Colors ─────────────────────────────────────────────────────────────────────
@export var color_core: Array = [1.0, 0.6, 0.4]
@export var color_outer: Array = [0.6, 0.8, 1.0]
@export var color_variation: float = 0.25

# ─── Nebulae ──────────────────────────────────────────────────────────────────
@export var nebula_count: int = 24
@export var nebula_radius_min: float = 8000.0
@export var nebula_radius_max: float = 28000.0
@export var nebula_colors: Array = [
	[0.8, 0.3, 0.2],
	[0.3, 0.5, 0.9],
	[0.6, 0.8, 0.4],
	[0.9, 0.6, 0.2],
]

# ─── Warp Travel ──────────────────────────────────────────────────────────────
@export var warp_range_min: float = 8000.0
@export var warp_range_max: float = 20000.0

# ─── Fallback record (hand-authored systems outside the catalog) ─────────────
@export var fallback_star_type: StringName = &"yellow_dwarf"
@export var fallback_color: Color = Color(1.0, 0.9, 0.5)
@export var fallback_brightness: float = 0.7
@export var fallback_apparent_size: float = 0.0006
@export var fallback_warp_range: float = 12000.0

# ─── Star Types ───────────────────────────────────────────────────────────────
@export var star_type_weights: Dictionary = {
	"red_dwarf": 0.6,
	"yellow_dwarf": 0.25,
	"blue_giant": 0.08,
	"neutron_star": 0.05,
	"white_dwarf": 0.02,
}
@export var star_types: Dictionary = {
	"red_dwarf": {
		"color": [1.0, 0.3, 0.1],
		"brightness": 0.35,
		"apparent_size": 1.5,
	},
	"yellow_dwarf": {
		"color": [1.0, 0.9, 0.5],
		"brightness": 0.7,
		"apparent_size": 2.0,
	},
	"blue_giant": {
		"color": [0.5, 0.7, 1.0],
		"brightness": 1.4,
		"apparent_size": 3.5,
	},
	"neutron_star": {
		"color": [0.8, 0.9, 1.0],
		"brightness": 0.9,
		"apparent_size": 1.2,
	},
	"white_dwarf": {
		"color": [0.95, 0.97, 1.0],
		"brightness": 0.5,
		"apparent_size": 1.5,
	},
}
