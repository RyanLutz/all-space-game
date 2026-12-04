extends Node

## All color, typography, and surface design tokens for Deep March UI.
## Every UI file must reference these constants — no hardcoded values elsewhere.
## Registered as autoload "UITokens" in project.godot.

# General tokens, mirrored from the Figma design system (system-ui_design.md, Design Tokens).
# A token names a general role. A new feature uses an existing token.

# ─── Text, line and fill ──────────────────────────────────────────────────────
# Base: rgb(210, 218, 224) — slightly cool light grey, never pure white.

const TEXT_PRIMARY   := Color(0.824, 0.855, 0.878, 0.95)   # Names, active values
const TEXT_SECONDARY := Color(0.824, 0.855, 0.878, 0.70)   # Data readouts, button text
const TEXT_MUTED     := Color(0.824, 0.855, 0.878, 0.42)   # Labels, keys, hints
const BORDER         := Color(0.824, 0.855, 0.878, 0.16)   # Borders, dividers, thin lines
const FILL_SUBTLE    := Color(0.824, 0.855, 0.878, 0.06)   # Bar tracks, inactive cells, fields

# ─── Surfaces ─────────────────────────────────────────────────────────────────

const SURFACE        := Color(0.024, 0.047, 0.086, 0.94)   # Panels
const SURFACE_RAISED := Color(0.039, 0.071, 0.125, 0.96)   # Menus, tips, hover, active slots

# ─── Accent — mode identity ───────────────────────────────────────────────────

const ACCENT           := Color(0.133, 0.800, 0.659, 1.00)  # Pilot
const ACCENT_DIM       := Color(0.133, 0.800, 0.659, 0.42)
const ACCENT_FAINT     := Color(0.133, 0.800, 0.659, 0.12)
const TAC_ACCENT       := Color(0.165, 0.722, 0.800, 1.00)  # Tactical
const TAC_ACCENT_DIM   := Color(0.165, 0.722, 0.800, 0.42)
const TAC_ACCENT_FAINT := Color(0.165, 0.722, 0.800, 0.12)

# ─── Status ───────────────────────────────────────────────────────────────────

const STATUS_SUCCESS      := Color(0.239, 0.722, 0.416, 1.00)
const STATUS_WARNING      := Color(0.784, 0.604, 0.157, 1.00)
const STATUS_DANGER       := Color(0.831, 0.298, 0.220, 1.00)  # Also hostile
const STATUS_DANGER_DIM   := Color(0.831, 0.298, 0.220, 0.42)
const STATUS_DANGER_FAINT := Color(0.831, 0.298, 0.220, 0.12)

# ─── Spacing ──────────────────────────────────────────────────────────────────

const SPACE_2XS := 2
const SPACE_XS  := 4
const SPACE_SM  := 6
const SPACE_MD  := 8
const SPACE_LG  := 16
const SPACE_XL  := 20
const BORDER_PX := 1

# ─── Typography (text styles) ─────────────────────────────────────────────────

const SIZE_DISPLAY    := 20   # Display: Orbitron bold
const SIZE_TITLE      := 16   # Title: Orbitron bold
const SIZE_LABEL      := 9    # Label / Label Strong: Orbitron
const SIZE_DATA       := 11   # Data: Share Tech Mono
const SIZE_DATA_SMALL := 9    # Data Small: Share Tech Mono
const WEIGHT_STRONG   := 600
const WEIGHT_BOLD     := 700

# ─── System map (system-locations.md §8, Q3) ──────────────────────────────────

const MAP_WINDOW_FRACTION := 0.8    # System map window size, fraction of the screen
const MAP_FIT_FRACTION    := 0.92   # Outermost body / location sits at this fraction of the map half-size
const MAP_STAR_RADIUS     := 6.0    # Star disc radius, px
const MAP_DOT_RADIUS      := 3.5    # Location dot radius, px
const MAP_DOT_RADIUS_HOT  := 5.0    # Current / hovered location dot radius, px
const MAP_RING_RADIUS     := 9.0    # Current-location ring radius, px
const MAP_HIT_RADIUS      := 10.0   # Mouse pick radius around a location dot, px
const MAP_LINE_WIDTH      := 1.0    # Orbit, ring and overlay line width, px
const MAP_LIST_RATIO      := 0.5    # Location list width as a stretch ratio of the drawn map (1.0)
const MAP_CANVAS_LAYER    := 7      # CanvasLayer of the map window: above the HUD (1), TacticalUI (5) and the warp view (6)
const WARP_CANVAS_LAYER   := 6      # Warp view: covers the HUD (1) and TacticalUI (5); below the map window (7)

