# FestQuest 2D RPG — Architecture Reference

## Overview

Side-scrolling 2D JRPG. 5-zone Act 1. Static party of 5: Ser Aldric (tank), Zephira (mage), Grub (rogue), Melody (bard healer), Chef Bramble (support). Boss-only leveling: beat boss → stat boost + 1 new ability per member.

## Battle Engine

Turn-based. Uses the same ElementType, LivingType, and HealEffMatrix as the card game. Menu: Attack, Defend, Ability, Item. Enemies from zone theme.

## Zone Progression

5 zones in Act 1. Each zone: exploration screens (2D backgrounds + interactive points), 2-3 random encounters, 1 boss. Beat boss → unlock next zone.

## Economy

Doubloons drop from battles. Slithering Crescent shop sells S25 cards for doubloons. Card acquisition through CardCollectionMgr.add_card().

## Card Game Integration

NPCs in FestQuest zones challenge player to card games → opens TCG through CyberGIRL with S25 season filter. Beating FestQuest bosses can reward cards.

## Scene Organization

```
festquest/
├── scenes/
│   ├── battle/
│   ├── zones/
│   └── ui/
├── scripts/
└── assets/
```

## Act 1 Status

Zone navigation working. Battle engine skeleton functional. Needs: sync with updated Constants, party ability system, boss encounters, shop UI, card table NPC integration.
