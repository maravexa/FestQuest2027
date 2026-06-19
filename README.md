# FestQuest 2027

A nested game universe built in Godot 4.6 for the 2027 Cyberdeck Fantasy Fest.

## The Vision

FestQuest 2027 is a **3D third-person RPG** with a cyberpunk-renaissance-fair theme — modest hardware, big ambitions. Inside it, players carry a CyberGIRL device that opens into a **collectible card game** — and its tower-defense and RTS variants — that ties everything together.

One card collection. A shared type system. Games within games.

## Game Layers

### FF27 RPG — The 3D World
Third-person exploration in a cyberpunk ren-fair city. Tactical grid combat (BG3-lite) on low-poly 3D battlefields. Craft gear from scavenged resources. Recruit Icon allies. Collect sealed datashards and crack them open on your CyberGIRL.

### Icons & Minions TCG — The Card Game (CyberGIRL Option 1)
A Gwent-style card game with six guild factions, a 10-element combat system, and three creature types (Living, Undead, Mech). Five AI personalities with split-personality variants. Tournament brackets with winners and losers paths — each with unique Icon bosses and exclusive exotic card rewards.

## The Connective Tissue

**Cards are the thread.** Every layer feeds the same card collection. Tactical battles produce datashards containing S27 cards. Tournament brackets award exotic cards. The deck you build from these sources is what you bring to card game battles across every layer.

**The type system is universal.** Living, Undead, and Mech creatures follow the same healing interaction rules whether you're playing a card or targeting a tactical grid square. Learn it once, apply it everywhere.

**The CyberGIRL is the bridge.** A diegetic handheld device (Gameplay Inventory Reality Link) that serves as menu, card game launcher, and datashard opener. It's not just UI — it's a plot device Mara hands you in the opening scene.

## Technical Stack

- **Engine:** Godot 4.6 (Compatibility renderer — OpenGL 3.3)
- **Language:** GDScript
- **Target:** Modest hardware (integrated graphics, 4GB RAM)
- **Multiplayer:** None — single-player only
- **Architecture:** core autoload singletons, 30 resource types, multiple combat engines

## Project Structure

```
fantasy_fest/
├── autoloads/          # 10 singleton managers (the data spine)
├── shared/             # Cross-layer types, data, and utilities
│   ├── types/          # Resource class definitions
│   ├── data/           # Cards, decks, AI, brackets (.tres)
│   └── util/           # Heal resolver, type vector math, loot roller
├── icons_tcg/          # Card game engine (used by all layers)
├── ff27/               # 3D tactical RPG layer
├── cyber_girl/         # CyberGIRL menu, datashard opener
├── ui/                 # Shared UI components
└── assets/             # Art, audio, fonts, card art
```

See [CLAUDE.md](CLAUDE.md) for the complete technical specification.

## Development Phases

The project is built from the data spine outward in phases, each independently testable:

1. Shared foundation (enums, card definitions, healing matrix)
2. Card collection and currency systems
3. Icons TCG card game engine
4. Tournament bracket system
5. CyberGIRL shell and layer management
6. FF27 3D world foundation
7. Tactical grid combat
8. Datashard and crafting economy
9. Shop rotation and economy polish
10. FF27 recruitment and party management
11. Integration testing and polish

## The Festival Connection

This game is built for an annual vegan Renaissance fair in the Finger Lakes region of New York. Each season of cards (S25, S26, S27) corresponds to a year of the festival, and the tournament brackets will run as a physical card game event at the 2027 festival. The digital game is both a standalone experience and a companion to the live event.

## Installation

Download the latest release from the [Releases page](../../releases).

**macOS users:** Right-click the app → Open → click "Open" on the dialog. You only need to do this once.

## License

TBD
