--!strict
-- InteractionService.luau
-- Authoritative onboarding, starter relic selection, and NPC interaction validation

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local CommonTypes = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("types"):WaitForChild("CommonTypes"))
local RelicDefinitions = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("RelicDefinitions"))
local NetworkUtil = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
local RemoteRegistry = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("RemoteRegistry"))

local ProfileService = require(script.Parent.ProfileService)
local InventoryService = require(script.Parent.InventoryService)
local TransactionService = require(script.Parent.TransactionService)
local EconomyService = require(script.Parent.EconomyService)
local RegionService = require(script.Parent.RegionService)

local InteractionService = {}

local NPC_REQUIRED_REGION: { [string]: string } = {
	Aurelius = "EmpireDistrict",
	NPC_TribuneAurelius = "EmpireDistrict",
	Sylva = "WhisperingWilds",
	NPC_KeeperSylva = "WhisperingWilds",
	VoidEcho = "HollowRealm",
	NPC_VoidEcho = "HollowRealm",
}

local NPC_MODEL_BY_ALIAS: { [string]: string } = {
	Valeria = "NPC_AntiquarianValeria",
	NPC_AntiquarianValeria = "NPC_AntiquarianValeria",
	Ignis = "NPC_AlchemistIgnis",
	NPC_AlchemistIgnis = "NPC_AlchemistIgnis",
	Torvald = "NPC_TorvaldBlacksmith",
	NPC_TorvaldBlacksmith = "NPC_TorvaldBlacksmith",
	Aurelius = "NPC_TribuneAurelius",
	NPC_TribuneAurelius = "NPC_TribuneAurelius",
	Sylva = "NPC_KeeperSylva",
	NPC_KeeperSylva = "NPC_KeeperSylva",
	VoidEcho = "NPC_VoidEcho",
	NPC_VoidEcho = "NPC_VoidEcho",
}

local function validateNPCProximity(player: Player, npcName: string): (boolean, string)
	local modelName = NPC_MODEL_BY_ALIAS[npcName]
	if not modelName then
		return false, "Unknown NPC."
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false, "Character unavailable."
	end

	local world = Workspace:FindFirstChild("RelicRushWorld")
	local npcModel = world and world:FindFirstChild(modelName, true)
	if not npcModel or not npcModel:IsA("Model") then
		return false, "NPC is unavailable."
	end

	local distance = (root.Position - npcModel:GetPivot().Position).Magnitude
	if distance > 18 then
		return false, string.format("Move closer to %s (Distance: %.1f studs).", modelName, distance)
	end

	return true, "Authorized."
end

function InteractionService.SelectStarterRelic(
	player: Player,
	relicDefId: string,
	idempotencyKey: string?
): (boolean, string, any)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Profile unavailable.", nil
	end

	if profile.hasSelectedStarter then
		return false, "Starter relic has already been selected.", nil
	end

	-- Check if chosen relic is in the allowed starter list
	local isStarter = false
	for _, id in ipairs(RelicDefinitions.StarterRelicIds) do
		if id == relicDefId then
			isStarter = true
			break
		end
	end

	if not isStarter then
		return false, "Selected relic is not an eligible starter relic.", nil
	end

	return TransactionService.Process(player, idempotencyKey, "SelectStarter:" .. relicDefId, function()
		local addOk, addMsg, instance = InventoryService.AddRelic(player, relicDefId)
		if not addOk or not instance then
			return false, addMsg, nil
		end

		InventoryService.EquipRelic(player, instance.instanceId)
		profile.hasSelectedStarter = true
		EconomyService.SyncProfileToClient(player)

		local questServiceModule = script.Parent:FindFirstChild("QuestService")
		if questServiceModule then
			local QuestService = require(questServiceModule :: ModuleScript) :: any
			QuestService.EvaluateQuests(player)
		end

		local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
		local relicDef = RelicDefinitions.Get(relicDefId)
		local rName = if relicDef then relicDef.name else relicDefId
		NetworkUtil.FireClient(notif, player, "Starter Relic Chosen", "You bonded with " .. rName .. "!", "Success")

		return true, "Starter relic acquired and equipped.", profile
	end)
