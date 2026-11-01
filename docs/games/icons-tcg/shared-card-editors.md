# Shared card editors

The TCG and IconicElements editors share workspace navigation, field rows, touch
sizing and asset-choice styling. Select a section at the top. **Preview** and
**Actions** switch panes on narrow screens; **Save** and **Back** remain at the top.
In Art & Models, narrow layouts use Images/Models to browse and Frame to edit
the selected preview; only one scroll surface is active.
At desktop widths the preview and action rail accompany the form. Scroll the form;
keyboard clearance follows the platform keyboard height and reveals focused inputs.

TCG sections: identity/keywords, stats/economy, attack/primary, defense, passive,
art/models and review. Ability geometry groups Splash radius, Sweep additional hops
and per-hop decay, and Fan total odd width. Hidden geometry values survive switching
types. Sweep direction is selected during targeting, not authored here. Momentum
remains an ability keyword. Overhealing is explicit. Presentation is a separate
collapsible group. Card targeting, purchase cost, companion IDs and provenance are
under Stats. IDs are namespace-managed; mod loading retains the MOD season policy.

Elements keeps its existing safe customization whitelist and per-ability presentation
scopes. It does not acquire TCG Sweep/Fan rules. Existing artwork/crop, sound preview,
particle picker, save/reset and private-audio restrictions remain adapter-owned.

Loaded unknown JSON fields survive editing. Explicitly clearing optional known
fields removes them, rather than resurrecting their old source values. Malformed new
authored fields are rejected. This does not migrate or rewrite existing user saves.

See [ADR 0129](../../architecture/decisions/0129-shared-card-editor-workspace.md).
