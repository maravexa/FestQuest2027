## AudioMgr — the game's single sound-effect and music playback manager.
##
## It owns the shared registry, playback, mixer, click hook, and audio shutdown lifecycle:
##
##   1. THE SOUND REGISTRY (SOUNDS / MUSIC) — every clip the game can play, addressed by a
##      StringName id rather than a path. Call sites say `AudioMgr.play_sfx(&"ui_click")`, so
##      swapping the placeholder audio behind an id is a one-line table edit and touches no
##      caller. Streams load lazily on first play and are cached for the session.
##   2. PLAYBACK — a fixed pool of SFX voices on the SFX bus and two crossfading music players
##      on the Music bus. Both run on PROCESS_MODE_ALWAYS: the CyberGIRL pauses its parent
##      layer's tree and every pause menu pauses the game, and audio must survive that (a
##      settings screen where the volume slider is silent because the tree is paused is useless).
##   3. THE MIX — master / music / sfx as three independent channels, each a 0..1 linear volume
##      plus a mute flag, mapped onto the bus graph in shared/data/audio_bus_layout.tres and
##      persisted to user://settings/audio.json. These are GLOBAL, deliberately: a player who
##      turns the music down means it everywhere, not per mini-game. (Contrast MiniGameSettings,
##      whose controls/video ARE per-game — see docs/systems/settings.md.)
##   4. THE UI CLICK HOOK — every Button in the game clicks when pressed, wired once here by
##      watching SceneTree.node_added, instead of several hundred call sites each remembering to.
##
## Element attack sounds resolve through ELEMENT_SFX, keyed by Constants.ElementType, so the ten
## elements stay in lockstep with the enum: a new element that forgets its row falls back to the
## generic hit rather than going silent, and pushes a warning once.
##
## Icons TCG and Icons TD route match audio through their battle presenters. The manager is layer-agnostic —
## the overworld and the other mini-games get button clicks from the global hook and can adopt
## music/SFX by calling in. See docs/systems/audio.md.
extends Node

const ProfileJSON = preload("res://shared/util/profile_json.gd")

## Emitted after any channel's volume or mute flag changes (including a reset), so an open audio
## settings panel can repaint. `channel` is one of CHANNELS.
signal mix_changed(channel: StringName)
## Emitted only after a voice starts; supports playback diagnostics without changing mixing.
signal sfx_started(id: StringName, stream: AudioStream, voice: AudioStreamPlayer)
var _original_sfx_scopes: Array[WeakRef] = []

func require_original_sfx(owner: Node) -> void:
	_original_sfx_scopes.append(weakref(owner))

func _original_sfx_required() -> bool:
	_original_sfx_scopes = _original_sfx_scopes.filter(func(ref: WeakRef): return is_instance_valid(ref.get_ref()) and ref.get_ref().is_inside_tree())
	return not _original_sfx_scopes.is_empty()


## Emitted when the music track changes, with the new track id (&"" when music stopped).
signal music_changed(track_id: StringName)

## Emitted once when a profile first gains a registered track. The shared unlock presenter uses
## this instead of treating music as an achievement.
signal music_unlocked(track_id: StringName, title: String)

const SETTINGS_PATH: String = "user://settings/audio.json"
const MUSIC_UNLOCKS_FILE: String = "music_unlocks.json"

## The three mixer channels, in display order. Each maps to one bus in the layout resource;
## `master` is the parent of the other two, so muting it silences everything.
const CHANNELS: Array[StringName] = [&"master", &"music", &"sfx"]

## channel → bus name in shared/data/audio_bus_layout.tres.
const CHANNEL_BUS: Dictionary = {
	&"master": &"Master",
	&"music": &"Music",
	&"sfx": &"SFX",
}

## channel → label shown in the settings UI.
const CHANNEL_LABEL: Dictionary = {
	&"master": "Master Volume",
	&"music": "Music Volume",
	&"sfx": "Sound Effects",
}

## Shipped default linear volume per channel. Music sits below the effects so the loops stay
## under the game rather than over it.
const CHANNEL_DEFAULT: Dictionary = {
	&"master": 0.8,
	&"music": 0.5,
	&"sfx": 0.8,
}

## Below this linear volume a channel is treated as silence and its bus is muted outright, rather
## than driven to linear_to_db(0) == -inf, which some platforms render as a click.
const SILENCE_EPSILON: float = 0.001

## The "silent" end of a music crossfade, in dB. Deliberately a finite floor and not
## linear_to_db(0.0): that is -inf, and interpolating a volume_db to or from -inf yields -inf/NaN
## for the whole fade — the track would jump rather than fade. -60 dB is inaudible.
const MUSIC_SILENT_DB: float = -60.0

## Number of concurrent SFX voices. A single TCG attack can emit ~22 engine signals; the presenter
## collapses those to a handful of sounds, and this leaves headroom for overlap without letting a
## momentum chain turn into a wall of noise.
const SFX_VOICES: int = 12

## A sound id will not retrigger within this many seconds of its own last play. Cheap, effective
## de-duplication for the burst of identical signals a single combat step produces (four splash
## hits of the same element read as one hit, not four phasing copies of it).
const SFX_REPEAT_GUARD: float = 0.05

