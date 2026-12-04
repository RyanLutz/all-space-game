class_name StationBuilder
extends Control

## Station builder UI (system-stations.md §13.6). Pure UI: it shows a StationBuilderModel and
## forwards clicks to it. The plan view is a 3D view (SubViewport, orthographic camera looking
## straight down at the plane y = 0). All layout rules live in the model.

const EDITOR_SAVE_DIR := "res://content/stations/"
const EXPORT_SAVE_DIR := "user://stations/"
const GRID_SHADER := preload("res://ui/station_builder_grid.gdshader")

var model: StationBuilderModel
## Node that holds one child per placed module (rebuilt on every model change).
var visuals: Node3D
## Save needs a second click when the file exists: the path that was asked once.
var _overwrite_armed: String = ""
## Set to a folder path to save there instead of the editor or export default (tests).
var save_dir_override: String = ""

var _cfg: StationConfig
var _lookup: Callable

# Plan view.
var _centre: Control
var _view: TextureRect
var _vp: SubViewport
var _world: Node3D
var _cam: Camera3D
var _grid: MeshInstance3D
var _overlay: Node3D
var _ghost: Node3D
var _ghost_id: StringName = &""
var _ghost_mat: StandardMaterial3D
var _flat_mats: Dictionary = {}
var _dim_mats: Dictionary = {}
var _visuals_key: int = 0
var _list_key: String = ""
var _preview: int = 0
var _tip_boxes: Dictionary = {}
var _ring_mesh: TorusMesh
var _dot_mesh: CylinderMesh
var _last_world: Vector3 = Vector3.ZERO
var _mouse_in: bool = false
var _space: bool = false
var _pan_active: bool = false
var _pan_anchor: Vector3 = Vector3.ZERO
var _fit_pending: bool = true

# Panels.
var _tip_panel: PanelContainer
var _tip: Label
var _ov_top_left: Label
var _ov_bottom_right: Label
var _btn_select: Button
var _btn_auto: Button
var _name_edit: LineEdit
var _title_name: Label
var _remain_tag: Label
var _list: VBoxContainer
var _cap_used: Label
var _cap_max: Label
var _core_name: Label
var _cap_bar: _CapBar
var _stats: Dictionary = {}
var _layer_chips: Dictionary = {}
var _inspector: VBoxContainer
var _log_box: VBoxContainer

var _layers: Dictionary = {"sockets": true, "lanes": true, "grid": true}
var _filter: String = "all"
var _log: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_cfg = ContentRegistry.get_station_config()
	_lookup = func(id: StringName) -> StationModuleDefinition: return ContentRegistry.get_station_module(id)
	model = StationBuilderModel.new(_cfg, _lookup)
	_build_view()
	_build_top_bar()
	_build_left_panel()
	_build_right_panel()
	_build_hints()
	model.changed.connect(_on_changed)
	var ids: Array[StringName] = _sorted_module_ids()
	for id in ids:
		if (_lookup.call(id) as StationModuleDefinition).role != "core":
			model.module_id = id
			break
	model.reset(_cfg.default_core_id)
	_log_add("", "Ready. Pick a module, then click the plan.")
	# The view has its size after the first layout pass.
	await get_tree().process_frame
	fit()


# ─── Public actions (the UI buttons, keys and the smoke test use these) ─────

## Updates the ghost for a mouse position on the plane (world metres, y = 0).
func update_ghost(world: Vector3) -> Dictionary:
	_last_world = world
	if model.tool != &"build":
		_hide_ghost()
		return {}
	var g: Dictionary = model.ghost_at(world)
	_show_ghost(g)
	return g


## The left click in the build tool: update the ghost there, then place it. Returns the reason.
func place_at_world(world: Vector3) -> StringName:
	var g: Dictionary = update_ghost(world)
	if g.is_empty():
		return &"no_ghost"
	var def: StationModuleDefinition = _lookup.call(model.module_id)
	var res: StringName = model.place_ghost()
	var shown: String = def.display_name if def != null else String(model.module_id)
	if res == &"ok":
		var cell: Vector3i = g["cell"]
		_log_add("ok", "+ %s  %d,%d%s" % [shown, cell.x, cell.z, "  snapped" if g["snap"] else ""])
	else:
		_log_add("bad", "× %s  %s" % [shown, String(res).to_upper()])
	return res


## The left click in the select tool.
func select_at_world(world: Vector3) -> int:
	return model.select_at(world)


## Removes the selected module and logs the result.
func remove_selected() -> StringName:
	if model.selected < 0:
		return &"bad_index"
	var m: Dictionary = model.layout.modules[model.selected]
	var shown: String = (m["def"] as StationModuleDefinition).display_name
	var res: StringName = model.remove_selected()
	if res == &"ok":
		_log_add("ok", "− %s" % shown)
	else:
		_log_add("bad", "× remove %s  %s" % [shown, String(res).to_upper()])
	return res


## Frames the whole station in the plan view.
func fit() -> void:
	var b: Dictionary = model.footprint_bounds()
	if b.is_empty():
		return
	var lo: Vector3i = b["min"]
	var hi: Vector3i = b["max"]
	var unit: float = _cfg.grid_unit
	var centre := Vector3(lo.x + hi.x, 0.0, lo.z + hi.z) * 0.5 * unit
	var w: float = (hi.x - lo.x + 2.0 * UITokens.BUILDER_FIT_PAD_CELLS) * unit
	var h: float = (hi.z - lo.z + 2.0 * UITokens.BUILDER_FIT_PAD_CELLS) * unit
	var aspect: float = maxf(float(_vp.size.x), 1.0) / maxf(float(_vp.size.y), 1.0)
	_cam.size = clampf(maxf(h, w / aspect), UITokens.BUILDER_ZOOM_MIN, UITokens.BUILDER_ZOOM_MAX)
	_cam.position = Vector3(centre.x, UITokens.BUILDER_CAM_HEIGHT, centre.z)


