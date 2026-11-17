## AchievementPopup — the in-game "unlocked!" notification, shared across every Icons & Minions
## screen. Mounted once (as a CanvasLayer) at the Icons TCG root so it floats above whatever screen
## is showing — the main menu, the Campaign board, a card battle, the deck builder / shop, or the
## Player Profile — and listens for three kinds of unlock:
##   • Achievements   — AchievementMgr.achievement_unlocked → the placeholder-icon title/description row.
##   • Profile banners — ProfileMgr.banner_unlocked → a "New Banner Unlocked" row over the banner's
##                        name, with a square swatch of the banner's colour as the picture.
##   • Profile pictures — CardCollectionMgr.card_first_acquired → a "New Profile Picture Unlocked" row
##                        over the card's name, with the card's authored focus-point square crop as
##                        the picture (every freshly owned card unlocks it as a selectable picture).
##   • Shop cards      — StatsMgr.shop_cards_unlocked → a title/description row announcing the count
##                        of cards a newly-unlocked Campaign bounty rarity opened for purchase.
##   • Music            — AudioMgr.music_unlocked → a discovery row with a music-note icon.
##
## On an unlock it slides a single row up from the bottom bar, holds it for a few seconds, then
## fades it away. The row spans the centre 50% of the screen — narrower than the full-width rows on
## the Achievements tab. Multiple unlocks queue and show one at a time.
class_name AchievementPopup
extends CanvasLayer

## Render above the regular (layer 0) screen content so the popup is never occluded by the
## board, hand, or any in-screen overlay.
const POPUP_LAYER: int = 100

## How long the row holds fully visible before it fades away.
const HOLD_TIME: float = 3.0

## Side length (px) of the generated square colour swatch used as a banner unlock's picture, and
## the width of its lighter border ring.
const SWATCH_SIZE: int = 72
const SWATCH_BORDER: int = 4
## Slide-in (up from the bottom) duration.
const SLIDE_TIME: float = 0.4
## Fade-out duration after the hold.
const FADE_TIME: float = 0.6
## Gap between the row and the bottom edge of the screen, clearing the bottom bar.
const BOTTOM_MARGIN: float = 28.0

## Pending unlocks not yet shown — entry dictionaries (see _build_row for the per-kind shape),
## shown oldest-first.
var _queue: Array[Dictionary] = []
## True while a row is on screen (or animating), so further unlocks queue behind it.
var _showing: bool = false
var _active_wrapper: Control
var _active_tween: Tween

func _ready() -> void:
	layer = POPUP_LAYER
	get_node("/root/AchievementMgr").achievement_unlocked.connect(_on_achievement_unlocked)
	get_node("/root/ProfileMgr").banner_unlocked.connect(_on_banner_unlocked)
	get_node("/root/ProfileMgr").profile_switched.connect(_on_profile_switched)
	get_node("/root/ProfileMgr").profile_created.connect(func(_label: String) -> void: _clear_profile_notifications())
	get_node("/root/ProfileMgr").profile_deleted.connect(_clear_profile_notifications)
	get_node("/root/CardCollectionMgr").card_first_acquired.connect(_on_card_first_acquired)
	get_node("/root/StatsMgr").shop_cards_unlocked.connect(_on_shop_cards_unlocked)
	get_node("/root/AudioMgr").music_unlocked.connect(_on_music_unlocked)

func _on_achievement_unlocked(id: StringName, title: String, description: String) -> void:
	# Showcase the achievement's bespoke photo when it has one (null falls back to the sword icon).
	var tex: Texture2D = get_node("/root/AchievementMgr").get_icon_texture(id)
	_enqueue({"kind": "achievement", "title": title, "description": description, "texture": tex})

func _on_banner_unlocked(_id: StringName, label: String, color: Color) -> void:
	_enqueue({"kind": "banner", "title": label, "color": color})

