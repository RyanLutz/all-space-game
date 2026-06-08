class_name GalaxyStar
extends Area3D

## Selectable overlay for a billboard-rendered galaxy star.
## The GalaxyBillboardField renders the star visually for all stars.
## This node adds: Area3D collision for hover/click, hover ring + name label,
## selection ring, and debug tilt visuals (shown when selected).
## No SphereMesh — billboard is always the visual representation.

# ─── Visual tuning (UI-only, no .tres needed) ────────────────────────────────
const HOVER_RING_RADIUS_FACTOR  := 2.5     # ring centre radius as multiple of star radius
const HOVER_RING_TUBE_FACTOR    := 0.10    # tube half-width as fraction of ring centre radius
const HOVER_RING_ALPHA          := 0.3
const HOVER_RING_COLOR          := Color(0.7, 0.85, 1.0, 1.0)   # faint light blue
const SELECTION_RING_ALPHA      := 0.9
const SELECTION_RING_COLOR      := Color(0.25, 0.82, 1.0, 1.0)  # bright cyan
const LABEL_FONT_SIZE           := 12
const LABEL_PIXEL_SIZE          := 0.04
const LABEL_OFFSET_FACTOR       := 4.0    # Y offset as multiple of star radius
const DEBUG_DISC_RADIUS_FACTOR  := 3.0
const DEBUG_DISC_HEIGHT         := 0.05
const DEBUG_DISC_ALPHA          := 0.15
const DEBUG_LINE_LENGTH_FACTOR  := 5.0
const DEBUG_LINE_RADIUS         := 0.04
## Collision sphere larger than the billboard so hovering is comfortable across
## the full container zoom range.
const HOVER_SPHERE_FACTOR       := 6.0

# ─── State ────────────────────────────────────────────────────────────────────
var star_record: SFStarRecord

var _collision: CollisionShape3D
var _blend_alpha: float = 1.0

var _hovered: bool = false
var _selected: bool = false

var _hover_ring: MeshInstance3D = null
var _hover_label: Label3D = null
var _selection_ring: MeshInstance3D = null
var _debug_disc: MeshInstance3D = null
var _debug_line: MeshInstance3D = null

# ─── Config cache (static — loads once for all instances) ─────────────────────
static var _config_loaded: bool = false
static var _mesh_star_radius: float = 0.5   # drives ring/label/collision sizing
static var _tilt_max_degrees: float = 20.0


func _ready() -> void:
	if not _config_loaded:
		_load_config()

	# Collision sphere — no sphere mesh; billboard field handles rendering.
	# Sphere is intentionally large so the star is easy to click at any zoom.
	_collision = get_node_or_null("CollisionShape3D")
	if _collision == null:
		_collision = CollisionShape3D.new()
		add_child(_collision)
	var hover_shape := SphereShape3D.new()
	hover_shape.radius = _mesh_star_radius * HOVER_SPHERE_FACTOR
	_collision.shape = hover_shape

	collision_layer = 1
	collision_mask = 0
	input_ray_pickable = true

	_build_hover_visuals()
	_build_selection_ring()
	_build_debug_visuals()

	# setup() runs before _ready() (GalaxyContainer calls it before add_child).
	if star_record != null and _hover_label != null:
		_hover_label.text = star_record.system_id


# ─── Visual construction ──────────────────────────────────────────────────────

func _build_hover_visuals() -> void:
	var ring_centre := _mesh_star_radius * HOVER_RING_RADIUS_FACTOR
	var tube_half   := ring_centre * HOVER_RING_TUBE_FACTOR

	_hover_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.outer_radius = ring_centre + tube_half
	torus.inner_radius = ring_centre - tube_half
	_hover_ring.mesh = torus

	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(HOVER_RING_COLOR.r, HOVER_RING_COLOR.g,
			HOVER_RING_COLOR.b, HOVER_RING_ALPHA)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	ring_mat.disable_receive_shadows = true
	_hover_ring.material_override = ring_mat
	_hover_ring.layers = 1 << 1
	_hover_ring.visible = false
	add_child(_hover_ring)

	_hover_label = Label3D.new()
	_hover_label.text = ""
	_hover_label.font_size = LABEL_FONT_SIZE
	_hover_label.pixel_size = LABEL_PIXEL_SIZE
	_hover_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hover_label.modulate = Color.WHITE
	_hover_label.position = Vector3(0.0, _mesh_star_radius * LABEL_OFFSET_FACTOR, 0.0)
	_hover_label.layers = 1 << 1
	_hover_label.visible = false
	add_child(_hover_label)