## Writes the model to a station.tres. Returns the saved path, or "" when it failed.
func save_station(id: String, display_name: String) -> String:
	var protected_id: String = String(_cfg.default_station_id)
	# macOS disks ignore letter case, so only lowercase ids are accepted.
	if id == "" or id != id.to_lower() or not id.is_valid_identifier():
		_log_add("bad", "× save: id must be lowercase letters, digits and _")
		return ""
	if id == protected_id:
		_log_add("bad", "× save refused: %s is the shipped station" % id)
		return ""
	var base: String = save_dir_override
	if base == "":
		base = EDITOR_SAVE_DIR if OS.has_feature("editor") else EXPORT_SAVE_DIR
	var dir: String = base.path_join(id)
	var path: String = dir.path_join("station.tres")
	if FileAccess.file_exists(path) and _overwrite_armed != path:
		_overwrite_armed = path
		_log_add("bad", "File exists: click Save again to overwrite")
		return ""
	_overwrite_armed = ""
	var err: Error = DirAccess.make_dir_recursive_absolute(dir)
	if err != OK:
		_log_add("bad", "× save: cannot create %s (%s)" % [dir, error_string(err)])
		return ""
	err = ResourceSaver.save(model.to_definition(StringName(id), display_name), path)
	if err != OK:
		_log_add("bad", "× save failed: %s (%s)" % [path, error_string(err)])
		return ""
	var note: String = "  (a file under user:// is not scanned by ContentRegistry)" if path.begins_with("user://") else ""
	_log_add("ok", "saved %s%s" % [path, note])
	return path


func load_reference() -> bool:
	var sdef: StationDefinition = ContentRegistry.get_station(_cfg.default_station_id)
	if sdef == null or not model.load_definition(sdef):
		_log_add("bad", "× could not load Station A")
		return false
	_log_add("ok", "loaded Station A")
	fit()
	return true


func reset_station() -> void:
	model.reset(_cfg.default_core_id)
	_log_add("ok", "new station, core hub")
	fit()


# ─── Model changes ───────────────────────────────────────────────────────────

func _on_changed() -> void:
	_overwrite_armed = ""
	# The module visuals only change when a module is added, removed or moved.
	var key: int = _layout_key()
	if key != _visuals_key or visuals == null:
		_visuals_key = key
		_rebuild_visuals()
	_rebuild_overlay()
	if _ghost != null and _ghost_id != model.module_id:
		_hide_ghost(true)
	if _mouse_in:
		update_ghost(_last_world)
	else:
		_hide_ghost()
	var list_key: String = "%s|%s|%d|%s" % [model.module_id, model.tool, model.remaining_capacity(), _filter]
	if list_key != _list_key:
		_list_key = list_key
		_refresh_list()
	_refresh_side()
	if _fit_pending and _vp.size.x > 0:
		_fit_pending = false
		fit()


func _layout_key() -> int:
	var parts: Array = []
	for m in model.layout.modules:
		parts.append([m["id"], m["cell"], m["rotation"]])
	return hash(parts)


func _rebuild_visuals() -> void:
	if visuals != null:
		visuals.free()
	visuals = Node3D.new()
	visuals.name = "StationVisuals"
	_world.add_child(visuals)
	var unit: float = _cfg.grid_unit
	for i in model.layout.modules.size():
		var m: Dictionary = model.layout.modules[i]
		var def: StationModuleDefinition = m["def"]
		var node := Node3D.new()
		node.name = "Module_%d_%s" % [i, def.id]
		node.transform = Station.module_xform_at(def, m["cell"], m["rotation"], unit)
		visuals.add_child(node)
		var v: Node3D = Station.build_module_visual(def, model.layout.faction)
		if v != null:
			_dim_glow(v)
			node.add_child(v)


## Builder view only: swap the shared faction material for a copy with weaker glow and a matte hull.
func _dim_glow(node: Node) -> void:
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var shared := mi.material_override as ShaderMaterial
			if shared != null:
				if not _dim_mats.has(shared):
					var copy := shared.duplicate() as ShaderMaterial
					copy.set_shader_parameter("glow_strength",
							float(shared.get_shader_parameter("glow_strength")) * UITokens.BUILDER_GLOW_SCALE)
					# Matte hull, no rim: all modules of one kind look the same from above.
					copy.set_shader_parameter("surface_primary", UITokens.BUILDER_HULL_SURFACE)
					copy.set_shader_parameter("surface_secondary", UITokens.BUILDER_HULL_SURFACE)
					copy.set_shader_parameter("rim_primary", Vector2.ZERO)
					copy.set_shader_parameter("rim_secondary", Vector2.ZERO)
					_dim_mats[shared] = copy
				mi.material_override = _dim_mats[shared]
		stack.append_array(n.get_children())


## Socket markers, dock lanes and the selection fill.
func _rebuild_overlay() -> void:
	if _overlay != null:
		_overlay.free()
	_overlay = Node3D.new()
	_overlay.name = "Overlay"
	_world.add_child(_overlay)
	var layout: StationLayout = model.layout
	if _layers["lanes"]:
		var lane_cells: Array[Vector3i] = []
		for m in layout.modules:
			lane_cells.append_array(StationLayout.reserved_cells(m["def"], m["cell"], m["rotation"]))
		_overlay.add_child(_quad_mesh(lane_cells, UITokens.BUILDER_LANE_INSET_M, UITokens.BUILDER_LANE_FILL))
	if model.selected >= 0 and model.selected < layout.modules.size():
		var s: Dictionary = layout.modules[model.selected]
		_overlay.add_child(_quad_mesh(StationLayout.placed_cells(s["def"], s["cell"], s["rotation"]),
				0.0, UITokens.ACCENT_FAINT))
	if _layers["sockets"]:
		for l in layout.links():
			_add_marker(_dot_mesh, l["cell"], l["face"], UITokens.BUILDER_SOCKET_LINKED)
		for o in layout.open_sockets():
			var col: Color = UITokens.BUILDER_SOCKET_BLOCKED if o["blocked"] else UITokens.BUILDER_SOCKET_OPEN
			_add_marker(_ring_mesh, o["cell"], o["face"], col)