# ─── Pips, selection and arrival banner (system-ui_design.md, Q6) ───────────

const GROUP_PATH_WIDTH    := 1.5               # F4: path line width, px
const GROUP_PATH_DOT_RADIUS := 3.0             # F4: waypoint dot radius, px
const GROUP_PATH_DEST_RADIUS := 6.0            # F4: destination ring radius, px
const WARP_FORMING_TEXT   := "WARP: FORMING UP"   # HUD warp panel while the fleet forms up before a warp
const WARP_CHARGING_TEXT  := "WARP: CHARGING"
const WARP_INTERRUPTED_TEXT := "WARP INTERRUPTED: %s"   # F5: header after warp_interrupted (own ship)
const WARP_REJECTED_TEXT  := "WARP REJECTED: %s"        # F5: header after warp_request_rejected
const WARP_MSG_SEC        := 3.0                        # How long the message stays
## Warp interrupt / rejection reason (system-warp_transition.md §3, §4, §4.1) → header text.
const WARP_REASON_TEXT := {
	"damage": "DAMAGE", "power": "NO POWER", "input": "CANCELLED",
	"combat": "IN COMBAT", "busy": "DRIVE BUSY", "unknown_location": "UNKNOWN DESTINATION",
	"same_location": "ALREADY HERE", "out_of_range": "OUT OF RANGE", "full": "DESTINATION FULL",
	"not_owner": "NOT YOUR SHIP", "not_in_transit": "NOT IN TRANSIT", "docked": "DOCKED",
}

# ─── Dock panel (system-docking.md §12) ──────────────────────────────────────
const DOCK_LANE_WIDTH     := 1.5                                   # Lane line width, UI px
const DOCK_MARKER_RADIUS  := 5.0                                   # Wait point marker radius, UI px
const DOCK_PANEL_LEFT     := 16.0                                  # Text panel, under the warp panel (top left)
const DOCK_PANEL_TOP      := 164.0
const DOCK_PANEL_WIDTH    := 280.0
const DOCK_TEXT_NO_STATION := "NO STATION IN RANGE"
const DOCK_TEXT_FREE      := "DOCK %s"                              # Header of a refusal / cancel message
const DOCK_TEXT_HEAD      := "DOCKING  %s · BERTH %d · %s"
const DOCK_TEXT_RUNWAY    := "TO RUNWAY"
const DOCK_TEXT_WAITING   := "WAITING · %d AHEAD"
const DOCK_TEXT_APPROACH  := "DOCKING  APPROACH"
const DOCK_TEXT_DIST      := "DIST %.0f M"
const DOCK_TEXT_SPEED     := "SPEED %.1f M/S"
const DOCK_TEXT_LIMIT     := "LIMIT %.1f M/S"
const DOCK_TEXT_NO_LIMIT  := "LIMIT —"
const DOCK_TEXT_AUTOPILOT := "AUTOPILOT · THRUST TO CANCEL"
const DOCK_TEXT_UNDOCKING := "UNDOCKING"
const DOCK_TEXT_DOCKED    := "DOCKED  %s"
const DOCK_TEXT_FLEET     := "FLEET DOCKED: %d"
const DOCK_TEXT_UNDOCK    := "G  UNDOCK"
const DOCK_TEXT_UNDOCK_WAIT := "UNDOCK: WAITING FOR LANE"
## Dock refusal / end reason (system-docking.md §7.1, §8.1, §8.3) -> header text.
const DOCK_REASON_TEXT := {
	"unknown_station": "UNKNOWN STATION", "too_far": "TOO FAR", "unknown_size_class": "UNKNOWN SHIP SIZE",
	"no_landing_dock": "NO LANDING DOCK", "no_berth": "NO BERTH FOR THIS SHIP", "no_ship": "NO SHIP",
	"docked": "ALREADY DOCKED", "cancelled": "CANCELLED", "timeout": "TIMED OUT", "destroyed": "SHIP DESTROYED",
	"lost": "SHIP LOST", "berth_lost": "BERTH LOST",
}
const BANNER_FADE_IN_SEC  := 0.6    # Arrival banner fade in
const BANNER_HOLD_SEC     := 3.0    # Arrival banner full-opacity hold
const BANNER_FADE_OUT_SEC := 1.0    # Arrival banner fade out
const BANNER_TOP_MARGIN   := 40.0   # Arrival banner offset from the top, UI px

# ─── Station builder (system-stations.md §13.6) ──────────────────────────────
# Sizes are logical UI px (the root window is scaled by UI_SCALE). World sizes are metres.

