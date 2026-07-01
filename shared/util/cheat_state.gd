## CheatState — the tiny global holder for the overworld cheat-console toggles.
##
## Static-var flags (no autoload needed) the relevant systems consult each frame: PlayerVitals honours the
## infinite-bar flags in its damage / spend seams, OverworldRanged honours infinite_ammo, the PlayerController
## honours godmode (fly + 2× move/jump), and OceanFog honours fog_disabled. Lives in `shared/` so a core
## autoload (PlayerVitals) can read it without a dependency on the `ff27/` overworld layer — the console +
## command processor that SET these flags are overworld-only (delete `ff27/` and only the setters go away,
## the flags stay harmlessly false).
##
## `godmode` is a super-flag: it implies infinite health + magick + stamina (see the *_infinite() helpers)
## PLUS the flight / speed / jump buffs the PlayerController reads directly. It does NOT grant ammo.
class_name CheatState
extends RefCounted

static var infinite_ammo: bool = false
static var infinite_magick: bool = false
static var infinite_health: bool = false
static var infinite_stamina: bool = false
static var godmode: bool = false
## Set by the `clearsky` cheat — stops the marine fog patches (the depth fog is cleared on DayNightCycle).
static var fog_disabled: bool = false


static func health_infinite() -> bool:
	return infinite_health or godmode


static func magick_infinite() -> bool:
	return infinite_magick or godmode


static func stamina_infinite() -> bool:
	return infinite_stamina or godmode


static func ammo_infinite() -> bool:
	return infinite_ammo   # godmode does NOT grant infinite ammo (bars + mobility only)


## True when any cheat is engaged (for a status line / save-guard hooks if ever needed).
static func any_active() -> bool:
	return infinite_ammo or infinite_magick or infinite_health or infinite_stamina or godmode or fog_disabled


## Clears every flag (e.g. on new game / map teardown) so cheats never leak across sessions.
static func reset() -> void:
	infinite_ammo = false
	infinite_magick = false
	infinite_health = false
	infinite_stamina = false
	godmode = false
	fog_disabled = false