func _build_selection_ring() -> void:
	var ring_centre := _mesh_star_radius * HOVER_RING_RADIUS_FACTOR
	var tube_half   := ring_centre * HOVER_RING_TUBE_FACTOR

	_selection_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.outer_radius = ring_centre + tube_half
	torus.inner_radius = ring_centre - tube_half
	_selection_ring.mesh = torus

	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(SELECTION_RING_COLOR.r, SELECTION_RING_COLOR.g,
			SELECTION_RING_COLOR.b, SELECTION_RING_ALPHA)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	ring_mat.disable_receive_shadows = true
	_selection_ring.material_override = ring_mat
	_selection_ring.layers = 1 << 1
	_selection_ring.visible = false
	add_child(_selection_ring)


func _build_debug_visuals() -> void:
	_debug_disc = MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius    = _mesh_star_radius * DEBUG_DISC_RADIUS_FACTOR
	disc.bottom_radius = _mesh_star_radius * DEBUG_DISC_RADIUS_FACTOR
	disc.height = DEBUG_DISC_HEIGHT
	_debug_disc.mesh = disc

	var disc_mat := StandardMaterial3D.new()
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc_mat.albedo_color = Color(0.4, 0.6, 1.0, DEBUG_DISC_ALPHA)
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	disc_mat.disable_receive_shadows = true
	_debug_disc.material_override = disc_mat
	_debug_disc.layers = 1 << 1
	_debug_disc.visible = false
	add_child(_debug_disc)

	_debug_line = MeshInstance3D.new()
	var line := CylinderMesh.new()
	line.top_radius    = DEBUG_LINE_RADIUS
	line.bottom_radius = DEBUG_LINE_RADIUS
	line.height = _mesh_star_radius * DEBUG_LINE_LENGTH_FACTOR
	_debug_line.mesh = line

	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.albedo_color = Color(0.5, 0.8, 1.0, 0.6)
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.disable_receive_shadows = true
	_debug_line.material_override = line_mat
	_debug_line.layers = 1 << 1
	_debug_line.visible = false
	add_child(_debug_line)


# ─── Public API ───────────────────────────────────────────────────────────────

func setup(record: SFStarRecord) -> void:
	star_record = record
	if _hover_label != null:
		_hover_label.text = record.system_id


## Fade ring opacity at the LOD boundary.
## Never sets visible = false — the collision sphere must stay active so stars
## near the boundary can still be clicked.
func set_blend_alpha(alpha: float) -> void:
	_blend_alpha = alpha
	if _hover_ring and _hover_ring.material_override is StandardMaterial3D:
		(_hover_ring.material_override as StandardMaterial3D).albedo_color.a = \
				HOVER_RING_ALPHA * alpha
	if _selection_ring and _selection_ring.material_override is StandardMaterial3D:
		(_selection_ring.material_override as StandardMaterial3D).albedo_color.a = \
				SELECTION_RING_ALPHA * alpha


## Reserved for future reachability tint on the rings.
func set_reachable(_reachable: bool) -> void:
	pass


func set_hovered(hovered: bool) -> void:
	if _hovered == hovered:
		return
	_hovered = hovered
	_refresh_visuals()


func set_selected(selected: bool) -> void:
	if _selected == selected:
		return
	_selected = selected
	_refresh_visuals()
	if selected and star_record != null:
		_apply_debug_tilt()


# ─── Internal ─────────────────────────────────────────────────────────────────

func _refresh_visuals() -> void:
	var show_sel   := _selected
	var show_hover := _hovered and not _selected

	if _selection_ring: _selection_ring.visible = show_sel
	if _hover_ring:     _hover_ring.visible = show_hover
	if _hover_label:    _hover_label.visible = show_hover
	if _debug_disc:     _debug_disc.visible = show_sel
	if _debug_line:     _debug_line.visible = show_sel


func _apply_debug_tilt() -> void:
	if star_record == null:
		return
	var tilt_basis := _compute_tilt_basis(star_record.id, _tilt_max_degrees)
	if _debug_disc: _debug_disc.transform.basis = tilt_basis
	if _debug_line: _debug_line.transform.basis = tilt_basis


## Same deterministic RNG as GalaxyContainer.compute_tilt_basis — keep in sync.
static func _compute_tilt_basis(star_id: int, tilt_max_degrees: float) -> Basis:
	if tilt_max_degrees <= 0.0:
		return Basis.IDENTITY
	var rng := RandomNumberGenerator.new()
	rng.seed = star_id
	var ang := rng.randf_range(0.0, TAU)
	var axis := Vector3(cos(ang), 0.0, sin(ang))
	var tilt := rng.randf_range(0.0, deg_to_rad(tilt_max_degrees))
	return Basis(axis, tilt)


func _load_config() -> void:
	var world_cfg: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
	if world_cfg != null and world_cfg.galaxy_scene != null:
		_mesh_star_radius = world_cfg.galaxy_scene.mesh_star_radius
	if world_cfg != null and world_cfg.galaxy_camera != null:
		_tilt_max_degrees = world_cfg.galaxy_camera.system_tilt_max_degrees
	_config_loaded = true
