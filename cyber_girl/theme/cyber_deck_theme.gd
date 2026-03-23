class_name CyberDeckTheme
extends Resource

## A complete CyberGIRL visual configuration.
## Combines a color scheme, font set, and screen effect.

@export var theme_id: StringName = &"default"
@export var display_name: String = "Stock CyberGIRL"

@export var color_scheme: CyberDeckColorScheme = null
@export var font_set: CyberDeckFontSet = null

## Screen effect ID — resolved by ThemeManager to a shader
## Options: "clean_digital", "crt_scanline", "e_ink"
@export var screen_effect: StringName = &"clean_digital"
