# TD opponent decks

Each authored S25 Icon commands a distinct TD enemy deck. [TD opponent catalogue](../../../icons_td/scripts/data/td_opponent_catalog.gd) owns the explicit deck names, pillar percentages and tactical descriptions; `/tdopponents [il|mg|bc|gg|sl|tf]` lists them in-game. New S25 Icons require a catalogue entry, checked by the [normal-startup fixture](../../../tools/verify_td_bounties.gd).

These are enemy wave rosters, separate from the player's four-Icon/four-Special loadout. The commander supplies the Icon waves. Minions are drawn from the selected pillars at their configured weights, using the wave's rarity or the nearest available Minion rarity. Each faction's three authored TCG Exotic decks contain the defining Common/Odd Minions, so the catalogue resolves those resources rather than copying card stats or inventing enemy abilities.

| Faction | Pure pillar commanders |
| --- | --- |
| Imperial Legion | Empress Rachel — Slayers; Blademaster Rio — Mercenaries; Royal General Daniel — Legion Bulwark |
| Mages Guild | Fire Mage Mik — Elemental Storm / Fire; Ice Mage Ram — Arcane Academy / Frost; Arch Mage Mara — Alchemical Chaos / Storm |
| Bards College | Firedancer Angie — Bardic Flames; Minstrel Libby — Magical Music; Harlequin Jo — Showstoppers |
| Gourmet Guild | Grilldaddy Seth — Scrumptious Sizzle; Chef Julia — Iron Chef; Forager Jerren — Forager's Table |
| Shadow Legion | Assassin Elite Jenna — Dark Shadows; Pirate Frankie — Black Sails; Bonehunter Squatch — Death and Taxes |
| Trashfighters | Recycler Angie — Trashfighters' Fury; Beast Herder Arty — Feral Pack; Oak Witch Hannah — Wild Growth |

Other commanders blend these pillars thematically. For example, Gem & Zozo's Twin Hunters use 80% Slayers and 20% Mercenaries, while the Imperial Trebuchet's Siege Train uses 65% Legion and 35% Mercenaries. Blends are distinct within each faction. These percentages select Minions; they do not modify the card's HP, damage, resistance or rules. The TD engine still supplies wave scaling and its documented real-time adaptations.

Campaign keeps Common on Harbor Approach while rotating commanders. Each displayed commander is frozen into the launched map and run provenance; Retry uses the same opponent. Returning to the board rerolls from a shuffled pool. Tier-wide best stars remain visible across opponent changes, with additional win/star records per commander. Built-in Quick Play maps also roll and preview a catalogue commander, frozen into the launch; custom maps retain their authored pools. `/tdopponent <icon_id>` can select any catalogue opponent during an assisted test.