func _add_marker(mesh: Mesh, cell: Vector3i, face: String, color: Color) -> void:
	var dir: Vector3i = StationLayout.face_dir(face)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _flat_mat(color, true)
	mi.position = Vector3(cell.x + 0.5 + dir.x * 0.5, 0.0, cell.z + 0.5 + dir.z * 0.5) * _cfg.grid_unit
	_overlay.add_child(mi)


## One mesh with a flat quad per cell (y = 0), shrunk by `inset` metres on every side.
func _quad_mesh(cells: Array[Vector3i], inset: float, color: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u: float = _cfg.grid_unit
	for c in cells:
		var x0: float = c.x * u + inset
		var x1: float = (c.x + 1) * u - inset
		var z0: float = c.z * u + inset
		var z1: float = (c.z + 1) * u - inset
		var a := Vector3(x0, 0.0, z0)
		var b := Vector3(x1, 0.0, z0)
		var d := Vector3(x1, 0.0, z1)
		var e := Vector3(x0, 0.0, z1)
		for p in [a, b, d, a, d, e]:
			st.add_vertex(p)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _flat_mat(color, true)
	return mi


func _flat_mat(color: Color, on_top: bool) -> StandardMaterial3D:
	var key: String = "%s_%s" % [color.to_html(true), on_top]
	if _flat_mats.has(key):
		return _flat_mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = on_top
	_flat_mats[key] = m
	return m


# ─── Ghost ───────────────────────────────────────────────────────────────────

func _show_ghost(g: Dictionary) -> void:
	if g.is_empty():
		_hide_ghost()
		return
	var def: StationModuleDefinition = _lookup.call(model.module_id)
	if _ghost == null:
		_ghost = Node3D.new()
		_ghost.name = "Ghost"
		_world.add_child(_ghost)
		var v: Node3D = Station.build_module_visual(def, model.layout.faction)
		if v != null:
			_set_ghost_material(v)
			_ghost.add_child(v)
		_ghost_id = model.module_id
	var ok: bool = g["reason"] == &"ok"
	var col: Color = UITokens.ACCENT if ok else UITokens.HOSTILE
	_ghost_mat.albedo_color = Color(col, UITokens.BUILDER_GHOST_ALPHA)
	_ghost.transform = Station.module_xform_at(def, g["cell"], g["rotation"], _cfg.grid_unit)
	_ghost.visible = true
	_tip.text = _reason_text(g, def)
	_tip.add_theme_color_override("font_color", col)
	_style_tip(ok)
	_tip_panel.visible = true
	var pos: Vector2 = _view.get_local_mouse_position() + UITokens.BUILDER_TIP_OFFSET
	var room: Vector2 = _view.size - _tip_panel.size
	_tip_panel.position = Vector2(clampf(pos.x, 0.0, maxf(room.x, 0.0)), clampf(pos.y, 0.0, maxf(room.y, 0.0)))
	_ov_bottom_right.text = "%s · TURN %d%s" % [def.display_name.to_upper(), g["rotation"],
			" · AUTO" if model.auto_turn else ""]
	_set_preview(int(g.get("load", 0)))


## The part of the capacity bar that shows the ghost's load.
func _set_preview(load_value: int) -> void:
	_preview = load_value
	_cap_bar.set_values(model.used_capacity(), model.capacity(), _preview)


func _hide_ghost(free_it: bool = false) -> void:
	if _ghost != null:
		if free_it:
			_ghost.free()
			_ghost = null
		else:
			_ghost.visible = false
	if _tip_panel != null:
		_tip_panel.visible = false
	if _cap_bar != null and model != null:
		_set_preview(0)
	if _ov_bottom_right != null and model != null and model.tool != &"build":
		_ov_bottom_right.text = "SELECT TOOL"


func _set_ghost_material(node: Node) -> void:
	if _ghost_mat == null:
		_ghost_mat = StandardMaterial3D.new()
		_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			(n as MeshInstance3D).material_override = _ghost_mat
		stack.append_array(n.get_children())


func _reason_text(g: Dictionary, def: StationModuleDefinition) -> String:
	var reason: String = String(g["reason"])
	var text: String = UITokens.BUILDER_REASON_TEXT.get(reason, reason)
	if reason == "ok":
		return "%s · %s" % ["Snap" if g["snap"] else "Place", def.display_name]
	if reason == "over_capacity":
		return "%s: needs %d, %d left" % [text, def.load_cost, model.remaining_capacity()]
	return text


# ─── Plan view input ─────────────────────────────────────────────────────────

## The 3D view has UI_SCALE times more pixels than the control that shows it.
func _sync_viewport_size() -> void:
	if _vp == null:
		return
	_vp.size = Vector2i(maxi(1, int(_view.size.x * UITokens.UI_SCALE)), maxi(1, int(_view.size.y * UITokens.UI_SCALE)))
	if _fit_pending and _vp.size.x > 1:
		_fit_pending = false
		fit.call_deferred()


## `pos` is in control (logical) pixels of the plan view.
func _screen_to_world(pos: Vector2) -> Vector3:
	pos *= UITokens.UI_SCALE
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(_cam.project_ray_origin(pos), _cam.project_ray_normal(pos))
	if hit == null:
		return Vector3.ZERO
	var p: Vector3 = hit
	return Vector3(p.x, 0.0, p.z)


func _zoom_at(pos: Vector2, factor: float) -> void:
	var before: Vector3 = _screen_to_world(pos)
	_cam.size = clampf(_cam.size * factor, UITokens.BUILDER_ZOOM_MIN, UITokens.BUILDER_ZOOM_MAX)
	var after: Vector3 = _screen_to_world(pos)
	_cam.position += before - after


func _on_view_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var pos: Vector2 = (event as InputEventMouseMotion).position
		if _pan_active:
			var now: Vector3 = _screen_to_world(pos)
			_cam.position += _pan_anchor - now
			return
		_last_world = _screen_to_world(pos)
		if model.tool == &"build":
			update_ghost(_last_world)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.0 / UITokens.BUILDER_ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, UITokens.BUILDER_ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE or (mb.button_index == MOUSE_BUTTON_LEFT and _space):
			_pan_active = mb.pressed
			_pan_anchor = _screen_to_world(mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_overwrite_armed = ""
			get_viewport().gui_release_focus()
			var world: Vector3 = _screen_to_world(mb.position)
			if model.tool == &"build":
				place_at_world(world)
			else:
				select_at_world(world)
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_pan_active = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var idx: int = model.index_at(_screen_to_world(mb.position))
			if idx >= 0:
				model.selected = idx
				if remove_selected() != &"ok":
					_on_changed()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.keycode == KEY_SPACE:
		_space = k.pressed
		get_viewport().set_input_as_handled()
		return
	if not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_R:
			model.rotate_manual()
		KEY_V:
			model.set_tool(&"select" if model.tool == &"build" else &"build")
		KEY_DELETE, KEY_BACKSPACE:
			remove_selected()
		KEY_F:
			fit()
		KEY_ESCAPE:
			model.deselect()
		_:
			return
	get_viewport().set_input_as_handled()


# ─── Build: plan view ────────────────────────────────────────────────────────

func _build_view() -> void:
	# The centre area holds the plan view and the text and buttons drawn over it.
	_centre = Control.new()
	_centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_centre.offset_left = UITokens.BUILDER_LEFT_W + UITokens.BUILDER_GAP * 2
	_centre.offset_right = -(UITokens.BUILDER_RIGHT_W + UITokens.BUILDER_GAP * 2)
	_centre.offset_top = UITokens.BUILDER_TOP_H + UITokens.BUILDER_GAP * 2
	_centre.offset_bottom = -(UITokens.BUILDER_BOTTOM_H + UITokens.BUILDER_GAP)
	_centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_centre)
	# The 3D view is rendered at real pixels (logical size x UI_SCALE) and shown scaled down,
	# so it stays sharp. Mouse positions are scaled up by UI_SCALE in _screen_to_world.
	_view = TextureRect.new()
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.gui_input.connect(_on_view_input)
	_view.mouse_entered.connect(func() -> void:
		_mouse_in = true
		get_viewport().gui_release_focus())
	_view.mouse_exited.connect(func() -> void:
		_mouse_in = false
		_hide_ghost())
	_view.resized.connect(_sync_viewport_size)
	_centre.add_child(_view)

	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.handle_input_locally = false
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_view.texture = _vp.get_texture()
	_sync_viewport_size()
	_world = Node3D.new()
	_world.name = "World"
	_vp.add_child(_world)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = UITokens.BUILDER_BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = UITokens.GREY_100
	env.ambient_light_energy = UITokens.BUILDER_AMBIENT_ENERGY
	var we := WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = UITokens.BUILDER_SUN_ROT_DEG
	sun.light_energy = UITokens.BUILDER_SUN_ENERGY
	sun.light_specular = 0.0
	sun.shadow_enabled = false
	_world.add_child(sun)

	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_cam.size = UITokens.BUILDER_START_SIZE
	_cam.near = 1.0
	_cam.far = UITokens.BUILDER_CAM_HEIGHT * 2.0
	_cam.position = Vector3(0.0, UITokens.BUILDER_CAM_HEIGHT, 0.0)
	_cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_world.add_child(_cam)

	var plane := PlaneMesh.new()
	var side: float = UITokens.BUILDER_GRID_CELLS * _cfg.grid_unit
	plane.size = Vector2(side, side)
	var gm := ShaderMaterial.new()
	gm.shader = GRID_SHADER
	gm.set_shader_parameter("cell", _cfg.grid_unit)
	gm.set_shader_parameter("major_every", UITokens.BUILDER_GRID_MAJOR_EVERY)
	gm.set_shader_parameter("line_px", UITokens.BUILDER_GRID_LINE_PX)
	gm.set_shader_parameter("minor_color", UITokens.BUILDER_GRID_MINOR)
	gm.set_shader_parameter("major_color", UITokens.BUILDER_GRID_MAJOR)
	_grid = MeshInstance3D.new()
	_grid.mesh = plane
	_grid.material_override = gm
	_grid.position = Vector3(0.0, UITokens.BUILDER_GRID_Y, 0.0)
	_world.add_child(_grid)

	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = UITokens.BUILDER_RING_INNER_M
	_ring_mesh.outer_radius = UITokens.BUILDER_RING_OUTER_M
	_dot_mesh = CylinderMesh.new()
	_dot_mesh.top_radius = UITokens.BUILDER_DOT_RADIUS_M
	_dot_mesh.bottom_radius = UITokens.BUILDER_DOT_RADIUS_M
	_dot_mesh.height = UITokens.BUILDER_DOT_HEIGHT_M

	# Text on the plan view: header, module name, and the reason tip next to the cursor.
	_ov_top_left = _make_label("PLAN VIEW · %d M GRID" % int(_cfg.grid_unit), UITokens.SIZE_PANEL_HDR, UITokens.GREY_50)
	_ov_top_left.position = Vector2(UITokens.COMPACT_PAD_W, UITokens.COMPACT_PAD_H)
	_ov_bottom_right = _make_label("", UITokens.SIZE_PANEL_HDR, UITokens.GREY_50)
	_ov_bottom_right.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_ov_bottom_right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_ov_bottom_right.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ov_bottom_right.offset_right = -UITokens.COMPACT_PAD_W
	_ov_bottom_right.offset_bottom = -UITokens.COMPACT_PAD_H
	_tip_panel = PanelContainer.new()
	_tip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip = _make_label("", UITokens.SIZE_DATA_VALUE, UITokens.GREY_100, true)
	_tip_panel.add_child(_tip)
	_tip_panel.visible = false
	for c in [_ov_top_left, _ov_bottom_right, _tip_panel]:
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_centre.add_child(c)
	# Tool buttons, top right of the plan view.
	var tools := HBoxContainer.new()
	tools.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	tools.grow_vertical = Control.GROW_DIRECTION_BEGIN
	tools.offset_left = UITokens.COMPACT_PAD_W
	tools.offset_bottom = -UITokens.COMPACT_PAD_H
	tools.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
	_centre.add_child(tools)
	_btn_select = _make_button("SELECT", func() -> void: model.set_tool(&"select" if model.tool == &"build" else &"build"))
	_btn_auto = _make_button("AUTO-TURN", func() -> void:
		model.auto_turn = not model.auto_turn
		_on_changed())
	tools.add_child(_btn_select)
	tools.add_child(_btn_auto)
	tools.add_child(_make_button("ROTATE", func() -> void: model.rotate_manual()))
	tools.add_child(_make_button("FIT", fit))


# ─── Build: panels ───────────────────────────────────────────────────────────

func _build_top_bar() -> void:
	var bar := _ChamferPanel.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = UITokens.BUILDER_GAP
	bar.offset_right = -UITokens.BUILDER_GAP
	bar.offset_top = UITokens.BUILDER_GAP
	bar.offset_bottom = UITokens.BUILDER_GAP + UITokens.BUILDER_TOP_H
	add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITokens.COMPACT_PAD_W)
	bar.add_child(_pad(row))

	var mode := _make_label("BUILDER", UITokens.SIZE_SHIP_NAME, UITokens.ACCENT)
	UITokens.apply_font_label_weight(mode, UITokens.SIZE_SHIP_NAME, 700)
	row.add_child(mode)
	# Construction method: display only in S3.
	var in_place := _make_button("IN PLACE", Callable())
	_style_button(in_place, true)
	in_place.disabled = true
	row.add_child(in_place)
	var tow := _make_button("TOW", Callable())
	tow.disabled = true
	row.add_child(tow)
	_name_edit = LineEdit.new()
	_name_edit.text = UITokens.BUILDER_DEFAULT_ID
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size.x = UITokens.BUILDER_NAME_MIN_W
	_name_edit.add_theme_font_override("font", UITokens.get_font_data())
	_name_edit.add_theme_font_size_override("font_size", UITokens.SIZE_DATA_VALUE)
	_name_edit.text_changed.connect(func(_t: String) -> void:
		_overwrite_armed = ""
		_refresh_title())
	_name_edit.text_submitted.connect(func(_t: String) -> void: _name_edit.release_focus())
	row.add_child(_name_edit)
	_title_name = _make_label("", UITokens.SIZE_COORD, UITokens.GREY_50, true)
	row.add_child(_title_name)
	row.add_child(_make_button("LOAD A", load_reference))
	row.add_child(_make_button("RESET", reset_station))
	var save := _make_button("SAVE", func() -> void:
		save_station(_name_edit.text.strip_edges(), _display_name()))
	_style_button(save, true)
	row.add_child(save)
	_refresh_title()