const BUILDER_LEFT_W        := 196    # Module list panel width
const BUILDER_RIGHT_W       := 196    # Station panel width
const BUILDER_TOP_H         := 44     # Top bar height
const BUILDER_BOTTOM_H      := 18     # Key hint strip height
const BUILDER_NAME_MIN_W    := 90     # Station id field, smallest width
const BUILDER_GLOW_SCALE    := 0.25   # Faction glow strength factor in the builder view
const BUILDER_ROW_H         := 38     # Module list row height
const BUILDER_THUMB_W       := 30     # Module thumbnail size, px
const BUILDER_THUMB_PAD     := 4      # Space around the drawn footprint, px
const BUILDER_THUMB_SOCKET  := 1.6    # Socket dot radius in a thumbnail, px
const BUILDER_BAR_H         := 8      # Capacity bar height
const BUILDER_BAR_WARN      := 0.66   # Capacity bar turns amber above this share
const BUILDER_BAR_CRIT      := 0.85   # Capacity bar turns red above this share
const BUILDER_LOG_LINES     := 8      # Lines kept in the log panel
const BUILDER_TIP_OFFSET    := Vector2(16.0, -28.0)   # Reason tip offset from the cursor, screen px
const BUILDER_DEFAULT_ID    := "independent_station_b"
const BUILDER_ROLES: Array[String] = ["all", "core", "structure", "dock", "hangar", "habitat", "industry", "power", "defense", "yard"]
const BUILDER_GRID_MAJOR_EVERY := 5      # Major grid line every N cells
const BUILDER_GRID_LINE_PX  := 1.0       # Grid line width, screen px
const BUILDER_GRID_CELLS    := 120       # Grid plane size, cells per side
const BUILDER_GRID_Y        := -2.0      # Grid plane height (m), under the modules
const BUILDER_LANE_INSET_M  := 2.0       # Lane quad is this much smaller than its cell (m)
const BUILDER_THUMB_FILL_ALPHA := 0.35  # Thumbnail footprint fill
const BUILDER_GHOST_ALPHA   := 0.55
const BUILDER_DIM_ALPHA     := 0.5       # Module list row that does not fit the free capacity
const BUILDER_PREVIEW_ALPHA := 0.45      # Capacity bar preview of a valid ghost
const BUILDER_KEYCAP_PAD    := 2         # Key hint cap padding, px
const BUILDER_DOT_HEIGHT_M  := 0.2       # Linked socket dot height (m)
# Plan view light: nearly straight down, no shadows, even ambient, no hull shine.
const BUILDER_SUN_ROT_DEG   := Vector3(-80.0, 20.0, 0.0)
const BUILDER_SUN_ENERGY    := 0.4
const BUILDER_AMBIENT_ENERGY := 0.5
const BUILDER_HULL_SURFACE  := Vector4(0.9, 0.0, 0.0, 1.0)   # roughness, metallic, clearcoat, clearcoat roughness
const BUILDER_RING_INNER_M  := 3.0       # Socket ring radii (m)
const BUILDER_RING_OUTER_M  := 4.5
const BUILDER_DOT_RADIUS_M  := 3.0       # Linked socket dot radius (m)
const BUILDER_CAM_HEIGHT    := 600.0     # Plan camera height (m); far plane is twice this
const BUILDER_ZOOM_STEP     := 1.12      # Camera size factor per wheel notch
const BUILDER_ZOOM_MIN      := 20.0      # Smallest camera size (m)
const BUILDER_ZOOM_MAX      := 4000.0    # Largest camera size (m)
const BUILDER_FIT_PAD_CELLS := 3.0       # Empty cells around the station on Fit
const BUILDER_START_SIZE    := 600.0     # Camera size at start (m), before the first Fit
## Reason code -> tip text. `over_capacity` gets its numbers added by the builder.
const BUILDER_REASON_TEXT := {
	"ok": "Place here", "first_must_be_core": "The first module is a core", "core_exists": "A station has one core",
	"too_many_modules": "Too many modules", "over_capacity": "Over capacity", "too_far": "Too far from the core",
	"overlap": "Overlaps another module", "berth_blocked": "Blocks a dock lane", "no_link": "No matching socket here",
	"wrong_faction": "Wrong faction", "bad_cell": "Bad cell", "is_core": "The core cannot be removed",
	"disconnects": "Would cut off other modules", "bad_index": "Nothing there", "no_ghost": "Nothing to place",
}

# ─── Font Paths ────────────────────────────────────────────────────────────────
# Place Orbitron-Regular.ttf and ShareTechMono-Regular.ttf in assets/fonts/.
# Both are Google Fonts (OFL licensed). Download from fonts.google.com.

# ─── Scale ─────────────────────────────────────────────────────────────────────
# Global UI scale (root content_scale_factor). The 3D view keeps full resolution.
const UI_SCALE := 2.0

