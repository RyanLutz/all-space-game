extends Node

## All color, typography, and surface design tokens for All Space UI.
## Every UI file must reference these constants — no hardcoded values elsewhere.
## Registered as autoload "UITokens" in project.godot.

# ─── Grey Scale — Primary Text System ─────────────────────────────────────────
# Base: rgb(210, 218, 224) — slightly cool light grey, never pure white.

const GREY_100 := Color(0.824, 0.855, 0.878, 0.95)   # Primary text — names, active values
const GREY_80  := Color(0.824, 0.855, 0.878, 0.70)   # Secondary text — data readouts
const GREY_50  := Color(0.824, 0.855, 0.878, 0.42)   # Tertiary — labels, keys, hints
const GREY_20  := Color(0.824, 0.855, 0.878, 0.16)   # Borders, dividers, bar tracks
const GREY_08  := Color(0.824, 0.855, 0.878, 0.06)   # Subtle fills — inactive slots, bg

# ─── Accent Colors — Mode Identity ────────────────────────────────────────────

const ACCENT        := Color(0.133, 0.800, 0.659, 1.00)  # #22cca8 — Pilot mode
const ACCENT_DIM    := Color(0.133, 0.800, 0.659, 0.42)  # Selection rings, bar borders
const ACCENT_FAINT  := Color(0.133, 0.800, 0.659, 0.12)  # Active slot background fill

const TAC_ACCENT       := Color(0.165, 0.722, 0.800, 1.00)  # #2ab8cc — Tactical mode
const TAC_ACCENT_DIM   := Color(0.165, 0.722, 0.800, 0.42)  # Tactical selection rings
const TAC_ACCENT_FAINT := Color(0.165, 0.722, 0.800, 0.12)  # Tactical button background

# ─── Status Colors — Game State ────────────────────────────────────────────────

const HOSTILE       := Color(0.831, 0.298, 0.220, 1.00)  # #d44c38 — Enemy, threats
const HOSTILE_DIM   := Color(0.831, 0.298, 0.220, 0.42)  # Attack vectors, target rings
const HOSTILE_FAINT := Color(0.831, 0.298, 0.220, 0.12)  # Target panel background

const STATUS_HULL     := Color(0.239, 0.722, 0.416, 1.00)  # #3db86a — Hull > 66%
const STATUS_POWER    := Color(0.784, 0.604, 0.157, 1.00)  # #c89a28 — Power bar; hull 33–66%
const STATUS_WARNING  := Color(0.784, 0.471, 0.157, 1.00)  # #c87828 — Heat mid; hull warn
const STATUS_CRITICAL := Color(0.831, 0.220, 0.220, 1.00)  # #d43838 — Heat critical; hull < 20%

# ─── Surfaces ──────────────────────────────────────────────────────────────────

const SURFACE        := Color(0.024, 0.047, 0.086, 0.94)  # All panel backgrounds
const SURFACE_RAISED := Color(0.039, 0.071, 0.125, 0.96)  # Active button/slot backgrounds

# ─── Typography — Font Sizes ───────────────────────────────────────────────────

const SIZE_MODE_NAME   := 20  # Orbitron 700 — mode name ("PILOT", "TACTICAL")
const SIZE_SHIP_NAME   := 16  # Orbitron 700 — ship name in Vessel Status
const SIZE_PANEL_HDR   := 9   # Orbitron 400 — panel section headers
const SIZE_BUTTON_LBL  := 8   # Orbitron 600 — order toolbar button labels
const SIZE_ROSTER_NAME := 9   # Orbitron 600 — fleet roster ship names
const SIZE_DATA_VALUE  := 11  # Share Tech Mono 400 — numeric readouts
const SIZE_DATA_LABEL  := 9   # Orbitron 400 — data field labels
const SIZE_COORD       := 9   # Share Tech Mono 400 — coordinate/speed strings

# ─── Geometry ─────────────────────────────────────────────────────────────────

const CLIP_SIZE       := 14   # Corner-clip polygon size in pixels
const PANEL_PAD_H     := 16   # Standard panel padding — vertical
const PANEL_PAD_W     := 20   # Standard panel padding — horizontal
const COMPACT_PAD_H   := 10   # Compact panel padding — vertical (mode tag, sector)
const COMPACT_PAD_W   := 18   # Compact panel padding — horizontal

# ─── System map (system-locations.md §8, Q3) ──────────────────────────────────

