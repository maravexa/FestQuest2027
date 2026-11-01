## OverworldCheats — the command processor for the overworld cheat console (CheatConsole, dropped with `).
##
## The overworld counterpart of the mini-games' shared DevCheats: it parses one command line and returns
## output as log lines ({ "text": String, "level": "head"|"info"|"ok"|"error" }) the console renders in its
## terminal. It lives in the FF27 layer (not shared/dev_cheats.gd) because its cheats manipulate overworld-
## only systems — PlayerVitals bars, CharacterProgression, DayNightCycle, the ranged ammo state and the
## PlayerController's flight — which shared/ must not depend on.
##
## The persistent toggles (infinite bars / ammo / godmode) live in CheatState (shared static flags the
## relevant systems consult); the one-shot cheats (money, levels, clock, fog) act on the autoloads / scene
## directly. `player` is the overworld PlayerController (for godmode flight), passed by the console.
class_name OverworldCheats
extends RefCounted


## Runs one command line and returns the output log lines. A single leading "/" is tolerated (so the same
## text works if the player types the mini-game slash convention out of habit).
static func run(raw: String, player: Node = null) -> Array:
	var line: String = raw.strip_edges()
	if line.begins_with("/"):
		line = line.substr(1).strip_edges()
	if line.is_empty():
		return [_err("type a command, e.g. help")]
	var parts: PackedStringArray = line.split(" ", false)
	var command: String = parts[0].to_lower()
	var args: PackedStringArray = parts.slice(1)

	match command:
		"help":
			return _cmd_help()
		"ineedammo":
			return _cmd_ammo(args)
		"poweroverwhelming":
			return _cmd_magick(args)
		"rhinotank":
			return _cmd_health(args)
		"stimout":
			return _cmd_stamina(args)
		"godmode":
			return _cmd_godmode(args, player)
		"gunslinger":
			return _cmd_gunslinger(args)
		"nomags":
			return _cmd_nomags(args)
		"speech100":
			return _cmd_speech100(args)
		"ilovemoney":
			return _cmd_ilovemoney()
		"levelup":
			return _cmd_levelup()
		"maxlevel":
			return _cmd_maxlevel()
		"clockset":
			return _cmd_clockset(args)
		"clearsky":
			return _cmd_clearsky(args)
	return [_err("unknown command '%s'. Type help for the list." % command)]


static func _cmd_ammo(args: PackedStringArray) -> Array:
	var on: Variant = _parse_toggle(args, CheatState.infinite_ammo)
	if on == null:
		return [_err("usage: ineedammo [on|off]")]
	CheatState.infinite_ammo = bool(on)
	return [_ok("infinite ammo for all ranged weapons %s." % ("ON" if on else "off"))]


static func _cmd_magick(args: PackedStringArray) -> Array:
	var on: Variant = _parse_toggle(args, CheatState.infinite_magick)
	if on == null:
		return [_err("usage: poweroverwhelming [on|off]")]
	CheatState.infinite_magick = bool(on)
	if on:
		PlayerVitals.restore_magic(PlayerVitals.max_magic)
	return [_ok("infinite magick %s." % ("ON" if on else "off"))]


static func _cmd_health(args: PackedStringArray) -> Array:
	var on: Variant = _parse_toggle(args, CheatState.infinite_health)
	if on == null:
		return [_err("usage: rhinotank [on|off]")]
	CheatState.infinite_health = bool(on)
	if on:
		PlayerVitals.heal(PlayerVitals.max_health)
	return [_ok("infinite health %s." % ("ON" if on else "off"))]


static func _cmd_stamina(args: PackedStringArray) -> Array:
	var on: Variant = _parse_toggle(args, CheatState.infinite_stamina)
	if on == null:
		return [_err("usage: stimout [on|off]")]
	CheatState.infinite_stamina = bool(on)
	if on:
		PlayerVitals.restore_stamina(PlayerVitals.max_stamina)
	return [_ok("infinite stamina %s." % ("ON" if on else "off"))]


# ── Commands ─────────────────────────────────────────────────────────────────────────────────────────

static func _cmd_help() -> Array:
	return [
		_head("Overworld cheats (` toggles this console):"),
		_info("  ineedammo [on|off]          infinite ammo for all ranged weapons"),
		_info("  poweroverwhelming [on|off]  infinite magick bar"),
		_info("  rhinotank [on|off]          infinite health bar"),
		_info("  stimout [on|off]            infinite stamina bar"),
		_info("  godmode [on|off]            all bars + fly (space) + double move/jump"),
		_info("  gunslinger [on|off]         instant reload (no reload wait time)"),
		_info("  nomags [on|off]             never reload — ranged weapons stay loaded"),
		_info("  speech100 [on|off]          all vendor items are free"),
		_info("  ilovemoney                  +100,000,000 credits"),
		_info("  levelup                     +1 character level and 1 perk point"),
		_info("  maxlevel                    jump to level 50 with 50 perk points"),
		_info("  clockset <sunrise|noon|sunset|midnight>   set the time of day"),
		_info("  clearsky <on|off>           toggle all fog off/on"),
		_info("  clear                       clear the console"),
	]