const _FONT_LABEL_PATH := "res://assets/fonts/Orbitron-VariableFont_wght.ttf"
const _FONT_DATA_PATH  := "res://assets/fonts/ShareTechMono-Regular.ttf"

var _font_label_cache: Font = null
var _font_data_cache: Font  = null


func _ready() -> void:
	get_tree().root.content_scale_factor = UI_SCALE


func get_font_label() -> Font:
	if _font_label_cache != null:
		return _font_label_cache
	if ResourceLoader.exists(_FONT_LABEL_PATH):
		_font_label_cache = load(_FONT_LABEL_PATH) as Font
	return _font_label_cache


func get_font_data() -> Font:
	if _font_data_cache != null:
		return _font_data_cache
	if ResourceLoader.exists(_FONT_DATA_PATH):
		_font_data_cache = load(_FONT_DATA_PATH) as Font
	return _font_data_cache


## Apply label-font override to a Label node. No-op if font not yet imported.
func apply_font_label(label: Control, size: int) -> void:
	var font := get_font_label()
	if font:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)


## Apply label-font with explicit weight (e.g. 700 for bold). Uses FontVariation
## to drive the variable font's wght axis. No-op if font not yet imported.
func apply_font_label_weight(label: Control, size: int, weight: int) -> void:
	var base := get_font_label()
	if base:
		var fv := FontVariation.new()
		fv.base_font = base
		fv.variation_opentype = {"wght": weight}
		label.add_theme_font_override("font", fv)
	label.add_theme_font_size_override("font_size", size)


## Apply data-font override to a Label node. No-op if font not yet imported.
func apply_font_data(label: Control, size: int) -> void:
	var font := get_font_data()
	if font:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)


# ─── Shared widget styles (Figma atoms Panel, Button) ─────────────────────────

## Square panel with a 1 px border. `active` gives the raised, accent-dim variant.
func panel_style(raised: bool = false, active: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = SURFACE_RAISED if raised or active else SURFACE
	sb.border_color = ACCENT_DIM if active else BORDER
	sb.set_border_width_all(BORDER_PX)
	return sb


func _button_box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(BORDER_PX)
	sb.content_margin_left = SPACE_MD
	sb.content_margin_right = SPACE_MD
	sb.content_margin_top = SPACE_SM
	sb.content_margin_bottom = SPACE_SM
	return sb


## Button states: default, hover, active, disabled. Call again when `active` changes.
func style_button(b: Button, active: bool = false, tactical: bool = false) -> void:
	var accent := TAC_ACCENT if tactical else ACCENT
	var on := _button_box(TAC_ACCENT_FAINT if tactical else ACCENT_FAINT, TAC_ACCENT_DIM if tactical else ACCENT_DIM)
	var idle := on if active else _button_box(SURFACE, BORDER)
	for state in ["normal", "pressed", "disabled"]:
		b.add_theme_stylebox_override(state, idle)
	b.add_theme_stylebox_override("hover", on if active else _button_box(SURFACE_RAISED, BORDER))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var fg := accent if active else TEXT_SECONDARY
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_color_override("font_hover_pressed_color", fg)
	b.add_theme_color_override("font_hover_color", accent if active else TEXT_PRIMARY)
	b.add_theme_color_override("font_disabled_color", accent if active else TEXT_MUTED)
	apply_font_label_weight(b, SIZE_LABEL, WEIGHT_STRONG)


func style_field(edit: LineEdit) -> void:
	for state in ["normal", "read_only"]:
		edit.add_theme_stylebox_override(state, _button_box(FILL_SUBTLE, BORDER))
	edit.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	edit.add_theme_color_override("font_color", TEXT_PRIMARY)
	edit.add_theme_color_override("font_uneditable_color", TEXT_MUTED)
	apply_font_data(edit, SIZE_DATA)


## Popup menu (Figma ContextMenu), tactical accent.
func style_menu(menu: PopupMenu) -> void:
	var panel := panel_style(true)
	panel.set_content_margin_all(SPACE_XS)
	menu.add_theme_stylebox_override("panel", panel)
	var hover := StyleBoxFlat.new()
	hover.bg_color = TAC_ACCENT_FAINT
	menu.add_theme_stylebox_override("hover", hover)
	menu.add_theme_color_override("font_color", TEXT_SECONDARY)
	menu.add_theme_color_override("font_hover_color", TAC_ACCENT)
	menu.add_theme_color_override("font_disabled_color", TEXT_MUTED)
	var font := get_font_data()
	if font:
		menu.add_theme_font_override("font", font)
	menu.add_theme_font_size_override("font_size", SIZE_DATA)
