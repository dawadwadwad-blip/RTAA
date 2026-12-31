# The Pilot — pause and session checks

The integration branch already contained the pause runtime, graphics, bindings and world interaction. The ecfc783 merge keeps the ordered hook regression. Controls now handles Escape when idle, and Field Map reads the configured keyboard binding and updates its hint.

From Day-One-Alpha run the following in PowerShell with cooked assets present. The runner isolates profiles. Keep the two session cases in one invocation so that the second process can continue the first profile.

```powershell
& ../.tools/rva-gis-python/Scripts/python.exe alpha_test.py verify_pause_controller verify_pause_menus verify_graphics_settings verify_input_settings verify_input_world_integration verify_world_interaction verify_pilot_session verify_pilot_session:RVA_SESSION_RELOAD=1
```

December 31, 2026 — local rendered smoke on Arc 140V, Godot 4.7.2 GL Compatibility, generation free_drive_f79f3ddfd1a21456. All 31 checks passed in logs/session-smoke/arc.log. An isolated profile started at the jump-started checkpoint. The harness seated Wilson directly, then exercised remapped exit and re-entry with Y, driving, walking, pause, held-input release, nested menus and Field Map with U. The Low preset and map binding persisted across processes. Focus and disconnect callbacks were simulated. Physical controller behavior remains unverified.

The separate repository project check passed 8 of 9 tests. Its project scan flagged 37 missing references under unrelated development tools. See logs/pause-project.txt. No validation thresholds or resource exclusions changed.
