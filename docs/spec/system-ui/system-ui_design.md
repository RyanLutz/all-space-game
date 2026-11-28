# UI Design System
*All Space — Tier 2 System Spec*

---

## Overview

This spec defines the visual language, design token system, component conventions, and HUD
layouts for all in-game UI in All Space.

**Design Goals:**

- A single coherent visual identity that reads as one game across both HUD modes
- Mode identity communicated through accent color and layout density, not a fundamentally
  different aesthetic
- Information hierarchy driven by opacity, not gradients or drop shadows
- Every panel, bar, and label derivable from the token set — no one-off values in any UI file
- All token values inspectable and editable in the Godot editor without touching a script
- Readable at 1080p under the stress of active combat

**Core Aesthetic Decisions:**

- Primary text color is light grey at varying opacity — never pure white, never a hue
- Accent colors are reserved for game-state meaning (friendly / hostile / warning) — not
  decoration
- No gradients. Color transitions are handled by discrete state swaps (normal / warning /
  critical)
- Panels use corner-clip polygon shapes — not rounded rectangles
- Two typefaces only: `Orbitron` for labels and headers, `Share Tech Mono` for data values

---

## Scene Tree Position

The UI lives entirely in a `CanvasLayer` that sits above the 3D world. It is never parented
to any ship, physics object, or game world node.

```
Main Scene
    ├── GameWorld
    │       ├── Player Ship (RigidBody3D)
    │       └── ...
    ├── GameCamera (Camera3D)
    └── UILayer (CanvasLayer)
            ├── PilotHUD       ← visible in Pilot mode
            ├── TacticalUI    ← tactical components (EscortPanel, ContextMenu, WarpPlotMenu)
            └── ModeSwitch    ← always visible; drives mode transition
```

`PilotHUD` and the tactical UI components (`EscortPanel`, `ContextMenu`, `WarpPlotMenu`) are
separate scenes. `ModeSwitch` shows and hides them. No tactical component holds a reference
to `PilotHUD` or to another tactical component. All listen to `GameEventBus` for state updates.

Each HUD subscribes only to the events it needs. Game systems (ShipSystem, WeaponSystem,
AIController) emit events; HUD nodes listen and update their own display. No game system
holds a reference to any UI node.

---

## Resources Defined

### UITokens Resource (`UITokens.tres`)

`UITokens.tres` is an instance of a custom `Resource` subclass. It holds all color and
typography tokens as exported properties, making every design value inspectable and editable
in the Godot Inspector without modifying a script.

It is the **single source of truth** for all visual values. No UI scene, theme, or script
may hardcode a color, font size, or surface value that is defined here. All styling flows
through this resource.

The resource is loaded once at startup and remains available for the lifetime of the session.

### UITheme (`UITheme.tres`)

A standard Godot `Theme` resource. All `StyleBoxFlat` definitions, font assignments, and
default color overrides reference token values from `UITokens.tres`. No UI scene overrides
theme properties inline.

---

## Design Tokens

These are the only values UI nodes may use for color, typography, and surface styling.
All token values live in `UITokens.tres` and are editable in the Godot Inspector without
modifying a script.

### Grey Scale — Primary Text System

The entire text hierarchy derives from one base color at varying opacity. Tokens:
`grey-100` (primary text), `grey-80` (secondary), `grey-50` (tertiary/labels),
`grey-20` (borders/dividers), `grey-08` (subtle fills).

### Accent Colors — Mode Identity

Each mode has one accent color family used for active indicators, selected highlights,
mode labels, and active bar fills. Pilot mode uses the `accent` family; tactical mode
uses the `tac-accent` family. Each family provides full, dim, and faint variants.

### Status Colors — Game State

Status colors communicate health, threat, and urgency: `hostile` (enemy/threat),
`status-hull` (healthy), `status-power` (mid-state), `status-warning` (caution),
`status-critical` (danger). Each has dim and faint variants for backgrounds and rings.

