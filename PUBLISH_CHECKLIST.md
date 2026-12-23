# Relic Rush — Publish Acceptance Checklist

**Release channel:** internal Release Candidate  
**Current project branch:** `main`  
**Place artifact:** `RelicRush.rbxlx` (Rojo build)  
**Important:** A successful source build is not proof of a successful Roblox runtime session. Do not switch the experience to public until every required Studio and staging-server gate below is complete.

## 1. Automated repository gates

- [x] Static source-contract validation (registered remotes, single ownership, valid references, server delivery wrapper, startup, persistence, proximity, progression, and quest wiring).
- [x] Compile every `.luau` source file with the pinned Luau compiler.
- [x] Build `RelicRush.rbxlx` using the pinned Rojo CLI.
- [x] Inspect the generated `.rbxlx` XML, required hierarchy, and non-empty script payloads.
- [x] Upload the inspected build artifact from GitHub Actions.
- [x] Repeat all gates against the merged release commit (`225a74958f057a11ac2b424b1c1a13aaf39a905c`); post-merge GitHub Actions run `50773393789` completed successfully.

## 2. Import and boot in Roblox Studio

- [ ] Download the `RelicRush.rbxlx` artifact produced by the final successful workflow run and open it in Roblox Studio.
- [ ] Check the Output window from a clean server start. Every critical subsystem must initialize successfully; there must be no `RelicRushStartupFailure` attribute.
- [ ] Confirm `Workspace.RelicRushServerReady == true` only after the five-region world and required services finish initializing.
- [ ] Confirm the world contains the Forgotten Market, Forgotten Wilds, Empire/Ashen Domain, Obsidian Outpost/Sunken Vault, Celestial Rift/Hollow Realm, 20 plots, dungeon landmarks, and exploration nodes.
- [ ] Confirm the focused coordinate contract validates region arrivals, return portals, highways/causeways, lore/caches, sentry patrols, and all configured relic nodes at their actual world positions.
- [ ] In Studio mock mode, confirm server startup automatically runs `ReleaseGateTestRunner` before the broader diagnostic suite and `Workspace.RelicRushQAFailed == false`; save the Output report following [docs/STUDIO_RELEASE_GATE_PROCEDURE.md](docs/STUDIO_RELEASE_GATE_PROCEDURE.md).
- [ ] Run the legacy `VerticalSliceTestRunner` as a diagnostic only; its mock fixtures predate the current proximity gates, so do not treat it as the release sign-off suite. Modernize any failing fixture before making it a required gate.
- [ ] Confirm synthetic QA is skipped whenever Studio uses live DataStore mode; the automatic QA gate must require `RunService:IsStudio()` and `ProfileService.IsMockMode()`.
- [ ] Confirm the built-in mock-mode QA run does not leave test-only objects or player state in the live play session.

## 3. Persistence and server-session safety

- [ ] In a private staging experience, enable and verify the required Roblox DataStore API access. Test with the actual published experience/universe, not only isolated Studio mock mode.
- [ ] Join, select a starter relic, collect currencies, modify a base, leave, and rejoin. Confirm every item, balance, unlock, quest flag, and placed-object position persists.
- [ ] Verify placed-object `Vector3` coordinates round-trip without shifting or resetting.
- [ ] Test two servers attempting to load the same test account/session. Only one session may own the profile; the second must be denied safely.
- [ ] Test a slow or failing DataStore read/write. The server must not replace saved progress with a blank profile.
- [ ] Test ordinary PlayerRemoving and graceful server shutdown. Confirm profiles are flushed and session locks are released or expire safely.
- [ ] Verify autosave and recovery logs do not produce repeated DataStore errors or profile-lock churn.

## 4. Progression, economy, and quests