end

function InteractionService.InteractNPC(player: Player, npcName: string): (boolean, string, any)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Player profile unavailable.", nil
	end

	local nearNPC, proximityMessage = validateNPCProximity(player, npcName)
	if not nearNPC then
		return false, proximityMessage, nil
	end

	local requiredRegion = NPC_REQUIRED_REGION[npcName]
	if requiredRegion then
		local canAccess, accessMessage = RegionService.CanAccessRegion(player, requiredRegion)
		if not canAccess then
			return false, accessMessage, nil
		end
	end

	local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)

	if npcName == "NPC_AntiquarianValeria" or npcName == "Valeria" then
		local hasDiscovered = profile.discoveredLore["npc_valeria_appraisal"]
		profile.discoveredLore["npc_valeria_appraisal"] = true

		if not hasDiscovered then
			profile.currencies.RelicShards += 15
			EconomyService.SyncProfileToClient(player)
			NetworkUtil.FireClient(notif, player, "Antiquarian's Insight", "Valeria analyzed your artifacts and rewarded +15 Relic Shards!", "Success")
			return true, "Valeria deciphered an ancient curio for you (+15 Shards).", { shards = 15 }
		else
			NetworkUtil.FireClient(notif, player, "Antiquarian Valeria", "'The excavation in the Wilds unearthed ancient sandstone tablets... keep exploring, seeker.'", "Info")
			return true, "Valeria shared ancient archaeological wisdom.", nil
		end

	elseif npcName == "NPC_AlchemistIgnis" or npcName == "Ignis" then
		-- Ignis converts 10 shards into one usable smoke capsule charge.
		if profile.currencies.RelicShards >= 10 then
			profile.currencies.RelicShards -= 10
			local grantOk, grantMessage = EconomyService.GrantOwnedItem(player, "tool_smoke_capsule", 1)
			if not grantOk then
				profile.currencies.RelicShards += 10
				EconomyService.SyncProfileToClient(player)
				return false, grantMessage, nil
			end
			EconomyService.SyncProfileToClient(player)
			NetworkUtil.FireClient(notif, player, "Smoke Capsule Brewed", "Ignis distilled one smoke capsule charge for 10 Shards. It can be deployed in an infiltration.", "Success")
			return true, "Ignis brewed one Smoke Capsule (-10 Shards).", { brewed = true, itemId = "tool_smoke_capsule", quantity = 1 }
		else
			NetworkUtil.FireClient(notif, player, "Alchemist Ignis", "'Bring me 10 Relic Shards, seeker, and I shall distill you one Smoke Capsule.'", "Info")
			return true, "Ignis requires 10 Relic Shards to brew one Smoke Capsule.", nil
		end

	elseif npcName == "NPC_TorvaldBlacksmith" or npcName == "Torvald" then
		local firstTalk = not profile.discoveredLore["npc_torvald_forging"]
		profile.discoveredLore["npc_torvald_forging"] = true

		if firstTalk then
			profile.currencies.Cash += 25
			EconomyService.SyncProfileToClient(player)
			NetworkUtil.FireClient(notif, player, "Forgemaster's Favor", "Torvald granted you +25 Cash for tending the settlement hearth!", "Success")
			return true, "Torvald granted +25 Cash.", { cash = 25 }
		else
			local tierMsg = if profile.baseData.tier >= 2
				then "'That workshop of yours does honor to the iron hearth. Forge ahead!'"
				else "'Upgrade your workbench to Tier 2 in the Base District, seeker. Real craftsmanship requires an anvil.'"
			NetworkUtil.FireClient(notif, player, "Torvald the Blacksmith", tierMsg, "Info")
			return true, tierMsg, nil
		end

	elseif npcName == "NPC_TribuneAurelius" or npcName == "Aurelius" then
		local firstTalk = not profile.discoveredLore["npc_aurelius_garrison"]
		profile.discoveredLore["npc_aurelius_garrison"] = true

		if firstTalk then
			profile.currencies.Cash += 50
			profile.currencies.RelicShards += 25
			EconomyService.SyncProfileToClient(player)
			NetworkUtil.FireClient(notif, player, "Praetorian Commission", "Tribune Aurelius granted you an Imperial Reconnaissance Bounty (+50 Cash, +25 Shards)!", "Success")
			return true, "Tribune Aurelius commissioned your reconnaissance (+50 Cash, +25 Shards).", { cash = 50, shards = 25 }
		else
			local msg = "'The imperial treasury stands locked to the east. Investigate the sunken aqueduct steps if you seek the lost catacombs.'"
			NetworkUtil.FireClient(notif, player, "Tribune Aurelius", msg, "Info")
			return true, msg, nil
		end

	elseif npcName == "NPC_KeeperSylva" or npcName == "Sylva" then
		local firstTalk = not profile.discoveredLore["npc_sylva_groves"]
		profile.discoveredLore["npc_sylva_groves"] = true

		if firstTalk then
			profile.currencies.Cash += 30
			profile.currencies.RelicShards += 40
			EconomyService.SyncProfileToClient(player)
			NetworkUtil.FireClient(notif, player, "Verdant Blessing", "Keeper Sylva granted you the favor of the Ironwood (+30 Cash, +40 Shards)!", "Success")
			return true, "Keeper Sylva granted the favor of the Ironwood (+30 Cash, +40 Shards).", { cash = 30, shards = 40 }
		else
			local msg = "'To the north lies the Shrine of Shifting Sands. The Ancient Hourglass awaits one whose spirit defies the pull of time.'"
			NetworkUtil.FireClient(notif, player, "Keeper Sylva", msg, "Info")
			return true, msg, nil
		end

	elseif npcName == "NPC_VoidEcho" or npcName == "VoidEcho" then
		local firstTalk = not profile.discoveredLore["npc_voidecho_prophecy"]
		profile.discoveredLore["npc_voidecho_prophecy"] = true

		if firstTalk then
			profile.currencies.Cash += 100
			profile.currencies.RelicShards += 100
			EconomyService.SyncProfileToClient(player)
			NetworkUtil.FireClient(notif, player, "Astral Awakening", "The Void Echo recognized your arrival atop the Crown Spire (+100 Cash, +100 Shards)!", "Success")
			return true, "Void Echo bestowed celestial starlight (+100 Cash, +100 Shards).", { cash = 100, shards = 100 }
		else
			local msg = "'Eight obsidian spires guard the Altar of the Hollow Crown. Commune with the core when your soul is ready for divine reign.'"
			NetworkUtil.FireClient(notif, player, "Echo of the Void", msg, "Info")
			return true, msg, nil
		end
	end

	return false, "Unknown NPC: " .. tostring(npcName), nil
