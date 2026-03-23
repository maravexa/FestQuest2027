class_name CyberDeckColorScheme
extends Resource

## A complete color palette for the CyberGIRL interface.
## Unlocked as complete sets. The Color Builder (late-game) allows custom creation.

@export var scheme_id: StringName = &"synthwave_cyan"
@export var display_name: String = "Synthwave Cyan"
@export var description: String = "Default CyberGIRL operating system."

## Primary text and accent — the dominant color (e.g., cyan)
@export var primary: Color = Color(0.0, 1.0, 1.0, 1.0)

## Dimmed primary — subtitles, secondary labels
@export var dim: Color = Color(0.0, 0.7, 0.7, 1.0)

## Faint primary — borders, inactive elements, hints
@export var faint: Color = Color(0.0, 0.4, 0.4, 0.6)

## Danger/destructive accent — Power Off, delete, warnings
@export var danger: Color = Color(1.0, 0.2, 0.7, 1.0)

## Danger dimmed — danger subtitles
@export var danger_dim: Color = Color(0.85, 0.15, 0.55, 1.0)

## Solid background — the main bg behind everything
@export var bg_solid: Color = Color(0.0, 0.0, 0.0, 1.0)

## Cell background — menu item card fill (translucent)
@export var bg_cell: Color = Color(0.12, 0.12, 0.14, 0.75)

## Cell hover — highlighted state
@export var bg_hover: Color = Color(0.18, 0.18, 0.22, 0.85)

## Border normal — active item outlines
@export var border_normal: Color = Color(0.0, 0.4, 0.4, 0.6)

## Border faint — empty/inactive item outlines
@export var border_faint: Color = Color(0.0, 0.4, 0.4, 0.3)

## Disabled — locked/greyed-out items
@export var disabled: Color = Color(0.3, 0.3, 0.3, 0.4)
