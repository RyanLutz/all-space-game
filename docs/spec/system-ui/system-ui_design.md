# UI Design System
*Deep March — Tier 2 System Spec*

---

## Overview

This spec defines the visual language, design token system, component conventions, and HUD
layouts for all in-game UI in Deep March.

**Design Goals:**

- A single coherent visual identity that reads as one game across both HUD modes
- Mode identity communicated through accent color and layout density, not a fundamentally
  different aesthetic
- Information hierarchy driven by opacity, not gradients or drop shadows
- Every panel, bar, and label derivable from the token set — no one-off values in any UI file
- Readable at 1080p under the stress of active combat

**Core Aesthetic Decisions:**

- Primary text color is light grey at varying opacity — never pure white, never a hue
- Accent colors are reserved for game-state meaning (friendly / hostile / warning) — not
  decoration
- No gradients. Color transitions are handled by discrete state swaps (normal / warning /
  critical)
- Panels are square rectangles (see Panel Conventions)
- Two typefaces only: `Orbitron` for labels and headers, `Share Tech Mono` for data values

---

## Scene Tree Position

The UI lives in `CanvasLayer`s above the 3D world. It is never parented to any ship, physics
object, or game world node.

```
Main.tscn
    ├── GameOrchestrator           ← adds FleetCommandLayer (TacticalUI) at start
    ├── LocationManager
    ├── GameCamera (Camera3D)
    ├── GalaxyContainer
    ├── UILayer (CanvasLayer, layer 1)
    │       ├── PilotHUD           ← visible only in Pilot mode
    │       ├── ModeSwitch         ← always visible
    │       ├── BoundaryIndicator  ← edge arrow to the ship outside the location radius
    │       ├── ShipPips           ← both modes
    │       ├── SystemMap          ← own CanvasLayer 7 (map window) + SYSTEM / GALAXY switch
    │       ├── NetPanel           ← F2 session panel
    │       ├── GalacticMapLayer (CanvasLayer)
    │       └── ArrivalBanner
    ├── WarpEffect (CanvasLayer 6) ← warp view
    └── PerformanceOverlay         ← F3

FleetCommandLayer
    └── TacticalUI (CanvasLayer, layer 5)
            ├── ContextMenu (PopupMenu)   ← Tactical right-click on an own ship
            └── EscortPanel               ← top right; visible while the escort queue is not empty
```

UI components are separate nodes. No component holds a reference to another component. They
listen to `GameEventBus` for state, or poll the local ship (N-10). No game system holds a
reference to any UI node.

**Global scale:** `UITokens.UI_SCALE` = 2.0 is set as the root `content_scale_factor` in
`UITokens._ready()` (D-17). Every UI size is in scaled units; the 3D view keeps full resolution.

**System map input (user decision B-11):** while the system map is open, the player ship gets a
neutral command (no thrust, no fire); `system-command_input.md §3` step 1.

---

## Resources Defined

### UITokens (`ui/UITokens.gd`, autoload `UITokens`)

As built (D-13, 2026-11-28): `UITokens` is an autoload script that holds every color,
typography, geometry and surface token as a `const`, plus the font helpers. It is not a
`.tres` Resource; a token changes in the script, not in the Inspector.

It is the **single source of truth** for all visual values. No UI scene or script may
hardcode a color, font size, or surface value: add a token to `UITokens.gd` and use it
(R1a moved the last literals in PilotHUD, Radar and GalaxyStar there). Because `UITokens`
is an autoload instance, a token cannot be used in another script's `const` expression.

### Theme

There is no `UITheme.tres` (deleted in R1a, D-16: the game never applied it). Each UI node
builds its `StyleBoxFlat` and font overrides in code from `UITokens`.

---

## Design Tokens

The design reference is the Figma file **Deep March - UI Design System**:
https://www.figma.com/design/CdR82mRLW4ISNrFBiZQ3FS (pages: Foundations, Atoms, one page per
module). `ui/UITokens.gd` holds the same general tokens. Tokens name a general role, not a
feature: a new feature uses an existing token (user, 2026-12-04).

Values live only in `ui/UITokens.gd` and the Figma variables. This table gives the use.

