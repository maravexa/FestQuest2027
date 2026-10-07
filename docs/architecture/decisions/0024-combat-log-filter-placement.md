# 0024 — Combat-log filter placement

Status: Accepted

## Decision

The shared combat-log category filter belongs to the expanded dropdown console. It floats below
the permanent match-bar controls at the console's upper-right edge and remains hidden while the
console is collapsed.

## Consequences

TCG, IconsTD and Empire Icon matches gain more room for the collapsed log preview. Filtering and
the active filter survive opening and closing the console because the shared controller still owns
the dropdown and filter state.

Owner: [CombatLogController](../../../shared/ui/combat_log_controller.gd).
