## CutsceneBeat — one step of a 2D cutscene, advanced by the Next button or the auto-timer.
##
## A beat can change the background, show a dialogue line, or both. Leaving the background empty
## keeps the previous beat's background (so a run of beats can talk over one image); leaving the
## dialogue empty hides the dialogue box (so a beat can be a pure image change). This is what lets
## one flat list express "next line of text" and "next background" as the same Next press.
class_name CutsceneBeat
extends Resource

## How a background image fills the 16:9 frame.
enum BackgroundFill { COVER, CONTAIN }

@export_group("Background")
## New background for this beat. Empty = keep whatever the previous beat showed.
@export var background: Texture2D = null
@export var background_fill: BackgroundFill = BackgroundFill.COVER

@export_group("Dialogue")
## Optional line for this beat. Null / empty hides the dialogue box for this beat.
@export var dialogue: DialogueLine = null

@export_group("Timing")
## In TIMER advance mode, how long this beat holds (seconds) after its text finishes revealing.
## <= 0 falls back to the cutscene's default_beat_seconds.
@export var hold_seconds: float = 0.0
