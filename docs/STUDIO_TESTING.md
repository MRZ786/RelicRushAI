# Relic Rush Studio Testing

## Normal Studio QA (safe default)

The project defaults to an isolated in-memory profile store whenever Roblox Studio is running. The server then runs the synthetic vertical-slice QA suite against its mock profiles. This keeps the suite's fixed test UserIds away from published player records.

On a normal Studio Play session, check the Output window for:

- `[ProfileService] Studio QA isolation enabled; using an in-memory store.`
- `[ServerInit] QA RESULT: ...`

The test suite must report zero failures before the build advances to multiplayer verification.

## Explicit live DataStore test mode

Use a **dedicated test experience / test universe**, never the production experience, for real persistence tests.

1. Publish the current branch to the test experience, not the production place.
2. Enable Studio Access to API Services for that test experience.
3. In Studio's Command Bar, before starting the server simulation, set the DataModel attribute:

   ```lua
   game:SetAttribute("RelicRushEnableStudioDataStore", true)
   ```

4. Start a fresh server simulation and confirm Output contains:
   `[ProfileService] Explicit Studio live-DataStore test mode enabled.`
5. Confirm Output also says synthetic mutating QA was skipped. This is deliberate: the automated test runner creates fake players and must never run against real DataStore records.
6. Use dedicated test accounts and disposable test profiles to verify save, rejoin, session lease renewal, shutdown save, and recovery after a failed load.

When the attribute is absent or false, Studio uses the mock store. When the attribute is true, DataStore failures are fatal; the game must not silently switch back to mock persistence.

## Multiplayer verification

Use Roblox Studio's multi-client test (at least two clients) for ordinary gameplay. Verify player allocation, profile isolation, remote-event replication, region travel, raids, heists, combat, base placement, reconnect, and leaving during a save. Capture the Output logs and screenshots with the QA run.

Do not test live persistence on real player accounts or the production universe.