## The sound registry: id → { path, db }. `db` is a per-sound trim applied on top of the channel
## volume, so a clip that sits too loud or too quiet against the rest is balanced HERE and the
## file on disk stays the untouched normalised master (see assets/audio/LICENSES.md).
const SOUNDS: Dictionary = {
	&"cc0_entropy_quanta_gen": {"path": "res://shared/audio/cc0/cc0_entropy_quanta_gen.wav", "db": 0.0},
	&"cc0_entropy_buff": {"path": "res://shared/audio/cc0/cc0_entropy_buff.wav", "db": 0.0},
	&"cc0_entropy_debuff": {"path": "res://shared/audio/cc0/cc0_entropy_debuff.wav", "db": 0.0},
	&"cc0_entropy_attack_cast": {"path": "res://shared/audio/cc0/cc0_entropy_attack_cast.wav", "db": 0.0},
	&"cc0_entropy_attack_impact": {"path": "res://shared/audio/cc0/cc0_entropy_attack_impact.wav", "db": 0.0},
	&"cc0_entropy_creature_spawn": {"path": "res://shared/audio/cc0/cc0_entropy_creature_spawn.wav", "db": 0.0},
	&"cc0_entropy_ability_use": {"path": "res://shared/audio/cc0/cc0_entropy_ability_use.wav", "db": 0.0},
	&"cc0_death_quanta_gen": {"path": "res://shared/audio/cc0/cc0_death_quanta_gen.wav", "db": 0.0},
	&"cc0_death_buff": {"path": "res://shared/audio/cc0/cc0_death_buff.wav", "db": 0.0},
	&"cc0_death_debuff": {"path": "res://shared/audio/cc0/cc0_death_debuff.wav", "db": 0.0},
	&"cc0_death_attack_cast": {"path": "res://shared/audio/cc0/cc0_death_attack_cast.wav", "db": 0.0},
	&"cc0_death_attack_impact": {"path": "res://shared/audio/cc0/cc0_death_attack_impact.wav", "db": 0.0},
	&"cc0_death_creature_spawn": {"path": "res://shared/audio/cc0/cc0_death_creature_spawn.wav", "db": 0.0},
	&"cc0_death_ability_use": {"path": "res://shared/audio/cc0/cc0_death_ability_use.wav", "db": 0.0},
	&"cc0_gravity_quanta_gen": {"path": "res://shared/audio/cc0/cc0_gravity_quanta_gen.wav", "db": 0.0},
	&"cc0_gravity_buff": {"path": "res://shared/audio/cc0/cc0_gravity_buff.wav", "db": 0.0},
	&"cc0_gravity_debuff": {"path": "res://shared/audio/cc0/cc0_gravity_debuff.wav", "db": 0.0},
	&"cc0_gravity_attack_cast": {"path": "res://shared/audio/cc0/cc0_gravity_attack_cast.wav", "db": 0.0},
	&"cc0_gravity_attack_impact": {"path": "res://shared/audio/cc0/cc0_gravity_attack_impact.wav", "db": 0.0},
	&"cc0_gravity_creature_spawn": {"path": "res://shared/audio/cc0/cc0_gravity_creature_spawn.wav", "db": 0.0},
	&"cc0_gravity_ability_use": {"path": "res://shared/audio/cc0/cc0_gravity_ability_use.wav", "db": 0.0},
	&"cc0_earth_quanta_gen": {"path": "res://shared/audio/cc0/cc0_earth_quanta_gen.wav", "db": 0.0},
	&"cc0_earth_buff": {"path": "res://shared/audio/cc0/cc0_earth_buff.wav", "db": 0.0},
	&"cc0_earth_debuff": {"path": "res://shared/audio/cc0/cc0_earth_debuff.wav", "db": 0.0},
	&"cc0_earth_attack_cast": {"path": "res://shared/audio/cc0/cc0_earth_attack_cast.wav", "db": 0.0},
	&"cc0_earth_attack_impact": {"path": "res://shared/audio/cc0/cc0_earth_attack_impact.wav", "db": 0.0},
	&"cc0_earth_creature_spawn": {"path": "res://shared/audio/cc0/cc0_earth_creature_spawn.wav", "db": 0.0},
	&"cc0_earth_ability_use": {"path": "res://shared/audio/cc0/cc0_earth_ability_use.wav", "db": 0.0},
	&"cc0_life_quanta_gen": {"path": "res://shared/audio/cc0/cc0_life_quanta_gen.wav", "db": 0.0},
	&"cc0_life_buff": {"path": "res://shared/audio/cc0/cc0_life_buff.wav", "db": 0.0},
	&"cc0_life_debuff": {"path": "res://shared/audio/cc0/cc0_life_debuff.wav", "db": 0.0},
	&"cc0_life_attack_cast": {"path": "res://shared/audio/cc0/cc0_life_attack_cast.wav", "db": 0.0},
	&"cc0_life_attack_impact": {"path": "res://shared/audio/cc0/cc0_life_attack_impact.wav", "db": 0.0},
	&"cc0_life_creature_spawn": {"path": "res://shared/audio/cc0/cc0_life_creature_spawn.wav", "db": 0.0},
	&"cc0_life_ability_use": {"path": "res://shared/audio/cc0/cc0_life_ability_use.wav", "db": 0.0},
	&"cc0_fire_quanta_gen": {"path": "res://shared/audio/cc0/cc0_fire_quanta_gen.wav", "db": 0.0},
	&"cc0_fire_buff": {"path": "res://shared/audio/cc0/cc0_fire_buff.wav", "db": 0.0},
	&"cc0_fire_debuff": {"path": "res://shared/audio/cc0/cc0_fire_debuff.wav", "db": 0.0},
	&"cc0_fire_attack_cast": {"path": "res://shared/audio/cc0/cc0_fire_attack_cast.wav", "db": 0.0},
	&"cc0_fire_attack_impact": {"path": "res://shared/audio/cc0/cc0_fire_attack_impact.wav", "db": 0.0},
	&"cc0_fire_creature_spawn": {"path": "res://shared/audio/cc0/cc0_fire_creature_spawn.wav", "db": 0.0},
	&"cc0_fire_ability_use": {"path": "res://shared/audio/cc0/cc0_fire_ability_use.wav", "db": 0.0},
	&"cc0_water_quanta_gen": {"path": "res://shared/audio/cc0/cc0_water_quanta_gen.wav", "db": 0.0},
	&"cc0_water_buff": {"path": "res://shared/audio/cc0/cc0_water_buff.wav", "db": 0.0},
	&"cc0_water_debuff": {"path": "res://shared/audio/cc0/cc0_water_debuff.wav", "db": 0.0},
	&"cc0_water_attack_cast": {"path": "res://shared/audio/cc0/cc0_water_attack_cast.wav", "db": 0.0},
	&"cc0_water_attack_impact": {"path": "res://shared/audio/cc0/cc0_water_attack_impact.wav", "db": 0.0},
	&"cc0_water_creature_spawn": {"path": "res://shared/audio/cc0/cc0_water_creature_spawn.wav", "db": 0.0},
	&"cc0_water_ability_use": {"path": "res://shared/audio/cc0/cc0_water_ability_use.wav", "db": 0.0},
	&"cc0_light_quanta_gen": {"path": "res://shared/audio/cc0/cc0_light_quanta_gen.wav", "db": 0.0},
	&"cc0_light_buff": {"path": "res://shared/audio/cc0/cc0_light_buff.wav", "db": 0.0},
	&"cc0_light_debuff": {"path": "res://shared/audio/cc0/cc0_light_debuff.wav", "db": 0.0},
	&"cc0_light_attack_cast": {"path": "res://shared/audio/cc0/cc0_light_attack_cast.wav", "db": 0.0},
	&"cc0_light_attack_impact": {"path": "res://shared/audio/cc0/cc0_light_attack_impact.wav", "db": 0.0},
	&"cc0_light_creature_spawn": {"path": "res://shared/audio/cc0/cc0_light_creature_spawn.wav", "db": 0.0},
	&"cc0_light_ability_use": {"path": "res://shared/audio/cc0/cc0_light_ability_use.wav", "db": 0.0},
	&"cc0_air_quanta_gen": {"path": "res://shared/audio/cc0/cc0_air_quanta_gen.wav", "db": 0.0},
	&"cc0_air_buff": {"path": "res://shared/audio/cc0/cc0_air_buff.wav", "db": 0.0},
	&"cc0_air_debuff": {"path": "res://shared/audio/cc0/cc0_air_debuff.wav", "db": 0.0},
	&"cc0_air_attack_cast": {"path": "res://shared/audio/cc0/cc0_air_attack_cast.wav", "db": 0.0},
	&"cc0_air_attack_impact": {"path": "res://shared/audio/cc0/cc0_air_attack_impact.wav", "db": 0.0},
	&"cc0_air_creature_spawn": {"path": "res://shared/audio/cc0/cc0_air_creature_spawn.wav", "db": 0.0},
	&"cc0_air_ability_use": {"path": "res://shared/audio/cc0/cc0_air_ability_use.wav", "db": 0.0},
	&"cc0_time_quanta_gen": {"path": "res://shared/audio/cc0/cc0_time_quanta_gen.wav", "db": 0.0},
	&"cc0_time_buff": {"path": "res://shared/audio/cc0/cc0_time_buff.wav", "db": 0.0},
	&"cc0_time_debuff": {"path": "res://shared/audio/cc0/cc0_time_debuff.wav", "db": 0.0},
	&"cc0_time_attack_cast": {"path": "res://shared/audio/cc0/cc0_time_attack_cast.wav", "db": 0.0},
	&"cc0_time_attack_impact": {"path": "res://shared/audio/cc0/cc0_time_attack_impact.wav", "db": 0.0},
	&"cc0_time_creature_spawn": {"path": "res://shared/audio/cc0/cc0_time_creature_spawn.wav", "db": 0.0},
	&"cc0_time_ability_use": {"path": "res://shared/audio/cc0/cc0_time_ability_use.wav", "db": 0.0},
	&"cc0_darkness_quanta_gen": {"path": "res://shared/audio/cc0/cc0_darkness_quanta_gen.wav", "db": 0.0},
	&"cc0_darkness_buff": {"path": "res://shared/audio/cc0/cc0_darkness_buff.wav", "db": 0.0},
	&"cc0_darkness_debuff": {"path": "res://shared/audio/cc0/cc0_darkness_debuff.wav", "db": 0.0},
	&"cc0_darkness_attack_cast": {"path": "res://shared/audio/cc0/cc0_darkness_attack_cast.wav", "db": 0.0},
	&"cc0_darkness_attack_impact": {"path": "res://shared/audio/cc0/cc0_darkness_attack_impact.wav", "db": 0.0},
	&"cc0_darkness_creature_spawn": {"path": "res://shared/audio/cc0/cc0_darkness_creature_spawn.wav", "db": 0.0},
	&"cc0_darkness_ability_use": {"path": "res://shared/audio/cc0/cc0_darkness_ability_use.wav", "db": 0.0},
	&"cc0_aether_quanta_gen": {"path": "res://shared/audio/cc0/cc0_aether_quanta_gen.wav", "db": 0.0},
	&"cc0_aether_buff": {"path": "res://shared/audio/cc0/cc0_aether_buff.wav", "db": 0.0},
	&"cc0_aether_debuff": {"path": "res://shared/audio/cc0/cc0_aether_debuff.wav", "db": 0.0},
	&"cc0_aether_attack_cast": {"path": "res://shared/audio/cc0/cc0_aether_attack_cast.wav", "db": 0.0},
	&"cc0_aether_attack_impact": {"path": "res://shared/audio/cc0/cc0_aether_attack_impact.wav", "db": 0.0},
	&"cc0_aether_creature_spawn": {"path": "res://shared/audio/cc0/cc0_aether_creature_spawn.wav", "db": 0.0},
	&"cc0_aether_ability_use": {"path": "res://shared/audio/cc0/cc0_aether_ability_use.wav", "db": 0.0},
	&"cc0_storm_quanta_gen": {"path": "res://shared/audio/cc0/cc0_storm_quanta_gen.wav", "db": 0.0},
	&"cc0_storm_buff": {"path": "res://shared/audio/cc0/cc0_storm_buff.wav", "db": 0.0},
	&"cc0_storm_debuff": {"path": "res://shared/audio/cc0/cc0_storm_debuff.wav", "db": 0.0},
	&"cc0_storm_attack_cast": {"path": "res://shared/audio/cc0/cc0_storm_attack_cast.wav", "db": 0.0},
	&"cc0_storm_attack_impact": {"path": "res://shared/audio/cc0/cc0_storm_attack_impact.wav", "db": 0.0},
	&"cc0_storm_creature_spawn": {"path": "res://shared/audio/cc0/cc0_storm_creature_spawn.wav", "db": 0.0},
	&"cc0_storm_ability_use": {"path": "res://shared/audio/cc0/cc0_storm_ability_use.wav", "db": 0.0},
	&"cc0_frost_quanta_gen": {"path": "res://shared/audio/cc0/cc0_frost_quanta_gen.wav", "db": 0.0},
	&"cc0_frost_buff": {"path": "res://shared/audio/cc0/cc0_frost_buff.wav", "db": 0.0},
	&"cc0_frost_debuff": {"path": "res://shared/audio/cc0/cc0_frost_debuff.wav", "db": 0.0},
	&"cc0_frost_attack_cast": {"path": "res://shared/audio/cc0/cc0_frost_attack_cast.wav", "db": 0.0},
	&"cc0_frost_attack_impact": {"path": "res://shared/audio/cc0/cc0_frost_attack_impact.wav", "db": 0.0},
	&"cc0_frost_creature_spawn": {"path": "res://shared/audio/cc0/cc0_frost_creature_spawn.wav", "db": 0.0},
	&"cc0_frost_ability_use": {"path": "res://shared/audio/cc0/cc0_frost_ability_use.wav", "db": 0.0},
	&"cc0_poison_quanta_gen": {"path": "res://shared/audio/cc0/cc0_poison_quanta_gen.wav", "db": 0.0},
	&"cc0_poison_buff": {"path": "res://shared/audio/cc0/cc0_poison_buff.wav", "db": 0.0},
	&"cc0_poison_debuff": {"path": "res://shared/audio/cc0/cc0_poison_debuff.wav", "db": 0.0},
	&"cc0_poison_attack_cast": {"path": "res://shared/audio/cc0/cc0_poison_attack_cast.wav", "db": 0.0},
	&"cc0_poison_attack_impact": {"path": "res://shared/audio/cc0/cc0_poison_attack_impact.wav", "db": 0.0},
	&"cc0_poison_creature_spawn": {"path": "res://shared/audio/cc0/cc0_poison_creature_spawn.wav", "db": 0.0},
	&"cc0_poison_ability_use": {"path": "res://shared/audio/cc0/cc0_poison_ability_use.wav", "db": 0.0},
	&"cc0_magic_quanta_gen": {"path": "res://shared/audio/cc0/cc0_magic_quanta_gen.wav", "db": 0.0},
	&"cc0_magic_buff": {"path": "res://shared/audio/cc0/cc0_magic_buff.wav", "db": 0.0},
	&"cc0_magic_debuff": {"path": "res://shared/audio/cc0/cc0_magic_debuff.wav", "db": 0.0},
	&"cc0_magic_attack_cast": {"path": "res://shared/audio/cc0/cc0_magic_attack_cast.wav", "db": 0.0},
	&"cc0_magic_attack_impact": {"path": "res://shared/audio/cc0/cc0_magic_attack_impact.wav", "db": 0.0},
	&"cc0_magic_creature_spawn": {"path": "res://shared/audio/cc0/cc0_magic_creature_spawn.wav", "db": 0.0},
	&"cc0_magic_ability_use": {"path": "res://shared/audio/cc0/cc0_magic_ability_use.wav", "db": 0.0},
	&"cc0_physical_quanta_gen": {"path": "res://shared/audio/cc0/cc0_physical_quanta_gen.wav", "db": 0.0},
	&"cc0_physical_buff": {"path": "res://shared/audio/cc0/cc0_physical_buff.wav", "db": 0.0},
	&"cc0_physical_debuff": {"path": "res://shared/audio/cc0/cc0_physical_debuff.wav", "db": 0.0},
	&"cc0_physical_attack_cast": {"path": "res://shared/audio/cc0/cc0_physical_attack_cast.wav", "db": 0.0},
	&"cc0_physical_attack_impact": {"path": "res://shared/audio/cc0/cc0_physical_attack_impact.wav", "db": 0.0},
	&"cc0_physical_creature_spawn": {"path": "res://shared/audio/cc0/cc0_physical_creature_spawn.wav", "db": 0.0},
	&"cc0_physical_ability_use": {"path": "res://shared/audio/cc0/cc0_physical_ability_use.wav", "db": 0.0},
	&"cc0_heal_quanta_gen": {"path": "res://shared/audio/cc0/cc0_heal_quanta_gen.wav", "db": 0.0},
	&"cc0_heal_buff": {"path": "res://shared/audio/cc0/cc0_heal_buff.wav", "db": 0.0},
	&"cc0_heal_debuff": {"path": "res://shared/audio/cc0/cc0_heal_debuff.wav", "db": 0.0},
	&"cc0_heal_attack_cast": {"path": "res://shared/audio/cc0/cc0_heal_attack_cast.wav", "db": 0.0},
	&"cc0_heal_attack_impact": {"path": "res://shared/audio/cc0/cc0_heal_attack_impact.wav", "db": 0.0},
	&"cc0_heal_creature_spawn": {"path": "res://shared/audio/cc0/cc0_heal_creature_spawn.wav", "db": 0.0},
	&"cc0_heal_ability_use": {"path": "res://shared/audio/cc0/cc0_heal_ability_use.wav", "db": 0.0},
	&"cc0_sanguine_quanta_gen": {"path": "res://shared/audio/cc0/cc0_sanguine_quanta_gen.wav", "db": 0.0},
	&"cc0_sanguine_buff": {"path": "res://shared/audio/cc0/cc0_sanguine_buff.wav", "db": 0.0},
	&"cc0_sanguine_debuff": {"path": "res://shared/audio/cc0/cc0_sanguine_debuff.wav", "db": 0.0},
	&"cc0_sanguine_attack_cast": {"path": "res://shared/audio/cc0/cc0_sanguine_attack_cast.wav", "db": 0.0},
	&"cc0_sanguine_attack_impact": {"path": "res://shared/audio/cc0/cc0_sanguine_attack_impact.wav", "db": 0.0},
	&"cc0_sanguine_creature_spawn": {"path": "res://shared/audio/cc0/cc0_sanguine_creature_spawn.wav", "db": 0.0},
	&"cc0_sanguine_ability_use": {"path": "res://shared/audio/cc0/cc0_sanguine_ability_use.wav", "db": 0.0},
	&"cc0_hex_quanta_gen": {"path": "res://shared/audio/cc0/cc0_hex_quanta_gen.wav", "db": 0.0},
	&"cc0_hex_buff": {"path": "res://shared/audio/cc0/cc0_hex_buff.wav", "db": 0.0},
	&"cc0_hex_debuff": {"path": "res://shared/audio/cc0/cc0_hex_debuff.wav", "db": 0.0},
	&"cc0_hex_attack_cast": {"path": "res://shared/audio/cc0/cc0_hex_attack_cast.wav", "db": 0.0},
	&"cc0_hex_attack_impact": {"path": "res://shared/audio/cc0/cc0_hex_attack_impact.wav", "db": 0.0},
	&"cc0_hex_creature_spawn": {"path": "res://shared/audio/cc0/cc0_hex_creature_spawn.wav", "db": 0.0},
	&"cc0_hex_ability_use": {"path": "res://shared/audio/cc0/cc0_hex_ability_use.wav", "db": 0.0},
	&"cc0_shred_quanta_gen": {"path": "res://shared/audio/cc0/cc0_shred_quanta_gen.wav", "db": 0.0},
	&"cc0_shred_buff": {"path": "res://shared/audio/cc0/cc0_shred_buff.wav", "db": 0.0},
	&"cc0_shred_debuff": {"path": "res://shared/audio/cc0/cc0_shred_debuff.wav", "db": 0.0},
	&"cc0_shred_attack_cast": {"path": "res://shared/audio/cc0/cc0_shred_attack_cast.wav", "db": 0.0},
	&"cc0_shred_attack_impact": {"path": "res://shared/audio/cc0/cc0_shred_attack_impact.wav", "db": 0.0},
	&"cc0_shred_creature_spawn": {"path": "res://shared/audio/cc0/cc0_shred_creature_spawn.wav", "db": 0.0},
	&"cc0_shred_ability_use": {"path": "res://shared/audio/cc0/cc0_shred_ability_use.wav", "db": 0.0},
	&"cc0_neutral_quanta_gen": {"path": "res://shared/audio/cc0/cc0_neutral_quanta_gen.wav", "db": 0.0},
	&"cc0_neutral_buff": {"path": "res://shared/audio/cc0/cc0_neutral_buff.wav", "db": 0.0},
	&"cc0_neutral_debuff": {"path": "res://shared/audio/cc0/cc0_neutral_debuff.wav", "db": 0.0},
	&"cc0_neutral_attack_cast": {"path": "res://shared/audio/cc0/cc0_neutral_attack_cast.wav", "db": 0.0},
	&"cc0_neutral_attack_impact": {"path": "res://shared/audio/cc0/cc0_neutral_attack_impact.wav", "db": 0.0},
	&"cc0_neutral_creature_spawn": {"path": "res://shared/audio/cc0/cc0_neutral_creature_spawn.wav", "db": 0.0},
	&"cc0_neutral_ability_use": {"path": "res://shared/audio/cc0/cc0_neutral_ability_use.wav", "db": 0.0},
	&"cc0_arrow_quanta_gen": {"path": "res://shared/audio/cc0/cc0_arrow_quanta_gen.wav", "db": 0.0},
	&"cc0_arrow_buff": {"path": "res://shared/audio/cc0/cc0_arrow_buff.wav", "db": 0.0},
	&"cc0_arrow_debuff": {"path": "res://shared/audio/cc0/cc0_arrow_debuff.wav", "db": 0.0},
	&"cc0_arrow_attack_cast": {"path": "res://shared/audio/cc0/cc0_arrow_attack_cast.wav", "db": 0.0},
	&"cc0_arrow_attack_impact": {"path": "res://shared/audio/cc0/cc0_arrow_attack_impact.wav", "db": 0.0},
	&"cc0_arrow_creature_spawn": {"path": "res://shared/audio/cc0/cc0_arrow_creature_spawn.wav", "db": 0.0},
	&"cc0_arrow_ability_use": {"path": "res://shared/audio/cc0/cc0_arrow_ability_use.wav", "db": 0.0},
	&"cc0_blade_quanta_gen": {"path": "res://shared/audio/cc0/cc0_blade_quanta_gen.wav", "db": 0.0},
	&"cc0_blade_buff": {"path": "res://shared/audio/cc0/cc0_blade_buff.wav", "db": 0.0},
	&"cc0_blade_debuff": {"path": "res://shared/audio/cc0/cc0_blade_debuff.wav", "db": 0.0},
	&"cc0_blade_attack_cast": {"path": "res://shared/audio/cc0/cc0_blade_attack_cast.wav", "db": 0.0},
	&"cc0_blade_attack_impact": {"path": "res://shared/audio/cc0/cc0_blade_attack_impact.wav", "db": 0.0},
	&"cc0_blade_creature_spawn": {"path": "res://shared/audio/cc0/cc0_blade_creature_spawn.wav", "db": 0.0},
	&"cc0_blade_ability_use": {"path": "res://shared/audio/cc0/cc0_blade_ability_use.wav", "db": 0.0},
	&"cc0_unarmed_quanta_gen": {"path": "res://shared/audio/cc0/cc0_unarmed_quanta_gen.wav", "db": 0.0},
	&"cc0_unarmed_buff": {"path": "res://shared/audio/cc0/cc0_unarmed_buff.wav", "db": 0.0},
	&"cc0_unarmed_debuff": {"path": "res://shared/audio/cc0/cc0_unarmed_debuff.wav", "db": 0.0},
	&"cc0_unarmed_attack_cast": {"path": "res://shared/audio/cc0/cc0_unarmed_attack_cast.wav", "db": 0.0},
	&"cc0_unarmed_attack_impact": {"path": "res://shared/audio/cc0/cc0_unarmed_attack_impact.wav", "db": 0.0},
	&"cc0_unarmed_creature_spawn": {"path": "res://shared/audio/cc0/cc0_unarmed_creature_spawn.wav", "db": 0.0},
	&"cc0_unarmed_ability_use": {"path": "res://shared/audio/cc0/cc0_unarmed_ability_use.wav", "db": 0.0},
	&"cc0_beast_quanta_gen": {"path": "res://shared/audio/cc0/cc0_beast_quanta_gen.wav", "db": 0.0},
	&"cc0_beast_buff": {"path": "res://shared/audio/cc0/cc0_beast_buff.wav", "db": 0.0},
	&"cc0_beast_debuff": {"path": "res://shared/audio/cc0/cc0_beast_debuff.wav", "db": 0.0},
	&"cc0_beast_attack_cast": {"path": "res://shared/audio/cc0/cc0_beast_attack_cast.wav", "db": 0.0},
	&"cc0_beast_attack_impact": {"path": "res://shared/audio/cc0/cc0_beast_attack_impact.wav", "db": 0.0},
	&"cc0_beast_creature_spawn": {"path": "res://shared/audio/cc0/cc0_beast_creature_spawn.wav", "db": 0.0},
	&"cc0_beast_ability_use": {"path": "res://shared/audio/cc0/cc0_beast_ability_use.wav", "db": 0.0},
	# --- UI chrome -------------------------------------------------------------------
	&"ui_click":   {"path": "res://assets/audio/sfx/ui/click.ogg",   "db": -6.0},
	&"ui_back":    {"path": "res://assets/audio/sfx/ui/back.ogg",    "db": -6.0},
	&"ui_toggle":  {"path": "res://assets/audio/sfx/ui/toggle.ogg",  "db": -6.0},
	&"ui_confirm": {"path": "res://assets/audio/sfx/ui/confirm.ogg", "db": -6.0},
	&"ui_error":   {"path": "res://assets/audio/sfx/ui/error.ogg",   "db": -6.0},

	# --- Attack elements (one per Constants.ElementType) -----------------------------
	# The four trims marked below were re-derived when their clips were replaced, so the new clip
	# lands at the same A-weighted level the old one did and the family's balance is unchanged:
	#   new_db = (old_level + old_db) - new_level, measured over each clip's loudest 150 ms.
	# Every voice stays at or below -1 dB, because Vorbis decoding can overshoot the file's -1.5 dBFS
	# peak by a decibel or two and a voice above 0 dBFS would clip.
	&"attack_fire":     {"path": "res://assets/audio/sfx/element/fire.ogg",     "db": -3.0},  # re-derived
	&"attack_storm":    {"path": "res://assets/audio/sfx/element/storm.ogg",    "db": -1.0},  # re-derived
	&"attack_frost":    {"path": "res://assets/audio/sfx/element/frost.ogg",    "db": -4.0},  # re-derived
	&"attack_poison":   {"path": "res://assets/audio/sfx/element/poison.ogg",   "db": -3.0},
	&"attack_magic":    {"path": "res://assets/audio/sfx/element/magic.ogg",    "db": -3.0},
	&"attack_physical": {"path": "res://assets/audio/sfx/element/physical.ogg", "db": -1.0},  # re-derived
	&"attack_miss":     {"path": "res://assets/audio/sfx/ui/back.ogg", "db": -3.0},
	&"attack_heal":     {"path": "res://assets/audio/sfx/element/heal.ogg",     "db": -4.0},
	&"attack_sanguine": {"path": "res://assets/audio/sfx/element/sanguine.ogg", "db": -4.0},
	&"attack_hex":      {"path": "res://assets/audio/sfx/element/hex.ogg",      "db": -3.0},
	&"attack_shred":    {"path": "res://assets/audio/sfx/element/shred.ogg",    "db": -3.0},

	# --- Match beats -----------------------------------------------------------------
	&"card_play":      {"path": "res://assets/audio/sfx/match/card_play.ogg",      "db": -4.0},
	&"creature_death": {"path": "res://assets/audio/sfx/match/creature_death.ogg", "db": -4.0},
	&"shield_break":   {"path": "res://assets/audio/sfx/match/shield_break.ogg",   "db": -5.0},
	&"turn_start":     {"path": "res://assets/audio/sfx/match/turn_start.ogg",     "db": -7.0},
	&"victory":        {"path": "res://assets/audio/sfx/match/victory.ogg",        "db": -3.0},
	&"defeat":         {"path": "res://assets/audio/sfx/match/defeat.ogg",         "db": -3.0},
}