func _build_left_panel() -> void:
	var panel := _ChamferPanel.new()
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = UITokens.BUILDER_GAP
	panel.offset_right = UITokens.BUILDER_GAP + UITokens.BUILDER_LEFT_W
	panel.offset_top = UITokens.BUILDER_TOP_H + UITokens.BUILDER_GAP * 2
	panel.offset_bottom = -(UITokens.BUILDER_BOTTOM_H + UITokens.BUILDER_GAP)
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
	panel.add_child(_pad(col))

	var head := HBoxContainer.new()
	head.add_child(_make_label("MODULES", UITokens.SIZE_PANEL_HDR, UITokens.GREY_50))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_remain_tag = _make_label("", UITokens.SIZE_PANEL_HDR, UITokens.GREY_80)
	head.add_child(_remain_tag)
	col.add_child(head)

	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", UITokens.BUILDER_GAP)
	flow.add_theme_constant_override("v_separation", UITokens.BUILDER_GAP)
	col.add_child(flow)
	for r in UITokens.BUILDER_ROLES:
		var role: String = r
		var chip := _make_button(role.to_upper(), func() -> void:
			_filter = role
			_refresh_list())
		chip.set_meta("role", role)
		flow.add_child(chip)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
	scroll.add_child(_list)
	set_meta("chip_flow", flow)


