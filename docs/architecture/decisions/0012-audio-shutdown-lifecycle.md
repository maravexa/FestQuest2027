# ADR 0012: Audio shutdown lifecycle

Status: accepted

Date: 2026-10-02

Godot retires stopped playback on its audio mixer thread. Quitting immediately after stopping a voice can leave playback resources alive during engine teardown.

Application quit paths use `AudioMgr.request_quit(exit_code)` after their normal save operations. The audio manager rejects new playback, stops its owned voices, and waits for their playback references to retire before quitting the SceneTree. Window-close handling uses the same lifecycle. Tests that start audio exercise this production path; they do not mute diagnostics or insert a fixed shutdown delay.

Audio ownership and the regression checks are documented in [the audio contract](../../systems/audio.md).
