# Icons & Minions TCG

Start at [the TCG index](../docs/games/icons-tcg/README.md), then read only the relevant topic and implementation. Use this guidance for TCG changes in shared code and tools as well as this directory.

- Match state and legal actions belong to `TCGMatchManager`, `TCGBoardState`, card instances, and their resolvers. UI, AI, and remote actions must use those contracts.
- `CardDefinition` resources are authored templates; mutate runtime instances during matches. The standard match preset is `data/match_rules/default.tres`; distinguish its defaults from custom match settings.
- Current authored card descriptions define intended card behavior. Check them against engine actions; repair stale tests, and fix implementation discrepancies instead of rewriting card text to conceal them.
- Preserve save keys, card IDs, wire fields, enum values, RNG ordering, and event order unless the task deliberately changes the contract. Apparently unused enum values and aliases can be compatibility surfaces.
- Check `BuildProfile` before assuming a native, web, full-project, or standalone capability. A runtime-disabled feature can still be a parse/export dependency.
- For UI changes, follow the [shared acceptance standard](../docs/systems/ui/themes.md#ui-change-acceptance). Compare component widths and occupied area with the established TCG UI; viewport containment alone does not establish usability.
- Reuse existing resolvers, battle presenters, shared UI, and tool checks. Extract a component when responsibility or duplication warrants it; file length alone is not a refactor specification.
- Describe the game's own mechanics. Remove borrowed product comparisons; keep accurate dependency names, attribution, and license records.
- State the current invariant in comments. Retain non-obvious rationale and ordering constraints; omit prompt history, tuning diaries, and obsolete descriptions of old code.
- Verify behavior with [the focused contract checks](../docs/games/icons-tcg/verification.md). A parser pass or test file's existence does not establish runtime correctness. Do not run profile-writing checks against personal user data.
- When rules change, update their owning documentation and meaningful checks together. Report existing failures and unsupported claims explicitly.

Canonical TCG prose lives under `docs/games/icons-tcg/`, with links to shared contracts and build/tool guides. Completed review copies have been removed; do not recreate them as agent context.