func _build_right_panel() -> void:
	var panel := _ChamferPanel.new()
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -(UITokens.BUILDER_GAP + UITokens.BUILDER_RIGHT_W)
	panel.offset_right = -UITokens.BUILDER_GAP
	panel.offset_top = UITokens.BUILDER_TOP_H + UITokens.BUILDER_GAP * 2
	panel.offset_bottom = -(UITokens.BUILDER_BOTTOM_H + UITokens.BUILDER_GAP)
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
	panel.add_child(_pad(col))

	var head := HBoxContainer.new()
	head.add_child(_make_label("CORE CAPACITY", UITokens.SIZE_PANEL_HDR, UITokens.GREY_50))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_core_name = _make_label("", UITokens.SIZE_PANEL_HDR, UITokens.GREY_50)
	head.add_child(_core_name)
	col.add_child(head)

	var nums := HBoxContainer.new()
	_cap_used = _make_label("0", UITokens.SIZE_MODE_NAME, UITokens.GREY_100)
	UITokens.apply_font_label_weight(_cap_used, UITokens.SIZE_MODE_NAME, 700)
	_cap_max = _make_label("/ 0", UITokens.SIZE_DATA_VALUE, UITokens.GREY_50, true)
	_cap_max.size_flags_vertical = Control.SIZE_SHRINK_END
	nums.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
	nums.add_child(_cap_used)
	nums.add_child(_cap_max)
	col.add_child(nums)
	_cap_bar = _CapBar.new()
	col.add_child(_cap_bar)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", UITokens.COMPACT_PAD_W)
	col.add_child(grid)
	for key in ["MODULES", "LINKS", "OPEN SOCKETS", "BERTHS", "FOOTPRINT"]:
		var name_l := _make_label(key, UITokens.SIZE_DATA_LABEL, UITokens.GREY_50)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_l)
		var val := _make_label("", UITokens.SIZE_DATA_VALUE, UITokens.GREY_100, true)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(val)
		_stats[key] = val

	var layers := HBoxContainer.new()
	layers.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
	col.add_child(layers)
	for pair in [["sockets", "SOCKETS"], ["lanes", "DOCK LANES"], ["grid", "GRID"]]:
		var key: String = pair[0]
		var chip := _make_button(pair[1], func() -> void:
			_layers[key] = not _layers[key]
			_grid.visible = _layers["grid"]
			_rebuild_overlay()
			_refresh_side())
		layers.add_child(chip)
		_layer_chips[key] = chip

	_inspector = VBoxContainer.new()
	_inspector.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
	col.add_child(_inspector)

	col.add_child(_make_label("LOG", UITokens.SIZE_PANEL_HDR, UITokens.GREY_50))
	_log_box = VBoxContainer.new()
	col.add_child(_log_box)