## A newly-unlocked Campaign bounty rarity opened a batch of cards for purchase in the shop. Announce
## how many, in the same title/description row as an achievement unlock.
func _on_shop_cards_unlocked(count: int) -> void:
	_enqueue({
		"kind": "shop",
		"title": "%d New Cards Unlocked in Shop" % count,
		"description": "Now available to purchase in the Shop",
	})

func _on_music_unlocked(_id: StringName, title: String) -> void:
	_enqueue({"kind": "music", "title": title, "texture": _music_note_texture()})

## A freshly owned card unlocks it as a profile picture. Show the card's name and its authored
## focus-point square crop (the same framing the profile picker / battle portrait use — not the
## full landscape art); skip cards with no art (which the picker can't show as a picture anyway).
func _on_card_first_acquired(card_id: StringName) -> void:
	var tex: Texture2D = CardDatabase.get_card_texture(card_id)
	if tex == null:
		return
	var card: CardDefinition = CardDatabase.get_card(card_id)
	var card_name: String = card.card_name if card != null else str(card_id)
	var focus: ArtFocus = card.art_focus if card != null else null
	var cropped: Texture2D = ArtFocus.make_atlas(tex, focus)
	_enqueue({"kind": "picture", "title": card_name, "texture": cropped})

## Queues an unlock entry and kicks off the presenter if it is idle.
func _on_profile_switched(_id: String, _label: String) -> void:
	_clear_profile_notifications()

func _clear_profile_notifications() -> void:
	_queue.clear()
	if is_instance_valid(_active_tween): _active_tween.kill()
	if is_instance_valid(_active_wrapper): _active_wrapper.queue_free()
	_active_wrapper = null
	_active_tween = null
	_showing = false

func _enqueue(entry: Dictionary) -> void:
	entry.profile_id = str(get_node("/root/ProfileMgr").get_profile_id())
	_queue.append(entry)
	if not _showing:
		_show_next()

## Pops the next queued unlock and presents it; idles when the queue drains.
func _show_next() -> void:
	while not _queue.is_empty() and _queue[0].get("profile_id", "") != str(get_node("/root/ProfileMgr").get_profile_id()): _queue.pop_front()
	if _queue.is_empty():
		_showing = false
		return
	_showing = true
	_present(_queue.pop_front())

## Builds the row content for one queued unlock, branching on its "kind".
func _build_row(entry: Dictionary) -> Button:
	match entry["kind"]:
		"banner":
			# Title is the fixed "New Banner Unlocked"; the banner's name is the subtitle; the
			# picture is a square swatch in the banner's own colour.
			return AchievementButton.build("New Banner Unlocked", str(entry["title"]), true, \
				AchievementButton.ROW_HEIGHT, _banner_swatch(entry["color"] as Color))
		"picture":
			# Title is the fixed "New Profile Picture Unlocked"; the card's name is the subtitle;
			# the picture is the card's focus-point square crop (set in _on_card_first_acquired).
			return AchievementButton.build("New Profile Picture Unlocked", str(entry["title"]), true, \
				AchievementButton.ROW_HEIGHT, entry["texture"] as Texture2D)
		"music":
			return AchievementButton.build("New Music Unlocked", str(entry["title"]), true, \
				AchievementButton.ROW_HEIGHT, entry["texture"] as Texture2D)
		_:
			# Achievement rows carry the achievement's photo when one exists (else null → sword);
			# shop rows have no "texture" key, so they keep the placeholder icon.
			return AchievementButton.build(str(entry["title"]), str(entry["description"]), true, \
				AchievementButton.ROW_HEIGHT, entry.get("texture") as Texture2D)