| Figma | `UITokens` | Use for |
|---|---|---|
| `text/primary` | `TEXT_PRIMARY` | Names, titles, active values |
| `text/secondary` | `TEXT_SECONDARY` | Data readouts, idle button text |
| `text/muted` | `TEXT_MUTED` | Section headers, field labels, hints, disabled text |
| `border/default` | `BORDER` | Panel borders, dividers, thin world-overlay lines |
| `fill/subtle` | `FILL_SUBTLE` | Bar tracks, inactive cells, text fields |
| `surface/default` | `SURFACE` | Panel and button background |
| `surface/raised` | `SURFACE_RAISED` | Menus, tips, hover, active slots |
| `accent/default`, `dim`, `faint` (mode Pilot) | `ACCENT`, `ACCENT_DIM`, `ACCENT_FAINT` | Own / selected / active: text and marks, borders, fills |
| the same (mode Tactical) | `TAC_ACCENT`, `TAC_ACCENT_DIM`, `TAC_ACCENT_FAINT` | The same, for Tactical mode and fleet orders |
| `status/success` | `STATUS_SUCCESS` | Healthy state (hull) |
| `status/warning` | `STATUS_WARNING` | Caution, limits, power |
| `status/danger`, `dim`, `faint` | `STATUS_DANGER`, `_DIM`, `_FAINT` | Hostile, critical, refused |
| `space/2xs` 2, `xs` 4, `sm` 6, `md` 8, `lg` 16, `xl` 20 | `SPACE_2XS` … `SPACE_XL` | Padding and gaps |

There is one amber (`STATUS_WARNING`) and one red (`STATUS_DANGER`). Radar, warp, map, galaxy,
dock and builder drawings use these tokens; they have no colors of their own.

### Typography

Two typefaces: Orbitron (labels, headers, buttons) and Share Tech Mono (data).

| Text style | Font, weight | Size constant |
|---|---|---|
| Display | Orbitron `WEIGHT_BOLD` | `SIZE_DISPLAY` 20 |
| Title | Orbitron `WEIGHT_BOLD` | `SIZE_TITLE` 16 |
| Label | Orbitron regular | `SIZE_LABEL` 9 |
| Label Strong | Orbitron `WEIGHT_STRONG` | `SIZE_LABEL` 9 |
| Data | Share Tech Mono | `SIZE_DATA` 11 |
| Data Small | Share Tech Mono | `SIZE_DATA_SMALL` 9 |

Set fonts with `UITokens.apply_font_label()` (Label), `apply_font_label_weight()` (Display, Title,
Label Strong) and `apply_font_data()` (Data, Data Small).

### Atoms

| Figma atom | Code | Use for |
|---|---|---|
| `Panel` | `UITokens.panel_style(raised, active)` | Every box behind UI content |
| `Button` | `UITokens.style_button(button, active, tactical)` | Every button and toggle |
| `Bar` | `ui/components/StatBar`, `HeatBar` | A value from 0 to 100 % (labelled; thin heat) |
| `Segment` | `ui/components/SegBar` | A value in ten steps (shields) |
| `Divider` | no shared code: `HSeparator` colored `BORDER` | Split sections in a panel |
| `Marker` | no shared code: drawn in `ShipPips`, `Radar`, `SystemMapView` | Dot or ring on a map or on screen |
| `KeyCap` | no shared code: built in `StationBuilder` | A key name in a hint |
| `Icon` | no code yet | Placeholder for future icons |

Text fields (`style_field`) and popup menus (`style_menu`) are shared styles too. Module
components (Figma pages per module) are described in the sections of this spec.

### Rules for new UI

1. Use an existing atom and its code. Give an atom shared code when a second user needs it.
2. Use an existing token. Add a token only for a general role.
3. Change Figma and `UITokens` together, and update this section.
4. `test/UIStyleCheck.tscn` fails when a UI file gets more color literals, own `StyleBoxFlat`
   boxes or number font sizes than its reviewed count. Raise a count only after a check against
   rules 1 and 2.

---

## Panel Conventions

All panels are square `StyleBoxFlat` rectangles with a 1 px `BORDER`, built by
`UITokens.panel_style()`. No corner radius, glow or drop shadow; the corner-clip shape stays a
later item (docs/todo.md, D-20), and the station builder no longer clips its panels. Background
is `SURFACE`; raised panels (menus, tips, active slots) use `SURFACE_RAISED`. An active panel
has an `ACCENT_DIM` border (no top bar).

