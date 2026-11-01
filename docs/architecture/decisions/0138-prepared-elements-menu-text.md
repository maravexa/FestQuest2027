# 0138 — Bounded prepared Elements menu text

Status: accepted

Elements inventory faces reuse prepared strings and colors, not controls, textures or presentation models. The cache is bounded by entry count and serialized payload/value bytes. Complete payload/title/compact signatures detect nested authored and runtime edits; profile scope and a theme load/save revision invalidate all entries. Failed saves do not advance the theme revision. Unknown payload fields participate in identity. Returned dictionaries are detached from retained values.

The cache does not alter geometry, binding order, artwork ownership, UI52 rollback, readiness or gameplay. Layout-specific font fitting remains per face. A cache miss and a hit must render identically across compact/stacked modes, profile/theme changes and editor reloads. Validate bounded growth, invalidation and strict native-error checks. Performance gains do not establish native texture root cause or device acceptance.
