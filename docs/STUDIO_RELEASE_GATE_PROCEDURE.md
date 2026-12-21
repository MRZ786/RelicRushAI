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

1. Open the latest `main` commit in a dedicated local worktree and sync that exact revision into Roblox Studio using the existing Rojo workflow. Do not mix it with an older local worktree.
2. Use a local Studio test server with the full server services and `WorldBuilder` initialized.
3. Keep the ProfileService on its isolated in-memory mock store for automated QA. Startup checks both `RunService:IsStudio()` and `ProfileService.IsMockMode()` before running any synthetic-player suite. When Studio API access resolves to a live DataStore mode, all automatic synthetic QA is skipped; do not override that safety gate or run mock fixtures against real player records.
4. After `Workspace.RelicRushServerReady` becomes `true` and the world is visible, the server automatically runs `ReleaseGateTestRunner` first, then the broader legacy vertical-slice suite. Check the server Output for both reports and confirm `Workspace.RelicRushQAFailed == false`.
5. To rerun the focused, non-mutating suite manually, open the **server** Command Bar and run:

```lua
local runner = require(game.ServerScriptService.RelicRush.tests.ReleaseGateTestRunner)
local report = runner.Run()
print(string.format("Release gate: %d passed, %d failed", report.passed, report.failed))
assert(report.failed == 0, "Relic Rush focused Studio release gates failed")
```

6. Save the Output log and the full test report as release evidence.

## Current limitations

- The repository CI cannot launch Roblox Studio. A passing Luau compile and Rojo place build only prove the source parses and the project assembles; the automatic Studio test run still needs owner-side execution and saved Output evidence.
- The older `VerticalSliceTestRunner` contains legacy fixtures written before the proximity/authority changes. It is not the release sign-off runner until those fixtures are modernized against real prompts, characters and player instances.
- The focused tests do not validate visual polish, mobile controls, DataStore persistence under live API access, two-player raid concurrency, heist gameplay, performance, moderation settings or Roblox publishing configuration. Those remain manual release gates and must be evidenced separately.