### Buttons and fields

Every button uses `UITokens.style_button()` (Figma `Button`): default `SURFACE` / `BORDER` /
secondary text; hover `SURFACE_RAISED` / primary text; active accent faint fill, accent dim
border, accent text; disabled muted text. Label Strong text. Tactical buttons pass the tactical
accent. Text fields use `UITokens.style_field()`; popup menus use `UITokens.style_menu()`.

---

## Indicator Components

Each component listed here is a reusable scene. Components receive their current value via
signal or method call and own their own display logic. No parent node reaches into a component
to set colors directly.

### Segmented Bar — Shields

Used for shields only. Ten equal segments in a horizontal row; inactive segments show a
subtle fill, active segments fill with the accent color. Number of lit segments is derived
from shield percentage.

### Filled Bar — Hull and Power

Single flat fill with no gradient. Track uses the subtle fill, no border. Hull bar uses
`STATUS_SUCCESS`; power bar uses `STATUS_WARNING`. The percentage label shifts to
`STATUS_DANGER` when hull drops below a danger threshold.

### Heat Bar — Weapons

Three discrete flat states (cool, warm, critical) with no gradient transitions. State is
applied instantly per update. Critical state adds a pulse animation.

### Roster HP Bar — Tactical Mode

Thin bar with no track border. Color shifts through success → warning → danger as hull percentage
drops.

`RosterRow` exists as a component; no built HUD uses it yet (the fleet roster panel is not
built, see Tactical HUD Layout).

---

## Pilot HUD Layout

The Pilot HUD has five panels (Target Lock is built but always hidden) and a hit-flash overlay.

```
┌──────────────────────────────────────────────────────────────────┐
│ [MODE TAG]                [TARGET LOCK]              [nothing]   │
│                                                                  │
│                        3D WORLD                                  │
│                                                                  │
│ [VESSEL STATUS]       [WEAPON SYSTEMS]              [RADAR]      │
└──────────────────────────────────────────────────────────────────┘
```

### Mode Tag — top-left

Shows the current mode name in the mode's accent color.

### Target Lock — top-center

**Not built yet** (D-21): the panel is created (target name in `STATUS_DANGER`, hull, distance,
threat) but stays hidden; there is no targeting system to fill it. See docs/todo.md.

### Vessel Status — bottom-left

Shows ship name, segmented shields bar, filled hull bar, filled power bar, and a
coordinate / speed readout in the data font.

### Weapon Systems — bottom-center

Grid of weapon slot panels, **one slot per hardpoint** of the local ship (D-18, user
2026-11-28), sorted by `hardpoint_id`; rebuilt on `player_ship_changed`. Each slot shows slot
number, weapon name, heat bar, and ammo text. A hardpoint without a weapon shows an empty slot.
The active slot receives accent-colored styling.

### Radar — bottom-right

Circular panel showing world-space positions converted to radar-local coordinates.
Player dot in accent, enemy dots in `STATUS_DANGER`. Animated sweep wedge rotates at a
constant rate. Range: `Radar.radar_range` (1000 m).

### Hit Flash Overlay

Full-screen `STATUS_DANGER` color rect that flashes on every `ship_damaged` for the local ship —
hull hits and hits the shield absorbs (D-19; `ship_damaged` fires for shield-only hits since F5)
— and decays linearly over time.

### Ship Pips (both modes)

`ShipPips` (`ui/pilot/ShipPips.gd`, a full-rect Control under `UILayer`) draws a dot on every
ship in the shown location when the camera is high (alpha from `fade_start_height` 350 m to
`fade_full_height` 900 m). Colour by relation: own ship (`TEXT_PRIMARY`, larger), own fleet
(`TAC_ACCENT`), hostile (`STATUS_DANGER`), other (`TEXT_SECONDARY`).

- **Selected (Q6):** a ring (`TAC_ACCENT`, radius `ring_radius`) around the pip of each
  ship in the tactical selection. Selection comes from `tactical_selection_changed` (local id
  set). The ring fades with the pips (visible whenever the pips are visible; the tactical
  zoom floor keeps them visible in Tactical).
