extends Resource
class_name BerthDefinition

## A place in a dock module where a ship holds (system-stations.md §10).
## This is data only. It never moves a ship.

## Cell and face where the berth opens (module space).
@export var cell: Vector3i = Vector3i.ZERO
@export_enum("px", "nx", "pz", "nz") var face: String = "pz"
## landing: a ship holds here and uses services. construction: a hull is built here (spec §10).
@export_enum("landing", "construction") var kind: String = "landing"
## Largest ship class that fits.
@export var ship_class_max: String = "fighter"
## Length of the reserved approach volume, in cells.
@export var approach_cells: int = 2
## Width of the reserved lane in cells, across the berth face. 1 = the berth cell only. An even
## width extends one more cell to the positive side (x or z).
@export var approach_width_cells: int = 1
## Three points in module space (metres).
@export var entry: Vector3 = Vector3.ZERO
@export var hold: Vector3 = Vector3.ZERO
@export var exit: Vector3 = Vector3.ZERO
## Speed limits on the approach, far to near. Each entry: {"distance": float, "max_speed": float}.
@export var speed_bands: Array[Dictionary] = []


## Speed limit (m/s) at distance d from the hold point (system-docking.md §3.3). Bands are far to
## near; the band with the smallest distance that is still >= d applies. INF beyond the farthest band.
static func limit_at(bands: Array, d: float) -> float:
	var best_dist := INF
	var limit := INF
	for b in bands:
		var bd := float(b.get("distance", 0.0))
		if bd >= d and bd < best_dist:
			best_dist = bd
			limit = float(b.get("max_speed", INF))
	return limit
