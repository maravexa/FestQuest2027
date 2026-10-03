## Pure source-path eligibility for the generic asset manifest injected at export.
extends RefCounted

const SEASON_ROOTS: PackedStringArray = [
	"res://assets/card_art/", "res://assets/concept_art/", "res://shared/data/cards/",
]

static func includes_path(path: String, features: PackedStringArray, exclude_filter: String) -> bool:
	if features.has(BuildProfile.TCG_ONLY_FEATURE):
		var seasons: PackedStringArray = BuildProfile.seasons_for_export_features(features)
		for root: String in SEASON_ROOTS:
			if path.begins_with(root):
				var slug: String = path.trim_prefix(root).get_slice("/", 0)
				if BuildProfile.SEASON_SLUGS.has(slug) and not seasons.has(slug):
					return false
		# Use the preset's real exclusion globs, including stripped model roots.
		# Godot preset paths are relative to res://; accept either spelling here.
		var relative: String = path.trim_prefix("res://")
		for raw: String in exclude_filter.split(",", false):
			var pattern: String = raw.strip_edges().trim_prefix("res://")
			if not pattern.is_empty() and relative.matchn(pattern):
				return false
		return true
	if features.has(BuildProfile.ICONS_MINI_FEATURE) and not features.has(BuildProfile.MINI_2D_FEATURE):
		return not BuildProfile.is_mini_3d_stripped_path(path)
	return true
