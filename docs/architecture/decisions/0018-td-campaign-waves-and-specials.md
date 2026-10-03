# TD Campaign, overlapping waves and reusable Specials

Status: accepted

Date: 2026-10-02

This supersedes the wave-charge and developer-tool visibility rules in ADR 0016. Campaign has four finite tiers: Common 30 waves, Odd 40, Rare 50 and Exotic 60. The fifth built-in map retains its stable ID but becomes Endless, unlocked by clearing Exotic. Endless generates waves on demand and ends on defeat or forfeit, without awarding a finite Campaign clear. Completion achievements require the four finite maps; existing earned achievements and historic fifth-map clears are preserved. Qualified Endless attempts save their highest wave separately.

Showing developer tools or opening the console does not invalidate a normal Campaign attempt. Gameplay-assistance entry points must explicitly mark the attempt as assisted through `TDRunSession.mark_developer()`; current TD console commands expose no match-resource or combat cheats. Gameplay-affecting mods and Quick Play remain separate from qualified Campaign progress. Settlement continues to belong to the initiating profile and commit atomically, once per run.

Once a wave has spawned all its creeps, the player may send the next wave while survivors remain. Those survivors retain their original wave identity and kill reward. Each wave grants its clear reward once, only after its own creeps are resolved. Early dispatch grants a bounded Essence bonus based on surviving creeps; it never deletes or skips them. Victory requires all finite waves and all remaining creeps to be resolved.

Each equipped Special is unlocked once per match for Essence, with an independent 100, 150, 200, 250 cost sequence. Icon placements use their existing independent sequence. Unlocked Specials have simulation-time cooldowns instead of wave charges or per-cast prices. Invalid targeting spends no cooldown. Pause freezes cooldowns; wave transitions do not reset them. Palette portraits show cooldown rings and Special slots follow deck order on keys 1–4.

The profile bar remains the deck-management entry point. Campaign and Quick Play omit duplicate deck selectors. Quick Play uses map thumbnails and portraits of possible enemy Icons from the production spawn pool; a candidate portrait is not a promise of a specific random spawn.