## Constants.ElementType → sound id. Kept complete against the enum; play_element_sfx() falls back
## to the physical hit for anything missing so a new element is audible before it is authored.
const ELEMENT_SFX: Dictionary = {
	Constants.ElementType.FIRE:     &"attack_fire",
	Constants.ElementType.STORM:    &"attack_storm",
	Constants.ElementType.FROST:    &"attack_frost",
	Constants.ElementType.POISON:   &"attack_poison",
	Constants.ElementType.MAGIC:    &"attack_magic",
	Constants.ElementType.PHYSICAL: &"attack_physical",
	Constants.ElementType.HEAL:     &"attack_heal",
	Constants.ElementType.SANGUINE: &"attack_sanguine",
	Constants.ElementType.HEX:      &"attack_hex",
	Constants.ElementType.SHRED:    &"attack_shred",
}

## The music tracks, id → path. Both are seam-free loop masters; looping is switched on at load
## time in _load_stream() rather than in the .import files, so a project reimport cannot silently
## turn a loop into a one-shot.
var MUSIC: Dictionary = {
	&"menu":   "res://assets/audio/music/menu_theme.ogg",
	&"battle": "res://assets/audio/music/battle_theme.ogg",
}

## Optional display metadata for dynamically registered music. Core ids fall back to capitalized
## ids and are always available; mod tracks opt into profile-scoped discovery.
var _music_metadata: Dictionary = {
	# Integrated loudness trims target roughly -19.5 LUFS without pushing any
	# source above -1.5 dBTP. Player Music volume remains a separate bus setting.
	&"menu": {"title": "The Bard's Tale (Loop)", "artist": "RandomMind", "group": "FestQuest", "locked": false, "gain_db": -6.3},
	&"battle": {"title": "Battle", "group": "FestQuest", "locked": false, "gain_db": -9.4},
}
var _unlocked_music: Dictionary = {}

