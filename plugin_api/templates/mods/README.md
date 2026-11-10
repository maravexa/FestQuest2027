# Mod manifest scaffolds

Copy one directory to a new user mod folder and replace `mod_id`, `name`, author
and any parent/example identity. The [hierarchy contract](../../../docs/modding/mod-hierarchy.md)
owns validation, menu scope, dependencies and season metadata.

| Directory | Purpose |
| --- | --- |
| `example_overworld` | Overworld data pack, parent `overworld`. |
| `example_minigame` | Minigame extending `icons_and_minions`; data scaffold only. |
| `example_tcg_tuning` | Tuning a core TCG game. Add supported generic content files. |
| `example_elements_tuning` | Tuning Iconic Elements with strict `elements_overlay.json`. |

`games` must contain exactly the declared parent. A tuning child cannot parent
another tuning pack. Missing/disabled parents keep children unavailable without
losing preferences. Content schemas and workload limits remain in the
[JSON reference](../../../docs/modding/mod_json_schema.md).

A manifest never discovers executable code. To make a new TCG ruleset playable,
implement and explicitly register a reviewed provider of the same ID through
[the host contract](../../../docs/modding/extension-contracts.md#reviewed-ui-providers).
The adjacent [provider scaffold](../reviewed_ruleset_provider.gd) deliberately
starts disabled; its native rules, assets, profile and recovery contract are the
adapter author's responsibility. Other core engines need a reviewed integration.
Do not claim generic TCG cards implement native Elements rules.

The empty Elements overlay is an importable starting point, not a bundled asset
format. Export valid customization text from the production Elements editor and
Save to Pack to a writable Elements child. Installed base content stays unchanged.
`content_contract.planned_unlockable` records future intent; it installs/unlocks
nothing. The shipped Elements Original base remains faithful, and full future
S25/S26 content is outside this foundation batch.
