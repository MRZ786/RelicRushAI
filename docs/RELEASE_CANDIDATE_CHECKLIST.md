# Relic Rush — Release Candidate Checklist

This checklist separates verified repository/build checks from checks that only Roblox Studio and the experience owner can perform.

## 1. Automated repository and build checks

- [x] Source guards pass in GitHub Actions.
- [x] Luau compiler is pinned and all source files compile.
- [x] Rojo builds a `.rbxlx` place file.
- [x] Post-build inspection parses the Roblox XML and checks required server/client/shared scripts.
- [ ] Review the latest CI run on the current branch head and confirm every job is green.

## 2. Studio smoke test (isolated mock DataStore)

Open the latest `.rbxlx` build in Roblox Studio. Do not publish it over the production place for testing.

- [ ] Server starts with `RelicRushServerReady = true`.
- [ ] Output contains `[ProfileService] Studio QA isolation enabled; using an in-memory store.`.
- [ ] The vertical-slice runner completes with **0 failed assertions** (the current runner contains 133 assertion calls).
- [ ] The Output window has no uncaught red errors after the QA suite and world builders finish.
- [ ] The character spawns at the Forgotten Market spawn and can move, jump, and interact.
- [ ] HUD appears with loaded Cash, Shards, inventory, quests, and region label.
- [ ] Starter relic selection and the full 9-step onboarding work; each step is backed by a server-recorded milestone, cannot be skipped by a forged remote request, and skip awards the bonus once.
- [ ] Three treasure urns have cooldowns; invalid urn IDs and requests from outside the physical urn radius cannot grant rewards.
- [ ] Base placement, moving, removal/refund, relic slotting, passive income, and collection work.
- [ ] Heist routes, terminal, alarm, extraction, combat, guardian rewards, and PvP state work.
- [ ] Base raids require reaching the target coffer, obey the siphon cap, and require leaving through the server-verified perimeter ring to extract.
- [ ] Dungeon runes/plates require physical proximity and valid indices; vault rewards remain claimable when inventory is full and deliver the relic before clearing the boss claim.
- [ ] Merchant purchases and relic sales require proximity to Brimstone Bob; starter relic selection requires Elder Corvus proximity.
- [ ] Regional travel requires the matching physical gateway; urns, nodes, caches, lore, NPC rewards, altar interactions, and dungeon objects enforce their server-side interaction ranges.
- [ ] Base defenses, alerts, decoy, sentry, raid cooldowns, region unlocks, discovery nodes, quests, milestones, and rebirth work.

Record the Studio output log and screenshots for any failing assertion or visible issue.

## 3. Two-client multiplayer

Use Studio's local server test with at least two clients.

- [ ] Both clients receive independent profiles and separate base plots.
- [ ] One client cannot read, edit, or raid its own plot through forged target IDs.
- [ ] A raid started by one client alerts the correct target client and transfers no permanent inventory items.
- [ ] PvP damage, health updates, safe-zone exit, respawn, and reward handling replicate correctly.
- [ ] Heist, loot, quest, profile, and region events reach the correct client only.
- [ ] Joining and leaving during profile load or save does not duplicate profiles or lose progress.
- [ ] Rejoining returns the expected profile and plot.

## 4. Live DataStore test (dedicated test universe only)

Follow the opt-in procedure in `STUDIO_TESTING.md`. Never run synthetic QA against production player records.

- [ ] Test profile can be created, saved, and loaded on a second server.
- [ ] A second server cannot acquire an unexpired profile session.
- [ ] Autosave renews the session lease.
- [ ] Graceful shutdown saves the profile and releases the lock.
- [ ] A failed save retains the lock until lease expiry rather than exposing stale data.
- [ ] Legacy profile records migrate without losing inventory, currencies, quests, base placements, vault items, rebirth state, or milestones.
- [ ] Vector3 placement coordinates survive save/rejoin round-trip.

## 5. Device, visual, and performance QA

- [ ] Desktop keyboard/mouse layout and interactions are usable.
- [ ] Mobile touch controls, prompts, HUD scaling, and safe areas are usable.
- [ ] Console/gamepad navigation and input bindings work.
- [ ] Lighting, shadows, atmosphere, material readability, and all region transitions look correct.
- [ ] Sound effects and zone ambience work and settings persist during the session.
- [ ] Merchant raid gadgets grant persistent charges and consume them on deployment; cosmetics are clearly marked preview-only until purchase/equip is implemented.
- [ ] NPC reward and starter-selection remotes reject interactions outside the NPC prompt range; showcase IDs must belong to the player's inventory; heist starts require the Vance briefing location.
- [ ] Lore, cache, treasure urn, discovery-node, dungeon puzzle/vault, terminal, merchant, regional gateway, coffer-collection, coffer-siphon, and raid-extraction interactions all enforce their intended server-side physical proximity.
- [ ] Measure frame rate and memory in the largest populated zone and a two-client raid.
- [ ] Streaming does not hide essential prompts, gates, portals, or active combat targets.

## 6. Roblox publishing checklist

- [ ] Confirm the target universe and place IDs in Studio before publishing.
- [ ] Confirm owner/group permissions and publish access.
- [ ] Set experience title, description, icon, thumbnails, genre, and supported devices.
- [ ] Complete Roblox maturity/content questionnaire and policy review.
- [ ] Review all gamepasses, developer products, prices, and purchase handling; disable monetization features that are not fully tested.
- [ ] Confirm DataStore/API access and production settings for the final universe.
- [ ] Publish a private test version first, verify the live server, then decide when to make the experience public.
- [ ] Save the final published version ID and rollback plan.

## Release sign-off

A green CI build is not a substitute for Studio runtime and live DataStore tests. Do not mark the experience publish-ready until Sections 2–6 have been completed and their evidence reviewed.