extends TCGRulesetProvider
## Copy into a reviewed game adapter and replace identities/capabilities deliberately.
## A manifest/data overlay must never register this executable adapter automatically.
## The template is disabled and advertises no routes until their owners are implemented.
## Implemented factories return fresh parentless Controls with signal closed (no arguments).
## Hosts defer close delivery and own screen disposal; never return an existing mounted view.
var enabled := false

func ruleset_id() -> StringName: return &"reviewed_ruleset_template"
func is_active(_game_context: int = DevCheats.Game.ICONS_MINIONS) -> bool: return enabled
func display_identity() -> Dictionary: return {"name": "Reviewed Ruleset", "title_words": ["REVIEWED", "", "RULESET"]}
func capabilities() -> Dictionary:
	return {"campaign": false, "quickplay": false, "multiplayer": false,
		"collection": false, "deck_editor": false, "shop": false,
		"onboarding": false, "native_backend": false}
func settings_identity() -> StringName: return &"reviewed_ruleset_template"
func theme_identity() -> StringName: return &"tcg_menu"
func preset_identity() -> StringName: return &"reviewed_ruleset_template_default"