end

local function getVerifiedTutorialStep(profile: CommonTypes.PlayerProfile): number
	-- Each tutorial milestone is derived from state written by authoritative
	-- server services. A client can request a step, but cannot manufacture progress.
	if not profile.hasSelectedStarter or #profile.inventory < 1 then
		return 0
	end

	local maxStep = 2
	if not profile.unlockedZones.ForgottenWilds then
		return maxStep
	end

	maxStep = 3
	if not profile.hasHarvestedWildsNode and not profile.discoveredCaches.cache_wilds_offering then
		return maxStep
	end

	maxStep = 4
	if not profile.baseData.plotAssigned then
		return maxStep
	end

	maxStep = 5
	local hasSlottedRelic = false
	for _, instanceId in pairs(profile.baseData.slottedRelicIds) do
		if instanceId ~= nil then
			hasSlottedRelic = true
			break
		end
	end
	if not hasSlottedRelic then
		return maxStep
	end

	maxStep = 6
	if not profile.baseData.hasCollectedTribute then
		return maxStep
	end

	-- Step 8 is a harmless journal-open acknowledgement. It is explicitly
	-- recorded by the Quest Journal UI rather than inferred from client state.
	maxStep = 7
	if profile.tutorialStep < 8 then
		return maxStep
	end

	if not profile.baseData.hasPlacedDefense and profile.completedHeistsCount < 1 then
		return 8
	end

	return 9
