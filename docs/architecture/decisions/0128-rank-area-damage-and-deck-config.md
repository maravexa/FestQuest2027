# ADR 0128: Rank-aware damage and deck configuration

Status: accepted

Date: 2026-10-30

## Original IconsTCG damage geometry

Damage footprints are separate from MELEE/RANGED/SPELL delivery, so existing resistance contracts and enum values remain stable. CardAbility adds a backward-compatible Auto/Splash/Sweep/Fan damage_pattern and radius/hops/decay/width fields. Auto preserves existing keywords. No cards are reassigned to Sweep or Fan automatically. Custom-card JSON and resource authoring preserve these fields.

Both seats use the visible board columns 0–8. Front slots occupy all nine columns; Icons occupy 2, 3, 5, 6. Identity/deck/graveyard/empty support cells are never recipients. Splash radius R covers offsets −R..R on the primary rank and −(R−1)..R−1 on the other rank. Nominal widths 3+1, 5+3, 7+5 are clipped by real creature slots, empty cells and protection. Existing authored damage percentages/bands remain; Splash healing keeps its existing same-rank contract.

Momentum carries post-primary-kill overkill to the occupied Icon directly behind a front target. Center column 4 chooses one eligible Icon at 3 or 5 using match RNG; if only one exists no selection RNG is needed. Flanks without a behind creature and all back-rank kills stop. It never travels sideways or into player HP. Preview shows possible center recipients without consuming or revealing future RNG. Existing per-recipient defenses remain.

Sweep starts on the selected cell and proceeds left/right for sweep_distance additional physical cells. Empty cells and the identity gap consume distance and decay; they are not targets. Damage falls by sweep_decay per cell, floored at zero. Mouse/touch chooses the clicked half; remote actions carry direction. Fan width 3 means three total centered same-rank cells, each receiving equal raw damage before individual defenses, with tracers from the single attacker.

Body Double (UNTARGETABLE_UNTIL_LAST) still blocks direct selection, but does not exclude collateral damage. Hard untargetability, portals and spawn protection retain their own rules. IconicElements native rules are unchanged.

## Elements menu ownership

The scrollable deck header owns one deck-config entry point. It contains deck controls, saved deck selection, mark and portrait choices. Its selected-mark gradient and full-height left portrait replace the separate mark button. Popup text input accounts for keyboard occlusion. Currency history is supplied by the active ruleset provider and hosted as a modal by ProfileBar; back returns to the underlying screen. Inventory element sorting does not change physical ownership or duplicate grouping.
