# Lightweight menu-card view

Status: Accepted

Catalogue consumers opt into a menu-only HandCard-compatible view. It inherits the established input signals and keyboard/touch routing, but does not call the gameplay card tree builder. A fixed face uses explicit rectangles and shared presentation formatters/constants; full gameplay and detail views remain unchanged. The browser owns pooling within its scene, artwork subscription/cancellation, and generation checks. No cross-scene pool or global face cache is introduced.

Bind replaces identity, every text/stat/badge, style, selection and lock state. Reset removes identity, model, art and touch state. Every callback resolves the current tile identity, never a captured previous card. Artwork is applied only through the browser's generation-checked subscription. Full visible-content readiness requires all visible lightweight tiles bound just as for full cards. No economic/gameplay/profile data is mutated by presentation.

TCG faces retain printed stats, stance icons/modifiers, subtype, rarity and spawn cost; Elements faces consume the same Adapter rules/status/cost formatters as detail cards, with distinct hand and compact-shop compositions. Stacked views keep the full title exposed. Schema/formatting fixes belong in shared formatters, not duplicated card rules.
