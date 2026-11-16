@tool
extends EditorExportPlugin

## LowresArtExportPlugin — ships the same art at a smaller size and a softer quality, for builds
## that have to travel over a network before they can start.
##
## THE PROBLEM. 92% of the Icons TCG pack is art: 15.1 MiB of S25 card art and 11.0 MiB of S25
## concept art, imported at their authored 768 px with `lossy_quality = 0.9`. That is the right
## trade for a download-once desktop binary. It is the wrong trade for the web build, where the
## whole pack is a blocking first-load — and it is over the line entirely for the intended host:
## Cloudflare Pages (and Workers static assets) refuse any single file larger than 25 MiB, so a
## 39 MiB `index.pck` cannot be deployed there at all.
##
## THE FIX. During an export that carries the `lowres_art` custom feature, hand Godot a re-encoded
## copy of every texture under a configured art root: downscaled to a maximum width and re-encoded
## as a lossy PortableCompressedTexture2D. Nothing on disk changes, no second art tree exists, and
## the `assets/card_art/<season>/<id>.png` convention that CardDatabase, ConceptArtLibrary, the
## export manifests and mod art all resolve against is untouched — the substitution happens inside
## the pack, behind the same path.
##
## SCOPE. The web profile remains 448px/q0.75. The explicit mobile_art profile uses
## native-resolution 768px/q0.85 card art only; transparent concept art and UI remain unchanged.
## Unflagged desktop and Android products keep their existing imports. Source images never change.
##
## WHAT IS DELIBERATELY NOT TOUCHED. UI icons and achievement badges. They are imported LOSSLESS on
## purpose (crisp edges on flat-shaded artwork), the whole set is under 1 MiB, and re-encoding them
## lossy would be visible immediately while saving nothing worth having.
##
## MEASURED (S25 micro build, 201 card + 92 concept images):
##
##   card art     768 px q0.90  15.1 MiB  ->  448 px q0.75   3.4 MiB
##   concept art  768 px q0.90  11.0 MiB  ->  448 px q0.75   2.6 MiB
##
## which is most of what takes the web pack from 39.2 MiB to under 18. See docs/systems/build/web.md.

## The custom feature tag that turns this on. Declared by the web preset; mirrors the idiom used by
## `tcg_only` / `icons_mini` / `season_sXX`. Duplicated as a literal here rather than read from
## BuildProfile because an export plugin runs in the editor with no access to game autoloads.
const LOWRES_ART_FEATURE: String = "lowres_art"
## Explicit Android Mini3D opt-in. Keep the native art resolution for 3x framing.
const MOBILE_ART_FEATURE: String = "mobile_art"
const MOBILE_ART_RULES: Dictionary = {
	"res://assets/card_art/": {"max_width": 768, "quality": 0.85},
}

## Per-art-root rules: res:// path prefix -> { max_width, quality }.
##
## `max_width` is an UPPER BOUND, applied preserving aspect — an image already narrower than it is
## left at its authored size rather than upscaled. `quality` is the WebP lossy quality, on the same
## 0..1 scale as an import's compress/lossy_quality.
##
## WHY 448 px AND NOT 512. The first shipped setting was 512 px q0.80, chosen to land near 1:1
## against the ~500 px card detail preview. It was dropped a step because of what
## `tools/card_cost.py` projects: at 512/q0.80 a complete Season 26 (251 cards + 251 images) puts
## index.pck at 25.82 MiB, which is OVER Cloudflare's hard 25 MiB per-file ceiling — the web build
## would simply stop being deployable partway through the season. At 448/q0.75 the same season lands
## at 23.90 MiB with 1.10 MiB to spare, and the room for future cards goes from 218 to 314.
##
## The cost is that a card's detail preview is now sampled slightly below its display size rather
## than at it. On the board, in hand, in the deck builder and on the bounty posters — every other
## place card art appears — 448 px is still above 1:1.
const ART_RULES: Dictionary = {
	"res://assets/card_art/": {"max_width": 448, "quality": 0.75},
	"res://assets/concept_art/": {"max_width": 448, "quality": 0.75},
}

## Bumped whenever the rules above (or the encoding below) change what this emits. Godot keys its
## per-resource export cache on _get_customization_configuration_hash(), so without this a rules
## change would be served copies made by the previous version of the plugin.
const CUSTOMIZATION_VERSION: int = 3

## True for the duration of an export that carries LOWRES_ART_FEATURE.
var _active: bool = false
var _profile: String = ""
var _rules: Dictionary = {}

## Counters for the completion heartbeat: images re-encoded, and bytes before / after.
var _converted: int = 0
var _bytes_in: int = 0
var _bytes_out: int = 0


func _get_name() -> String:
	return "LowresArtExporter"


