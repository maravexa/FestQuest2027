# 0129 — Shared card editor workspace

Status: accepted

Both card editors use `shared/ui/editor_workspace.gd`, `editor_field_row.gd`,
`editor_asset_choice.gd` and `editor_section.gd`. The workspace owns navigation,
responsive panes and keyboard clearance; adapters own schemas, preview content,
validation and persistence. Original TCG mechanics must not become Elements rules.

Below 760 canvas pixels (or short usable height), preview/actions replace the form.
At 1200 pixels, actions and preview accompany the form. Fields retain values while
sections are hidden. Shared controls have at least 48-pixel action heights.

Custom-card JSON retains unknown data on loaded resources and re-emits it beneath
known authored values. Explicitly removed abilities stay removed. New targeting,
cost and overheal fields have backward-compatible defaults; invalid new fields are
rejected before save/load. Existing mod ID namespaces and MOD season policy remain.
No personal saves are migrated by this UI change.