- [ ] Complete the nine onboarding steps in order. Attempt to spoof a later step through the client and confirm the server rejects it.
- [ ] Verify the Forgotten Wilds remains locked until a starter relic is selected and that legacy profiles do not receive a free unlock.
- [ ] Harvest a dynamic node in the Wilds. Confirm the Wilds progression quest completes only for a Wilds harvest (or its documented offering cache).
- [ ] Harvest two dynamic nodes in a server day. Confirm Daily Excavation shows 1/2 then 2/2, awards once, and resets after the day boundary.
- [ ] Place a base item, slot a relic, collect tribute, place a defence, and upgrade the workshop. Confirm the corresponding progression quests update.
- [ ] Collect tribute twice on separate occasions. Confirm Repeatable Tithe cannot be claimed twice from one collection and re-arms after the next successful collection.
- [ ] Start a rival raid, siphon tribute, and extract. Confirm raid quests update only on the correct actions and the daily raid objective resets.
- [ ] Verify quest rewards are paid once per claim cycle and no remote request can award a reward for an incomplete objective.

## 5. Regions, dungeons, raids, and heists

- [ ] Test region gates using both valid and invalid progression states, including all region aliases.
- [ ] Confirm NPC first-visit rewards are paid once, only when the player is near the NPC and has unlocked that region. Confirm opening a dialogue does not charge or reward twice.
- [ ] Test regional lore, caches, urns, and altars from the correct location and from a remote location. Remote attempts must fail without changing balances.
- [ ] Solve all dungeon puzzles in sequence. Confirm a player cannot damage the guardian before solving the puzzle or claim the vault from a remote location.
- [ ] Defeat each dungeon guardian, claim its vault reward, and verify rewards cannot be claimed repeatedly from one defeat.
- [ ] Test Vance briefing, heist launch, terminal proximity, objective pickup, all three extraction routes, timer expiry, death, abort, and reward protection.
- [ ] Test rival raids with two real players. Verify only uncollected tribute can be siphoned, the amount stays within the configured percentage, the coffer must be approached, and extraction must occur at the target plot perimeter.
- [ ] Test the no-tribute case, target disconnect, cooldown, full plot capacity, and raid timeout.
- [ ] Confirm player-versus-player damage remains restricted to the designated PvP Crucible.

## 6. Multiplayer, devices, and performance

- [ ] Run a two-client Studio server test for the full onboarding, economy, collection, raid, and heist loops.
- [ ] Verify all four sentries patrol around a temporary obstacle using Roblox navigation paths; confirm their full anchored models move as one unit and blocked paths are recomputed without repeated errors.
- [ ] Run a multi-client plot-allocation test. No two players may receive the same plot; the server must reject admission when all 20 plots are occupied.
- [ ] Verify remote event/function ordering, late-joining clients, respawns, and disconnects.
- [ ] Test desktop, touch/mobile, and controller input where enabled. All prompts, buttons, dialogue panels, journal cards, and HUD overlays must remain usable.
- [ ] Check frame rate, memory, loading time, streaming, and replication with a realistic player count on low-end hardware.
- [ ] Check for persistent Output errors, stuck prompts, invisible rewards, broken respawns, and unbounded effects/instances.

## 7. Roblox experience settings and public release

- [ ] Confirm the experience owner/group, place, and universe are the intended production targets.
- [ ] Set the experience's maximum player count to match the 20-plot design.
- [ ] Complete Roblox content maturity questionnaire, privacy/compliance disclosures, and all current platform-required settings.
- [ ] Add final experience name, description, genre/category, icon, thumbnails, and supported-device settings.
- [ ] Review all meshes, textures, audio, fonts, and other assets for ownership/licensing and platform compliance.
- [ ] Review monetization, paid items, passes, developer products, and purchase flows. Confirm no test products or test prices remain.
- [ ] Publish to a private staging experience first. Re-run Sections 2–6 against the published staging build.
- [ ] Keep staging logs and record the final passing build commit and artifact hash.
- [ ] Only then publish the approved place to the public experience and perform a live smoke test.

## Release decision

**Current status:** internal Release Candidate. Automated source validation, Luau compilation, Rojo build, and artifact upload have passed on a prior checkpoint. Studio runtime (including the focused ReleaseGateTestRunner), real DataStore/session contention, real multiplayer/device acceptance, experience metadata/compliance, and public publishing remain external release gates.

A build is publish-approved only when all required items in Sections 2–7 are checked and the final commit has a green CI run.