func _build_hints() -> void:
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_left = UITokens.BUILDER_GAP * 2
	row.offset_top = -UITokens.BUILDER_BOTTOM_H
	row.offset_bottom = -UITokens.BUILDER_KEYCAP_PAD
	row.add_theme_constant_override("separation", UITokens.COMPACT_PAD_W)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	for pair in [["Click", "place"], ["R", "rotate"], ["V", "select tool"], ["Del", "remove selected"],
			["Wheel", "zoom"], ["Space", "+drag or middle-drag pan"], ["Esc", "deselect"], ["F", "fit"]]:
		var cap := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = UITokens.SURFACE
		sb.border_color = UITokens.GREY_20
		sb.set_border_width_all(int(UITokens.BUILDER_BORDER_PX))
		sb.set_content_margin_all(UITokens.BUILDER_KEYCAP_PAD)
		cap.add_theme_stylebox_override("panel", sb)
		cap.add_child(_make_label(pair[0], UITokens.SIZE_COORD, UITokens.GREY_80, true))
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
		item.add_child(cap)
		item.add_child(_make_label(pair[1], UITokens.SIZE_COORD, UITokens.GREY_50, true))
		row.add_child(item)


# ─── Refresh: panels ─────────────────────────────────────────────────────────

func _display_name() -> String:
	return _name_edit.text.strip_edges().replace("_", " ").capitalize()


func _refresh_title() -> void:
	_title_name.text = _display_name()


func _sorted_module_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for k in ContentRegistry.station_modules.keys():
		ids.append(StringName(k))
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var ca: bool = (_lookup.call(a) as StationModuleDefinition).role == "core"
		var cb: bool = (_lookup.call(b) as StationModuleDefinition).role == "core"
		if ca != cb:
			return ca
		return String(a) < String(b))
	return ids


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _refresh_list() -> void:
	for chip in (get_meta("chip_flow") as Control).get_children():
		_style_button(chip as Button, chip.get_meta("role") == _filter)
	_remain_tag.text = "%d LOAD FREE" % model.remaining_capacity()
	_clear(_list)
	for id in _sorted_module_ids():
		var def: StationModuleDefinition = _lookup.call(id)
		if _filter != "all" and def.role != _filter:
			continue
		_list.add_child(_make_row(def))


func _make_row(def: StationModuleDefinition) -> Button:
	var is_core: bool = def.role == "core"
	var no_fit: bool = not is_core and not model.fits_capacity(def.id)
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = UITokens.BUILDER_ROW_H
	b.tooltip_text = ("Needs %d load, %d left" % [def.load_cost, model.remaining_capacity()]) if no_fit else def.display_name
	_style_button(b, model.module_id == def.id and model.tool == &"build")
	b.pressed.connect(func() -> void: model.set_module(def.id))
	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.offset_left = UITokens.BUILDER_GAP
	hb.offset_right = -UITokens.BUILDER_GAP
	hb.add_theme_constant_override("separation", UITokens.BUILDER_GAP)
	if no_fit:
		hb.modulate = Color(1.0, 1.0, 1.0, UITokens.BUILDER_DIM_ALPHA)
	b.add_child(hb)
	var thumb := _Thumb.new(def)
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(thumb)
	var names := VBoxContainer.new()
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.custom_minimum_size.x = 0.0
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	var nm := _make_label(def.display_name.to_upper(), UITokens.SIZE_ROSTER_NAME, UITokens.GREY_100)
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var meta := _make_label("%d×%d · %d×%d m" % [def.size_cells.x, def.size_cells.z,
			int(def.size_cells.x * _cfg.grid_unit), int(def.size_cells.z * _cfg.grid_unit)],
			UITokens.SIZE_COORD, UITokens.GREY_50, true)
	names.add_child(nm)
	names.add_child(meta)
	hb.add_child(names)
	var load_box := VBoxContainer.new()
	load_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	load_box.alignment = BoxContainer.ALIGNMENT_CENTER
	var num := _make_label(str(def.capacity if is_core else def.load_cost), UITokens.SIZE_DATA_VALUE,
			UITokens.HOSTILE if no_fit else UITokens.GREY_100, true)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var unit_l := _make_label("CAPACITY" if is_core else "LOAD", UITokens.SIZE_BUTTON_LBL, UITokens.GREY_50)
	unit_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	load_box.add_child(num)
	load_box.add_child(unit_l)
	hb.add_child(load_box)
	return b