## Whether this export wants resource customization at all. Returning false (every non-web preset)
## means Godot skips _customize_resource entirely, so the desktop builds pay nothing.
func _begin_customize_resources(_platform: EditorExportPlatform, features: PackedStringArray) -> bool:
	_profile = "mobile" if features.has(MOBILE_ART_FEATURE) else ("web" if features.has(LOWRES_ART_FEATURE) else "")
	_rules = MOBILE_ART_RULES if _profile == "mobile" else (ART_RULES if _profile == "web" else {})
	_active = not _rules.is_empty()
	_converted = 0
	_bytes_in = 0
	_bytes_out = 0
	if _active:
		var rules: PackedStringArray = PackedStringArray()
		for root: String in _rules:
			var rule: Dictionary = _rules[root]
			rules.append("%s -> %dpx q%.2f" % [root.trim_prefix("res://"), rule["max_width"], rule["quality"]])
		print("[LowresArt] %s profile — re-encoding art: %s" % [_profile, ", ".join(rules)])
	return _active


## Cache key for customized resources. It must differ between the full-quality and low-resolution
## forms, or a desktop export could be served copies cached from a web export (or the reverse) —
## the two produce different bytes for the same source path.
func _get_customization_configuration_hash() -> int:
	return hash([_get_name(), CUSTOMIZATION_VERSION, _profile, _rules])


## Called for each resource being exported — including imported textures, which arrive here as the
## CompressedTexture2D their .png imported to, keyed by the SOURCE path. Returns a replacement, or
## null to leave the original untouched (the answer for everything outside ART_RULES).
func _customize_resource(resource: Resource, path: String) -> Resource:
	if not _active:
		return null
	if not (resource is Texture2D):
		return null
	var rule: Dictionary = _rule_for(path)
	if rule.is_empty():
		return null

	var texture: Texture2D = resource as Texture2D
	var image: Image = texture.get_image()
	if image == null or image.is_empty():
		push_warning("[LowresArt] %s has no readable image; shipping it unchanged" % path)
		return null

	# Work on a copy: the Image handed back by a loaded texture belongs to the editor's own
	# instance, and resizing it in place would mutate what the editor is displaying.
	var out: Image = image.duplicate() as Image
	if out.is_compressed():
		# A VRAM-compressed source has to be decompressed before it can be resized or re-encoded.
		# The micro-build art is not (compress/mode = Lossy), so this is a guard, not the path.
		if out.decompress() != OK:
			push_warning("[LowresArt] could not decompress %s; shipping it unchanged" % path)
			return null
	# Mobile opaque cards stay RGB8: smaller encoded bytes must not silently
	# increase their uploaded texture format from three channels to four.
	out.convert(Image.FORMAT_RGB8 if _profile == "mobile" and image.get_format() == Image.FORMAT_RGB8 else Image.FORMAT_RGBA8)
	out.clear_mipmaps()

	var max_width: int = int(rule["max_width"])
	if out.get_width() > max_width:
		var height: int = maxi(1, int(round(float(out.get_height()) * float(max_width) / float(out.get_width()))))
		out.resize(max_width, height, Image.INTERPOLATE_LANCZOS)

	var replacement: PortableCompressedTexture2D = PortableCompressedTexture2D.new()
	# keep_compressed_buffer = false: the compressed bytes are freed once the texture is uploaded,
	# so the runtime cost matches an ordinary imported texture instead of holding both forms.
	replacement.keep_compressed_buffer = false
	replacement.create_from_image(out, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSY,
		false, float(rule["quality"]))

	_converted += 1
	# Summary numbers only: the source re-encoded at its own import quality, against what this
	# plugin actually emitted. Neither figure feeds the export, so a wrong one cannot break a build.
	_bytes_in += image.save_webp_to_buffer(true, 0.9).size()
	_bytes_out += out.save_webp_to_buffer(true, float(rule["quality"])).size()
	return replacement


## The ART_RULES entry governing [path], or an empty Dictionary when the path is outside every
## configured art root.
func _rule_for(path: String) -> Dictionary:
	for root: String in _rules:
		if path.begins_with(root):
			return _rules[root]
	return {}


## A count of 0 here does NOT mean the re-encode failed. Godot caches customized resources under
## .godot/exported/<configuration-hash>/, so a repeat export with nothing changed reuses last run's
## copies and never calls _customize_resource. The signal that this is ACTIVE is the
## _begin_customize_resources line above, which prints on every lowres_art export.
func _end_customize_resources() -> void:
	if _active:
		print("[LowresArt] Re-encoded %d images, ~%.2f MiB -> ~%.2f MiB (0 = served from the export cache)"
			% [_converted, _bytes_in / 1048576.0, _bytes_out / 1048576.0])
	_active = false
