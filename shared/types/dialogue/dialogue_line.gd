## DialogueLine — one spoken/narrated line for the reusable DialogueBox component.
##
## Deliberately decoupled from cutscenes: a DialogueLine is the unit the shared DialogueBox
## (shared/ui/dialogue/dialogue_box.gd) renders, so the same data drives a cutscene beat, an
## NPC barker, a tutorial pop-up, etc. The text is BBCode (rich text); the portrait can be a 2D
## texture OR a 3D object rendered in a small viewport (see DialoguePortrait3D).
class_name DialogueLine
extends Resource

## Where the portrait art comes from. NONE hides the portrait frame entirely.
enum PortraitKind { NONE, TEXTURE_2D, MODEL_3D }
## Which side of the box the portrait sits on.
enum PortraitSide { LEFT, RIGHT }

@export_group("Speaker")
## Name shown above the text. Empty = no name row (pure narration).
@export var speaker_name: String = ""
## Tint for the speaker-name label.
@export var speaker_color: Color = Color(1.0, 0.85, 0.4, 1.0)

@export_group("Text")
## The dialogue body. BBCode is enabled, so [b]…[/b], [color=…]…[/color], [i], etc. all work.
@export_multiline var text: String = ""

@export_group("Portrait")
@export var portrait_kind: PortraitKind = PortraitKind.NONE
## Used when portrait_kind == TEXTURE_2D.
@export var portrait_texture: Texture2D = null
## res:// path to a .glb / .gltf / .tscn, used when portrait_kind == MODEL_3D. Stored as a path
## (not a PackedScene ref) so the 3D portrait stays loosely coupled and loads on demand.
@export var portrait_model_path: String = ""
@export var portrait_side: PortraitSide = PortraitSide.LEFT

@export_group("Reveal")
## Typewriter speed in characters/second. 0 (or less) shows the whole line instantly.
@export var chars_per_second: float = 45.0


## True when this line has nothing to show (no text and no portrait), so a host can skip it.
func is_empty() -> bool:
	return text.strip_edges() == "" and portrait_kind == PortraitKind.NONE and speaker_name == ""