### Surfaces

`surface` for all panel backgrounds; `surface-raised` for active buttons and slots.

### Typography

Two typefaces only: `font-label` (Orbitron — all labels, headers, buttons) and
`font-data` (Share Tech Mono — all data values, coordinates, counts). Each role
(mode name, ship name, panel header, button label, data value, etc.) has a defined
typeface, size, weight, and letter-spacing assignment.

Full token value table, exact colors, sizes, and spacing live in `phase-ui_tokens.md`
(tier 3 — not yet written).

---

## Panel Conventions

### Shape

All panels use corner-clip polygon shapes — not rounded rectangles. Clip size and which
corner(s) are clipped depend on the panel's screen position. In Godot, this is implemented
via `StyleBoxFlat` with baked polygon geometry.

### Border

All panels use a thin solid border in `grey-20`. No glow, no drop shadow. Active state
panels gain an accent-dim border and a small accent-colored top bar.

### Background

All panels use `surface`. Active slot backgrounds use `surface-raised`.

### Padding

Standard and compact padding values are defined in `UITokens.tres`.

Full panel geometry rules, clip sizes, and padding values live in `phase-ui_tokens.md`
(tier 3 — not yet written).

---

## Indicator Components

Each component listed here is a reusable scene. Components receive their current value via
signal or method call and own their own display logic. No parent node reaches into a component
to set colors directly.

### Segmented Bar — Shields

Used for shields only. Ten equal segments in a horizontal row; inactive segments show a
subtle border, active segments fill with the accent color. Number of lit segments is derived
from shield percentage.

### Filled Bar — Hull and Power

Single flat fill with no gradient. Track uses subtle fill and border colors. Hull bar uses
`status-hull`; power bar uses `status-power`. The percentage label shifts to
`status-critical` when hull drops below a danger threshold.

### Heat Bar — Weapons

Three discrete flat states (cool, warm, critical) with no gradient transitions. State is
applied instantly per update. Critical state adds a pulse animation.

### Roster HP Bar — Tactical Mode

Thin bar with no track border. Color shifts through green → amber → red as hull percentage
drops.

Full dimensions, thresholds, and animation parameters live in `phase-ui_components.md`
(tier 3 — not yet written).

---

## Pilot HUD Layout

The Pilot HUD has five panels and a hit-flash overlay.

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

Visible when a target is locked. Shows target name (in `hostile`), hull percentage,
distance, and threat level.

### Vessel Status — bottom-left

Shows ship name, segmented shields bar, filled hull bar, filled power bar, and a
coordinate / speed readout in the data font.

### Weapon Systems — bottom-center

Grid of weapon slot panels. Each slot shows slot number, weapon name, heat bar, and
ammo count. The active slot receives accent-colored styling.

### Radar — bottom-right

Circular panel showing world-space positions converted to radar-local coordinates.
Player dot in accent, enemy dots in `hostile`. Animated sweep wedge rotates at a
constant rate.

### Hit Flash Overlay

Full-screen color rect that flashes on hull impact and decays linearly over time.

### Ship Pips (both modes)

`ShipPips` (`ui/pilot/ShipPips.gd`, a full-rect Control under `UILayer`) draws a dot on every
ship in the shown location when the camera is high (alpha from `fade_start_height` 350 m to
`fade_full_height` 900 m). Colour by relation: own ship (`GREY_100`, larger), own fleet
(`TAC_ACCENT`), hostile (`HOSTILE`), other (`GREY_80`).

- **Selected (Q6):** a ring (`PIP_SELECT_RING`, radius `ring_radius`) around the pip of each
  ship in the tactical selection. Selection comes from `tactical_selection_changed` (local id
  set). The ring fades with the pips (visible whenever the pips are visible; the tactical
  zoom floor keeps them visible in Tactical).
