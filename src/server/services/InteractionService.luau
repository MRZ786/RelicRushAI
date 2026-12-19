--!strict
-- InteractionService.luau
-- Authoritative onboarding, starter relic selection, and NPC interaction validation

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CommonTypes = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("types"):WaitForChild("CommonTypes"))
local RelicDefinitions = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("RelicDefinitions"))
local NetworkUtil = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
local RemoteRegistry = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("RemoteRegistry"))

local ProfileService = require(script.Parent.ProfileService)
local InventoryService = require(script.Parent.InventoryService)
local TransactionService = require(script.Parent.TransactionService)
local EconomyService = require(script.Parent.EconomyService)

local InteractionService = {}

local NPC_MODEL_BY_NAME: { [string]: string } = {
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
	ElderCorvus = "NPC_ElderCorvus",
	Corvus = "NPC_ElderCorvus",
	NPC_ElderCorvus = "NPC_ElderCorvus",
}

local function validateNPCProximity(player: Player, npcName: string): (boolean, string)
	-- Synthetic players are used by the Studio-only in-memory QA harness.
	if RunService:IsStudio() and ProfileService.IsMockMode() then
		return true, "Studio mock QA."
	end

	local modelName = NPC_MODEL_BY_NAME[npcName]
	if not modelName then
		return false, "Unknown NPC."
	end

	local world = Workspace:FindFirstChild("RelicRushWorld")
	local npcModel = world and world:FindFirstChild(modelName, true)
	if not npcModel or not npcModel:IsA("Model") then
		return false, "This NPC is not currently available in the world."
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false, "Your character must be present to interact with an NPC."
	end

	local distance = (root.Position - npcModel:GetPivot().Position).Magnitude
	if distance > 18 then
		return false, string.format("Move closer to %s to interact (Distance: %.1f studs).", modelName, distance)
	end

	return true, ""
end


function InteractionService.RecordTutorialMilestone(player: Player, stepNumber: number, shouldSync: boolean?): boolean
	if type(stepNumber) ~= "number" or stepNumber ~= stepNumber
		or stepNumber % 1 ~= 0 or stepNumber < 1 or stepNumber > 9 then
		return false
	end

	local profile = ProfileService.GetProfile(player)
	if not profile or profile.completedTutorial then
		return false
	end

	profile.tutorialMilestones = profile.tutorialMilestones or {}
	local key = tostring(stepNumber)
	if profile.tutorialMilestones[key] == true then
		return false
	end

	profile.tutorialMilestones[key] = true
	if shouldSync ~= false then
		EconomyService.SyncProfileToClient(player)
	end
	return true
end

function InteractionService.SelectStarterRelic(
	player: Player,
	relicDefId: string,
	idempotencyKey: string?
): (boolean, string, any)
	local nearElder, proximityMessage = validateNPCProximity(player, "ElderCorvus")
	if not nearElder then
		return false, proximityMessage, nil
	end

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
		-- The guide conversation leads directly into starter bonding.
		InteractionService.RecordTutorialMilestone(player, 1, false)
		InteractionService.RecordTutorialMilestone(player, 2, false)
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
	local nearNPC, proximityMessage = validateNPCProximity(player, npcName)
	if not nearNPC then
		return false, proximityMessage, nil
	end

	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Player profile unavailable.", nil
	end

	local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)

	if npcName == "NPC_ElderCorvus" or npcName == "ElderCorvus" or npcName == "Corvus" then
		InteractionService.RecordTutorialMilestone(player, 1, false)
		EconomyService.SyncProfileToClient(player)
		NetworkUtil.FireClient(notif, player, "Elder Corvus", "Welcome, seeker. Bond with a starter relic, then follow the golden beacons to awaken the Forgotten Wilds.", "Info")
		return true, "Elder Corvus welcomed you to the Forgotten Market.", { tutorialMilestone = 1 }

	elseif npcName == "NPC_AntiquarianValeria" or npcName == "Valeria" then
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
		-- Alchemist brews volatile stealth smoke or elixir
		if profile.currencies.RelicShards >= 10 then
			profile.currencies.RelicShards -= 10
			EconomyService.SyncProfileToClient(player)
			NetworkUtil.FireClient(notif, player, "Alchemical Elixir Brewed", "Ignis infused a draught of shadow-essence for 10 Shards!", "Success")
			return true, "Ignis brewed an alchemical draught (-10 Shards).", { brewed = true }
		else
			NetworkUtil.FireClient(notif, player, "Alchemist Ignis", "'Bring me 10 Relic Shards, seeker, and I shall distill you essence of the deep void.'", "Info")
			return true, "Ignis requires 10 Relic Shards to distill an elixir.", nil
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

function InteractionService.CompleteTutorialStep(player: Player, stepNumber: number): (boolean, string)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Player profile unavailable."
	end

	if type(stepNumber) ~= "number"
		or stepNumber ~= stepNumber
		or stepNumber % 1 ~= 0
		or stepNumber < 1
		or stepNumber > 9 then
		return false, "Tutorial step must be an integer from 1 to 9."
	end

	if profile.completedTutorial then
		return true, "Tutorial already completed."
	end

	local savedStep = math.clamp(profile.tutorialStep or 0, 0, 9)
	if stepNumber <= savedStep then
		return true, string.format("Tutorial step %d is already recorded.", savedStep)
	end
	if stepNumber ~= savedStep + 1 then
		return false, "Complete the previous tutorial objective first."
	end

	profile.tutorialMilestones = profile.tutorialMilestones or {}
	-- Opening the quest journal is a client-only action; the step endpoint is
	-- invoked by QuestController.Open only after the journal has actually opened.
	if stepNumber == 8 then
		profile.tutorialMilestones["8"] = true
	end
	if profile.tutorialMilestones[tostring(stepNumber)] ~= true then
		return false, "The server has not recorded completion of this tutorial objective."
	end

	profile.tutorialStep = stepNumber
	if profile.tutorialStep >= 9 then
		profile.completedTutorial = true
		profile.currencies.Cash += 200
		profile.currencies.RelicShards += 25
		EconomyService.SyncProfileToClient(player)

		local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
		NetworkUtil.FireClient(notif, player, "🎓 Tutorial Completed!", "You completed the onboarding journey! Rewarded +$200 Cash & +25 Shards. The open world awaits!", "Success")

		return true, "Tutorial completed! Onboarding bonus awarded."
	end

	EconomyService.SyncProfileToClient(player)
	return true, string.format("Tutorial advanced to step %d of 9.", profile.tutorialStep)
end

function InteractionService.SkipTutorial(player: Player): (boolean, string)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Player profile unavailable."
	end

	if profile.completedTutorial then
		return true, "Tutorial already completed."
	end

	profile.completedTutorial = true
	profile.tutorialStep = 9
	profile.currencies.Cash += 200
	profile.currencies.RelicShards += 25
	EconomyService.SyncProfileToClient(player)

	local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
	NetworkUtil.FireClient(notif, player, "Tutorial Skipped", "Onboarding skipped. Rewarded +$200 Cash and +25 Relic Shards. You have full access to explore, build, and raid!", "Success")

	return true, "Tutorial skipped. Onboarding bonus awarded."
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
		local ok, msg = InteractionService.CompleteTutorialStep(player, step)
		return { success = ok, message = msg, profile = ProfileService.GetProfile(player) }
	end

	local skipFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.SkipTutorial)
	skipFn.OnServerInvoke = function(player: Player)
		local ok, msg = InteractionService.SkipTutorial(player)
		return { success = ok, message = msg }
	end
end

return InteractionService