func _refresh_side() -> void:
	var layout: StationLayout = model.layout
	var used: int = model.used_capacity()
	var cap: int = model.capacity()
	_cap_used.text = str(used)
	_cap_max.text = "/ %d" % cap
	_cap_bar.set_values(used, cap, _preview)
	var core_i: int = -1
	for i in layout.modules.size():
		if (layout.modules[i]["def"] as StationModuleDefinition).role == "core":
			core_i = i
	_core_name.text = (layout.modules[core_i]["def"] as StationModuleDefinition).display_name.to_upper() if core_i >= 0 else "NO CORE"
	var open_count: int = 0
	for o in layout.open_sockets():
		if not o["blocked"]:
			open_count += 1
	var berths: int = 0
	for m in layout.modules:
		berths += (m["def"] as StationModuleDefinition).berths.size()
	(_stats["MODULES"] as Label).text = str(layout.modules.size())
	(_stats["LINKS"] as Label).text = str(layout.links().size())
	(_stats["OPEN SOCKETS"] as Label).text = str(open_count)
	(_stats["BERTHS"] as Label).text = str(berths)
	var b: Dictionary = model.footprint_bounds()
	if b.is_empty():
		(_stats["FOOTPRINT"] as Label).text = "0 × 0 m"
	else:
		var size: Vector3i = (b["max"] as Vector3i) - (b["min"] as Vector3i)
		(_stats["FOOTPRINT"] as Label).text = "%d × %d m" % [int(size.x * _cfg.grid_unit), int(size.z * _cfg.grid_unit)]
	for key in _layer_chips:
		_style_button(_layer_chips[key], _layers[key])
	_style_button(_btn_select, model.tool == &"select")
	_style_button(_btn_auto, model.auto_turn)
	_refresh_inspector()
	_refresh_log()


func _refresh_inspector() -> void:
	_clear(_inspector)
	var i: int = model.selected
	if i < 0 or i >= model.layout.modules.size():
		return
	var m: Dictionary = model.layout.modules[i]
	var def: StationModuleDefinition = m["def"]
	var head := HBoxContainer.new()
	head.add_child(_make_label("SELECTED", UITokens.SIZE_PANEL_HDR, UITokens.GREY_50))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(_make_label("#%d" % i, UITokens.SIZE_PANEL_HDR, UITokens.GREY_50))
	_inspector.add_child(head)
	_inspector.add_child(_make_label(def.display_name.to_upper(), UITokens.SIZE_ROSTER_NAME, UITokens.GREY_100))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", UITokens.COMPACT_PAD_W)
	_inspector.add_child(grid)
	var cell: Vector3i = m["cell"]
	var rows: Array = [
		["ROLE", def.role],
		["LOAD", ("core · cap %d" % def.capacity) if def.role == "core" else str(def.load_cost)],
		["HULL", str(int(def.hull_hp))],
		["CELL", "%d, %d · turn %d" % [cell.x, cell.z, m["rotation"]]],
	]
	for r in rows:
		var name_l := _make_label(r[0], UITokens.SIZE_DATA_LABEL, UITokens.GREY_50)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_l)
		var val := _make_label(r[1], UITokens.SIZE_DATA_VALUE, UITokens.GREY_100, true)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(val)
	grid.add_child(_make_label("STAGE", UITokens.SIZE_DATA_LABEL, UITokens.GREY_50))
	var stage_row := HBoxContainer.new()
	stage_row.alignment = BoxContainer.ALIGNMENT_END
	var stage: int = m["stage"]
	stage_row.add_child(_make_button("-", func() -> void: model.set_stage(i, stage - 1)))
	var sv := _make_label(str(stage), UITokens.SIZE_DATA_VALUE, UITokens.GREY_100, true)
	stage_row.add_child(sv)
	stage_row.add_child(_make_button("+", func() -> void: model.set_stage(i, stage + 1)))
	grid.add_child(stage_row)
	var rm := _make_button("REMOVE MODULE", remove_selected)
	rm.disabled = def.role == "core"
	_inspector.add_child(rm)


func _log_add(kind: String, msg: String) -> void:
	_log.push_front({"kind": kind, "msg": msg, "time": Time.get_time_string_from_system().substr(0, 5)})
	if _log.size() > UITokens.BUILDER_LOG_LINES:
		_log.resize(UITokens.BUILDER_LOG_LINES)
	print("[StationBuilder] %s" % msg)
	if _log_box != null:
		_refresh_log()


func _refresh_log() -> void:
	_clear(_log_box)
	for e in _log:
		var kind: String = e["kind"]
		var col: Color = UITokens.GREY_80
		if kind == "ok":
			col = UITokens.ACCENT
		elif kind == "bad":
			col = UITokens.HOSTILE
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", UITokens.COMPACT_PAD_H)
		line.add_child(_make_label(e["time"], UITokens.SIZE_COORD, UITokens.GREY_50, true))
		var t := _make_label(e["msg"], UITokens.SIZE_COORD, col, true)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.custom_minimum_size.x = 1.0
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(t)
		_log_box.add_child(line)


# ─── Small UI helpers ────────────────────────────────────────────────────────