- **Drag preview (Q6):** from `tactical_drag_box_changed`, a box (`DRAG_BOX_FILL`, border
  `DRAG_BOX_BORDER`) and a fainter ring (`PIP_PREVIEW_RING`) on each ship in the box. The box
  is drawn at full opacity at any zoom. Preview rules: system-fleet_command.md §5.2.
- **Group path (F4):** in Tactical mode only, from `group_path_changed` (own groups), a line
  from the leader through the remaining waypoints to the destination (`GROUP_PATH_LINE`,
  width `GROUP_PATH_WIDTH`), a dot on each intermediate waypoint (`GROUP_PATH_WAYPOINT`,
  `GROUP_PATH_DOT_RADIUS`) and a ring on the destination (`GROUP_PATH_DEST_RADIUS`). Full
  opacity at any zoom; removed when the path is empty or the leader is gone.
  Rules: system-fleet_command.md §5.10.
- These rings are the only selection indicator: the 3D "Selection Rings" overlay below is not
  built, so there is nothing to disagree with.

### Arrival Banner (both modes)

`ArrivalBanner` (`ui/pilot/ArrivalBanner.gd`, under `UILayer`) shows, top centre, the
location name (line 1, `SIZE_MODE_NAME`, `GREY_100`) and `SYSTEM_ID · kind` (line 2,
`SIZE_DATA_LABEL`, `GREY_80`; kind `_` → space), e.g. `BELT 1` / `SOL_START · belt`.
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
`UITokens.WARP_ALERT` colour for `UITokens.WARP_MSG_SEC` (3 s). The reason text comes from
`UITokens.WARP_REASON_TEXT` (reason string → short upper-case text; an unknown reason shows the
reason string upper-cased). F5, 2026-11-27.

Full panel dimensions, font sizes, and radar plotting details live in `phase-ui_layout.md`
(tier 3 — not yet written).

---

## Tactical HUD Layout

The Tactical HUD has five panels. No radar, no weapon slots.

```
┌──────────────────────────────────────────────────────────────────┐
│ [MODE TAG]            [FLEET SELECTION]          [SECTOR INFO]   │
│                                                                  │
│                        3D WORLD                                  │
│                                                                  │
│ [FLEET ROSTER]        [ORDER TOOLBAR]            [nothing]       │
└──────────────────────────────────────────────────────────────────┘
```

### Mode Tag — top-left

Same structure as Pilot mode tag; shows "TACTICAL" in the tactical accent color.

### Fleet Selection — top-center

Shows fleet selection summary and aggregate stats (average hull, speed, weapons status).

### Sector Info — top-right

Shows sector name and elapsed mission time; right-aligned.

### Fleet Roster — bottom-left

Scrollable list of all player ships. Each row shows ship icon, name, class label, HP bar,
and status string. Selected rows use tactical accent styling. Ship icons vary by state:
unselected (subtle circle), selected (accent chevron), enemy (hostile diamond).

### Order Toolbar — bottom-center

Row of order buttons (ATTACK, PATROL, ESCORT, DEFEND, HOLD) with icon, label, and shortcut
hint. Active button receives accent styling. Second row provides formation and stance
sub-options.

Full panel dimensions, row limits, and icon specifications live in `phase-ui_layout.md`
(tier 3 — not yet written).

---

## World-Space Overlays — Tactical Mode

These overlays are drawn in world space via a dedicated draw node, not through the CanvasLayer.
They use the same token colors as the HUD but are positioned relative to ship world coordinates
projected to screen space.

### Selection Rings

Animated circle around each selected ship with opacity pulse and rotating tick marks.
Not built. Q6 decision: the pip ring (Ship Pips, above) is the selection indicator. If this
overlay is built later it must use the same selection set and colour (`PIP_SELECT_RING`).

### Attack Vectors

Dashed animated line (marching ants) from selected ship to assigned target, with an
open chevron arrowhead. Uses `hostile-dim` color.

### Formation Lines

Dashed static line between co-selected ships in tactical accent color.

### Patrol Route

Closed dashed polyline through waypoints with animated marching ants and waypoint dots.

