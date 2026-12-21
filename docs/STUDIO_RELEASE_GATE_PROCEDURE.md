# Relic Rush — Studio Release-Gate Procedure

This document describes the focused, non-mutating Studio checks integrated into the release-candidate branch. These checks supplement the CI source/rojo build; they do not replace live gameplay and multiplayer testing.

## What the focused runner verifies

`ReleaseGateTestRunner` runs:
- The four-region world-coordinate contract test: Wilds, Sunken Vault, Ashen Domain and Hollow Realm.
- Server-authority rejection paths for remote-only NPC/starter interaction, region travel, heist start, terminal access, base raids, coffer siphon and raid extraction.
- Unknown relic-node rejection.
- Placement rejection for NaN and infinite coordinates, plus acceptance of a valid in-bounds vector.

The security contract test deliberately sends requests from a synthetic player with no character. These requests must be rejected without mutating a profile, awarding currency or firing client notifications.

## Studio execution

1. Check out `integration/relic-rush-release-candidate-20261221` (or the merged release-candidate commit) in a dedicated worktree and sync that exact revision into Roblox Studio using the existing Rojo workflow. Do not mix it with an older local worktree.
2. Use a local Studio test server with the full server services and `WorldBuilder` initialized.
3. Ensure the profile service reports Studio mock mode. The runner refuses to execute against a real DataStore. If Studio API access is configured so that the real DataStore probe succeeds, do not run the mutating legacy suite against real player data; use an isolated test environment.
4. After `Workspace.RelicRushServerReady` becomes `true` and the world is visible, open the **server** Command Bar and run:

```lua
local runner = require(game.ServerScriptService.RelicRush.tests.ReleaseGateTestRunner)
local report = runner.Run()
print(string.format("Release gate: %d passed, %d failed", report.passed, report.failed))
assert(report.failed == 0, "Relic Rush focused Studio release gates failed")
```

5. Save the Output log and the full test report as release evidence.

## Current limitations

- This suite has not been run in Studio by the repository automation. A passing Luau compile and Rojo place build only prove the source parses and the project assembles.
- The older `VerticalSliceTestRunner` contains legacy fixtures written before the proximity/authority changes. It is not the release sign-off runner until those fixtures are modernized against real prompts, characters and player instances.
- The focused tests do not validate visual polish, mobile controls, DataStore persistence under live API access, two-player raid concurrency, heist gameplay, performance, moderation settings or Roblox publishing configuration. Those remain manual release gates and must be evidenced separately.
