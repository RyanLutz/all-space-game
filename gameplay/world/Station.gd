class_name StationPlacement
extends Node3D

## Station placement stub. Follows its parent planet automatically via scene tree.
## Docking, trading, and combat logic deferred to the Station spec.

var station_type: String = "generic"
## Obstacle radius around the mesh for group paths (F4): half the mesh diagonal on the XZ plane.
var nav_radius: float = 0.0

var _mesh_instance: MeshInstance3D


func setup(data: Dictionary) -> void:
	station_type = data.get("station_type", "generic")
	_build_visual()
	var size := _mesh_instance.mesh.get_aabb().size
	nav_radius = sqrt(size.x * size.x + size.z * size.z) * 0.5
	if is_inside_tree():
		EntityRegistry.of(self).register(self, &"station")


## Obstacle centre on the play plane (the mesh sits off the node, F4).
func nav_center() -> Vector3:
	var p := _mesh_instance.global_position if _mesh_instance and _mesh_instance.is_inside_tree() else global_position
	return Vector3(p.x, 0.0, p.z)


func _build_visual() -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "StationMesh"
	# Offset from planet surface — sits slightly above the play plane
	_mesh_instance.position = Vector3(800.0, 50.0, 0.0)

	var box := BoxMesh.new()
	box.size = Vector3(120.0, 40.0, 120.0)
	_mesh_instance.mesh = box

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.6, 0.65, 0.7)
	_mesh_instance.material_override = mat
	add_child(_mesh_instance)