### Ship Labels

Ship name rendered in canvas space above each ship's projected position. Color varies
by faction/selection state. Thin HP bar below the label.

Full overlay dimensions, dash patterns, animation rates, and projection math live in
`phase-ui_overlays.md` (tier 3 — not yet written).

---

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

| Event                    | Consumer        | Description                                      |
|--------------------------|-----------------|--------------------------------------------------|
| `ship_hull_changed`      | `PilotHUD`      | Updates hull bar and percentage label            |
| `ship_shield_changed`    | `PilotHUD`      | Updates segmented shield bar                     |
| `ship_power_changed`     | `PilotHUD`      | Updates power bar                                |
| `ship_position_changed`  | `PilotHUD`      | Updates coordinate and speed string              |
| `weapon_heat_changed`    | `PilotHUD`      | Updates heat bar state for the relevant slot     |
| `weapon_ammo_changed`    | `PilotHUD`      | Updates ammo count for the relevant slot         |
| `weapon_active_changed`  | `PilotHUD`      | Shifts active slot styling                       |
| `target_locked`          | `PilotHUD`      | Shows Target Lock panel with target data         |
| `target_cleared`         | `PilotHUD`      | Hides Target Lock panel                          |
| `hull_damage_taken`      | `PilotHUD`      | Triggers hit-flash overlay                       |
| `enemy_position_updated` | `PilotHUD`      | Updates radar dot positions                      |
| `fleet_roster_changed`   | `EscortPanel`   | Rebuilds fleet roster list                       |
| `ship_selected`          | `EscortPanel`   | Updates selected state in roster                 |
| `ship_hull_changed`      | `EscortPanel`   | Updates roster HP bar for the relevant ship      |
| `order_issued`           | `ContextMenu`   | Updates active state on order toolbar buttons    |
| `mode_changed`           | Both HUDs       | Switches visibility; resets transient UI state   |
| `tactical_selection_changed` | `ShipPips` | Selected rings (Q6)                            |
| `tactical_drag_box_changed`  | `ShipPips` | Drag box and preview rings (Q6)                |
| `shown_location_changed`     | `ArrivalBanner` | Arrival banner (Q6)                       |
| `cinematic_active_changed`   | `ArrivalBanner` | Delay the banner until the warp view ends |

---

## Performance Instrumentation

The UI layer is not expected to be a frame budget concern. Instrumentation is conditional:
add it only if profiling reveals a problem.

| Metric              | Canonical name          | Condition to instrument                |
|---------------------|-------------------------|----------------------------------------|
| Pilot HUD update    | `UI.pilot_hud_update`   | If per-frame label/bar rebuild is slow |
| Tactical HUD update | `UI.tactical_hud_update`| If roster rebuild becomes expensive    |

Instrument only the full HUD update pass, never individual label or bar updates.
Target budget: < 0.5ms per HUD per frame on target hardware.

---

## File Map

| Path                           | Description                                               |
|--------------------------------|-----------------------------------------------------------|
| `system-ui_design.md` | This file                                               |
| `ui/UITokens.gd`               | Autoload defining all design token constants and font helpers      |
| `ui/UITokens.tres`             | Project instance of UITokens — all token values live here       |
| `ui/UITheme.tres`              | Godot Theme resource — all StyleBoxFlat and font assignments |
| `ui/PilotHUD.tscn`             | Pilot mode HUD scene                                      |
| `ui/PilotHUD.gd`               | Pilot HUD controller — subscribes to events, updates display |
| `ui/tactical/ContextMenu.gd`   | Popup menu for stance, escort, and order actions            |
| `ui/tactical/EscortPanel.gd`   | Escort queue panel with stance selector and member list   |
| `ui/tactical/WarpPlotMenu.gd`  | Warp destination selection overlay                        |
| `ui/ModeSwitch.tscn`           | Always-visible mode toggle                                |
| `ui/ModeSwitch.gd`             | Mode indicator; listens to `game_mode_changed`, asks `PlayerState.request_mode()` |
| `ui/components/StatBar.tscn`   | Reusable filled bar (hull, power)                         |
| `ui/components/SegBar.tscn`    | Reusable segmented bar (shields)                          |
| `ui/components/HeatBar.tscn`   | Reusable heat bar with state logic                        |
| `ui/components/WeaponSlot.tscn`| Single weapon slot panel                                  |
| `ui/components/RosterRow.tscn` | Single fleet roster row                                   |
| `ui/radar/Radar.tscn`          | Radar display (Pilot HUD only)                            |
| `ui/radar/Radar.gd`            | Radar draw logic and sweep animation                      |
| `ui/tactical/ContextMenu.gd`   | Tactical context menu (world-space overlays deferred)     |