## Buttons whose lowercase text starts with one of these get the softer "back" click instead of the
## default one, so leaving a screen doesn't sound identical to committing to something.
const BACK_BUTTON_WORDS: Array[String] = ["back", "close", "cancel", "exit", "quit", "return"]

## Set this meta on a Button to opt it out of the global click hook
## (`button.set_meta(&"no_click_sound", true)`), for a control that plays its own sound or fires
## `pressed` on every frame of a drag.
const NO_CLICK_META: StringName = &"no_click_sound"

## Internal marker set on a button once the click hook is attached, so re-parenting it (which
## re-fires node_added) cannot connect the same handler twice.
const HOOKED_META: StringName = &"_audio_click_hooked"
const CLICK_SOUND_META: StringName = &"button_click_sound"
const CLICK_HANDLER_META: StringName = &"button_click_handler"

## channel → linear volume in 0..1.
var _volume: Dictionary = {}

## channel → muted bool.
var _muted: Dictionary = {}

## sound id → loaded AudioStream (session cache; a miss is cached as null so a broken path warns once).
var _stream_cache: Dictionary = {}

## The SFX voice pool, round-robined by _next_voice().
var _sfx_voices: Array[AudioStreamPlayer] = []
## Private authored timelines retain independent overlapping voices until completion.
var _private_sfx_voices: Array[AudioStreamPlayer] = []

