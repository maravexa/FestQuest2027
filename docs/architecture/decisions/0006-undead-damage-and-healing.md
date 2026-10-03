# ADR 0006: Undead damage, pip and Lifesteal rules

Status: accepted

Date: 2026-09-29

## Context

Undead needs one consistent contract across attacks, spells, healing, previews and static
balance metrics. Existing code and documentation disagreed on Physical resistance and the
healing multiplier outside creature attacks.

## Decision

Undead has innate 50% resistance to Poison and Sanguine damage, with each reduction rounded
up using the shared resistance pipeline. It has no innate Physical resistance. Undead cannot
receive Poison or Sanguine pips; becoming Undead clears existing pips of these types without
restoring HP. These rules take precedence over ROTBORN on an Undead carrier. Explicit defenses
such as ANTIDOTE and HEAL_IMMUNE retain their own effects.

Lifesteal never heals or overheals its attacker when the target is Undead. Undead attackers
may still drain non-Undead targets. Healing effects against Undead convert to 150% damage,
rounded up; the shared HealEffMatrix and HealResolver own that conversion for all consumers.
Explicit HP grants and Lifesteal are distinct from healing-element effects.

## Consequences

Both S25 and S26 are affected. The report's static survival calculation must match runtime
resistance. Historical sweeps remain snapshots of their original rules. The temporary
Sanguine healing cap in ADR 0005 applies only to creatures that can receive Sanguine pips.

## Related implementation and knowledge

- `icons_tcg/scripts/effects/damage_pipeline.gd`
- `icons_tcg/scripts/tcg_card_instance.gd`
- `autoloads/constants/core_enums.gd`, `shared/util/heal_resolver.gd`
- `icons_tcg/scripts/stats/tcg_deck_metrics.gd`
- `tools/verify_undead_rules.gd`
- [Sanguine healing cap](0005-sanguine-healing-cap.md)