- **Drag preview (Q6):** from `tactical_drag_box_changed`, a box (`TAC_ACCENT_FAINT`, border
  `TAC_ACCENT_DIM`) and a fainter ring (`TAC_ACCENT_DIM`) on each ship in the box. The box
  is drawn at full opacity at any zoom. Preview rules: system-fleet_command.md §5.2.
- **Group path (F4):** in Tactical mode only, from `group_path_changed` (own groups), a line
  from the leader through the remaining waypoints to the destination (`TAC_ACCENT_DIM`,
  width `GROUP_PATH_WIDTH`), a dot on each intermediate waypoint (`TAC_ACCENT`,
  `GROUP_PATH_DOT_RADIUS`) and a ring on the destination (`GROUP_PATH_DEST_RADIUS`). Full
  opacity at any zoom; removed when the path is empty or the leader is gone.
  Rules: system-fleet_command.md §5.10.
- These rings are the only selection indicator: the 3D "Selection Rings" overlay below is not
  built, so there is nothing to disagree with.

### Arrival Banner (both modes)

`ArrivalBanner` (`ui/pilot/ArrivalBanner.gd`, under `UILayer`) shows, top centre, the
location name (line 1, `SIZE_DISPLAY`, `TEXT_PRIMARY`) and `SYSTEM_ID · kind` (line 2,
`SIZE_LABEL`, `TEXT_SECONDARY`; kind `_` → space), e.g. `BELT 1` / `SOL_START · belt`.
Trigger: `shown_location_changed` (game start, in-system warp, jump). If a cinematic is
active (`cinematic_active_changed(true)`, the warp view), the banner waits for
`cinematic_active_changed(false)`, which `WarpEffect` emits after its arrival fade, so it
never shows over the warp view or its "WARP / JUMP" label. Timing: fade in
`BANNER_FADE_IN_SEC`, hold `BANNER_HOLD_SEC`, fade out `BANNER_FADE_OUT_SEC`; offset
`BANNER_TOP_MARGIN` from the top (all UITokens). A new arrival restarts it.

### Warp Panel (Pilot HUD)

`PilotHUD` warp panel, top left under the mode tag (moved from top right 2026-11-27: the
session and escort panels covered it). Shown while the own ship's drive is `CHARGING` (charge bar
and percent) and for 3 s after a rejection or interrupt. Header: `UITokens.WARP_FORMING_TEXT`
("WARP: FORMING UP") between `warp_forming_changed(ship, true)` and `(ship, false)`
(`system-warp_transition.md §2.5`), else `UITokens.WARP_CHARGING_TEXT`.
After an interrupt (`warp_interrupted` for the own ship) the header shows
`UITokens.WARP_INTERRUPTED_TEXT % reason` ("WARP INTERRUPTED: DAMAGE"), after a rejection
(`warp_request_rejected`) `UITokens.WARP_REJECTED_TEXT % reason` ("WARP REJECTED: IN COMBAT"), in
`UITokens.STATUS_WARNING` colour for `UITokens.WARP_MSG_SEC` (3 s). The reason text comes from
`UITokens.WARP_REASON_TEXT` (reason string → short upper-case text; an unknown reason shows the
reason string upper-cased). F5, 2026-11-27.



---

## Tactical HUD Layout

As built (D-15, user 2026-11-28): in Tactical the Pilot HUD is hidden. What shows:

| Element | Where | Content |
|---|---|---|
| `ModeSwitch` | always | Mode indicator / buttons (tactical accent) |
| `ShipPips` | full screen | Pips, selection rings, drag box, group path (above) |
| `EscortPanel` | top right | Escort queue members and the escort stance selector; visible while the queue is not empty (also in Pilot) |
| `ContextMenu` | at the cursor | Right-click on an own ship: stance submenu, add to / remove from escort |
| `NetPanel`, `ArrivalBanner`, `BoundaryIndicator` | as in Pilot | |

**Not built yet** (docs/todo.md): the Fleet Selection (top centre), Sector Info (top right),
Fleet Roster (bottom left) and Order Toolbar (bottom centre) panels, and the warp plot menu.

---

## World-Space Overlays — Tactical Mode

These overlays are drawn in world space via a dedicated draw node, not through the CanvasLayer.
They use the same token colors as the HUD but are positioned relative to ship world coordinates
projected to screen space.

### Selection Rings