## Index of the next voice to try in _sfx_voices.
var _voice_cursor: int = 0

## sound id → the Time.get_ticks_msec() at which it last started, for SFX_REPEAT_GUARD.
var _last_played_ms: Dictionary = {}

## ElementType values already warned about for having no ELEMENT_SFX row, so a fallback in a combat
## loop warns once rather than once per hit.
var _warned_elements: Dictionary = {}

## The two music players. _music_active indexes whichever is currently the foreground track.
var _music_players: Array[AudioStreamPlayer] = []
var _music_active: int = 0

## The id of the track currently playing (&"" when stopped). Read by is_music_playing / play_music's
## same-track early-out, so re-entering a menu doesn't restart the loop from the top.
var _current_track: StringName = &""

## The live crossfade tween, killed before a new one starts so two fades can't fight over a player.
var _fade_tween: Tween = null

## True while a debounced settings write is pending. See _queue_save().
var _save_queued: bool = false

## AudioServer retires stopped stream playbacks on its mixer thread, then releases them on a
## later main frame. Keep weak observations, never ownership, of each playback we start.
var _playback_refs: Array[WeakRef] = []
var _player_refs: Array[WeakRef] = []
var _quit_requested: bool = false
var _quit_notice: AcceptDialog
var _quit_code: int = 0
const AUDIO_DRAIN_TIMEOUT_MS: int = 2000



func _ready() -> void:
	# Audio must keep running while a parent layer's tree is paused (CyberGIRL, pause menus).
	process_mode = Node.PROCESS_MODE_ALWAYS
	_seed_defaults()
	_load_settings()
	_build_players()
	_load_music_unlocks()
	_apply_all_channels()
	# One hook for every button in the game, present and future.
	get_tree().node_added.connect(_on_node_added)
	_hook_existing_buttons(get_tree().root)
	get_tree().auto_accept_quit = false
	add_child(preload("res://shared/util/minigame_back_router.gd").new())
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: _load_music_unlocks())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: _load_music_unlocks())
	ProfileMgr.profile_deleted.connect(_load_music_unlocks)


## Called by application Quit actions and native window close. Deferring lets other close
## notifications finish their synchronous saves before the tree is dismantled.
func request_quit(exit_code: int = 0) -> void:
	_quit_code = maxi(_quit_code, exit_code)
	if _quit_requested:
		return
	_quit_requested = true
	if is_instance_valid(_quit_notice): _quit_notice.queue_free()
	ThreadedLoads.begin_shutdown()
	get_tree().call_group("menu_quit_owners", "_cancel_navigation_for_quit")
	_finish_quit.call_deferred()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		request_quit()

func is_quitting() -> bool:
	return _quit_requested

func _finish_quit(load_timeout_ms: int = 10000) -> void:
	if not await ThreadedLoads.drain_pending(get_tree(), load_timeout_ms):
		# Keep the tree and its collectors alive rather than tearing down under a worker.
		_quit_requested = false
		ThreadedLoads.abort_shutdown()
		push_warning("Quit deferred: a menu resource is still loading.")
		var notice := AcceptDialog.new()
		_quit_notice = notice
		notice.process_mode = Node.PROCESS_MODE_ALWAYS
		notice.title = "Unable to quit yet"
		notice.dialog_text = "A resource is still loading. The application has stayed open safely. Please try quitting again."
		add_child(notice)
		notice.confirmed.connect(notice.queue_free)
		notice.canceled.connect(notice.queue_free)
		notice.popup_centered()
		return
	_stop_all_players()
	if _save_queued:
		_flush_save()
	var deadline: int = Time.get_ticks_msec() + AUDIO_DRAIN_TIMEOUT_MS
	while _pending_playbacks() > 0:
		if Time.get_ticks_msec() >= deadline:
			push_error("AudioMgr: mixer did not retire %d playback(s) before shutdown." % _pending_playbacks())
			_quit_code = maxi(_quit_code, 1)
			break
		await get_tree().process_frame
	get_tree().quit(_quit_code)

## Scene-owned audition/cutscene players use this entry point too, so interrupted or replaced
## streams remain observable until the audio server releases their playback handles.
func play_stream(player: AudioStreamPlayer, from_position: float = 0.0) -> void:
	if _quit_requested or not is_instance_valid(player):
		return
	_prune_player_refs()
	var tracked: bool = false
	for ref: WeakRef in _player_refs:
		if ref.get_ref() == player:
			tracked = true
			break
	if not tracked:
		_player_refs.append(weakref(player))
	_pending_playbacks()
	player.play(from_position)
	if player.has_stream_playback():
		_playback_refs.append(weakref(player.get_stream_playback()))

func _pending_playbacks() -> int:
	for index: int in range(_playback_refs.size() - 1, -1, -1):
		if _playback_refs[index].get_ref() == null:
			_playback_refs.remove_at(index)
	return _playback_refs.size()

