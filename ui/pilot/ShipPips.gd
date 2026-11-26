extends Control
class_name ShipPips

## Client ship pips: a small dot on every ship in the shown location when the camera
## is zoomed out far enough that ship models become hard to see. Colour by relation:
## own ship, own fleet, hostile, other. Polls the "ships" group (client view only).

## Camera height (m) where pips start to fade in, and where they are fully opaque.
@export var fade_start_height: float = 350.0
@export var fade_full_height: float = 900.0
@export var pip_radius: float = 3.0
@export var own_pip_radius: float = 4.0

var _alpha := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var a := 0.0
	if cam:
		a = clampf(inverse_lerp(fade_start_height, fade_full_height, cam.global_position.y), 0.0, 1.0)
	if a > 0.0 or _alpha > 0.0:
		queue_redraw()
	_alpha = a


func _draw() -> void:
	if _alpha <= 0.0:
		return
	var cam := get_viewport().get_camera_3d()
	var world := get_viewport().find_world_3d()
	if cam == null:
		return
	for s: Node in get_tree().get_nodes_in_group("ships"):
		var ship := s as Node3D
		if ship == null or not ship.is_inside_tree() or ship.get_world_3d() != world:
			continue
		if cam.is_position_behind(ship.global_position):
			continue
		var col: Color
		var r := pip_radius
		if ship == PlayerState.get_active_ship():
			col = UITokens.GREY_100
			r = own_pip_radius
		elif ship.is_in_group("player_fleet"):
			col = UITokens.TAC_ACCENT
		elif ship.is_in_group("enemies"):
			col = UITokens.HOSTILE
		else:
			col = UITokens.GREY_80
		col.a *= _alpha
		draw_circle(cam.unproject_position(ship.global_position), r, col)
