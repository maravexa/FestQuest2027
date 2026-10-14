## AssetEntry — one row in the AssetCatalog: a single fetchable asset (a picture, a 3D model, a card,
## or an authored .tres) decorated with the context the editors filter on (which layer / mod it came
## from) plus a LAZY, thread-safe way to produce its thumbnail.
##
## A plain RefCounted (no scene-tree ties), so a whole catalog of these is cheap to build in bulk and an
## entry can be safely captured by a JobSystem `produce` closure. The catalog fills the data fields; the
## picker widget asks for `thumbnail_produce()` (the heavy, maybe-off-thread part) and feeds the result
## back through `texture_from_result()` (cheap, MAIN thread) — both via the shared LazyLoader. See
## AssetCatalog for how rows are built and AssetPickerGrid for how they are consumed.
class_name AssetEntry
extends RefCounted

## res:// (or user://) load path of the asset. "" for entries backed by an in-memory texture or a card id.
var path: String = ""
## Display name (file stem, or card_name for CARD entries).
var name: String = ""
## Bucket for the category filter (folder-inside-assets for files; season/"mod" for cards).
var category: String = ""
## AssetCatalog.AssetType enum value.
var asset_type: int = 0
## AssetCatalog.Source enum value — the layer/context this asset belongs to.
var source: int = 0
## Owning mod id, or "" for built-in assets.
var mod_id: String = ""
## For CARD entries: the card id, resolved to a texture through CardDatabase on the main thread.
var card_id: StringName = &""
## For CHARACTER entries: the CharacterDef id a card maps to via `model_character_id` (resolved from the
## .tres so it survives an id that differs from the file stem). Its thumbnail is rendered by BUILDING the
## character through UnitModelFactory's avatar seam (see AssetPickerGrid), never decoded from a file.
var character_id: StringName = &""
## In-memory texture (runtime mod art that has no scannable source path). Wins over `path`/`card_id`.
var runtime_texture: Texture2D = null


## The LAZY, maybe-off-thread half of thumbnail loading. Returns a PURE Callable (captures only locals,
## never the scene tree) so it is safe on a JobSystem STREAMING worker. What it returns is intentionally
## "plain data" the main-thread `texture_from_result()` turns into a Texture2D:
##   • runtime_texture  → returns the Texture2D directly (nothing to decode).
##   • CARD             → returns the card_id (StringName); the texture is resolved on the main thread
##                        via CardDatabase (which touches the RenderingServer and must not run threaded).
##   • file, in editor  → decodes the source image off-thread into an Image (the parallel fast path).
##   • file, in export  → returns the path; imported textures ship as .ctex so Image.load() would fail —
##                        load() on the main thread follows the import remap instead.
func thumbnail_produce() -> Callable:
	if runtime_texture != null:
		var tex: Texture2D = runtime_texture
		return func() -> Variant: return tex
	if card_id != &"":
		var cid: StringName = card_id
		return func() -> Variant: return cid
	var p: String = path
	if p.is_empty() or p.get_extension().to_lower() not in ["png", "jpg", "jpeg", "webp", "svg", "bmp"]:
		return func() -> Variant: return null
	if OS.has_feature("editor") or not p.begins_with("res://"):
		return func() -> Variant:
			var img := Image.new()
			if img.load(p) != OK:
				return null
			var longest := maxi(img.get_width(), img.get_height())
			if longest > 256:
				var scale := 256.0 / longest
				img.resize(maxi(1, int(img.get_width() * scale)), maxi(1, int(img.get_height() * scale)), Image.INTERPOLATE_BILINEAR)
			return img
	return func() -> Variant: return p


## The cheap MAIN-thread half: turn whatever `thumbnail_produce()` yielded into a Texture2D. Tolerant of
## a null/failed produce (returns null → caller shows a fallback). Safe to call on the main thread only
## (StringName → CardDatabase and String → load() both touch the RenderingServer).
func texture_from_result(result: Variant) -> Texture2D:
	if result is Texture2D:
		return result as Texture2D
	if result is Image:
		return ImageTexture.create_from_image(result as Image)
	if result is StringName and result != &"":
		return CardDatabase.get_card_texture(result as StringName)
	if result is String and result != "":
		return load(result as String) as Texture2D
	return null
