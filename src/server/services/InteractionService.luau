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

local InteractionService = {}

local NPC_ALIASES: { [string]: string } = {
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
	NPC_ElderCorvus = "NPC_ElderCorvus",
}

local TUTORIAL_MILESTONES = {
	"tutorial_met_elder_corvus",
	"tutorial_selected_starter",
	"tutorial_entered_wilds",
	"tutorial_excavated_relic",
	"tutorial_returned_to_market",
	"tutorial_slotted_relic",
	"tutorial_collected_tribute",
	"tutorial_opened_quest_journal",
	"tutorial_started_heist",
}

local function isPlayerNearNPC(player: Player, npcModelName: string): (boolean, string)
	local world = Workspace:FindFirstChild("RelicRushWorld")
	local npcModel = world and world:FindFirstChild(npcModelName, true)
	if not npcModel or not npcModel:IsA("Model") then
		return false, "That NPC is not available in the world."
	end

	local prompt = npcModel:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt or not prompt.Enabled then
		return false, "That NPC is not available for interaction."
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return false, "Your character is not ready to interact."
	end

	local promptParent = prompt.Parent
	local targetPosition: Vector3
	if promptParent and promptParent:IsA("Attachment") then
		targetPosition = promptParent.WorldPosition
	elseif promptParent and promptParent:IsA("BasePart") then
		targetPosition = promptParent.Position
	else
		targetPosition = npcModel:GetPivot().Position
	end

	local allowedDistance = prompt.MaxActivationDistance + 2
	local distance = ((root :: BasePart).Position - targetPosition).Magnitude
	if distance > allowedDistance then
		return false, string.format("Move closer to %s to interact.", npcModel.Name)
	end

	return true, ""
end

function InteractionService.RecordTutorialMilestone(player: Player, milestone: string): boolean
	local profile = ProfileService.GetProfile(player)
	if not profile or profile.completedTutorial then
		return false
	end

	local isKnownMilestone = false
	for _, validMilestone in ipairs(TUTORIAL_MILESTONES) do
		if validMilestone == milestone then
			isKnownMilestone = true
			break
		end
	end
	if not isKnownMilestone then
		warn("[InteractionService] Ignored unknown tutorial milestone: " .. tostring(milestone))
		return false
	end

	profile.discoveredLore[milestone] = true

	local highestSequentialStep = profile.tutorialStep
	for index, requiredMilestone in ipairs(TUTORIAL_MILESTONES) do
		if profile.discoveredLore[requiredMilestone] then
			highestSequentialStep = math.max(highestSequentialStep, index)
		else
			break
		end
	end

	local advanced = highestSequentialStep > profile.tutorialStep
	if advanced then
		profile.tutorialStep = highestSequentialStep
	end

	if profile.tutorialStep >= #TUTORIAL_MILESTONES and not profile.completedTutorial then
		profile.completedTutorial = true
		profile.currencies.Cash += 200
		profile.currencies.RelicShards += 25
		local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
		notif:FireClient(player, "🎓 Tutorial Completed!", "You completed the onboarding journey! Rewarded +$200 Cash & +25 Shards. The open world awaits!", "Success")
	end

	if advanced or milestone == "tutorial_opened_quest_journal" or profile.completedTutorial then
		EconomyService.SyncProfileToClient(player)
	end

	return advanced
end

function InteractionService.SelectStarterRelic(
	player: Player,
	relicDefId: string,
	idempotencyKey: string?
): (boolean, string, any)
	local nearGuide, guideMessage = isPlayerNearNPC(player, "NPC_ElderCorvus")
	if not nearGuide then
		return false, guideMessage, nil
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
		InteractionService.RecordTutorialMilestone(player, "tutorial_met_elder_corvus")
		InteractionService.RecordTutorialMilestone(player, "tutorial_selected_starter")
		EconomyService.SyncProfileToClient(player)

		local questServiceModule = script.Parent:FindFirstChild("QuestService")
		if questServiceModule then
			local QuestService = require(questServiceModule :: ModuleScript) :: any
			QuestService.EvaluateQuests(player)
		end

		local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
		local relicDef = RelicDefinitions.Get(relicDefId)
		local rName = if relicDef then relicDef.name else relicDefId
		notif:FireClient(player, "Starter Relic Chosen", "You bonded with " .. rName .. "!", "Success")

		return true, "Starter relic acquired and equipped.", profile
	end)
