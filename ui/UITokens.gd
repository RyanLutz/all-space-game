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
	"not_owner": "NOT YOUR SHIP", "not_in_transit": "NOT IN TRANSIT", "docked": "DOCKED",
}

# ─── Dock panel (system-docking.md §12) ──────────────────────────────────────
const DOCK_LANE           := Color(0.133, 0.800, 0.659, 0.60)      # Lane line mouth -> hold (ACCENT hue)
const DOCK_RING           := Color(0.133, 0.800, 0.659, 0.90)      # Hold tolerance ring, wait point marker
const DOCK_OVER_LIMIT     := STATUS_WARNING                        # SPEED line when above the band limit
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
const BUILDER_GAP           := 6      # Gap between panels
const BUILDER_PANEL_PAD     := 8      # Padding inside the builder panels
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
## Role colours for module thumbnails.
const BUILDER_ROLE_COLOR := {
	"core": Color(0.133, 0.800, 0.659, 1.0), "structure": Color(0.55, 0.62, 0.70, 1.0),
	"dock": Color(0.165, 0.722, 0.800, 1.0), "hangar": Color(0.45, 0.60, 0.85, 1.0),
	"habitat": Color(0.239, 0.722, 0.416, 1.0), "industry": Color(0.784, 0.471, 0.157, 1.0),
	"power": Color(0.784, 0.604, 0.157, 1.0), "defense": Color(0.831, 0.298, 0.220, 1.0),
	"yard": Color(0.70, 0.55, 0.80, 1.0),
}
const BUILDER_BG            := Color(0.012, 0.027, 0.055, 1.0)    # Plan view background
const BUILDER_GRID_MINOR    := Color(0.824, 0.855, 0.878, 0.06)
const BUILDER_GRID_MAJOR    := Color(0.824, 0.855, 0.878, 0.14)
const BUILDER_GRID_MAJOR_EVERY := 5      # Major grid line every N cells
const BUILDER_GRID_LINE_PX  := 1.0       # Grid line width, screen px
const BUILDER_GRID_CELLS    := 120       # Grid plane size, cells per side
const BUILDER_GRID_Y        := -2.0      # Grid plane height (m), under the modules
const BUILDER_SOCKET_OPEN   := STATUS_POWER      # Open socket marker (amber)
const BUILDER_SOCKET_LINKED := ACCENT            # Linked socket marker (teal)
const BUILDER_SOCKET_BLOCKED := HOSTILE          # Blocked socket marker (red)
const BUILDER_LANE_FILL     := Color(0.165, 0.722, 0.800, 0.12)   # Dock lane quad
const BUILDER_LANE_INSET_M  := 2.0       # Lane quad is this much smaller than its cell (m)
const BUILDER_THUMB_FILL_ALPHA := 0.35  # Thumbnail footprint fill
const BUILDER_GHOST_ALPHA   := 0.55
const BUILDER_DIM_ALPHA     := 0.5       # Module list row that does not fit the free capacity
const BUILDER_PREVIEW_ALPHA := 0.45      # Capacity bar preview of a valid ghost
const BUILDER_BORDER_PX     := 1.0       # Border and line width of builder widgets, px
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