## Godmode: infinite health + magick + stamina (via the CheatState super-flag), fly toggled with space,
## and double move + jump. Tops the bars up on enable; lands the player (exit flight) on disable.
static func _cmd_godmode(args: PackedStringArray, player: Node) -> Array:
	var on: Variant = _parse_toggle(args, CheatState.godmode)
	if on == null:
		return [_err("usage: godmode [on|off]")]
	CheatState.godmode = bool(on)
	if on:
		PlayerVitals.heal(PlayerVitals.max_health)
		PlayerVitals.restore_magic(PlayerVitals.max_magic)
		PlayerVitals.restore_stamina(PlayerVitals.max_stamina)
		return [_ok("GODMODE ON — infinite bars, press SPACE to fly (R/F up/down), double move + jump.")]
	if player != null and player.has_method("exit_fly"):
		player.exit_fly()
	return [_ok("godmode off.")]


static func _cmd_gunslinger(args: PackedStringArray) -> Array:
	var on: Variant = _parse_toggle(args, CheatState.instant_reload)
	if on == null:
		return [_err("usage: gunslinger [on|off]")]
	CheatState.instant_reload = bool(on)
	return [_ok("instant reload (no reload wait) %s." % ("ON" if on else "off"))]


static func _cmd_nomags(args: PackedStringArray) -> Array:
	var on: Variant = _parse_toggle(args, CheatState.no_mags)
	if on == null:
		return [_err("usage: nomags [on|off]")]
	CheatState.no_mags = bool(on)
	return [_ok("no reloading — ranged weapons stay loaded %s." % ("ON" if on else "off"))]


static func _cmd_speech100(args: PackedStringArray) -> Array:
	var on: Variant = _parse_toggle(args, CheatState.free_shopping)
	if on == null:
		return [_err("usage: speech100 [on|off]")]
	CheatState.free_shopping = bool(on)
	return [_ok("all vendor items free %s." % ("ON" if on else "off"))]


static func _cmd_ilovemoney() -> Array:
	const AMOUNT: int = 100000000
	CurrencyMgr.add_credits(AMOUNT, "Developer cheat", "ff27")
	return [_ok("+%d credits. Balance: %d." % [AMOUNT, CurrencyMgr.get_credits()])]


static func _cmd_levelup() -> Array:
	var before: int = CharacterProgression.level
	# Add exactly enough XP to cross the next boundary (grants +1 level and +1 skill point).
	CharacterProgression.add_xp(CharacterProgression.xp_to_next(before) - CharacterProgression.xp)
	return [_ok("level %d → %d (+1 perk point; %d unspent)." % [
		before, CharacterProgression.level, CharacterProgression.skill_points])]


static func _cmd_maxlevel() -> Array:
	CharacterProgression.debug_set_level(50, 50)
	return [_ok("level %d with %d perk points." % [CharacterProgression.level, CharacterProgression.skill_points])]


## clockset <sunrise|noon|sunset|midnight> — jumps the day/night cycle. The console words map onto the
## DayNightCycle phase targets (sunrise=morning, sunset=evening).
const _CLOCK_PHASES: Dictionary = {
	"sunrise": &"morning", "noon": &"noon", "sunset": &"evening", "midnight": &"midnight",
}

static func _cmd_clockset(args: PackedStringArray) -> Array:
	if args.is_empty():
		return [_err("usage: clockset <sunrise|noon|sunset|midnight>")]
	var when: String = args[0].to_lower()
	if not _CLOCK_PHASES.has(when):
		return [_err("'%s' is not a time. Choose: sunrise, noon, sunset, midnight." % when)]
	var dnc: Node = _day_night()
	if dnc == null or not dnc.has_method("skip_to_phase"):
		return [_err("day/night cycle unavailable on this map.")]
	dnc.skip_to_phase(_CLOCK_PHASES[when])
	return [_ok("time set to %s." % when)]


## clearsky <on|off> — ON clears ALL fog (the environment depth fog AND the marine fog patches); OFF
## restores it. With no argument it flips the current state.
static func _cmd_clearsky(args: PackedStringArray) -> Array:
	var clear: Variant = _parse_toggle(args, CheatState.fog_disabled)
	if clear == null:
		return [_err("usage: clearsky <on|off>")]
	CheatState.fog_disabled = bool(clear)                 # the marine fog patches (OceanFog) read this
	var dnc: Node = _day_night()
	if dnc != null and dnc.has_method("set_fog_enabled"):
		dnc.set_fog_enabled(not bool(clear))              # the environment depth fog
	return [_ok("clear sky %s — fog %s." % ["ON" if clear else "OFF", "cleared" if clear else "restored"])]


# ── Helpers ──────────────────────────────────────────────────────────────────────────────────────────

## Parses an [on|off] argument into a bool, flipping `current` when no argument is given. Returns null on
## an unrecognised argument so the caller can print a usage hint.
static func _parse_toggle(args: PackedStringArray, current: bool) -> Variant:
	if args.is_empty():
		return not current
	var a: String = args[0].to_lower()
	if a in ["on", "1", "true", "yes"]:
		return true
	if a in ["off", "0", "false", "no"]:
		return false
	return null


## The DayNightCycle scene node (in the "day_night" group), or null when the current map has none.
static func _day_night() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).get_first_node_in_group("day_night")
	return null


static func _head(text: String) -> Dictionary:
	return {"text": text, "level": "head"}

static func _info(text: String) -> Dictionary:
	return {"text": text, "level": "info"}

static func _ok(text: String) -> Dictionary:
	return {"text": text, "level": "ok"}

static func _err(text: String) -> Dictionary:
	return {"text": text, "level": "error"}