func _pad(child: Control) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", UITokens.BUILDER_PANEL_PAD)
	m.add_theme_constant_override("margin_right", UITokens.BUILDER_PANEL_PAD)
	m.add_theme_constant_override("margin_top", UITokens.BUILDER_PANEL_PAD)
	m.add_theme_constant_override("margin_bottom", UITokens.BUILDER_PANEL_PAD)
	m.add_child(child)
	return m


func _make_label(text: String, size: int, color: Color, data_font: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if data_font:
		UITokens.apply_font_data(l, size)
	else:
		UITokens.apply_font_label(l, size)
	l.add_theme_color_override("font_color", color)
	return l


func _make_button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	if on_press.is_valid():
		b.pressed.connect(on_press)
	_style_button(b, false)
	return b


func _style_button(b: Button, active: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITokens.ACCENT_FAINT if active else UITokens.SURFACE
	sb.border_color = UITokens.ACCENT if active else UITokens.GREY_20
	sb.set_border_width_all(int(UITokens.BUILDER_BORDER_PX))
	sb.set_content_margin_all(UITokens.BUILDER_GAP)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(state, sb)
	var fg: Color = UITokens.ACCENT if active else UITokens.GREY_80
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", UITokens.GREY_100)
	b.add_theme_color_override("font_pressed_color", UITokens.GREY_100)
	b.add_theme_color_override("font_disabled_color", UITokens.GREY_50 if not active else fg)
	var font: Font = UITokens.get_font_label()
	if font != null:
		b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", UITokens.SIZE_BUTTON_LBL)


func _style_tip(ok: bool) -> void:
	if not _tip_boxes.has(ok):
		var color: Color = UITokens.ACCENT if ok else UITokens.HOSTILE
		var sb := StyleBoxFlat.new()
		sb.bg_color = UITokens.SURFACE_RAISED
		sb.border_color = color
		sb.set_border_width_all(int(UITokens.BUILDER_BORDER_PX))
		sb.set_content_margin_all(UITokens.BUILDER_GAP)
		_tip_boxes[ok] = sb
	_tip_panel.add_theme_stylebox_override("panel", _tip_boxes[ok])


## Panel with the two corners clipped by UITokens.CLIP_SIZE.
class _ChamferPanel extends PanelContainer:
	func _init() -> void:
		add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	func _draw() -> void:
		var c: float = float(UITokens.CLIP_SIZE)
		var s: Vector2 = size
		var pts := PackedVector2Array([Vector2(c, 0.0), Vector2(s.x, 0.0), Vector2(s.x, s.y - c),
				Vector2(s.x - c, s.y), Vector2(0.0, s.y), Vector2(0.0, c)])
		draw_colored_polygon(pts, UITokens.SURFACE)
		pts.append(pts[0])
		draw_polyline(pts, UITokens.GREY_20, UITokens.BUILDER_BORDER_PX)


## Capacity bar: used load, and a preview of the ghost's load after it.
class _CapBar extends Control:
	var _used: int = 0
	var _cap: int = 0
	var _pre: int = 0

	func _init() -> void:
		custom_minimum_size = Vector2(0.0, UITokens.BUILDER_BAR_H)

	func set_values(used: int, cap: int, pre: int) -> void:
		_used = used
		_cap = cap
		_pre = pre
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UITokens.GREY_08)
		draw_rect(Rect2(Vector2.ZERO, size), UITokens.GREY_20, false, UITokens.BUILDER_BORDER_PX)
		if _cap <= 0:
			return
		var f: float = clampf(float(_used) / _cap, 0.0, 1.0)
		var col: Color = UITokens.ACCENT
		if f > UITokens.BUILDER_BAR_CRIT:
			col = UITokens.STATUS_CRITICAL
		elif f > UITokens.BUILDER_BAR_WARN:
			col = UITokens.STATUS_POWER
		draw_rect(Rect2(0.0, 0.0, size.x * f, size.y), col)
		if _pre > 0:
			var over: bool = _used + _pre > _cap
			var pf: float = (1.0 - f) if over else float(_pre) / _cap
			var pc: Color = UITokens.HOSTILE if over else Color(col, UITokens.BUILDER_PREVIEW_ALPHA)
			draw_rect(Rect2(size.x * f, 0.0, size.x * pf, size.y), pc)


## Module thumbnail: flat footprint in the role colour, with a dot on every socket.
class _Thumb extends Control:
	var _def: StationModuleDefinition

	func _init(def: StationModuleDefinition) -> void:
		_def = def
		custom_minimum_size = Vector2(UITokens.BUILDER_THUMB_W, UITokens.BUILDER_THUMB_W)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UITokens.GREY_08)
		var cells: Array[Vector3i] = _def.footprint()
		var w: int = 1
		var h: int = 1
		for c in cells:
			w = maxi(w, c.x + 1)
			h = maxi(h, c.z + 1)
		var pad: float = float(UITokens.BUILDER_THUMB_PAD)
		var scale: float = (size.x - 2.0 * pad) / float(maxi(w, h))
		var origin := Vector2((size.x - w * scale) * 0.5, (size.y - h * scale) * 0.5)
		var col: Color = UITokens.BUILDER_ROLE_COLOR.get(_def.role, UITokens.GREY_50)
		for c in cells:
			var r := Rect2(origin + Vector2(c.x, c.z) * scale, Vector2(scale, scale))
			draw_rect(r, Color(col, UITokens.BUILDER_THUMB_FILL_ALPHA))
			draw_rect(r, col, false, UITokens.BUILDER_BORDER_PX)
		for s in _def.sockets:
			var dir: Vector3i = StationLayout.face_dir(s.face)
			var p := origin + Vector2(s.cell.x + 0.5 + dir.x * 0.5, s.cell.z + 0.5 + dir.z * 0.5) * scale
			draw_circle(p, UITokens.BUILDER_THUMB_SOCKET, UITokens.ACCENT)
