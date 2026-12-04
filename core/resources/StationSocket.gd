extends Resource
class_name StationSocket

## One join point of a station module (system-stations.md §4.3).
## Two sockets form a link when they touch face to face.

## A cell inside the module footprint (module space, y = 0).
@export var cell: Vector3i = Vector3i.ZERO
## Which side of that cell has the join point. Plan view: px = +x, pz = +z.
@export_enum("px", "nx", "pz", "nz") var face: String = "pz"
