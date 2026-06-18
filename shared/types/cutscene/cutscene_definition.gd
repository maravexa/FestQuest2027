## CutsceneDefinition — a complete, playable cutscene authored as a .tres.
##
## Two kinds exist. 2D cutscenes (the implemented path) are a slideshow of background images layered
## with the reusable DialogueBox, advanced manually (Next) or on a timer, and bracketed by a chosen
## intro/outro transition. 3D cutscenes are STUBBED for now (CutscenePlayer shows a placeholder) —
## the schema reserves the type so authored 3D scenes can be added later without a data migration.
##
## Played by CutscenePlayer (shared/ui/cutscene/cutscene_player.gd); authored by CutsceneEditor
## (shared/ui/cutscene/cutscene_editor.gd); listed/loaded by CutsceneLibrary (shared/util).
## Instances live in res://shared/data/cutscenes/<cutscene_id>.tres so they're shared across the
## main game and every mini-game.
class_name CutsceneDefinition
extends Resource

enum CutsceneType { TWO_D, THREE_D }
## How the player advances between beats.
enum AdvanceMode { MANUAL, TIMER }

@export_group("Identity")
@export var cutscene_id: StringName = &""
@export var title: String = ""
@export var cutscene_type: CutsceneType = CutsceneType.TWO_D

@export_group("Playback")
@export var advance_mode: AdvanceMode = AdvanceMode.MANUAL
## TIMER mode: seconds each beat holds (after its text reveals) before auto-advancing. A beat can
## override this with its own hold_seconds.
@export var default_beat_seconds: float = 4.0
## Whether the player offers a Skip control to jump straight to the outro.
@export var allow_skip: bool = true

@export_group("Transitions")
## Intro plays when the cutscene starts (reveals the first beat). The string order MUST match
## SceneTransition.Kind: None, Fade, Wipe, Dissolve, Pixelate. Stored as an int (no UI-class coupling).
@export_enum("None", "Fade", "Wipe", "Dissolve", "Pixelate") var intro_transition: int = 1
## Outro plays when the cutscene ends (covers the screen before the caller loads the next scene).
@export_enum("None", "Fade", "Wipe", "Dissolve", "Pixelate") var outro_transition: int = 1
@export_range(0.05, 5.0, 0.05) var transition_seconds: float = 0.6
## The colour the cover transitions fade to / from.
@export var transition_color: Color = Color(0.0, 0.0, 0.0, 1.0)

@export_group("Content")
@export var beats: Array[CutsceneBeat] = []

@export_group("Audio")
## Optional looping bed played for the whole cutscene.
@export var music: AudioStream = null


## Convenience for the player/editor: total beats, guarding the null/empty case.
func beat_count() -> int:
	return beats.size()
