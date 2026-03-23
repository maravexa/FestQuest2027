class_name CyberDeckFontSet
extends Resource

## A set of fonts for the CyberGIRL interface.

@export var font_id: StringName = &"default_mono"
@export var display_name: String = "System Mono"
@export var description: String = "Default terminal typeface."

## Used for titles, slot labels, section headers
@export var heading_font: Font = null  # Falls back to Godot default if null

## Used for subtitles, descriptions, body text
@export var body_font: Font = null

## Used for timestamps, version labels, hints, technical readouts
@export var mono_font: Font = null