const MAP_WINDOW_FRACTION := 0.8    # System map window size, fraction of the screen
const MAP_FIT_FRACTION    := 0.92   # Outermost body / location sits at this fraction of the map half-size
const MAP_STAR            := Color(1.0, 0.85, 0.4, 1.0)            # Star(s) at the system centre
const MAP_TRANSIT_OWN     := ACCENT                                 # Own fleet in transit: marker, path, flip point
const MAP_TRANSIT_OTHER   := TAC_ACCENT                             # Other players' fleets in transit
const MAP_ROUTE           := ACCENT                                 # Galaxy map route line to the selected reachable star (Q5)
const MAP_ORBIT           := GREY_20                                # Planet orbit circles
const MAP_BELT            := Color(0.784, 0.604, 0.157, 0.16)      # Belt rings (STATUS_POWER hue, faint)
const MAP_STAR_RADIUS     := 6.0    # Star disc radius, px
const MAP_DOT_RADIUS      := 3.5    # Location dot radius, px
const MAP_DOT_RADIUS_HOT  := 5.0    # Current / hovered location dot radius, px
const MAP_RING_RADIUS     := 9.0    # Current-location ring radius, px
const MAP_HIT_RADIUS      := 10.0   # Mouse pick radius around a location dot, px
const MAP_LINE_WIDTH      := 1.0    # Orbit, ring and overlay line width, px
const MAP_LIST_RATIO      := 0.5    # Location list width as a stretch ratio of the drawn map (1.0)
const MAP_CANVAS_LAYER    := 7      # CanvasLayer of the map window: above the HUD (1), TacticalUI (5) and the warp view (6)
const WARP_CANVAS_LAYER   := 6      # Warp view: covers the HUD (1) and TacticalUI (5); below the map window (7)

# ─── Radar, warp charge, galaxy map markers (D-13) ───────────────────────────
const RADAR_BG            := Color(0.016, 0.039, 0.078, 0.96)      # Radar disc fill
const RADAR_SWEEP         := Color(0.133, 0.800, 0.659, 0.65)      # Radar sweep line (ACCENT hue)
const WARP_CHARGE         := Color(0.25, 0.82, 1.0, 1.0)           # Pilot HUD warp charge bar
const GALAXY_HOVER_RING   := Color(0.7, 0.85, 1.0, 1.0)            # Galaxy star hover ring (alpha set in GalaxyStar)
const GALAXY_SELECT_RING  := Color(0.25, 0.82, 1.0, 1.0)           # Galaxy star selection ring
const GALAXY_DEBUG_DISC   := Color(0.4, 0.6, 1.0, 1.0)             # Debug disc (alpha set in GalaxyStar)
const GALAXY_DEBUG_LINE   := Color(0.5, 0.8, 1.0, 0.6)             # Debug line

# ─── Pips, selection and arrival banner (system-ui_design.md, Q6) ───────────

const PIP_SELECT_RING     := TAC_ACCENT        # Ring around the pip of a selected ship
const PIP_PREVIEW_RING    := TAC_ACCENT_DIM    # Fainter ring on ships inside the drag box
const DRAG_BOX_FILL       := TAC_ACCENT_FAINT  # Tactical drag-select box fill
const DRAG_BOX_BORDER     := TAC_ACCENT_DIM    # Tactical drag-select box border
const GROUP_PATH_LINE     := TAC_ACCENT_DIM    # F4: group leader path line (Tactical)
const GROUP_PATH_WAYPOINT := TAC_ACCENT        # F4: dot on each path waypoint
const GROUP_PATH_WIDTH    := 1.5               # F4: path line width, px
const GROUP_PATH_DOT_RADIUS := 3.0             # F4: waypoint dot radius, px
const GROUP_PATH_DEST_RADIUS := 6.0            # F4: destination ring radius, px
const WARP_FORMING_TEXT   := "WARP: FORMING UP"   # HUD warp panel while the fleet forms up before a warp
const WARP_CHARGING_TEXT  := "WARP: CHARGING"
const WARP_INTERRUPTED_TEXT := "WARP INTERRUPTED: %s"   # F5: header after warp_interrupted (own ship)
const WARP_REJECTED_TEXT  := "WARP REJECTED: %s"        # F5: header after warp_request_rejected
const WARP_ALERT          := STATUS_WARNING             # Header colour of the two messages above
const WARP_MSG_SEC        := 3.0                        # How long the message stays
## Warp interrupt / rejection reason (system-warp_transition.md §3, §4, §4.1) → header text.
const WARP_REASON_TEXT := {
	"damage": "DAMAGE", "power": "NO POWER", "input": "CANCELLED",
	"combat": "IN COMBAT", "busy": "DRIVE BUSY", "unknown_location": "UNKNOWN DESTINATION",
	"same_location": "ALREADY HERE", "out_of_range": "OUT OF RANGE", "full": "DESTINATION FULL",
	"not_owner": "NOT YOUR SHIP", "not_in_transit": "NOT IN TRANSIT",
}
const BANNER_FADE_IN_SEC  := 0.6    # Arrival banner fade in
const BANNER_HOLD_SEC     := 3.0    # Arrival banner full-opacity hold
const BANNER_FADE_OUT_SEC := 1.0    # Arrival banner fade out
const BANNER_TOP_MARGIN   := 40.0   # Arrival banner offset from the top, UI px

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
func apply_font_label(label: Label, size: int) -> void:
	var font := get_font_label()
	if font:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)


## Apply label-font with explicit weight (e.g. 700 for bold). Uses FontVariation
## to drive the variable font's wght axis. No-op if font not yet imported.
func apply_font_label_weight(label: Label, size: int, weight: int) -> void:
	var base := get_font_label()
	if base:
		var fv := FontVariation.new()
		fv.base_font = base
		fv.variation_opentype = {"wght": weight}
		label.add_theme_font_override("font", fv)
	label.add_theme_font_size_override("font_size", size)


## Apply data-font override to a Label node. No-op if font not yet imported.
func apply_font_data(label: Label, size: int) -> void:
	var font := get_font_data()
	if font:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
