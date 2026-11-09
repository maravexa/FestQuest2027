# 0159: Match inspection modes and aligned status

Status: Accepted. Supersedes the mode, content-height, portrait-target, and status-row policies in [0158](0158-compact-inspection-context-acceptance.md); retains its whole-screen and physical-device acceptance requirements.

## Decision

The match top-bar question mark cycles through Off (struck question mark), Card (?), and Card + status (??), using the speed control's single-press and focus behavior. One existing `tcg.hover_info` preference owns both mods. Legacy false maps to Off and true to Card + status. Menu View Card is deliberate card-only inspection regardless of this match preference; only match hosts enable status/equipment flanks.

Use the original TCG effect rows and equipment component as the compact layout reference. Elements status width follows its actual key/value content, capped by the original TCG flank width and responsive text growth for ordinary lists. Dense lists may use two adjacent compact key/value tables, each sized from its contents, within the available space. Side panels remain narrow and match the full adjacent card height. The TCG equipment panel retains its five empty-slot placeholders. Widescreen is the default target and 4:3 the narrowest; portrait is not an acceptance target. Its scalar rows have one shared key column and one shared value column: ATK, Max ATK, HP, and Max HP are distinct keys. Unknown maximum attack stays unknown; no printed-stat diagnostics appear. Only passive abilities receive a Passive label; other abilities retain their names. Card descriptions and status values use the same effective rendered caption size.

Match inspection reserves the hand rectangle. It floats left of the vertical Elements hand; the full-width horizontal TCG hand reserves the area above it. Source position cannot move a preview over either hand. Noninteractive hover status/equipment never scroll. Titles choose a readable foreground against their actual element title surface, including light cards.

## Acceptance

Check real Oracle and both match screens at 1280×720, 1920×1080, 1024×600, and 1024×768 (4:3), all three modes, touch press/release and top-bar cycling, focus confirmation, whole-screen hand exclusion, shared value-column positions, title contrast, and effective description/status font sizes. Compare with the actual original TCG components, recording their source identity and any reference-only loading adaptation. Viewport containment alone does not establish usable dimensions. Desktop-simulated touch/controller checks and captured layouts are not physical Android acceptance.
