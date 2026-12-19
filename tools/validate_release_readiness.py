#!/usr/bin/env python3
"""Fast source-level release guards for Relic Rush.

This does not replace Roblox Studio playtests or publish validation. It catches
repository structure and safety regressions before a build reaches Studio.
"""
from __future__ import annotations

import json
import re
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
failures: list[str] = []
checks = 0


def check(name: str, condition: bool, detail: str) -> None:
    global checks
    checks += 1
    if condition:
        print(f"[PASS] {name}")
    else:
        failures.append(f"{name}: {detail}")
        print(f"[FAIL] {name}: {detail}")


def read(path: str) -> str:
    file_path = ROOT / path
    if not file_path.is_file():
        failures.append(f"Missing required file: {path}")
        print(f"[FAIL] Required file exists: {path}")
        return ""
    return file_path.read_text(encoding="utf-8")


project_text = read("default.project.json")
try:
    project = json.loads(project_text)
    check("Rojo project JSON parses", True, "")
except json.JSONDecodeError as exc:
    project = {}
    check("Rojo project JSON parses", False, str(exc))

required_paths = [
    "src/client/init.client.luau",
    "src/client/controllers/HUDController.luau",
    "src/client/controllers/NavigationController.luau",
    "src/server/init.server.luau",
    "src/server/services/ProfileService.luau",
    "src/server/services/TransactionService.luau",
    "src/server/services/InventoryService.luau",
    "src/server/services/BaseService.luau",
    "src/server/services/HeistService.luau",
    "src/server/services/DungeonCombatService.luau",
    "src/server/world/WorldBuilder.luau",
    "src/server/tests/VerticalSliceTestRunner.luau",
    "src/shared/network/NetworkUtil.luau",
    "src/shared/network/RemoteRegistry.luau",
    "src/shared/definitions/RelicDefinitions.luau",
    "src/shared/definitions/EconomyConfig.luau",
]
for path in required_paths:
    checks += 1
    if (ROOT / path).is_file():
        print(f"[PASS] Required module exists: {path}")
    else:
        failures.append(f"Missing required module: {path}")
        print(f"[FAIL] Required module exists: {path}")

tree = project.get("tree", {}) if isinstance(project, dict) else {}
for key, expected in (
    ("ReplicatedStorage", "src/shared"),
    ("ServerScriptService", "src/server"),
    ("StarterPlayer", "src/client"),
):
    # The project uses a nested DataModel mapping; search its serialized text
    # as well as parsed JSON to avoid depending on optional Rojo schema details.
    check(
        f"Rojo mapping contains {expected}",
        expected in project_text,
        f"{key} is not mapped to {expected}",
    )

profile = read("src/server/services/ProfileService.luau")
network_util = read("src/shared/network/NetworkUtil.luau")
interaction_service = read("src/server/services/InteractionService.luau")
region_service = read("src/server/services/RegionService.luau")
exploration_service = read("src/server/services/ExplorationService.luau")
base_service = read("src/server/services/BaseService.luau")
dungeon_service = read("src/server/services/DungeonCombatService.luau")
heist_service = read("src/server/services/HeistService.luau")
world_builder = read("src/server/world/WorldBuilder.luau")
quest_controller = read("src/client/controllers/QuestController.luau")
server = read("src/server/init.server.luau")
tests = read("src/server/tests/VerticalSliceTestRunner.luau")
economy_service = read("src/server/services/EconomyService.luau")
interaction_service = read("src/server/services/InteractionService.luau")
base_service = read("src/server/services/BaseService.luau")
inventory_service = read("src/server/services/InventoryService.luau")
heist_service = read("src/server/services/HeistService.luau")
region_service = read("src/server/services/RegionService.luau")
onboarding_controller = read("src/client/controllers/OnboardingController.luau")
quest_controller = read("src/client/controllers/QuestController.luau")
world_builder = read("src/server/world/WorldBuilder.luau")
shop_controller = read("src/client/controllers/ShopController.luau")
types_source = read("src/shared/types/CommonTypes.luau")
base_service_source = base_service
exploration_service = read("src/server/services/ExplorationService.luau")
gitignore = read(".gitignore")
rokit = read("rokit.toml")