func _prune_player_refs() -> void:
	for index: int in range(_player_refs.size() - 1, -1, -1):
		if _player_refs[index].get_ref() == null:
			_player_refs.remove_at(index)

func _stop_all_players() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null
	for ref: WeakRef in _player_refs:
		var player: AudioStreamPlayer = ref.get_ref() as AudioStreamPlayer
		if player != null:
			player.stop()
			player.stream = null
	_stream_cache.clear()
	_current_track = &""

func _exit_tree() -> void:
	_stop_all_players()


# ---------------------------------------------------------------------------
# Startup
# ---------------------------------------------------------------------------

func _seed_defaults() -> void:
	for channel: StringName in CHANNELS:
		_volume[channel] = float(CHANNEL_DEFAULT[channel])
		_muted[channel] = false


## Creates the SFX voice pool and the two music players. All are PROCESS_MODE_ALWAYS children of
## this autoload, so they outlive every scene change and ignore pause.
func _build_players() -> void:
	for i: int in range(SFX_VOICES):
		var voice := AudioStreamPlayer.new()
		voice.bus = &"SFX"
		voice.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(voice)
		_sfx_voices.append(voice)

	for i: int in range(2):
		var player := AudioStreamPlayer.new()
		player.bus = &"Music"
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		player.volume_db = MUSIC_SILENT_DB
		add_child(player)
		_music_players.append(player)


# ---------------------------------------------------------------------------
# Sound effects
# ---------------------------------------------------------------------------

## Plays a registered sound effect once. Unknown ids warn (once, via the stream cache) and are
## otherwise ignored, so a typo at a call site never crashes a match.
##
## `pitch_variation` randomises the pitch by ±that fraction (0.08 → ±8%), which stops a sound that
## fires repeatedly — a splash chain, a row of card plays — from sounding machine-gunned. Pass 0.0
## for anything that must sound identical every time (UI chrome).
func play_sfx(sfx_id: StringName, pitch_variation: float = 0.0, owner: int = 0) -> void:
	if _quit_requested or sfx_id == &"":
		return
	var stream: AudioStream = _load_stream(sfx_id)
	if stream == null:
		return
	play_sfx_stream(sfx_id, stream, float((SOUNDS[sfx_id] as Dictionary).get("db", 0.0)), pitch_variation, owner)


## External development streams share the ordinary mixer, pool and repeat guard.
func play_sfx_stream(sfx_id: StringName, stream: AudioStream, trim_db: float = 0.0, pitch_variation: float = 0.0, owner: int = 0) -> void:
	if _quit_requested or stream == null or sfx_id == &"":
		return
	if _original_sfx_required() and not str(sfx_id).begins_with("elements_private/") and not str(sfx_id).begins_with("cc0_"):
		return
	# Collapse a burst of the same sound in the same instant into one play.
	var now_ms: int = Time.get_ticks_msec()
	var last_ms: int = int(_last_played_ms.get(sfx_id, -1000000))
	if not str(sfx_id).begins_with("elements_private/") and now_ms - last_ms < int(SFX_REPEAT_GUARD * 1000.0):
		return
	_last_played_ms[sfx_id] = now_ms

	var voice: AudioStreamPlayer
	if str(sfx_id).begins_with("elements_private/"):
		voice = AudioStreamPlayer.new()
		voice.bus = &"SFX"
		voice.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(voice)
		_private_sfx_voices.append(voice)
		voice.finished.connect(func() -> void:
			_private_sfx_voices.erase(voice)
			voice.queue_free(), CONNECT_ONE_SHOT)
	else:
		voice = _next_voice()
	voice.stream = stream
	voice.set_meta("sfx_owner", owner)
	voice.volume_db = clampf(trim_db, -80.0, 0.0)
	voice.pitch_scale = 1.0 if pitch_variation <= 0.0 else randf_range(
		maxf(0.01, 1.0 - pitch_variation), 1.0 + pitch_variation)
	play_stream(voice)
	sfx_started.emit(sfx_id, stream, voice)


func stop_sfx_owner(owner: int) -> void:
	if owner == 0:
		return
	for voice: AudioStreamPlayer in _sfx_voices:
		if int(voice.get_meta("sfx_owner", 0)) == owner:
			voice.stop()
	for voice: AudioStreamPlayer in _private_sfx_voices.duplicate():
		if is_instance_valid(voice) and int(voice.get_meta("sfx_owner", 0)) == owner:
			voice.stop()
			_private_sfx_voices.erase(voice)
			voice.queue_free()


## Only registered authored CC0 hits defer playback to visual arrival. Unknown IDs
## retain the element fallback instead of disappearing between the two presenters.
func hit_sound_uses_arrival(sound_id: StringName) -> bool:
	return str(sound_id).begins_with("cc0_") and sound_path(sound_id) != ""


## Shared authored-hit policy for live presenters and relayed visual arrivals.
func play_ability_hit(sound_id: StringName, element: int, pitch_variation: float = 0.0, owner: int = 0) -> void:
	if sound_id == &"__none__":
		return
	if sound_id != &"" and sound_path(sound_id) != "":
		play_sfx(sound_id, pitch_variation, owner)
	else:
		play_element_sfx(element, pitch_variation, owner)


## Plays the attack sound for an element (Constants.ElementType). Falls back to the physical hit
## for an element with no row in ELEMENT_SFX, warning once, so a newly added element is audible
## rather than silent.
func play_element_sfx(element: int, pitch_variation: float = 0.06, owner: int = 0) -> void:
	var sfx_id: StringName = ELEMENT_SFX.get(element, &"")
	if sfx_id == &"":
		if not _warned_elements.has(element):
			_warned_elements[element] = true
			push_warning("AudioMgr: no attack sound registered for element %d — using physical" % element)
		sfx_id = &"attack_physical"
	play_sfx(sfx_id, pitch_variation, owner)


## The next SFX voice to use: the first idle one from the round-robin cursor, else the one the
## cursor lands on (stealing the oldest-started voice rather than dropping the new sound).
func _next_voice() -> AudioStreamPlayer:
	for i: int in range(_sfx_voices.size()):
		var idx: int = (_voice_cursor + i) % _sfx_voices.size()
		if not _sfx_voices[idx].playing:
			_voice_cursor = (idx + 1) % _sfx_voices.size()
			return _sfx_voices[idx]
	var stolen: AudioStreamPlayer = _sfx_voices[_voice_cursor]
	_voice_cursor = (_voice_cursor + 1) % _sfx_voices.size()
	return stolen


# ---------------------------------------------------------------------------
# Music
# ---------------------------------------------------------------------------

## Crossfades to a registered music track. Re-requesting the track already playing is a no-op, so a
## screen can call this unconditionally in _ready() and menu music rides across screen changes
## without restarting from the top.
var music_paused := false

func set_music_paused(value: bool) -> void:
	if music_paused==value: return
	music_paused=value
	if _fade_tween != null and _fade_tween.is_valid():
		if value: _fade_tween.pause()
		else: _fade_tween.play()
	for player: AudioStreamPlayer in _music_players: player.stream_paused=value
	music_changed.emit(_current_track)

func music_artist(track_id: StringName) -> String:
	return str(_music_metadata.get(track_id, {}).get("artist", "Unknown artist"))

func music_album(track_id: StringName) -> String:
	return str(_music_metadata.get(track_id, {}).get("album", "Unknown album"))

func play_music(track_id: StringName, fade_in: float = 0.5) -> void:
	if _quit_requested: return
	if track_id == _current_track:
		set_music_paused(false)
		return
	set_music_paused(false)
	if not MUSIC.has(track_id):
		push_warning("AudioMgr: unknown music track '%s'" % track_id)
		return
	var stream: AudioStream = _load_music_stream(track_id)
	if stream == null:
		return

	_music_active = 1 - _music_active
	var incoming: AudioStreamPlayer = _music_players[_music_active]

	incoming.stream = stream
	incoming.volume_db = MUSIC_SILENT_DB
	play_stream(incoming)
	_current_track = track_id

	_start_fade(incoming, fade_in, music_gain_db(track_id))
	music_changed.emit(track_id)


## Fades the current track out and stops it. Safe to call when nothing is playing.
func stop_music(fade_out: float = 0.5) -> void:
	set_music_paused(false)
	if _current_track == &"":
		return
	_current_track = &""
	_start_fade(null, fade_out)
	music_changed.emit(&"")


