# ADR 0166: Native menu gamepad fallbacks

Status: accepted

Date: 2026-11-10

## Context and decision

The pinned Godot runtime's built-in UI action map has keyboard-only Accept and
navigation events in this project. A synthetic `ui_accept` action therefore
checks focus activation, but does not establish activation from a raw pad button.

Shared native action buttons and branded panel-focus controls initialize native
UI pad fallbacks through `shared/ui/menu_input_defaults.gd`. Preserve all key
bindings. If an action already has any pad button or axis binding, leave that
whole action unchanged. Otherwise add A for Accept, B for Cancel, and D-pad plus
left-stick directions for native UI navigation, on any controller. Repeated
initialization is idempotent. Use the native focus/activation path; do not add a
second per-button activation implementation or rewrite mini-game controls.

These defaults are runtime UI routing, not a persisted profile schema or a change
to namespaced gameplay bindings. Physical controller/device acceptance remains
separate from raw-event and action-event checks. This supplements
[ADR 0165](0165-shared-action-button-contract.md).
