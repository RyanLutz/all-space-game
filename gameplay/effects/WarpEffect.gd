extends CanvasLayer
class_name WarpEffect

## Client warp transition controller (system-warp_transition.md §2, §2.2). Shows while the local
## player's fleet is in transit, hides the instance swap, and emits cinematic_active_changed
## (InputManager: neutral commands; PlayerState: Tactical locked). Two transition views:
##   in-system  WarpStreakView   (warp_transit_changed for the local owner; retarget updates it)
##   jump       fold (Q5, §2.4): FoldCharge glows the charging ships (every peer); on
##              warp_transition_started a white flash fades to black, black holds until the
##              arrival, then fades out while FoldCharge plays the arrival ring.
## Each view starts on its own signal; the arrival (shown_location_changed) fades either out.
## Layer WARP_CANVAS_LAYER: the system map window draws above it; the view hides while the
## galaxy map is open.

var _cfg: WarpConfig
var _root: Control          # faded as a whole
var _streak: WarpStreakView
var _fold: ColorRect        # jump: white flash → black
var _fold_charge: FoldCharge
var _label: Label
var _dest_name: String = ""
var _transit: WarpTransit = null   # in-system
var _ends_at: int = 0              # jump
var _active: bool = false
var _tween: Tween


func _ready() -> void:
	layer = UITokens.WARP_CANVAS_LAYER
	_cfg = (ResourceLoader.load("res://data/world_config.tres") as WorldConfig).warp
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var factory := ShipFactory.new()   # visual-only stand-ins (build_visual)
	factory.name = "StandInFactory"
	add_child(factory)
	_streak = WarpStreakView.new()
	_root.add_child(_streak)
	_streak.setup(_cfg, factory)

	_fold = ColorRect.new()
	_fold.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fold)
	_fold_charge = FoldCharge.new()
	_fold_charge.name = "FoldCharge"
	add_child(_fold_charge)
	_fold_charge.setup(_cfg)

	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_label.position.y -= 80
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITokens.apply_font_label_weight(_label, UITokens.SIZE_TITLE, UITokens.WEIGHT_BOLD)
	_root.add_child(_label)
	visible = false

	GameEventBus.warp_transition_started.connect(_on_jump_started)
	GameEventBus.warp_transit_changed.connect(_on_transit_changed)
	GameEventBus.shown_location_changed.connect(_on_shown_changed)
	GameEventBus.game_mode_changed.connect(func(_o: String, _n: String) -> void: _update_visible())


func _process(_delta: float) -> void:
	if not _active:
		return
	var left: float
	if _transit != null:
		left = maxf(0.0, _transit.end_time() - _transit.now())
	else:
		left = maxf(0.0, float(_ends_at - Time.get_ticks_msec()) / 1000.0)
	_label.text = "%s → %s   %.1f s" % ["JUMP" if _fold.visible else "WARP", _dest_name, left]


func _on_jump_started(to_location_id: StringName, travel_time: float) -> void:
	_ends_at = Time.get_ticks_msec() + int(travel_time * 1000.0)
	_transit = null
	_streak.visible = false
	_fold.visible = true
	_begin(to_location_id)
	# Flash: the screen is white at once, then fades to black; black holds until the arrival.
	if _tween:
		_tween.kill()
	_root.modulate.a = 1.0
	_fold.color = _cfg.fold_flash_color
	create_tween().tween_property(_fold, "color", Color.BLACK, _cfg.jump_flash_sec)


func _on_transit_changed(d: Dictionary) -> void:
	if int(d.get("owner_peer", 0)) != Session.local_peer:
		return   # another player's fleet: system map marker only
	var w := WarpTransit.from_dict(d)
	if _active and _transit != null:
		_transit = w   # retarget
		_streak.set_transit(w)
		_dest_name = _name_of(w.to_id)
		return
	_transit = w
	_fold.visible = false
	_streak.visible = true
	_streak.begin(w)
	_begin(w.to_id)


func _begin(to_id: StringName) -> void:
	_dest_name = _name_of(to_id)
	_active = true
	_update_visible()
	_root.modulate.a = 0.0
	_label.modulate.a = 1.0
	_fade(1.0, _cfg.fade_in_sec)
	GameEventBus.cinematic_active_changed.emit(true)


func _on_shown_changed(_location_id: StringName) -> void:
	if not _active:
		return
	_active = false
	_label.modulate.a = 0.0
	_streak.arrive()
	if _fold.visible:
		_fold_charge.arrival_ring()
	var sec := _cfg.arrival_fade_sec if _fold.visible else _cfg.streak_arrival_fade_sec
	_fade(0.0, sec, func() -> void:
		_streak.end()
		_transit = null
		_update_visible()
		GameEventBus.cinematic_active_changed.emit(false))


## Fade the view to `to` over `sec`; 0 s = cut at once (§2.2). `done` runs at the end.
func _fade(to: float, sec: float, done: Callable = Callable()) -> void:
	if _tween:
		_tween.kill()
	_tween = null
	if sec <= 0.0:
		_root.modulate.a = to
		if done.is_valid():
			done.call()
		return
	_tween = create_tween()
	_tween.tween_property(_root, "modulate:a", to, sec)
	if done.is_valid():
		_tween.finished.connect(done)


## Shown during a transition (and its fade-out), except over the galaxy map.
func _update_visible() -> void:
	visible = (_active or (_tween != null and _tween.is_running())) and PlayerState.game_mode != "galaxy_map"


static func _name_of(id: StringName) -> String:
	var def := LocationDirectory.get_definition(id)
	return def.display_name if def else String(id)
