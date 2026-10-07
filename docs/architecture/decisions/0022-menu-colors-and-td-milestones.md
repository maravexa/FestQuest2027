# 0022 — Menu colors and TD achievement milestones

Status: Accepted

## Context

Mini-game menus share navigation and player profiles. Their action colors and profile-bar geometry must remain consistent across games and theme changes. TD milestones should award at the event described by the achievement.

## Decision

MenuStyle owns semantic action colors: Exit/Back use white on red; Mods orange on black; Campaign gold on black; Quick Play (including Play/Skirmish entry points) silver on black; editors green on black. Themes preserve these meanings. ProfileBar uses Exit's square dimensions for its standard action buttons and a flush top-left banner, with a shorter reserved header.

Icons Mini remains the Android mini-game boot scene and is also reachable from the full title's Mini-Games column. Its carousel reads the same plugin shortcodes and progress descriptions as CyberGIRL, filtered by BuildProfile.

For qualified TD Campaign runs, Veteran Tower commits when a tower reaches level four, independent of the terminal outcome. Endless wave 69 commits NICE and the existing Season 26 opening milestone (Tropical Towers). Early wave dispatches are accumulated across committed attempts, including losses, exactly once per run. What's the Special? counts a completed match without unlocking Specials, including natural defeat but excluding forfeit. Missing metrics in historic results do not imply completion without Specials.

Campaign Defender is retired from the achievement roster; historical saved unlock data is retained. Creep Reaper retains the `td_icon_breaker` save ID. Rarity achievements read TD's existing unlock gates. This extends [0016](0016-td-runtime-and-profile-contracts.md) with committed live milestones and replaces the former win-only Veteran Tower requirement and Campaign Defender roster entry; other qualification and persistence rules remain in force.

## Consequences

Live milestones save before achievement evaluation and retry through terminal settlement after a failed write. Already earned milestones survive later assistance or a loss. Profile ownership and content eligibility apply at the time of the milestone. No TCG progression or save identifiers change.

Owners: [MenuStyle](../../../shared/util/menu_style.gd), [ProfileBar](../../../icons_tcg/scripts/profile_bar.gd), [Icons Mini](../../../icons_mini/scripts/mini_main_controller.gd), [TD progress](../../../icons_td/scripts/icons_td_save_manager.gd).