---

## Dependencies

| Dependency         | Why                                                                 |
|--------------------|---------------------------------------------------------------------|
| `GameEventBus.gd`  | Both HUDs subscribe to ship, weapon, and mode events               |
| `PerformanceMonitor.gd` | Conditional instrumentation of HUD update passes             |
| Camera System      | `mode_changed` event triggers camera behavior change               |
| Orbitron font      | Must be imported as a `.ttf` / `.otf` resource in the Godot project |
| Share Tech Mono font | Must be imported as a `.ttf` / `.otf` resource in the Godot project |
| Ship System        | Emits hull, shield, and power events consumed by Pilot HUD         |
| Weapon System      | Emits heat, ammo, and active-weapon events consumed by weapon slots |

HUD implementation should not begin until `GameEventBus` and at least one emitting system
(Ship or Weapon) exist so that displays can be tested with live data.

---

## Constraints

- Shield bar always uses 10 segments regardless of ship class or max shield value.
- The Pilot HUD always displays 4 weapon slots. Ships with fewer than 4 weapons leave
  remaining slots in an inactive (empty) visual state.
- Fleet roster displays a maximum of 8 rows without scrolling. Scrolling behavior for larger
  fleets is handled by the implementing agent.
- Radar range is a fixed world-space radius defined in the project configuration; it is not
  influenced by ship sensor modules.
- Mode transition is instant. A cross-dissolve or fade animation is a deferred polish item.
- Ship meshes remain visible in Tactical mode. The world-space overlay is drawn on top, not
  instead of, the rendered ship geometry. Full icon-swap (hide mesh, show icon) is deferred.
- The kill feed seen in early prototypes is deferred and not part of this spec. It will be
  added as a separate component when the event bus can supply kill events.

---

## Success Criteria

- [ ] `UITokens.tres` is the single source of all color and font values; no UI scene or script
      contains a hardcoded color that is not read from this resource
- [ ] `UITheme.tres` is applied to both HUD scenes; removing the theme visually breaks the
      layout, confirming nothing is hardcoded inline
- [ ] All token values are editable in the Godot Inspector via `UITokens.tres` without
      modifying any script
- [ ] Pilot HUD displays shield segments, hull bar, power bar, and 4 weapon slots with correct
      values driven by `GameEventBus` events from Ship and Weapon systems
- [ ] Heat bar transitions correctly between cool / warm / critical states; pulse animation
      is active only at critical
- [ ] Tactical HUD displays fleet roster with correct HP bar colors per ship hull percentage
- [ ] Order toolbar highlights exactly one active order at a time
- [ ] Tab key transitions between modes; correct HUD becomes visible, incorrect HUD hidden
- [ ] Radar sweep animates at a constant rate and correctly plots enemy positions within range
- [ ] All text uses only Orbitron or Share Tech Mono — confirmed by temporarily assigning a
      third font in the theme and verifying nothing changes
- [ ] Hit flash fires on hull impact event and decays to zero within approximately 1 second
- [ ] `UI.pilot_hud_update` and `UI.tactical_hud_update` both measure < 0.5ms per frame on
      target hardware when instrumentation is active