end

function InteractionService.InteractNPC(player: Player, npcName: string): (boolean, string, any)
	local canonicalNpc = NPC_ALIASES[npcName]
	if not canonicalNpc then
		return false, "Unknown NPC interaction.", nil
	end

	local nearNpc, distanceMessage = isPlayerNearNPC(player, canonicalNpc)
	if not nearNpc then
		return false, distanceMessage, nil
	end

	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Player profile unavailable.", nil
	end

	local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)

	if canonicalNpc == "NPC_ElderCorvus" then
		InteractionService.RecordTutorialMilestone(player, "tutorial_met_elder_corvus")
		return true, "Elder Corvus welcomed you to the Forgotten Market.", nil

	elseif npcName == "NPC_AntiquarianValeria" or npcName == "Valeria" then
		local hasDiscovered = profile.discoveredLore["npc_valeria_appraisal"]
		profile.discoveredLore["npc_valeria_appraisal"] = true

		if not hasDiscovered then
			profile.currencies.RelicShards += 15
			EconomyService.SyncProfileToClient(player)
			notif:FireClient(player, "Antiquarian's Insight", "Valeria analyzed your artifacts and rewarded +15 Relic Shards!", "Success")
			return true, "Valeria deciphered an ancient curio for you (+15 Shards).", { shards = 15 }
		else
			notif:FireClient(player, "Antiquarian Valeria", "'The excavation in the Wilds unearthed ancient sandstone tablets... keep exploring, seeker.'", "Info")
			return true, "Valeria shared ancient archaeological wisdom.", nil
		end

	elseif npcName == "NPC_AlchemistIgnis" or npcName == "Ignis" then
		-- Ignis converts 10 Relic Shards into one real, persisted Smoke Capsule.
		if profile.currencies.RelicShards < 10 then
			notif:FireClient(player, "Alchemist Ignis", "Bring me 10 Relic Shards and I will prepare one Alchemical Smoke Capsule.", "Info")
			return true, "Ignis requires 10 Relic Shards to prepare a Smoke Capsule.", nil
		end

		profile.ownedTools = profile.ownedTools or {}
		profile.currencies.RelicShards -= 10
		profile.ownedTools["tool_smoke_capsule"] = (profile.ownedTools["tool_smoke_capsule"] or 0) + 1
		EconomyService.SyncProfileToClient(player)

		notif:FireClient(
			player,
			"Smoke Capsule Prepared",
			string.format("Ignis distilled one Alchemical Smoke Capsule. You now own %d.", profile.ownedTools["tool_smoke_capsule"]),
			"Success"
		)
		return true, "One Alchemical Smoke Capsule added to your tactical supplies.", {
			toolId = "tool_smoke_capsule",
			ownedCount = profile.ownedTools["tool_smoke_capsule"],
		}

	elseif npcName == "NPC_TorvaldBlacksmith" or npcName == "Torvald" then
		local firstTalk = not profile.discoveredLore["npc_torvald_forging"]
		profile.discoveredLore["npc_torvald_forging"] = true

		if firstTalk then
			profile.currencies.Cash += 25
			EconomyService.SyncProfileToClient(player)
			notif:FireClient(player, "Forgemaster's Favor", "Torvald granted you +25 Cash for tending the settlement hearth!", "Success")
			return true, "Torvald granted +25 Cash.", { cash = 25 }
		else
			local tierMsg = if profile.baseData.tier >= 2
				then "'That workshop of yours does honor to the iron hearth. Forge ahead!'"
				else "'Upgrade your workbench to Tier 2 in the Base District, seeker. Real craftsmanship requires an anvil.'"
			notif:FireClient(player, "Torvald the Blacksmith", tierMsg, "Info")
			return true, tierMsg, nil
		end

	elseif npcName == "NPC_TribuneAurelius" or npcName == "Aurelius" then
		local firstTalk = not profile.discoveredLore["npc_aurelius_garrison"]
		profile.discoveredLore["npc_aurelius_garrison"] = true

		if firstTalk then
			profile.currencies.Cash += 50
			profile.currencies.RelicShards += 25
			EconomyService.SyncProfileToClient(player)
			notif:FireClient(player, "Praetorian Commission", "Tribune Aurelius granted you an Imperial Reconnaissance Bounty (+50 Cash, +25 Shards)!", "Success")
			return true, "Tribune Aurelius commissioned your reconnaissance (+50 Cash, +25 Shards).", { cash = 50, shards = 25 }
		else
			local msg = "'The imperial treasury stands locked to the east. Investigate the sunken aqueduct steps if you seek the lost catacombs.'"
			notif:FireClient(player, "Tribune Aurelius", msg, "Info")
			return true, msg, nil
		end

	elseif npcName == "NPC_KeeperSylva" or npcName == "Sylva" then
		local firstTalk = not profile.discoveredLore["npc_sylva_groves"]
		profile.discoveredLore["npc_sylva_groves"] = true

		if firstTalk then
			profile.currencies.Cash += 30
			profile.currencies.RelicShards += 40
			EconomyService.SyncProfileToClient(player)
			notif:FireClient(player, "Verdant Blessing", "Keeper Sylva granted you the favor of the Ironwood (+30 Cash, +40 Shards)!", "Success")
			return true, "Keeper Sylva granted the favor of the Ironwood (+30 Cash, +40 Shards).", { cash = 30, shards = 40 }
		else
			local msg = "'To the north lies the Shrine of Shifting Sands. The Ancient Hourglass awaits one whose spirit defies the pull of time.'"
			notif:FireClient(player, "Keeper Sylva", msg, "Info")
			return true, msg, nil
		end

	elseif npcName == "NPC_VoidEcho" or npcName == "VoidEcho" then
		local firstTalk = not profile.discoveredLore["npc_voidecho_prophecy"]
		profile.discoveredLore["npc_voidecho_prophecy"] = true

		if firstTalk then
			profile.currencies.Cash += 100
			profile.currencies.RelicShards += 100
			EconomyService.SyncProfileToClient(player)
			notif:FireClient(player, "Astral Awakening", "The Void Echo recognized your arrival atop the Crown Spire (+100 Cash, +100 Shards)!", "Success")
			return true, "Void Echo bestowed celestial starlight (+100 Cash, +100 Shards).", { cash = 100, shards = 100 }
		else
			local msg = "'Eight obsidian spires guard the Altar of the Hollow Crown. Commune with the core when your soul is ready for divine reign.'"
			notif:FireClient(player, "Echo of the Void", msg, "Info")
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

	if profile.completedTutorial then
		return true, "Tutorial already completed."
	end

	if stepNumber % 1 ~= 0 or stepNumber < 1 or stepNumber > #TUTORIAL_MILESTONES then
		return false, "Invalid tutorial step."
	end

	-- Steps 1-7 and 9 are recorded by server-validated gameplay actions only.
	-- Step 8 is recorded when the quest journal is actually opened by the client UI.
	if stepNumber == 8 and profile.tutorialStep == 7
		and profile.discoveredLore["tutorial_collected_tribute"] == true then
		InteractionService.RecordTutorialMilestone(player, "tutorial_opened_quest_journal")
		return true, "Quest journal discovery recorded."
	end

	if stepNumber <= profile.tutorialStep then
		return true, string.format("Tutorial already reached step %d.", profile.tutorialStep)
	end

	return false, "Complete the current in-game objective. Tutorial progress is recorded by the server."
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
	notif:FireClient(player, "Tutorial Skipped", "Onboarding skipped. You have full access to explore, build, and raid!", "Info")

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
		local ok, msg = InteractionService.CompleteTutorialStep(player, step)
		return { success = ok, message = msg }
	end

	local skipFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.SkipTutorial)
	skipFn.OnServerInvoke = function(player: Player)
		local ok, msg = InteractionService.SkipTutorial(player)
		return { success = ok, message = msg }
	end
end

return InteractionService
