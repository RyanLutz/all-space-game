extends Resource
class_name LocationKind

## A location kind (system-locations.md §4.6): content/location_kinds/<id>/kind.tres.
## The folder name is the kind id (LocationDefinition.kind). A new kind that uses an
## existing placement needs only a new folder.

## Kind label shown to the player (system map, arrival banner).
@export var display_name: String = ""

@export_group("Generation")
## Kinds generate in ascending order (ties: kind id). Shared RNG draws follow this order, so a
## new kind with a higher order than every existing kind never changes their locations (§5.1).
@export var order: int = 0
## Placement strategy (§5.1): none = never generated (authored only).
@export_enum("none", "near_star", "at_planet", "at_station", "at_moon", "along_belt", "random") var placement: String = "none"
## Local id of each location. {n} = planet number for at_planet, else the running count of this kind.
@export var id_format: String = ""
## Name on the system map. Same {n}; {planet_type} (capitalized) for at_planet and at_station.
@export var name_format: String = ""
## Locations per belt (along_belt) or per system (near_star, random). One per planet / station otherwise.
@export var count_min: int = 1
@export var count_max: int = 1
## Each location is kept with this probability (rolled on the kind's own RNG, only when < 1).
@export_range(0.0, 1.0) var chance: float = 1.0
## near_star / random: distance from the star. at_planet / at_station: distance from the planet.
## at_moon: distance beyond the moon, away from its planet.
@export var distance: float = 0.0
## random: locations sit between distance and distance_max from the star.
@export var distance_max: float = 0.0
## at_station: angle (radians) between successive stations of one planet.
@export var spread_angle: float = 0.0
## Radius (m) of the entry-point ring of generated locations of this kind.
## 0 = use the location radius x LocationsConfig.entry_ring_fraction.
@export var entry_ring_m: float = 0.0

@export_group("Spawns")
## Spawn-table entries added to every generated location of this kind (§4.4).
@export var spawn_tables: Array[Dictionary] = []

@export_group("Background")
## Background layers for locations of this kind (§4.6). Schema only until Q2 renders them.
@export var background_layers: Array[LocationBackgroundLayer] = []

@export_group("Lighting")
## Replace the global minimum star-light elevation for this kind (Q2), e.g. a corona-skim silhouette.
@export var override_light_elevation: bool = false
@export_range(0.0, 90.0) var light_min_elevation_deg: float = 35.0