check(
    "Rojo build version is pinned",
    'rojo = "rojo-rbx/rojo@7.8.0"' in rokit,
    "The Rojo CLI version must be pinned for reproducible builds.",
)
check(
    "CI inspects the built Roblox place before artifact upload",
    "tools/validate_place_artifact.py" in read(".github/workflows/release-readiness.yml")
    and "validate_place_artifact.py" in read(".github/workflows/release-readiness.yml")
    and (ROOT / "tools" / "validate_place_artifact.py").is_file(),
    "CI must parse the generated .rbxlx and verify critical scripts are embedded before upload.",
)
check(
    "CI compiles all Luau source with pinned compiler",
    "luau-lang/luau" in read(".github/workflows/release-readiness.yml")
    and 'ref: "0.751"' in read(".github/workflows/release-readiness.yml")
    and "Luau.Compile.CLI" in read(".github/workflows/release-readiness.yml")
    and "luau-compile" in read(".github/workflows/release-readiness.yml"),
    "The release pipeline must syntax-compile every Luau source file with a pinned compiler.",
)


check(
    "Profile saves use atomic UpdateAsync",
    "store:UpdateAsync" in profile and "SetAsync" not in profile,
    "Profile persistence must use guarded atomic updates, not blind overwrites.",
)
check(
    "Profile envelopes carry session leases",
    "PROFILE_ENVELOPE_FORMAT" in profile
    and "SESSION_LOCK_TTL" in profile
    and "expiresAt" in profile
    and "sessionToken" in profile,
    "Session lock/lease metadata is incomplete.",
)
check(
    "Profile lock ownership is verified before save",
    "raw.session.token ~= sessionToken" in profile,
    "A server must never overwrite a profile after losing its session lock.",
)
check(
    "Repeated autosave failure stops unsaved gameplay",
    "Ending %s's session because persistent saving failed after 3 attempts." in profile
    and 'player:Kick("Your progress could not be saved safely.' in profile,
    "Players must not continue indefinitely after persistent profile saves repeatedly fail.",
)
check(
    "Duplicate concurrent profile loads are serialized",
    "loadingProfiles" in profile and "while loadingProfiles[userId] do" in profile,
    "The same user must not race two profile acquisitions during startup.",
)
check(
    "Legacy profile sub-tables are normalized",
    'if type(raw.baseData) ~= "table" then raw.baseData = {} end' in profile
    and 'if type(raw.currencies) ~= "table" then raw.currencies = {} end' in profile,
    "A partial legacy record must be repaired before fields are accessed.",
)
check(
    "Base placement Vector3 values are DataStore-safe",
    "serializeProfile" in profile
    and "Vector3.new(x, y, z)" in profile
    and "serializedObject.position" in profile,
    "Runtime Vector3 placement positions must be encoded as numeric x/y/z records.",
)
check(
    "Studio mock storage is isolated",
    "RunService:IsStudio()" in profile
    and "In-memory profile storage is forbidden outside Roblox Studio." in profile,
    "The in-memory store must never be used in a published server.",
)
check(
    "Studio live DataStore testing requires explicit opt-in",
    'game:GetAttribute("RelicRushEnableStudioDataStore") == true' in profile,
    "Studio should default to mocks and require an explicit attribute for real DataStore tests.",
)
check(
    "Synthetic QA is skipped when Studio live DataStore mode is enabled",
    "ProfileService.IsMockMode()" in server
    and "synthetic mutating QA was skipped" in server,
    "Synthetic test users must never be run against real player DataStore records.",
)
check(
    "Production startup fails when persistence is unavailable",
    "Production startup blocked: persistent player-data storage is not available." in profile,
    "Do not start a production server with temporary player-data storage.",
)
check(
    "Server readiness defaults to false",
    'game:SetAttribute("RelicRushServerReady", false)' in server,
    "Readiness must remain false until required subsystems initialize.",
)
check(
    "Server publishes a profile snapshot after successful load",
    "notifyProfileLoaded(player, profile)" in profile
    and "RemoteRegistry.Events.ProfileUpdated" in profile,
    "The client must be notified when a real player profile finishes loading.",
)
client = read("src/client/init.client.luau")
hud = read("src/client/controllers/HUDController.luau")
for event_name, display_check in (
    ("BaseRaidAlert", 'ShowToast('),
    ("CombatDamageDealt", "ShowCombatDamage"),
    ("PvPZoneStateChanged", "SetPvPState"),
):
    event_pattern = rf"local (\w+) = NetworkUtil\.GetEvent\(RemoteRegistry\.Events\.{event_name}\)\s*\n\s*\1\.OnClientEvent:Connect"
    has_listener = re.search(event_pattern, client) is not None
    check(
        f"Client handles {event_name}",
        has_listener and display_check in (client + hud),
        f"The {event_name} event needs a client listener and visible UI handling.",
    )