## The id of the track currently playing, or &"" when music is stopped.
func current_music() -> StringName:
	return _current_track


## Adds a music track to the live registry. Namespaced ids let a mod register safely after startup;
## re-registering the same id refreshes its presentation metadata without restarting playback.
func register_music(track_id: StringName, path: String, title: String, group: String = "Music",
		locked: bool = true, gain_db: float = 0.0, artist: String = "Unknown artist", album: String = "Unknown album") -> void:
	if track_id == &"" or path.is_empty():
		push_warning("AudioMgr: cannot register music without an id and path")
		return
	MUSIC[track_id] = path
	_music_metadata[track_id] = {"title": title, "group": group, "locked": locked,
		"gain_db": clampf(gain_db, MUSIC_SILENT_DB, 24.0), "artist": artist, "album": album}
	_stream_cache.erase(StringName("music/" + str(track_id)))


## Records the first encounter for the active profile. Saving precedes the notification so closing
## during its animation cannot make the same discovery replay next launch.
func unlock_music(track_id: StringName) -> bool:
	if not MUSIC.has(track_id) or is_music_unlocked(track_id):
		return false
	_unlocked_music[track_id] = true
	if ProfileMgr.has_profile():
		var path := str(ProfileMgr.get_profile_path(MUSIC_UNLOCKS_FILE))
		var result := ProfileJSON.write(path, {"version": 1, "unlocked": _unlocked_music.keys()})
		if result != OK:
			_unlocked_music.erase(track_id)
			push_warning("AudioMgr: could not save music unlock '%s': %s" % [track_id, error_string(result)])
			return false
	music_unlocked.emit(track_id, music_title(track_id))
	return true


func is_music_unlocked(track_id: StringName) -> bool:
	if not MUSIC.has(track_id):
		return false
	var metadata: Dictionary = _music_metadata.get(track_id, {})
	return not bool(metadata.get("locked", false)) or _unlocked_music.has(track_id)


func music_title(track_id: StringName) -> String:
	return str((_music_metadata.get(track_id, {}) as Dictionary).get("title", String(track_id).capitalize()))


func music_group(track_id: StringName) -> String:
	return str((_music_metadata.get(track_id, {}) as Dictionary).get("group", "Music"))


## Per-master loudness correction applied before the player's Music bus volume.
func music_gain_db(track_id: StringName) -> float:
	return float((_music_metadata.get(track_id, {}) as Dictionary).get("gain_db", 0.0))


func _load_music_unlocks() -> void:
	_unlocked_music.clear()
	if not ProfileMgr.has_profile():
		return
	var loaded := ProfileJSON.read(str(ProfileMgr.get_profile_path(MUSIC_UNLOCKS_FILE)), {"version": 1, "unlocked": []})
	if loaded.error != OK:
		push_warning("AudioMgr: could not read music unlocks; preserving the profile file")
		return
	var values: Variant = loaded.data.get("unlocked", [])
	if not values is Array:
		return
	for value: Variant in values:
		if value is String:
			_unlocked_music[StringName(value)] = true


## Replacing a fade cancels its callbacks. Fade every non-incoming music voice, including the
## previous outgoing voice, so stopping during a crossfade cannot leave a background track alive.
func _start_fade(incoming: AudioStreamPlayer, duration: float, target_db: float = 0.0) -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null
	duration = maxf(duration, 0.0)
	var outgoing: Array[AudioStreamPlayer] = []
	for player: AudioStreamPlayer in _music_players:
		if player != incoming:
			outgoing.append(player)
	if duration <= 0.0:
		for player: AudioStreamPlayer in outgoing:
			_release_music_voice(player)
		if incoming != null:
			incoming.volume_db = target_db
		return

	_fade_tween = create_tween().set_parallel(true)
	if incoming != null:
		_fade_tween.tween_property(incoming, "volume_db", target_db, duration).from(MUSIC_SILENT_DB)
	for player: AudioStreamPlayer in outgoing:
		if player.playing:
			_fade_tween.tween_property(player, "volume_db", MUSIC_SILENT_DB, duration)
	# A single chained step releases every outgoing stream only after the parallel fades settle.
	_fade_tween.chain().tween_callback(_release_music_voices.bind(outgoing))

func _release_music_voices(players: Array[AudioStreamPlayer]) -> void:
	for player: AudioStreamPlayer in players:
		_release_music_voice(player)

func _release_music_voice(player: AudioStreamPlayer) -> void:
	player.stop()
	player.stream = null
	player.volume_db = MUSIC_SILENT_DB


# ---------------------------------------------------------------------------
# Stream loading
# ---------------------------------------------------------------------------

## Loads (and caches) a registered SFX stream. A missing file or unknown id caches null, so the
## warning fires once rather than on every play attempt.
func _load_stream(sfx_id: StringName) -> AudioStream:
	if _stream_cache.has(sfx_id):
		return _stream_cache[sfx_id]
	if not SOUNDS.has(sfx_id):
		push_warning("AudioMgr: unknown sound id '%s'" % sfx_id)
		_stream_cache[sfx_id] = null
		return null
	var path: String = str((SOUNDS[sfx_id] as Dictionary)["path"])
	var stream: AudioStream = _load_audio(path)
	_stream_cache[sfx_id] = stream
	return stream


## Loads (and caches) a music stream, forcing looping on. Both shipped tracks are seam-free loop
## masters; setting `loop` here rather than in the .import file means a reimport (which rewrites
## import options from defaults) can never silently break the loop.
func _load_music_stream(track_id: StringName) -> AudioStream:
	var cache_key: StringName = StringName("music/" + str(track_id))
	if _stream_cache.has(cache_key):
		return _stream_cache[cache_key]
	var stream: AudioStream = _load_audio(str(MUSIC[track_id]))
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	_stream_cache[cache_key] = stream
	return stream


