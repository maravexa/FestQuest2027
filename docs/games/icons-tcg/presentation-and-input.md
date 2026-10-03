# TCG presentation and input

Presentation reads production match state and submits legal actions through the controller/manager seams. It must not become a second combat engine. [Architecture](architecture.md) describes those boundaries; [networking](networking.md) describes viewer snapshots.

Quick Play and saved-deck popups share [`DeckPickerGrid`](../../../icons_tcg/ui/deck_picker_grid.gd): the art grid adapts its columns to available space, Random remains a compact action, and full-name faction/season controls open through **Show filters**. Collapsing filters preserves the selected filter and its summary. LAN browser build/platform text has its own full-width footer, and lobby identities appear below participant names so metadata can wrap without compressing into a narrow side column.

## Board layout

[`GameBoardController`](../../../icons_tcg/ui/game_board_controller.gd) owns row layout, card slots, support squares, and board coordinates. Creature slots remain square even when empty. `_apply_slot_square_heights()` derives their height from available width, bounded by row height; resize processing waits for layout before reapplying it.

[`CardSlot`](../../../icons_tcg/ui/card_slot.gd) owns the displayed card within that square. Its plain `Control` hosts isolate content minimum sizes from board layout. Preserve that boundary: text/content must not enlarge the square or push an entire row beyond the board. `MIN_SLOT_PX` supplies the fallback floor. Stance changes affect the internal card frame rather than redefining the board cell.

Preview cards use a 5:7 portrait aspect ratio. Reuse the established preview controller and shared components rather than copying another layout. Numeric details and active effects must read effective runtime values; a change signature must include the derived maxima needed by HP/SHD bars, not just current pool values.

[`TCGNotation`](../../../icons_tcg/scripts/match/tcg_notation.gd) defines engine-space square names used by logs and events. A mirrored guest screen does not redefine the authoritative coordinate system.

## Previews and effects

`TCGMatchManager.preview_attack()` and `SpecialResolver` feed hover/tracer presentation. A preview must not consume RNG or mutate the match. Distinguish possible retaliation from a guaranteed outcome, and damaged/healed pools from raw attack values. See [known limitations](../../../KNOWN_ISSUES.md) and the verification results before assuming preview/commit agreement for every effect.

`AttackPreview.return_components` describes Parry and ward damage independently, including each component's probability, element and attack type. Hover rendering displays separate return tracers; it must not combine a possible counter and guaranteed ward into one guaranteed amount. Single-component compatibility fields remain available, but mixed results require the component list.

Battle results/audio presenters consume engine signals; viewer/replay presentation reconstructs events from snapshots. Retain the referee-view mute path so a hidden authoritative engine and its local spectator do not play the same audio twice.

[`BattleResultsPresenter`](../../../icons_tcg/scripts/battle/battle_results_presenter.gd) receives explicit board/log/arrow/text controls and callbacks for card references, refresh scheduling and animation delay. It owns result formatting and effects without retaining the battle controller or its selection state. Delayed effects must tolerate the view being removed while awaiting a timer.

Shared text formatting is owned by [`CardTextMarkup`](../../../shared/ui/card_text_markup.gd) and [UI text rules](../../systems/ui/text.md). Preserve readable effect attribution and authored card text; history about how a layout used to work belongs outside current instructions.

## Input

[`BattleKeyboardNav`](../../../icons_tcg/scripts/battle/battle_keyboard_nav.gd) manages hand/board focus and routes confirmation/stance actions into the same controller handlers used by pointer input. Mouse right-click, the configured stance action, and touch long-press share the stance path. Bindings belong to `project.godot` and the per-game input settings; do not document one fixed key as an immutable rule when the binding is configurable.

Whole-side specials use their target-type contract; selection highlights must not imply a target the engine rejects. Face previews and END must preserve the player's attacker toggles. Opening or closing the hand, pause, profile overlays, and modal pickers must preserve action state and prevent clicks leaking into the board.

For Card3D authoring, `CardEditorController` guards 3D loading through `BuildProfile`; standalone no-3D templates cannot resolve unavailable class references just because a control is hidden. `CardDefinition.model_scene` is an optional cross-game representation, separate from TCG card art.

## Verification

Use the relevant existing `verify_card_slot_bars`, `verify_battle_overlay_order`, `verify_touch_ui`, `verify_help_menu`, `verify_editor_dropdown_layout`, and menu/layout checks. Read their entry points and assertions before running them. Headless layout checks do not establish readability, touch comfort, animation timing, or controller usability on hardware; inspect those on the intended target. [Verification](verification.md) records the tested subset and gaps.