check(
    "Client retries the initial profile fetch and remote acquisition",
    "maxAttempts = 15" in read("src/client/init.client.luau")
    and "getProfileFn: RemoteFunction? = nil" in read("src/client/init.client.luau")
    and "RemoteFunction):InvokeServer()" in read("src/client/init.client.luau"),
    "A transient missing remote or nil profile response must not permanently leave the HUD uninitialized.",
)
check(
    "Critical startup errors block the server",
    "if criticalFailure then" in server
    and 'game:SetAttribute("RelicRushServerReady", true)' in server,
    "Critical subsystem failures must prevent readiness.",
)
check(
    "Synthetic QA is restricted to isolated Studio mock mode",
    "if RunService:IsStudio() and ProfileService and ProfileService.IsMockMode() then" in server
    and "VerticalSliceTestRunner" in server,
    "The mutating synthetic-player QA suite must not run in public servers.",
)
check(
    "QA suite includes serialization round-trip invariant",
    "Check 101: DataStore Profile Serialization Round-Trip (Vector3 Base Placement)" in tests,
    "The expected profile serialization round-trip check is missing.",
)
check(
    "QA suite validates every registered remote",
    "Check 1b: Every Registered Remote Has the Correct Class" in tests,
    "The complete RemoteRegistry integration check is missing.",
)
test_user_ids = re.findall(r"UserId\s*=\s*(\d+)", tests)
check(
    "Synthetic QA players use unique UserIds",
    len(test_user_ids) == len(set(test_user_ids)),
    "Two synthetic QA players share a UserId and may overwrite each other's mock profiles.",
)

check(
    "Sensitive local configuration is ignored",
    ".env" in gitignore and "*.pem" in gitignore and "credentials.*" in gitignore,
    "Credential and environment files are not comprehensively ignored.",
)