## A square texture for a banner unlock's picture: a bright border ring over a darker tinted fill,
## mirroring the lit swatch the profile banner selector paints, so the notification reads as the
## banner itself rather than a generic icon.
func _banner_swatch(color: Color) -> Texture2D:
	var img: Image = Image.create(SWATCH_SIZE, SWATCH_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(color.lightened(0.3))
	img.fill_rect(
		Rect2i(SWATCH_BORDER, SWATCH_BORDER, SWATCH_SIZE - SWATCH_BORDER * 2, SWATCH_SIZE - SWATCH_BORDER * 2),
		color.darkened(0.45))
	return ImageTexture.create_from_image(img)

func _music_note_texture() -> Texture2D:
	var img := Image.create(SWATCH_SIZE, SWATCH_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var gold := AchievementButton.HIGHLIGHT_GOLD
	# An eighth note, rasterized here so the notification does not depend on font glyph coverage.
	img.fill_rect(Rect2i(42, 12, 8, 40), gold)
	img.fill_rect(Rect2i(20, 20, 28, 7), gold)
	img.fill_rect(Rect2i(20, 20, 7, 34), gold)
	for center: Vector2i in [Vector2i(19, 55), Vector2i(43, 53)]:
		for y: int in range(-9, 10):
			for x: int in range(-12, 13):
				if float(x * x) / 144.0 + float(y * y) / 81.0 <= 1.0:
					img.set_pixelv(center + Vector2i(x, y), gold)
	return ImageTexture.create_from_image(img)

## Builds, animates, and tears down one notification row: slide up from the bottom while
## fading in, hold, fade out, free, then show whatever queued behind it.
func _present(entry: Dictionary) -> void:
	# A bottom-anchored wrapper spanning the centre 50% of the screen, parked one row tall just
	# above the bottom edge. The row inside it slides up from below and fades in/out.
	var wrapper: Control = Control.new()
	wrapper.anchor_left = 0.25
	wrapper.anchor_right = 0.75
	wrapper.anchor_top = 1.0
	wrapper.anchor_bottom = 1.0
	wrapper.offset_top = -(AchievementButton.ROW_HEIGHT + BOTTOM_MARGIN)
	wrapper.offset_bottom = -BOTTOM_MARGIN
	wrapper.clip_contents = true
	wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wrapper)

	var row: Button = _build_row(entry)
	# Span the wrapper's full width at one row tall, top-anchored so its `position:y` is free to
	# animate (anchoring the bottom too would stretch it instead of moving it).
	row.anchor_left = 0.0
	row.anchor_right = 1.0
	row.anchor_top = 0.0
	row.anchor_bottom = 0.0
	row.offset_left = 0.0
	row.offset_right = 0.0
	row.offset_top = 0.0
	row.offset_bottom = float(AchievementButton.ROW_HEIGHT)
	# Purely a notification: ignore mouse so it never intercepts clicks meant for the screen
	# underneath (and never flips into a hover/pressed state). Not `disabled`, which would drop
	# the styled normal stylebox for the theme's default greyed one.
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrapper.add_child(row)
	var fit_height := func() -> void:
		var height := maxf(AchievementButton.ROW_HEIGHT, row.get_combined_minimum_size().y)
		wrapper.offset_top = -(height + BOTTOM_MARGIN)
		row.offset_bottom = height
	row.minimum_size_changed.connect(fit_height)
	fit_height.call_deferred()

	# Start below the wrapper (off the bottom, clipped) and transparent, then slide up.
	row.position.y = AchievementButton.ROW_HEIGHT
	row.modulate.a = 0.0

	var tween: Tween = create_tween()
	_active_tween = tween
	_active_wrapper = wrapper
	# Slide up and fade in together...
	tween.tween_property(row, "position:y", 0.0, SLIDE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(row, "modulate:a", 1.0, SLIDE_TIME)
	# ...hold, then fade the whole row out, free the wrapper, and advance the queue.
	tween.tween_interval(HOLD_TIME)
	tween.tween_property(row, "modulate:a", 0.0, FADE_TIME)
	tween.tween_callback(func() -> void:
		wrapper.queue_free()
		_active_wrapper = null
		_active_tween = null
		_show_next()
	)
