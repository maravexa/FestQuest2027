# 0130 — Opt-in UI design system reference

Status: accepted for reference evaluation; wider migration pending visual approval.

`shared/ui/design/` owns version1 tokens, unit mapping, semantic sizing and primitives.
Only `icons_tcg/scenes/ui_reference.tscn` opts in. Existing MenuStyle/UITextStandard,
themes and game screens retain their current behavior until explicitly migrated.
The reference temporarily disables its window's legacy content stretch and uses one
uniform root density transform. It restores the previous window policy on exit.
Containers own all subsequent layout; controls never apply independent UI scaling.

UI units map to drawable pixels through explicit platform density × UI scale. Desktop
reference density defaults to1; reported physical DPI is informational, not Android
dp. A verified platform density can be supplied by the host. Text scale is separate
and deliberate; Godot does not automatically inherit OS sp. No device-dp compliance
is claimed without a platform integration/device check. Safe/keyboard insets are
accepted as physical pixels and converted once. No settings or saved themes migrate.