end

function InteractionService.CompleteTutorialStep(player: Player, stepNumber: number): (boolean, string, number)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Player profile unavailable.", 0
	end

	if profile.completedTutorial then
		return true, "Tutorial already completed.", profile.tutorialStep
	end

	if type(stepNumber) ~= "number" or stepNumber % 1 ~= 0 or stepNumber < 1 or stepNumber > 9 then
		return false, "Invalid tutorial step.", profile.tutorialStep
	end

	local verifiedStep = getVerifiedTutorialStep(profile)
	local maxAcceptedStep = verifiedStep
	if stepNumber == 8 and verifiedStep >= 7 then
		maxAcceptedStep = 8
	end
	if stepNumber > maxAcceptedStep then
		return false, string.format(
			"Complete the current objective first. Verified progress: %d of 9.",
			verifiedStep
		), profile.tutorialStep
	end

	if stepNumber <= profile.tutorialStep then
		return true, "Tutorial progress already saved.", profile.tutorialStep
	end

	profile.tutorialStep = stepNumber
	if profile.tutorialStep >= 9 then
		profile.completedTutorial = true
		profile.currencies.Cash += 200
		profile.currencies.RelicShards += 25

		local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
		NetworkUtil.FireClient(notif, player, "🎓 Tutorial Completed!", "You completed the onboarding journey! Rewarded +$200 Cash & +25 Shards. The open world awaits!", "Success")
	end

	EconomyService.SyncProfileToClient(player)
	return true,
		if profile.completedTutorial then "Tutorial completed! Onboarding bonus awarded." else string.format("Tutorial advanced to step %d of 9.", profile.tutorialStep),
		profile.tutorialStep
end

function InteractionService.SkipTutorial(player: Player): (boolean, string)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Player profile unavailable."
	end

	profile.completedTutorial = true
	profile.tutorialStep = 9
	EconomyService.SyncProfileToClient(player)

	local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
	NetworkUtil.FireClient(notif, player, "Tutorial Skipped", "Onboarding skipped. You have full access to explore, build, and raid!", "Info")

	return true, "Tutorial skipped."
end

function InteractionService.Init()
	local selectFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.SelectStarterRelic)
	selectFn.OnServerInvoke = function(player: Player, defId: any, key: any)
		if type(defId) ~= "string" then
			return { success = false, message = "Malformed relic ID." }
		end

		local ok, msg, profile = InteractionService.SelectStarterRelic(
			player,
			defId,
			if type(key) == "string" then key else nil
		)
		return { success = ok, message = msg, profile = profile }
	end

	local npcFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.InteractNPC)
	npcFn.OnServerInvoke = function(player: Player, npcName: any)
		if type(npcName) ~= "string" then
			return { success = false, message = "Invalid NPC identifier." }
		end
		local ok, msg, data = InteractionService.InteractNPC(player, npcName)
		return { success = ok, message = msg, data = data }
	end

	local tutFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.CompleteTutorialStep)
	tutFn.OnServerInvoke = function(player: Player, step: any)
		if type(step) ~= "number" then
			return { success = false, message = "Malformed step number." }
		end
		local ok, msg, savedStep = InteractionService.CompleteTutorialStep(player, step)
		return { success = ok, message = msg, tutorialStep = savedStep }
	end

	local skipFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.SkipTutorial)
	skipFn.OnServerInvoke = function(player: Player)
		local ok, msg = InteractionService.SkipTutorial(player)
		return { success = ok, message = msg }
	end
end

return InteractionService