registry = read("src/shared/network/RemoteRegistry.luau")
registry_functions = registry.split("Functions = {", 1)[1].split("},", 1)[0]
registry_events = registry.split("Events = {", 1)[1].split("},", 1)[0]
declared_functions = set(re.findall(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=", registry_functions, re.M))
declared_events = set(re.findall(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=", registry_events, re.M))
client_source_text = "\n".join(
    path.read_text(encoding="utf-8")
    for path in (ROOT / "src" / "client").rglob("*.luau")
)
client_event_references = set(
    re.findall(r"NetworkUtil\.GetEvent\(RemoteRegistry\.Events\.([A-Za-z_][A-Za-z0-9_]*)\)", client_source_text)
)
missing_client_events = sorted(declared_events - client_event_references)
check(
    "Every registered RemoteEvent is consumed by a client",
    not missing_client_events,
    "Missing client event references: " + ", ".join(missing_client_events),
)
remote_references: set[tuple[str, str]] = set()
for source_path in (ROOT / "src").rglob("*.luau"):
    source_text = source_path.read_text(encoding="utf-8")
    remote_references.update(re.findall(r"RemoteRegistry\.(Functions|Events)\.([A-Za-z_][A-Za-z0-9_]*)", source_text))
missing_references = sorted(
    f"{namespace}.{name}"
    for namespace, name in remote_references
    if (name not in (declared_functions if namespace == "Functions" else declared_events))
)

server_function_wiring_counts: dict[str, int] = {}
for source_path in (ROOT / "src" / "server").rglob("*.luau"):
    source_text = source_path.read_text(encoding="utf-8")
    for function_name in re.findall(
        r"NetworkUtil\.GetFunction\(RemoteRegistry\.Functions\.([A-Za-z_][A-Za-z0-9_]*)\)",
        source_text,
    ):
        server_function_wiring_counts[function_name] = server_function_wiring_counts.get(function_name, 0) + 1
missing_handlers = sorted(name for name in declared_functions if server_function_wiring_counts.get(name, 0) == 0)
duplicate_handlers = sorted(name for name, count in server_function_wiring_counts.items() if count > 1)
check(
    "All RemoteRegistry references are declared",
    not missing_references,
    "Missing registry entries: " + ", ".join(missing_references),
)
check(
    "Synthetic QA client-event sends are safely suppressed",
    'typeof(player) ~= "Instance"' in network_util
    and 'not player:IsA("Player")' in network_util
    and "remoteEvent:FireClient(player, ...)" in network_util
    and "Check 1d: Synthetic QA Event Dispatch Is Safely Suppressed" in tests,
    "RemoteEvent sends to table-based QA fixtures must be ignored safely.",
)
direct_fire_files = []
for source_path in (ROOT / "src" / "server").rglob("*.luau"):
    if source_path.name == "NetworkUtil.luau":
        continue
    source_text = source_path.read_text(encoding="utf-8")
    if re.search(r"\b[A-Za-z_][A-Za-z0-9_]*:FireClient\(", source_text):
        direct_fire_files.append(str(source_path.relative_to(ROOT)))
check(
    "All server RemoteEvent sends use guarded dispatch",
    not direct_fire_files,
    "Direct FireClient calls remain in: " + ", ".join(direct_fire_files),
)
check(
    "Every registered RemoteFunction has exactly one server handler",
    not missing_handlers and not duplicate_handlers,
    "Missing handlers: " + ", ".join(missing_handlers)
    + "; duplicate handlers: " + ", ".join(duplicate_handlers),
)
check(
    "Profile schema v5 persists tutorial objective milestones",
    "tutorialMilestones: { [string]: boolean }" in types_source
    and "CURRENT_SCHEMA_VERSION = 5" in profile
    and "tutorialMilestones = {}" in profile
    and 'if type(raw.tutorialMilestones) ~= "table" then raw.tutorialMilestones = {} end' in profile,
    "Tutorial milestones must survive profile migration and reconnect.",
)
check(
    "Tutorial server rejects skipped and unverified steps",
    "stepNumber ~= savedStep + 1" in interaction_service
    and 'profile.tutorialMilestones[tostring(stepNumber)] ~= true' in interaction_service
    and "RecordTutorialMilestone" in interaction_service,
    "A client must not grant the tutorial completion reward by requesting a later step.",
)
check(
    "Onboarding UI resumes from saved milestones and commits steps sequentially",
    "profile.tutorialMilestones[milestoneKey] == true" in onboarding_controller
    and "newStep ~= lastSavedStep + 1" in onboarding_controller
    and "return tutFn:InvokeServer(newStep)" in onboarding_controller,
    "Tutorial progress must resume from the server profile and only commit the next objective.",
)
check(
    "Quest journal open completes tutorial step 8",
    "OnboardingController.AdvanceStep(8)" in quest_controller,
    "The tutorial's quest-journal objective must connect to the actual journal-open action.",
)
check(
    "Tutorial objective milestones are connected to authoritative gameplay events",
    "RecordTutorialMilestone(player, 3, false)" in region_service
    and "RecordTutorialMilestone(player, 4)" in exploration_service
    and "RecordTutorialMilestone(player, 5)" in base_service
    and "RecordTutorialMilestone(player, 6, false)" in base_service
    and "RecordTutorialMilestone(player, 7, false)" in base_service
    and "RecordTutorialMilestone(infiltrator, 9)" in base_service
    and "RecordTutorialMilestone(player, 9)" in heist_service,
    "Wilds travel, excavation, base return, relic slotting, tribute collection, and defense/heist actions must record objectives.",
)
check(
    "World treasure urn prompts are connected once on the server",
    "prompt.Triggered:Connect(function(player)" in world_builder
    and "local urnIndex = i" in world_builder
    and "explorationService.LootTreasureUrn(player, urnIndex)" in world_builder
    and "Prompt_LootUrn" not in read("src/client/init.client.luau"),
    "Each urn prompt must call the authoritative server reward path exactly once with a stable captured index.",
)
check(
    "Lore and regional-cache rewards require a present character within range",
    "validatePlayerDistance(player, steleData.pos, 18" in exploration_service
    and "validatePlayerDistance(player, cacheData.pos, 18" in exploration_service
    and "Your character must be present to interact with " in exploration_service,
    "Lore/cache remotes must reject calls without a character or from outside the prompt radius.",
)
check(
    "Hourglass, Hollow, and crypt rewards require physical altar proximity",
    'validateWorldPartDistance(player, "WhisperingWilds", "HourglassAltar"' in exploration_service
    and 'validateWorldPartDistance(player, "HollowRealm", "AltarCore"' in exploration_service
    and 'validateWorldPartDistance(player, "EmpireDistrict", "CryptRelicPlinth"' in exploration_service,
    "Altar and plinth rewards must only be granted near their actual world objects.",
)
check(
    "Base coffer collection and raid siphon require coffer proximity",
    "validatePlayerNearCoffer(player, profile.baseData.plotIndex)" in base_service
    and "validatePlayerNearCoffer(infiltrator, targetProfile.baseData.plotIndex)" in base_service
    and "Reach the target vault coffer before siphoning tribute." in base_service,
    "Collection/siphon remotes must require reaching the correct physical coffer.",
)
check(
    "Coffer proximity helper is declared after its local plot-folder resolver",
    base_service.index("local function getPlotFolder") < base_service.index("local function validatePlayerNearCoffer"),
    "validatePlayerNearCoffer must close over the local getPlotFolder resolver.",
)
check(
    "Starter relic selection requires Elder Corvus proximity",
    'validateNPCProximity(player, "ElderCorvus")' in interaction_service
    and "local NPC_MODEL_BY_NAME" in interaction_service,
    "The starter relic remote must be gated by the server's Elder Corvus proximity check.",
)
check(
    "Raid loot extraction requires the server-verified perimeter ring",
    "Reach the perimeter extraction ring" in base_service
    and "distance < 18 or distance > 30" in base_service,
    "A raider must leave the sanctum perimeter before collecting a siphoned haul.",
)
check(
    "Raid no-session extraction cannot be used as a free teleport",
    'return false, "No active raid session to extract from."' in base_service,
    "The raid extraction remote must not teleport players who have no active raid.",
)
check(
    "Heist no-session return requires a physical extraction beacon",
    "Reach the extraction beacon to return" in heist_service
    and "local returnPosition = EXTRACTION_POSITIONS[extractionPointId]" in heist_service,
    "The heist return remote must not teleport inactive players from arbitrary locations.",
)
check(
    "QA regression tests cover no-session teleport prevention",
    "Check 1f: No-Session Exit Remotes Cannot Teleport From Anywhere" in tests,
    "No-session raid/heist return behavior must be covered by the Studio regression suite.",
)
check(
    "Heist terminal override requires proximity to the physical desk",
    'FindFirstChild("SecurityConsoleDesk", true)' in heist_service
    and "Move closer to the security terminal" in heist_service,
    "The security terminal remote must not disable lasers from another location.",
)
check(
    "Treasure urn reward requires physical proximity",
    'FindFirstChild("TreasureUrn_" .. tostring(urnIndex))' in exploration_service
    and "Move closer to the treasure urn" in exploration_service
    and "Check 23e: Treasure Urns Require Physical Proximity" in tests,
    "Remote treasure urn requests must not award currency outside the overlook.",
)
check(
    "NPC reward interactions require physical proximity",
    "validateNPCProximity(player, npcName)" in interaction_service
    and "npcModel:GetPivot().Position" in interaction_service
    and "Move closer to %s to interact" in interaction_service,
    "A forged NPC RemoteFunction call must not grant currency or shards from anywhere in the map.",
)
check(
    "Showcase selection requires an owned inventory relic",
    "ownedInInventory" in inventory_service
    and "You can only showcase a relic currently in your inventory." in inventory_service
    and "Check 59c: Showcase Relic Must Be Owned" in tests,
    "A player must not set another player's or a fabricated relic ID as their showcase.",
)
check(
    "Heist start requires proximity to Vance's physical briefing model",
    "validateHeistBriefingProximity(player)" in heist_service
    and 'FindFirstChild("NPC_VanceShadow")' in heist_service
    and "Visit Vance the Shadow at the Market briefing table" in heist_service,
    "A forged StartHeist RemoteFunction call must not teleport a player from across the world.",
)
check(
    "Heist proximity guard imports RunService for Studio mock isolation",
    'local RunService = game:GetService("RunService")' in heist_service
    and "RunService:IsStudio() and ProfileService.IsMockMode()" in heist_service,
    "The heist entry point must distinguish real players from Studio synthetic QA fixtures without an undefined service.",
)
check(
    "Tutorial progression has one authoritative RemoteFunction handler",
    interaction_service.count("NetworkUtil.GetFunction(RemoteRegistry.Functions.CompleteTutorialStep)") == 1
    and "RemoteRegistry.Functions.CompleteTutorialStep" not in economy_service
    and "stepNumber > 9" in interaction_service
    and "stepNumber < 1" in interaction_service,
    "Tutorial progression must have one bounded, authoritative server handler.",
)
check(
    "Elder Corvus prompt records tutorial step 1",
    'connectNpcPrompt(market, "NPC_ElderCorvus", "ElderCorvus")' in world_builder
    and 'ElderCorvus = "NPC_ElderCorvus"' in interaction_service
    and 'RecordTutorialMilestone(player, 1, false)' in interaction_service,
    "Elder Corvus interaction must be reachable and record the first onboarding objective.",
)
check(
    "Starter selection records tutorial step 2",
    'RecordTutorialMilestone(player, 2, false)' in interaction_service,
    "A successful starter relic selection must record tutorial step 2.",
)
check(
    "Forgotten Wilds travel records tutorial step 3",
    'RecordTutorialMilestone(player, 3, false)' in region_service,
    "Entering the Forgotten Wilds gateway must record tutorial step 3.",
)
check(
    "Relic-node harvest records tutorial step 4",
    'RecordTutorialMilestone(player, 4)' in exploration_service,
    "A successful relic-node harvest must record tutorial step 4.",
)
check(
    "Assigned base arrival records tutorial step 5 and stops after completion",
    'tutorialMilestones["5"]' in base_service and "not profile.completedTutorial" in base_service,
    "Base setup must record the physical return objective and end its polling loop after skip/completion.",
)
check(
    "Plinth slotting records tutorial step 6",
    'RecordTutorialMilestone(player, 6, false)' in base_service,
    "Successfully slotting a relic must record tutorial step 6.",
)
check(
    "Collecting tribute records tutorial step 7",
    'RecordTutorialMilestone(player, 7, false)' in base_service,
    "Collecting base tribute must record tutorial step 7.",
)
check(
    "Quest journal opening records tutorial step 8",
    'OnboardingController.AdvanceStep(8)' in quest_controller
    and 'profile.tutorialMilestones["8"] = true' in interaction_service,
    "Step 8 must be recorded through the journal-open action.",
)
check(
    "Starting a heist or raid records tutorial step 9",
    'RecordTutorialMilestone(player, 9)' in heist_service
    and 'RecordTutorialMilestone(infiltrator, 9)' in base_service,
    "A successful heist or raid start must record the final tutorial milestone.",
)
check(
    "Tutorial skip awards the bonus once",
    "if profile.completedTutorial then" in interaction_service
    and "profile.currencies.Cash += 200" in interaction_service
    and "profile.currencies.RelicShards += 25" in interaction_service
    and "repeatSkipOk" in tests,
    "Tutorial skip must award the onboarding bonus exactly once.",
)
check(
    "Treasure urn payout is restricted to configured urn IDs",
    "urnIndex < 1 or urnIndex > 3" in exploration_service
    and "Check 23d: Treasure Urn Index Bounds (Only 1 Through 3)" in tests,
    "The server must reject arbitrary/fractional urn IDs that bypass the three urn cooldowns.",
)
check(
    "Regional travel requires the matching physical gateway",
    "validateGatewayProximity(player, targetRegion)" in region_service
    and "GATE_PROMPTS_BY_REGION" in region_service
    and "Prompt_Gate_WhisperingWilds" in region_service
    and "Prompt_ReturnMarket_Vault" in region_service,
    "Unlocked-region RemoteFunction calls must not teleport players from arbitrary locations.",
)
check(
    "Lore and cache rewards require a nearby living character",
    "validatePlayerDistance(player, steleData.pos, 18, steleData.name)" in exploration_service
    and "validatePlayerDistance(player, cacheData.pos, 18, cacheData.name)" in exploration_service
    and 'if not root then' in exploration_service
    and 'if distance > maxDistance then' in exploration_service,
    "Remote lore/cache reward calls must reject players without a character or outside the interaction radius.",
)
check(
    "Dungeon puzzle interaction requires physical proximity and valid plate IDs",
    "PUZZLE_TARGETS" in dungeon_service
    and "validateDungeonObjectProximity(player, targetName, 18)" in dungeon_service
    and "plateNum > 3" in dungeon_service
    and "stepNum > 4" in dungeon_service,
    "Puzzle remotes must not accept arbitrary plate IDs or solve puzzles away from the physical objects.",
)
check(
    "Dungeon treasure claims require proximity to the correct vault",
    "DUNGEON_TREASURE_OBJECTS" in dungeon_service
    and "validateDungeonObjectProximity(player, treasureObject, 18)" in dungeon_service,
    "Guardian victory must not allow a remote vault claim from anywhere in the world.",
)
check(
    "Dungeon vault claims preserve rewards when inventory is full",
    dungeon_service.index("InventoryService.AddRelic(player, reward.relicId)")
    < dungeon_service.index("dungeon.bossDefeated[uId] = false")
    and "Make room in your relic inventory before claiming this vault." in dungeon_service,
    "A vault claim must not consume the boss reward flag or grant partial rewards before the relic is delivered.",
)
check(
    "Merchant purchases and sales require Brimstone Bob proximity",
    "validateMerchantProximity(player)" in economy_service
    and 'FindFirstChild("NPC_BrimstoneBob", true)' in economy_service
    and "Visit Brimstone Bob to trade" in economy_service,
    "Merchant buy/sell remotes must not be usable from arbitrary map locations.",
)
check(
    "Base placement rejects non-finite coordinates and rotations",
    "not isFiniteNumber(position.X)" in base_service
    and "not isFiniteNumber(position.Y)" in base_service
    and "not isFiniteNumber(position.Z)" in base_service
    and "not isFiniteNumber(rotationY)" in base_service
    and "not isFiniteNumber(newRotationY)" in base_service,
    "NaN/infinite coordinates or angles must not enter saved base placement data.",
)
check(
    "Base slot and raid identifiers require finite integers",
    "not isFiniteInteger(slotIndex)" in base_service
    and "not isFiniteInteger(targetUserId)" in base_service,
    "Fractional, NaN, or infinite indexes/target IDs must be rejected.",
)
check(
    "Base restoration waits for profile readiness rather than a fixed delay",
    "local deadline = os.clock() + 60" in base_service
    and "while not profile and player.Parent" in base_service
    and "task.delay(1.5" not in base_service,
    "A slow profile load must not leave a joined player without a restored base.",
)
check(
    "Relic buffs wait for the loaded profile on character spawn",
    "applyBuffsAfterProfileLoad" in read("src/server/services/InventoryService.luau")
    and "ProfileService.GetProfile(player)" in read("src/server/services/InventoryService.luau")
    and "task.delay(0.2" not in read("src/server/services/InventoryService.luau"),
    "Character buffs must not be skipped when DataStore loading takes longer than character spawn.",
)
check(
    "Initial quest evaluation waits for profile readiness",
    "evaluateAfterProfileLoad" in read("src/server/services/QuestService.luau")
    and "local deadline = os.clock() + 30" in read("src/server/services/QuestService.luau")
    and "task.delay(2" not in read("src/server/services/QuestService.luau"),
    "Fresh and returning players must receive initial quest evaluation after profile load.",
)
check(
    "Released plots clear old player content and restore tier-one visuals",
    "resetPlotForReuse(idx, plotFolder)" in base_service
    and 'FindFirstChild("PlacedObjectsFolder")' in base_service
    and 'FindFirstChild("WorkshopTier2Visuals")' in base_service
    and 'FindFirstChild("SanctuaryTier3Visuals")' in base_service,
    "A reused plot must not leak decorations, relic displays, theme, or tier upgrades.",
)
check(
    "Tool charges are part of profile schema and migrate safely",
    "toolInventory: { [string]: number }" in types_source
    and "toolInventory = {}" in profile
    and "if type(raw.toolInventory) ~= \"table\" then raw.toolInventory = {} end" in profile
    and "CURRENT_SCHEMA_VERSION = 5" in profile,
    "The profile schema must persist and migrate purchased raid/heist tool charges.",
)
check(
    "Merchant only sells tools and no longer auto-places base decorations",
    'shopItem.category ~= "Tool"' in economy_service
    and "profile.toolInventory[itemId] = ownedCount + 1" in economy_service
    and 'if item.category ~= "Tool" then' in shop_controller
    and "profile.baseData.placedObjects" not in economy_service[economy_service.find("function EconomyService.BuyShopItem"):economy_service.find("function EconomyService.SyncProfileToClient")],
    "Merchant purchases must grant tool charges; base objects must use the workshop's placement transaction.",
)
check(
    "Raid gadgets require and consume a stored tool charge",
    'profile.toolInventory[gadgetItemId]' in base_service
    and "charges - 1" in base_service
    and "Check 73: Raid Gadgets Require and Consume Saved Tool Charges" in tests,
    "A player must own a charge before using a raid gadget, and each successful use consumes one.",
)
check(
    "Heist smoke gadget requires a character root before consuming a charge",
    "local hrp = character and character:FindFirstChild(\"HumanoidRootPart\") :: BasePart?" in heist_service
    and "Your character is not ready to deploy the smoke capsule." in heist_service
    and "Check 15b: Heist Gadget Requires a Live Character Root" in tests,
    "A gadget must not be consumed when it cannot be physically deployed.",
)
check(
    "Heist gadget start and deployment validate owned tool charges",
    "profile.toolInventory[chosenTool]" in heist_service
    and "profile.toolInventory[session.chosenTool]" in heist_service
    and "charges - 1" in heist_service
    and "toolDefinition.category ~= \"Tool\"" in heist_service,
    "Heists must reject forged/unowned gadgets and consume a charge when the gadget is deployed.",
)
check(
    "Cosmetics are labelled preview-only until unlock/equip is implemented",
    'UIComponents.CreateButton(row, "Preview"' in shop_controller
    and "no cosmetic was unlocked" in shop_controller
    and 'UIComponents.CreateButton(row, "Unlock"' not in shop_controller,
    "The UI must not claim a cosmetic was purchased or equipped without a server-side unlock/equip flow.",
)
check(
    "Merchant and workshop separation has a runtime regression test",
    "Check 103: Merchant Tool Charges and Workshop-Only Base Items" in tests,
    "The shop purchase routing and stored tool charge behavior must be covered by Studio QA.",
)
check(
    "Selling and vaulting a relic clears its plinth slot and showcase pointer",
    "clearRelicFromBaseSlots(player, profile, instanceId)" in inventory_service
    and "profile.baseData.slottedRelicIds[slotIndex] = nil" in inventory_service
    and "profile.showcaseRelicId = nil" in inventory_service
    and "Check 59b: Vault Deposit Clears Slotted Relic and Showcase State" in tests,
    "Relics removed from active inventory must not remain in base plinths or showcase references.",
)
check(
    "Player base restoration reapplies saved themes and plinth relics",
    "BaseService.SetBaseTheme(player, profile.baseData.theme" in base_service
    and "RelicMeshBuilder.SpawnRelicModel(" in base_service
    and "profile.baseData.slottedRelicIds[slotIndex]" in base_service,
    "Reconnect must rebuild the player's saved theme and physical relic plinth displays.",
)
check(
    "Plot allocation rejects servers beyond configured plot capacity",
    "local assignedIndex: number? = nil" in base_service
    and "if not assignedIndex then" in base_service
    and "if not plotIndex then" in base_service
    and "player:Kick(\"This server has no free base plots." in base_service,
    "When every configured plot is assigned, a joining player must not overwrite plot 1.",
)
check(
    "QA suite verifies RemoteFunction handlers at runtime",
    "Check 1c: Every RemoteFunction Has a Server Handler" in tests,
    "The runtime RemoteFunction handler assertion is missing.",
)

print(f"\nRelease guard: {checks - len(failures)}/{checks} checks passed.")
if failures:
    print("\nBlocking findings:")
    for failure in failures:
        print(f" - {failure}")
    sys.exit(1)

print("Static source guards passed. Roblox Studio runtime, multiplayer, DataStore, and publish checks are still required.")