Animated circle around each selected ship with opacity pulse and rotating tick marks.
Not built. Q6 decision: the pip ring (Ship Pips, above) is the selection indicator. If this
overlay is built later it must use the same selection set and colour (`TAC_ACCENT`).

### Attack Vectors

Dashed animated line (marching ants) from selected ship to assigned target, with an
open chevron arrowhead. Uses `STATUS_DANGER_DIM` color.

### Formation Lines

Dashed static line between co-selected ships in tactical accent color.

### Patrol Route

Closed dashed polyline through waypoints with animated marching ants and waypoint dots.

### Ship Labels

Ship name rendered in canvas space above each ship's projected position. Color varies
by faction/selection state. Thin HP bar below the label.

**Not built yet:** attack vectors, formation lines, patrol route and ship labels. The only
built world overlays are the `ShipPips` drawings above.

---

### Dock panel (`ui/pilot/DockPanel.gd`, system-docking.md §12)

Child of `PilotHUD`. Text box at the top left, under the warp panel (`UITokens.DOCK_PANEL_LEFT / TOP / WIDTH`). The full-rect control also draws the lane (mouth to hold, wait point marker, hold tolerance ring, lane out of an undocking ship) with points projected by the camera. States (from `dock_state_changed`, controlled ship only): requested, approaching (DIST, SPEED, LIMIT; the SPEED row turns `DOCK_OVER_LIMIT` colour above the band limit), docked (`DOCKED <STATION>`, fleet count, `G  UNDOCK`; the full services screen is D4), undocking, free with a reason (`DOCK <REASON>` for `WARP_MSG_SEC`). The `dock` action (G) sends `request_dock`, `request_tactical_stop` or `request_undock` by state. Tokens: `DOCK_LANE`, `DOCK_RING`, `DOCK_OVER_LIMIT`, `DOCK_TEXT_*`, `DOCK_REASON_TEXT`.

## Mode Transition

- **Trigger:** Tab key (handled by the mode owner, `PlayerState`), or button press in `ModeSwitch` (calls `PlayerState.request_mode()`)
- **Behavior:** The inactive HUD's visibility is set to false; the active HUD's to true
- **Camera:** `GameCamera` responds to `game_mode_changed`, emitted only by `PlayerState` (N-13) —
  see the Camera System spec
- **Transition animation:** Instant swap; no fade or cross-dissolve

---

## Signals Emitted

| Node         | Signal           | Payload                         | Description                              |
|--------------|------------------|---------------------------------|------------------------------------------|
| `PlayerState` | `game_mode_changed` | `old_mode, new_mode: String` | Sole emitter (N-13). `ModeSwitch` listens and asks for changes |

## Events Consumed from GameEventBus

| Event                        | Consumer        | Description                                      |
|------------------------------|-----------------|--------------------------------------------------|
| *(polled, N-10)*             | `PilotHUD`      | Hull, shield, power, coordinates, speed and weapon heat / ammo: read from the local ship each frame |
| `player_ship_changed`        | `PilotHUD`      | New local ship; rebuild the weapon slots         |
| `game_mode_changed`          | `PilotHUD`, `ModeSwitch`, `ShipPips`, `SystemMap` | Visibility and mode styling |
| `ship_damaged`               | `PilotHUD`      | Hit flash for the local ship (shield or hull)    |
| `warp_interrupted`, `warp_request_rejected`, `warp_forming_changed` | `PilotHUD` | Warp panel header |
| `escort_queue_changed`       | `EscortPanel`, `ContextMenu` | Escort members                     |
| `escort_stance_changed`      | `EscortPanel`   | Escort stance selector                           |
| `context_menu_requested`     | `ContextMenu`   | Open the menu for a ship                         |
| `tactical_selection_changed` | `ShipPips`      | Selected rings (Q6)                              |
| `tactical_drag_box_changed`  | `ShipPips`      | Drag box and preview rings (Q6)                  |
| `group_path_changed`         | `ShipPips`      | Group path line (F4)                             |
| `shown_location_changed`     | `ArrivalBanner`, `BoundaryIndicator`, `SystemMap` | Arrival banner, hold radius, map |
| `cinematic_active_changed`   | `ArrivalBanner` | Delay the banner until the warp view ends        |

---

## Performance Instrumentation