func _load_audio(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		push_warning("AudioMgr: missing audio file '%s'" % path)
		return null
	var res: Resource = load(path)
	if not (res is AudioStream):
		push_warning("AudioMgr: '%s' is not an AudioStream" % path)
		return null
	return res as AudioStream


# ---------------------------------------------------------------------------
# Registry — read
#
# The registry is the game's catalogue of audio, so anything that wants to LIST what exists (the
# Jukebox, tools/verify_audio.gd) reads it through here rather than scanning assets/audio/. A file
# on disk that no id points at is unreachable by the game and does not belong in a browser that
# claims to show what the game can play.
# ---------------------------------------------------------------------------

## Every registered sound-effect id, in registry order (UI chrome, then elements, then match beats).
func sound_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: Variant in SOUNDS:
		ids.append(id as StringName)
	return ids


## Every registered music track id, in registry order.
func music_ids(unlocked_only: bool = false) -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: Variant in MUSIC:
		var track_id := id as StringName
		if not unlocked_only or is_music_unlocked(track_id):
			ids.append(track_id)
	return ids


## The res:// path behind a sound id, or "" if the id is not registered.
func sound_path(sfx_id: StringName) -> String:
	if not SOUNDS.has(sfx_id):
		return ""
	return str((SOUNDS[sfx_id] as Dictionary)["path"])


## The res:// path behind a music id, or "" if the id is not registered.
func music_path(track_id: StringName) -> String:
	return str(MUSIC.get(track_id, ""))


## The per-sound trim (dB) applied on top of the channel volume, so a caller playing a sound through
## its own AudioStreamPlayer (the Jukebox does) reproduces the same balance play_sfx() would.
func sound_db(sfx_id: StringName) -> float:
	if not SOUNDS.has(sfx_id):
		return 0.0
	return float((SOUNDS[sfx_id] as Dictionary).get("db", 0.0))


## The loaded stream behind a sound id (null if unregistered or missing), from the shared session
## cache — so a browser that previews every sound doesn't load a second copy of each one.
func get_sound_stream(sfx_id: StringName) -> AudioStream:
	return _load_stream(sfx_id)


## The loaded stream behind a music id, with looping already forced on (see _load_music_stream).
## Null for an unregistered id.
func get_music_stream(track_id: StringName) -> AudioStream:
	if not MUSIC.has(track_id):
		return null
	return _load_music_stream(track_id)


# ---------------------------------------------------------------------------
# Mix — read
# ---------------------------------------------------------------------------

## Current linear volume (0..1) for a channel. 0.0 for an unknown channel.
func get_volume(channel: StringName) -> float:
	return float(_volume.get(channel, 0.0))

## Whether a channel is muted.
func is_muted(channel: StringName) -> bool:
	return bool(_muted.get(channel, false))

## The channel's volume rendered for a settings row ("Muted" wins over the percentage, because a
## muted channel at 80% is silent and the UI must not claim otherwise).
func volume_display(channel: StringName) -> String:
	if is_muted(channel):
		return "Muted"
	return "%d%%" % roundi(get_volume(channel) * 100.0)

## Human label for a channel's settings row.
func channel_label(channel: StringName) -> String:
	return str(CHANNEL_LABEL.get(channel, str(channel)))


# ---------------------------------------------------------------------------
# Mix — write
# ---------------------------------------------------------------------------

## Sets a channel's linear volume (clamped to 0..1), applies it to the bus, persists and signals.
## A no-op when the value doesn't actually change, so dragging a slider across one step doesn't
## write the settings file on every mouse-move frame.
func set_volume(channel: StringName, linear: float) -> void:
	if not _volume.has(channel):
		return
	linear = clampf(linear, 0.0, 1.0)
	if is_equal_approx(float(_volume[channel]), linear):
		return
	_volume[channel] = linear
	_apply_channel(channel)
	_queue_save()
	mix_changed.emit(channel)


## Mutes/unmutes a channel. Volume is preserved across a mute, so unmuting restores the level the
## player had set rather than snapping to a default.
func set_muted(channel: StringName, muted: bool) -> void:
	if not _muted.has(channel):
		return
	if bool(_muted[channel]) == muted:
		return
	_muted[channel] = muted
	_apply_channel(channel)
	_queue_save()
	mix_changed.emit(channel)


## Flips a channel's mute flag.
func toggle_muted(channel: StringName) -> void:
	set_muted(channel, not is_muted(channel))


## Restores every channel to its shipped volume, unmuted. Persists, then signals once per channel
## so any open panel repaints all three rows.
func reset_mix() -> void:
	_seed_defaults()
	_apply_all_channels()
	_save_settings()
	for channel: StringName in CHANNELS:
		mix_changed.emit(channel)


## Legacy shorthands kept from the stub's API so existing call sites keep compiling.
func set_sfx_volume(linear: float) -> void:
	set_volume(&"sfx", linear)

func set_music_volume(linear: float) -> void:
	set_volume(&"music", linear)


# ---------------------------------------------------------------------------
# Mix — bus application
# ---------------------------------------------------------------------------

func _apply_all_channels() -> void:
	for channel: StringName in CHANNELS:
		_apply_channel(channel)


## Pushes one channel's state onto its bus. A channel at (or effectively at) zero is muted rather
## than driven to -inf dB.
func _apply_channel(channel: StringName) -> void:
	var bus_idx: int = AudioServer.get_bus_index(str(CHANNEL_BUS[channel]))
	if bus_idx < 0:
		push_warning("AudioMgr: audio bus '%s' not found — is shared/data/audio_bus_layout.tres registered?"
			% CHANNEL_BUS[channel])
		return
	var linear: float = get_volume(channel)
	var silent: bool = is_muted(channel) or linear <= SILENCE_EPSILON
	AudioServer.set_bus_mute(bus_idx, silent)
	AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(linear, SILENCE_EPSILON)))


# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

## Overlays the saved mix on top of the defaults. Unknown channels and malformed values are ignored
## so a hand-edited or truncated file can't stop the game booting silently-broken.
func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var file: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if file == null:
		push_warning("AudioMgr: cannot read '%s'" % SETTINGS_PATH)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed as Dictionary

	var volumes: Variant = data.get("volume")
	if volumes is Dictionary:
		for key: Variant in (volumes as Dictionary):
			var channel: StringName = StringName(str(key))
			if _volume.has(channel):
				_volume[channel] = clampf(float((volumes as Dictionary)[key]), 0.0, 1.0)

	var mutes: Variant = data.get("muted")
	if mutes is Dictionary:
		for key: Variant in (mutes as Dictionary):
			var channel: StringName = StringName(str(key))
			if _muted.has(channel):
				_muted[channel] = bool((mutes as Dictionary)[key])


## Debounce window for the settings write, in seconds. A volume slider emits value_changed on every
## mouse-move frame; without this, one drag across the bar would rewrite the settings file ~60 times
## a second. The live mix is applied immediately either way — only the disk write waits.
const SAVE_DEBOUNCE: float = 0.4


## Schedules a settings write SAVE_DEBOUNCE seconds out, collapsing a burst of changes into one.
## The timer is created with process_always so it still fires while the tree is paused — the audio
## settings are edited from pause menus, which is exactly when the tree is paused.
func _queue_save() -> void:
	if _save_queued:
		return
	_save_queued = true
	var timer: SceneTreeTimer = get_tree().create_timer(SAVE_DEBOUNCE, true, false, true)
	timer.timeout.connect(_flush_save)


func _flush_save() -> void:
	_save_queued = false
	_save_settings()


## Writes the whole mix in one small file, fully rewritten each time, so the on-disk copy is always
## the complete current state.
func _save_settings() -> void:
	DirAccess.make_dir_recursive_absolute(SETTINGS_PATH.get_base_dir())
	var file: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("AudioMgr: cannot write '%s'" % SETTINGS_PATH)
		return
	var volumes: Dictionary = {}
	var mutes: Dictionary = {}
	for channel: StringName in CHANNELS:
		volumes[str(channel)] = get_volume(channel)
		mutes[str(channel)] = is_muted(channel)
	file.store_string(JSON.stringify({"volume": volumes, "muted": mutes}, "\t"))
	file.close()


# ---------------------------------------------------------------------------
# Global button click hook
# ---------------------------------------------------------------------------

## Every Button in the game clicks, wired here rather than at each of the several hundred places
## one is constructed. SceneTree.node_added fires for every node ever added, so the type check is
## kept as the first thing this does.
##
## The sound is chosen from the button's kind: a checkbox/check-button gets the toggle tick, a
## Back/Close/Cancel-style button gets the softer back click, everything else the default click.
## Set the NO_CLICK_META meta on a button to opt out.
func _on_node_added(node: Node) -> void:
	if not (node is BaseButton):
		return
	_hook_button(node as BaseButton)


## Wires up buttons that already exist when this autoload readies. Autoloads are added to the tree
## before the main scene, so in practice this only ever walks a near-empty tree — but the manager
## must not depend on that ordering to work.
func _hook_existing_buttons(root: Node) -> void:
	if root is BaseButton:
		_hook_button(root as BaseButton)
	for child: Node in root.get_children():
		_hook_existing_buttons(child)


func _hook_button(button: BaseButton) -> void:
	if button.has_meta(NO_CLICK_META) and bool(button.get_meta(NO_CLICK_META)):
		return
	# _hook_existing_buttons and node_added can both reach the same button, and re-parenting a
	# control re-fires node_added — so hooking has to be idempotent. The marker meta is what makes
	# it so: the connected callable is `_on_button_pressed.bind(button)`, and is_connected() would
	# have to be handed an identically-bound callable to answer correctly, which is easy to get
	# subtly wrong. A flag on the button is unambiguous.
	if button.has_meta(HOOKED_META):
		return
	button.set_meta(HOOKED_META, true)
	button.pressed.connect(_on_button_pressed.bind(button))


## Configure the existing single hook; custom handlers receive the resolved sound identity.
func configure_button_click(button: BaseButton, enabled: bool = true, sound: StringName = &"", handler: Callable = Callable()) -> void:
	button.set_meta(NO_CLICK_META, not enabled)
	button.set_meta(CLICK_SOUND_META, sound)
	button.set_meta(CLICK_HANDLER_META, handler)
	_hook_button(button)

func _on_button_pressed(button: BaseButton) -> void:
	if not is_instance_valid(button) or button.disabled or bool(button.get_meta(NO_CLICK_META, false)):
		return
	var sound := _click_sound_for(button)
	var handler: Variant = button.get_meta(CLICK_HANDLER_META, Callable())
	if handler is Callable and handler.is_valid(): handler.call(sound)
	else: play_sfx(sound)


func _click_sound_for(button: BaseButton) -> StringName:
	var override: Variant=button.get_meta(CLICK_SOUND_META, &"")
	if (override is String or override is StringName) and not str(override).is_empty(): return StringName(override)
	if button is CheckBox or button is CheckButton:
		return &"ui_toggle"
	var text: String = ""
	if button is Button:
		text = (button as Button).text.strip_edges().to_lower()
	for word: String in BACK_BUTTON_WORDS:
		if text.begins_with(word):
			return &"ui_back"
	return &"ui_click"
