# 0189: Inventory upgrade validation and menu entry points

Status: Accepted (2026-11-12).

This refines [0188](0188-elements-shared-inventory-and-native-activations.md).
Shared inventory import must use the season decoder's plain-data normalization
before its validator, matching the season service's normal load path. JSON whole
numbers reload as floats. Nonempty settled reward receipts compare against an
integer policy result; validating unnormalized JSON incorrectly rejected valid
prior saves. Normalization converts only finite whole numbers and preserves
fractional values, strings, booleans and unknown fields for strict rejection.
Receipt contents, account balances and source files are not rewritten by decoding.

Top-level menu buttons require an explicit user request. Recovery state must not
inject Resume/Continue Match, Finish Rewards or tournament buttons into the main
menu. Existing play flows retain their saved-match/tournament dialogs; pending
rewards use the same existing-flow recovery pattern. Removing the unsolicited
main-menu entry must not delete, settle or abandon saved sessions automatically.