| Metric              | Canonical name          | Status |
|---------------------|-------------------------|--------|
| Pilot HUD update    | `UI.pilot_hud_update`   | Built: wraps the `PilotHUD._process` update |
| Tactical HUD update | `UI.tactical_hud_update`| Not built (no tactical HUD panels yet) |

Instrument only the full HUD update pass, never individual label or bar updates.
Target budget: < 0.5ms per HUD per frame on target hardware.

---

## File Map

| Path                           | Description                                               |
|--------------------------------|-----------------------------------------------------------|
| `system-ui_design.md` | This file                                               |
| `ui/UITokens.gd`               | Autoload defining all design token constants and font helpers      |
| `ui/PilotHUD.tscn`             | Pilot mode HUD scene                                      |
| `ui/PilotHUD.gd`               | Pilot HUD controller — subscribes to events, updates display |
| `ui/tactical/ContextMenu.gd`   | Popup menu for stance, escort, and order actions            |
| `ui/tactical/EscortPanel.gd`   | Escort queue panel with stance selector and member list   |
| `ui/ModeSwitch.tscn`           | Always-visible mode toggle                                |
| `ui/ModeSwitch.gd`             | Mode indicator; listens to `game_mode_changed`, asks `PlayerState.request_mode()` |
| `ui/components/StatBar.tscn`   | Reusable filled bar (hull, power)                         |
| `ui/components/SegBar.tscn`    | Reusable segmented bar (shields)                          |
| `ui/components/HeatBar.tscn`   | Reusable heat bar with state logic                        |
| `ui/components/WeaponSlot.tscn`| Single weapon slot panel                                  |
| `ui/components/RosterRow.tscn` | Single fleet roster row                                   |
| `ui/radar/Radar.tscn`          | Radar display (Pilot HUD only)                            |
| `ui/radar/Radar.gd`            | Radar draw logic and sweep animation                      |
| `ui/pilot/ShipPips.gd`, `ArrivalBanner.gd`, `BoundaryIndicator.gd` | Both-mode overlays |
| `ui/system_map/SystemMap.gd`, `SystemMapView.gd` | System map window and view switch |
| `ui/net/NetPanel.gd`           | Session panel (F2)                                        |

---

## Dependencies

| Dependency         | Why                                                                 |
|--------------------|---------------------------------------------------------------------|
| `GameEventBus.gd`  | UI components subscribe to mode, warp, fleet and damage events     |
| `PerformanceMonitor.gd` | Conditional instrumentation of HUD update passes             |
| Camera System      | `game_mode_changed` triggers camera behavior change                |
| Orbitron font      | Must be imported as a `.ttf` / `.otf` resource in the Godot project |
| Share Tech Mono font | Must be imported as a `.ttf` / `.otf` resource in the Godot project |
| Ship / Weapon systems | The HUD polls the local ship and its hardpoints (N-10)          |

---

## Constraints

- Shield bar always uses 10 segments regardless of ship class or max shield value.
- The Pilot HUD displays one weapon slot per hardpoint of the local ship (D-18).
- Radar range is a fixed world-space radius (`Radar.radar_range`); it is not influenced by
  ship sensor modules.
- Mode transition is instant. A cross-dissolve or fade animation is a deferred polish item.
- Ship meshes remain visible in Tactical mode. The world-space overlay is drawn on top, not
  instead of, the rendered ship geometry. Full icon-swap (hide mesh, show icon) is deferred.
- The kill feed seen in early prototypes is deferred and not part of this spec. It will be
  added as a separate component when the event bus can supply kill events.

---

## Success Criteria

- [ ] `ui/UITokens.gd` is the single source of all color and font values; no UI scene or script
      contains a hardcoded color that is not read from it
- [ ] Pilot HUD displays shield segments, hull bar, power bar, and one weapon slot per hardpoint
      with correct values polled from the local ship
- [ ] Heat bar transitions correctly between cool / warm / critical states; pulse animation
      is active only at critical
- [ ] Tab key transitions between modes; correct HUD becomes visible, incorrect HUD hidden
- [ ] Radar sweep animates at a constant rate and correctly plots enemy positions within range
- [ ] All text uses only Orbitron or Share Tech Mono (`UITokens` font helpers)
- [ ] Hit flash fires on every hit on the local ship (shield or hull) and decays to zero within approximately 1 second
- [ ] `UI.pilot_hud_update` measures < 0.5ms per frame on target hardware
