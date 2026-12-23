#!/usr/bin/env python3
"""Static release-contract checks for Relic Rush.

This does not replace Roblox Studio playtests. It verifies repository wiring
and persistence/startup invariants that can be checked without a live server.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
REGISTRY = SRC / "shared" / "network" / "RemoteRegistry.luau"


def fail(message: str) -> None:
    print(f"[FAIL] {message}")
    raise SystemExit(1)


def section_keys(source: str, section_name: str) -> set[str]:
    marker = f"{section_name} = {{"
    start = source.find(marker)
    if start < 0:
        fail(f"RemoteRegistry is missing {section_name} section.")
    end = source.find("\n\t},", start)
    if end < 0:
        fail(f"Could not parse RemoteRegistry.{section_name} section.")
    section = source[start + len(marker):end]
    return set(re.findall(r'^\s*(\w+)\s*=\s*"[^"]+"', section, re.MULTILINE))


def main() -> None:
    if not REGISTRY.is_file():
        fail("RemoteRegistry.luau is missing.")

    registry_source = REGISTRY.read_text(encoding="utf-8")
    remote_functions = section_keys(registry_source, "Functions")
    remote_events = section_keys(registry_source, "Events")

    files = sorted(SRC.rglob("*.luau"))
    if not files:
        fail("No Luau source files were found.")

    referenced_functions: set[str] = set()
    referenced_events: set[str] = set()
    function_owners: dict[str, list[str]] = {}
    direct_server_fireclient: list[str] = []

    for path in files:
        source = path.read_text(encoding="utf-8")
        relative = path.relative_to(ROOT).as_posix()

        referenced_functions.update(re.findall(r"RemoteRegistry\.Functions\.(\w+)", source))
        referenced_events.update(re.findall(r"RemoteRegistry\.Events\.(\w+)", source))

        if relative.startswith("src/server/services/"):
            for name in re.findall(
                r"NetworkUtil\.GetFunction\(RemoteRegistry\.Functions\.(\w+)\)",
                source,
            ):
                function_owners.setdefault(name, []).append(relative)

            if re.search(r"(?<!NetworkUtil)\b\w+:FireClient\s*\(", source):
                direct_server_fireclient.append(relative)

    unknown_functions = sorted(referenced_functions - remote_functions)
    unknown_events = sorted(referenced_events - remote_events)
    if unknown_functions:
        fail("Unknown RemoteFunction references: " + ", ".join(unknown_functions))
    if unknown_events:
        fail("Unknown RemoteEvent references: " + ", ".join(unknown_events))

    duplicates = {name: owners for name, owners in function_owners.items() if len(owners) > 1}
    if duplicates:
        fail("RemoteFunctions have multiple service owners: " + repr(duplicates))

    unhandled = sorted(remote_functions - set(function_owners))
    if unhandled:
        fail("Registered RemoteFunctions have no service handler: " + ", ".join(unhandled))

    if direct_server_fireclient:
        fail("Server services bypass NetworkUtil.FireClient: " + ", ".join(direct_server_fireclient))

    project_path = ROOT / "default.project.json"
    try:
        project = json.loads(project_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        fail(f"default.project.json is invalid: {exc}")

    tree = project.get("tree", {})
    required_roots = {"Workspace", "Lighting", "ReplicatedStorage", "ServerScriptService", "StarterPlayer"}
    missing_roots = sorted(required_roots - set(tree))
    if missing_roots:
        fail("Rojo project is missing DataModel roots: " + ", ".join(missing_roots))

    profile_source = (SRC / "server" / "services" / "ProfileService.luau").read_text(encoding="utf-8")
    if "local CURRENT_SCHEMA_VERSION = 5" not in profile_source:
        fail("Player profile schema version is not incremented for the daily quest and owned-item ledgers.")
    if "ownedItems = {}" not in profile_source or 'if type(raw.ownedItems) ~= "table" then raw.ownedItems = {} end' not in profile_source:
        fail("Owned tool/consumable counts are not initialized and migrated.")
    if "dailyQuestDay = math.floor(os.time() / 86400)" not in profile_source or "raw.dailyRelicNodesHarvested" not in profile_source:
        fail("Daily quest fields are not initialized and migrated.")
    if "unlockedZones = {}," not in profile_source:
        fail("Fresh profiles must not start with Forgotten Wilds unlocked.")
    if "hasHarvestedWildsNode = false" not in profile_source:
        fail("Player profile does not persist the region-specific Wilds excavation milestone.")
    if "if not raw.hasSelectedStarter then" not in profile_source:
        fail("Legacy profile migration must clear Wilds unlock aliases before starter bond.")
    required_profile_invariants = {
        "production DataStore fail-closed": "Refusing to start with volatile player data",
        "session-lock lease acquisition": "acquireSessionLock",
        "session-lock renewal before saves": "renewSessionLock(userId, sessionToken)",
        "profile-store fencing token acquisition": "setProfileSessionFence(userId, sessionToken)",
        "fencing token checked on every profile write": "current._sessionToken ~= sessionToken",
        "profile writes use atomic UpdateAsync": "store:UpdateAsync(\"player_\" .. tostring(userId)",
        "profile save serialization is single-writer": "savingProfiles[userId] = true",
        "Vector3 serialization for placed objects": "serializeProfileForDataStore(profile)",
        "Vector3 restoration on load": "placedObject.position = Vector3.new(x, y, z)",
    }
    for label, needle in required_profile_invariants.items():
        if needle not in profile_source:
            fail("Profile persistence invariant missing: " + label)

    server_init = (SRC / "server" / "init.server.luau").read_text(encoding="utf-8")
    if "Automated QA skipped on production servers." not in server_init:
        fail("Automated QA is not guarded from production servers.")
    if "Automated QA skipped because Studio is using live DataStore mode." not in server_init:
        fail("Studio live DataStore mode must skip synthetic QA rather than touching real player records.")
    if "local qaEnabled = RunService:IsStudio() and ProfileService ~= nil and ProfileService.IsMockMode()" not in server_init:
        fail("Synthetic QA must require Studio and the isolated in-memory profile mock; live DataStore mode must skip it.")
    if "ReleaseGateRunner.Run()" not in server_init or "script.tests.ReleaseGateTestRunner" not in server_init:
        fail("Studio mock startup must automatically execute the focused coordinate and server-authority release gates.")
    if "result.failed > 0 or releaseGateFailed" not in server_init:
        fail("A focused release-gate failure must remain visible in the aggregate QA result.")
    if 'Workspace:SetAttribute("RelicRushServerReady", true)' not in server_init:
        fail("Server readiness flag is not set after successful startup.")

    economy = (SRC / "server" / "services" / "EconomyService.luau").read_text(encoding="utf-8")
    if "RemoteRegistry.Functions.CompleteTutorialStep" in economy:
        fail("EconomyService still registers the duplicate tutorial handler.")

    economy_source = (SRC / "server" / "services" / "EconomyService.luau").read_text(encoding="utf-8")
    for required in ("profile.ownedItems[itemId] = (profile.ownedItems[itemId] or 0) + 1",
                     "function EconomyService.ConsumeOwnedItem", "function EconomyService.GrantOwnedItem"):
        if required not in economy_source:
            fail("Purchased tool/consumable ownership ledger invariant missing: " + required)

    # Merchant remotes must be physically anchored to Brimstone Bob, and base
    # decorations/defenses must use the validated workshop placement transaction.
    if "local function validateMerchantProximity(player: Player)" not in economy_source:
        fail("Merchant actions are missing server-side proximity validation.")
    if economy_source.count("validateMerchantProximity(player)") < 2:
        fail("Both relic sales and merchant purchases must require Brimstone Bob proximity.")
    if 'FindFirstChild("NPC_BrimstoneBob", true)' not in economy_source:
        fail("Merchant proximity validation does not resolve the world merchant.")
    if 'if shopItem.category ~= "Tool" then' not in economy_source:
        fail("Brimstone Bob must reject decorations, defenses, and unsupported item categories.")
    buy_start = economy_source.find("function EconomyService.BuyShopItem")
    buy_end = economy_source.find("function EconomyService.GrantOwnedItem", buy_start)
    buy_section = economy_source[buy_start:buy_end] if buy_start >= 0 and buy_end > buy_start else ""
    if not buy_section or "profile.baseData.placedObjects" in buy_section or "Vector3.new(0, 1, 0)" in buy_section:
        fail("Merchant purchases must not auto-place base objects at a hard-coded position.")
    shop_controller = (SRC / "client" / "controllers" / "ShopController.luau").read_text(encoding="utf-8")
    if 'if item.category ~= "Tool" then' not in shop_controller or "profile.ownedItems[itemId]" not in shop_controller:
        fail("Merchant UI must show only tool items and display the persisted owned-charge count.")
    if 'UIComponents.CreateButton(row, "Preview"' not in shop_controller or "no cosmetic was unlocked" not in shop_controller:
        fail("Cosmetics must remain preview-only until a server-backed unlock/equip flow exists.")
    if 'UIComponents.CreateButton(row, "Unlock"' in shop_controller:
        fail("Cosmetic UI must not claim an unsupported unlock action.")

    base_gadgets = (SRC / "server" / "services" / "BaseService.luau").read_text(encoding="utf-8")
    heist_gadgets = (SRC / "server" / "services" / "HeistService.luau").read_text(encoding="utf-8")
    if "EconomyService.ConsumeOwnedItem(infiltrator, gadgetItemId)" not in base_gadgets:
        fail("Raid gadget deployment does not consume an owned item charge.")
    if "EconomyService.ConsumeOwnedItem(player, toolId)" not in heist_gadgets:
        fail("Heist gadget deployment does not consume an owned item charge.")
    if "(profile.ownedItems[chosenTool] or 0) < 1" not in heist_gadgets:
        fail("Heist start does not require the selected owned gadget.")

    inventory = (SRC / "server" / "services" / "InventoryService.luau").read_text(encoding="utf-8")
    if "RemoteRegistry.Events.ShowNotification" in inventory:
        fail("InventoryService references an unregistered ShowNotification event.")

    region_source = (SRC / "server" / "services" / "RegionService.luau").read_text(encoding="utf-8")
    if 'or profile.hasSelectedStarter then' in region_source:
        fail("Starter relic selection must not grant the paid Sunken Vault region for free.")
    if "Purchase permanent Sunken Vault access for $350" not in region_source:
        fail("Sunken Vault purchase lock/message is missing.")
    if 'if regionId == "ForgottenWilds" or regionId == "WhisperingWilds" then' not in region_source:
        fail("Forgotten Wilds must validate starter bond before saved unlock flags.")
    if "WorldCoordinates.RegionSpawns" not in region_source or "isNearRegionGateway(player, targetRegion)" not in region_source:
        fail("Regional travel must use canonical destinations and require the matching physical gateway.")
    world_coordinates = (SRC / "shared" / "definitions" / "WorldCoordinates.luau").read_text(encoding="utf-8")
    for required in ("ForgottenWilds = {", "SunkenVault = {", "AshenDomain = {", "HollowRealm = {"):
        if required not in world_coordinates:
            fail("Canonical world coordinate family missing: " + required)
    coordinate_test = (SRC / "server" / "tests" / "WorldCoordinateContractTest.luau").read_text(encoding="utf-8")
    for required in ("ForgottenWilds", "SunkenVault", "AshenDomain", "HollowRealm"):
        if required not in coordinate_test:
            fail("Studio coordinate contract is missing region coverage: " + required)
    authority_test = (SRC / "server" / "tests" / "ServerAuthorityContractTest.luau").read_text(encoding="utf-8")
    if 'if not world or Workspace:GetAttribute("RelicRushServerReady") ~= true then' not in authority_test:
        fail("Server-authority tests must use the real server-ready signal after WorldBuilder completes.")
    if "WorldBuildComplete" in authority_test:
        fail("Server-authority tests must not depend on an unset WorldBuildComplete attribute.")
    release_runner = (SRC / "server" / "tests" / "ReleaseGateTestRunner.luau").read_text(encoding="utf-8")
    if "WorldCoordinateContractTest.Run()" not in release_runner or "ServerAuthorityContractTest.Run()" not in release_runner:
        fail("Focused Studio release runner must execute world-coordinate and server-authority contracts.")
    if "coordinateReport.failures" not in release_runner or "coordinateReport.results" in release_runner:
        fail("Release-gate runner must consume the actual WorldCoordinateContractTest report shape.")
    if "ServerAuthorityContractTest.Run()" not in release_runner or "authorityReport.results" not in release_runner:
        fail("Release-gate runner must aggregate the server-authority test results.")

    sentry_service = (SRC / "server" / "services" / "SentryService.luau").read_text(encoding="utf-8")
    for required in ("PathfindingService:CreatePath", "path:ComputeAsync", "path.Blocked:Connect",
                     "AgentCanJump = false", "sentry.model:PivotTo("):
        if required not in sentry_service:
            fail("Sentry navigation integration is missing: " + required)
    if "root.CFrame = CFrame.lookAt" in sentry_service:
        fail("Sentry movement must pivot the complete anchored model, not only its root part.")

    interaction = (SRC / "server" / "services" / "InteractionService.luau").read_text(encoding="utf-8")
    if "validateNPCProximity(player, npcName)" not in interaction:
        fail("NPC rewards are not guarded by server-side proximity validation.")
    for required in ("getVerifiedTutorialStep", "stepNumber > maxAcceptedStep", "profile.completedTutorial = true"):
        if required not in interaction:
            fail("Server-verified tutorial progression invariant missing: " + required)

    onboarding = (SRC / "client" / "controllers" / "OnboardingController.luau").read_text(encoding="utf-8")
    if "OnboardingController.AdvanceStep(completedStep)" not in onboarding:
        fail("Onboarding client does not report server-verifiable milestones.")

    quest_controller = (SRC / "client" / "controllers" / "QuestController.luau").read_text(encoding="utf-8")
    if "tutorialFn:InvokeServer(8)" not in quest_controller:
        fail("Quest Journal does not record the tutorial journal-open milestone.")
    if "NPC_REQUIRED_REGION" not in interaction or "RegionService.CanAccessRegion(player, requiredRegion)" not in interaction:
        fail("Regional NPC interactions are not guarded by unlock progression.")

    exploration = (SRC / "server" / "services" / "ExplorationService.luau").read_text(encoding="utf-8")
    for required in ("validateWorldProximity", "TreasureUrn_", "HourglassAltar", "AltarCore", "CryptRelicPlinth",
                     "validateRegionAccess", "LORE_REGION_REQUIREMENTS", "CACHE_REGION_REQUIREMENTS"):
        if required not in exploration:
            fail("Exploration proximity/progression invariant missing: " + required)

    dungeon = (SRC / "server" / "services" / "DungeonCombatService.luau").read_text(encoding="utf-8")
    for required in ("validateDungeonAccess", "validateDungeonProximity", "DUNGEON_WORLD_TARGETS",
                     "getDungeonTargetPosition", "isDungeonPuzzleSolved(player, guardian.dungeonId)",
                     "isDungeonPuzzleSolved(player, dungeonId)", "Guardian_DruidGolem_Model",
                     "SingularityReliquary"):
        if required not in dungeon:
            fail("Dungeon access/puzzle/proximity invariant missing: " + required)

    base_service = (SRC / "server" / "services" / "BaseService.luau").read_text(encoding="utf-8")
    if "getPlotFolder(EconomyConfig.PLOT_COUNT)" not in base_service:
        fail("Base plots can be assigned before the complete Base District exists.")
    for required in ("local function isFiniteNumber(value: number): boolean",
                     "not isFiniteNumber(position.X)", "not isFiniteNumber(position.Y)",
                     "not isFiniteNumber(position.Z)", "if not isFiniteNumber(rotationY) then",
                     "if not isFiniteNumber(newRotationY) then"):
        if required not in base_service:
            fail("Base placement must reject non-finite coordinates and rotations: " + required)
    for required in ("profile.baseData.plotAssigned = true", "profile.baseData.hasCollectedTribute = true",
                     "profile.baseData.hasPlacedDefense = true"):
        if required not in base_service:
            fail("Persisted tutorial milestone write missing: " + required)

    quest_service = (SRC / "server" / "services" / "QuestService.luau").read_text(encoding="utf-8")
    if "profile.dailyRelicNodesHarvested," not in quest_service:
        fail("Quest progress updates do not replicate daily excavation progress.")
    quest_client = (SRC / "client" / "init.client.luau").read_text(encoding="utf-8")
    if "currentProfile.dailyRelicNodesHarvested = dailyRelicNodesHarvested" not in quest_client:
        fail("Client does not apply daily excavation progress updates.")
    for required in ("BaseRaidAlert", "CombatDamageDealt", "PvPZoneStateChanged"):
        if f"RemoteRegistry.Events.{required}" not in quest_client:
            fail("Client remote listener missing: " + required)
    hud_controller = (SRC / "client" / "controllers" / "HUDController.luau").read_text(encoding="utf-8")
    for required in ("function HUDController.SetPvPState", "function HUDController.ShowCombatDamage"):
        if required not in hud_controller:
            fail("HUD combat feedback method missing: " + required)
    for required in ("resetDailyQuestsIfNeeded", "dailyRelicNodesHarvested >= 2",
                     'profile.claimedQuests["repeatable_tribute_collect"] = nil',
                     'eventDetail == "ForgottenWilds"',
                     "profile.hasHarvestedWildsNode or profile.discoveredCaches["):

        if required not in quest_service:
            fail("Daily/repeatable quest invariant missing: " + required)
    if 'profile.completedQuests["quest_vault_breach"] = true' not in quest_service:
        fail("Raid extraction event does not complete the vault-breach quest.")
    if "for _, player in ipairs(Players:GetPlayers()) do" not in quest_service:
        fail("Quest initialization does not evaluate already-connected players.")

    if 'QuestService.RecordEvent(player, "income_collected")' not in base_service:
        fail("Base income collection is not connected to quest events.")
    if 'QuestService.RecordEvent(infiltrator, "raid_started")' not in base_service or 'QuestService.RecordEvent(infiltrator, "raid_extracted")' not in base_service:
        fail("Base raid start/extraction are not connected to quest events.")
    exploration_source = (SRC / "server" / "services" / "ExplorationService.luau").read_text(encoding="utf-8")
    if 'QuestService.RecordEvent(player, "node_harvested", nodeInfo.zoneId)' not in exploration_source:
        fail("Relic node harvest is not connected to daily quest events.")

    base = (SRC / "server" / "services" / "BaseService.luau").read_text(encoding="utf-8")
    if 'if zoneId == "ForgottenWilds" and (not profile.hasSelectedStarter' not in base:
        fail("Zero-cost Zone Map requests can bypass the Forgotten Wilds starter gate.")
    for required in ("function BaseService.TriggerDecoyTrap", "session.decoyTriggered = true",
                     'placedModel:GetAttribute("ItemId") == "defense_decoy_coffer"',
                     "if nearestDistance > 16 then",
                     "NetworkUtil.GetFunction(RemoteRegistry.Functions.TriggerDecoyTrap)"):
        if required not in base:
            fail("Decoy trap ownership/proximity/once-only invariant missing: " + required)
    client_init_source = (SRC / "client" / "init.client.luau").read_text(encoding="utf-8")
    if 'prompt.Name == "DecoyCofferPrompt" then\n\t\tlocal decoyFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.TriggerDecoyTrap)' not in client_init_source:
        fail("Decoy Coffer prompt does not call its dedicated server action.")
    if 'prompt.Name == "DecoyCofferPrompt" then\n\t\tlocal siphonFn' in client_init_source:
        fail("Decoy Coffer prompt is incorrectly wired to the regular siphon action.")
    for required in ("validateCofferProximity", "targetPlotIndex", "session.phase == \"CofferBreached\"",
                     'session.phase = "Repelled"', "if os.time() >= session.deadlineTime then"):
        if required not in base:
            fail("Raid/coffer server validation invariant missing: " + required)
    if "Check 60c: Raid Deadline Is Enforced Server-Side" not in (SRC / "server" / "tests" / "VerticalSliceTestRunner.luau").read_text(encoding="utf-8"):
        fail("Studio QA does not test expired raid extraction.")

    heist = (SRC / "server" / "services" / "HeistService.luau").read_text(encoding="utf-8")
    for required in ("NPC_VanceShadow", "SecurityConsoleDesk", "validateWorldProximity",
                     "local activeHeistOwner: number? = nil", "HEIST_SETUP_TIMEOUT_SECONDS = 180",
                     "activeHeistOwner = player.UserId", "releaseHeistOwnership(player.UserId)"):
        if required not in heist:
            fail("Heist proximity/session lifecycle invariant missing: " + required)

    world = (SRC / "server" / "world" / "WorldBuilder.luau").read_text(encoding="utf-8")
    if "interactionService.InteractNPC(player" in world:
        fail("WorldBuilder still duplicates NPC rewards on prompt open.")

    exploration_init = (SRC / "server" / "services" / "ExplorationService.luau").read_text(encoding="utf-8")
    server_init_source = server_init
    if "function ExplorationService.StartWorldSystems()" not in exploration_init:
        fail("Exploration world systems do not expose post-build startup.")
    if "WorldBuilder.Build(HeistService, ExplorationService, RegionService, InteractionService, DungeonCombatService)\n\tExplorationService.StartWorldSystems()" not in server_init_source:
        fail("Exploration systems are not started after WorldBuilder completes.")

    print("[PASS] Rojo project JSON and required DataModel roots")
    print(f"[PASS] {len(remote_functions)} RemoteFunctions have exactly one service owner")
    print(f"[PASS] {len(remote_events)} registered RemoteEvents; all references resolve")
    print("[PASS] Server event delivery uses NetworkUtil.FireClient")
    workflow = (ROOT / ".github" / "workflows" / "roblox-validation.yml").read_text(encoding="utf-8")
    if "tools/validate_place_artifact.py" not in workflow or "Inspect built Roblox place hierarchy" not in workflow:
        fail("CI must inspect the built Roblox place hierarchy and script payloads before artifact upload.")

    print("[PASS] Merchant proximity, tool-only shop, persisted owned charges, and truthful cosmetic preview")
    print("[PASS] Canonical regional coordinates, physical gateway travel, and Studio release contracts")
    print("[PASS] Roblox-native sentry pathfinding, blocked-path recovery, and full-model movement")
    print("[PASS] Combat damage and contested PvP HUD feedback")
    print("[PASS] Built Roblox place hierarchy and script-payload validation")
    print("[PASS] Production profile persistence, session locks, and Vector3 encoding")
    print("[PASS] Startup readiness / production QA guards")
    print("[PASS] Tutorial and milestone notification wiring")
    print(f"Validated {len(files)} Luau source files.")
    print("NOTE: Roblox Studio multiplayer/runtime tests remain a separate release gate.")


if __name__ == "__main__":
    main()
