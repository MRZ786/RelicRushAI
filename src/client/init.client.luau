--!strict
-- init.client.luau
-- Authoritative client entry point for Relic Rush Full Game Build
-- Coordinates HUD, dialogues, shops, base management, heist state, quests, and settings.

print("==================================================")
print("  STARTING RELIC RUSH CLIENT (Release Candidate)  ")
print("==================================================")

local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local player = Players.LocalPlayer

local CommonTypes = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("types"):WaitForChild("CommonTypes"))
local NetworkUtil = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
local RemoteRegistry = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("RemoteRegistry"))
local WorldCoordinates = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("WorldCoordinates"))
local SoundEffects = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("audio"):WaitForChild("SoundEffects"))

local HUDController = require(script.controllers.HUDController)
local DialogueController = require(script.controllers.DialogueController)
local ShopController = require(script.controllers.ShopController)
local BaseController = require(script.controllers.BaseController)
local HeistController = require(script.controllers.HeistController)
local RaidController = require(script.controllers.RaidController)
local CollectionController = require(script.controllers.CollectionController)
local QuestController = require(script.controllers.QuestController)
local SettingsController = require(script.controllers.SettingsController)
local OnboardingController = require(script.controllers.OnboardingController)
local RebirthController = require(script.controllers.RebirthController)
local NavigationController = require(script.controllers.NavigationController)
local CameraController = require(script.controllers.CameraController)

type PlayerProfile = CommonTypes.PlayerProfile

local currentProfile: PlayerProfile? = nil

-- 1. Initialize Controllers
HUDController.Init()
CameraController.Init()
NavigationController.Init()
HeistController.Init()
RaidController.Init()
OnboardingController.Init()

HUDController.SetCollectionCallback(function(profile: PlayerProfile)
	CollectionController.OpenShowcase(profile)
end)

HUDController.SetQuestsCallback(function(profile: PlayerProfile)
	QuestController.Toggle(profile)
end)

HUDController.SetRebirthCallback(function(profile: PlayerProfile)
	RebirthController.Toggle(profile)
end)

HUDController.SetSettingsCallback(function()
	SettingsController.Toggle()
end)

HUDController.SetMobileGadgetCallback(function()
	HeistController.DeployGadget()
end)

-- 2. Connect Remote Listeners
local profileUpdateEvent = NetworkUtil.GetEvent(RemoteRegistry.Events.ProfileUpdated)
profileUpdateEvent.OnClientEvent:Connect(function(profile: PlayerProfile)
	currentProfile = profile
	HUDController.UpdateProfile(profile)
	OnboardingController.UpdateProfile(profile)
end)

local questUpdateEvent = NetworkUtil.GetEvent(RemoteRegistry.Events.QuestProgressUpdated)
questUpdateEvent.OnClientEvent:Connect(function(completedMap: any, claimedMap: any)
	if currentProfile then
		currentProfile.completedQuests = completedMap
		currentProfile.claimedQuests = claimedMap
		HUDController.UpdateProfile(currentProfile)
		OnboardingController.UpdateProfile(currentProfile)
	end
end)

local notifEvent = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
notifEvent.OnClientEvent:Connect(function(title: string, message: string, alertType: string)
	HUDController.ShowToast(title, message, alertType)
end)

local surgeEvent = NetworkUtil.GetEvent(RemoteRegistry.Events.TreasureSurgeActive)
surgeEvent.OnClientEvent:Connect(function(zoneId: string, displayName: string, description: string, expiresAt: number)
	HUDController.ShowToast("⚡ " .. displayName, string.format("Manifested in %s! %s", zoneId, description), "Warning")
end)

local incomeEvent = NetworkUtil.GetEvent(RemoteRegistry.Events.BaseIncomeTick)
incomeEvent.OnClientEvent:Connect(function(uncollectedCash: number, uncollectedShards: number, cashRate: number, shardsRate: number)
	if currentProfile then
		currentProfile.baseData.uncollectedTributeCash = uncollectedCash
		currentProfile.baseData.uncollectedTributeShards = uncollectedShards
		HUDController.UpdateProfile(currentProfile)
	end
end)

-- 3. Connect World Interaction Triggers (ProximityPrompts opening Client GUIs)
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, triggeringPlayer: Player)
	if triggeringPlayer ~= player or not currentProfile then
		return
	end

	-- Client UI Panels
	if prompt.Name == "Prompt_Guide" then
		DialogueController.OpenGuideDialogue(currentProfile)
	elseif prompt.Name == "Prompt_Merchant" then
		ShopController.OpenShop(currentProfile)
	elseif prompt.Name == "Prompt_Heist" then
		HeistController.OpenBriefing()
	elseif prompt.Name == "Prompt_BaseWorkbench" then
		BaseController.OpenBaseManager(currentProfile)
	elseif prompt.Name == "Prompt_Plinth" then
		CollectionController.OpenShowcase(currentProfile)
	elseif prompt.Name == "Prompt_StorageChest" then
		CollectionController.OpenShowcase(currentProfile, "Vault")
	elseif prompt.Name == "Prompt_Valeria" then
		DialogueController.OpenValeriaDialogue(currentProfile)
	elseif prompt.Name == "Prompt_Ignis" then
		DialogueController.OpenIgnisDialogue(currentProfile)
	elseif prompt.Name == "Prompt_Torvald" then
		DialogueController.OpenTorvaldDialogue(currentProfile)
	elseif prompt.Name == "Prompt_Aurelius" then
		DialogueController.OpenAureliusDialogue(currentProfile)
	elseif prompt.Name == "Prompt_Sylva" then
		DialogueController.OpenSylvaDialogue(currentProfile)
	elseif prompt.Name == "Prompt_VoidEcho" then
		DialogueController.OpenVoidEchoDialogue(currentProfile)
	elseif prompt.Name == "ExcavatePrompt" then
		local nodeModel = prompt.Parent and prompt.Parent.Parent
		if nodeModel then
			local harvestFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.HarvestRelicNode)
			harvestFn:InvokeServer(nodeModel.Name)
		end
	elseif prompt.Name == "CofferPrompt" then
		local raidSession = RaidController.GetCurrentSession()
		if raidSession and (raidSession.phase == "Infiltrating" or raidSession.phase == "CofferBreached") then
			local siphonFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.RequestSiphonCoffer)
			siphonFn:InvokeServer()
		else
			local collectFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.RequestCollectBaseIncome)
			collectFn:InvokeServer()
		end
	elseif prompt.Name == "DecoyCofferPrompt" then
		local siphonFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.RequestSiphonCoffer)
		siphonFn:InvokeServer()
	elseif prompt.Name == "PlinthPrompt" then
		local plinthModel = prompt.Parent and prompt.Parent.Parent
		local slotIndex = nil
		if plinthModel then
			local slotText = string.match(plinthModel.Name, "^Plinth_(%d+)$")
			slotIndex = if slotText then tonumber(slotText) else nil
		end
		BaseController.OpenBaseManager(currentProfile, "plinths", slotIndex)
	end
	-- Note: Server operations (Gates, Steles, Altars, Caches, Heist Objective, Extractions)
	-- are handled directly by server-side ProximityPrompt listeners in WorldBuilder.luau
end)

-- 4. Cross-platform action combat: F / right trigger / touch button.
-- The server remains authoritative for target range, PvP-zone membership and swing timing.
local COMBAT_ACTION_NAME = "RelicRushStrike"
local lastCombatInputAt = 0
local CLIENT_COMBAT_INPUT_COOLDOWN = 0.55
local PVP_CRUCIBLE_BOUNDS = {
	minX = -80, maxX = 80,
	minZ = -4580, maxZ = -4420,
	minY = 0, maxY = 60,
}

local BOSS_TARGETS = {
	{ folder = "WhisperingWilds", model = "Guardian_DruidGolem_Model", targetId = "Guardian_DruidGolem" },
	{ folder = "EmpireDistrict", model = "Guardian_PraetorCenturion_Model", targetId = "Guardian_PraetorCenturion" },
	{ folder = "HollowRealm", model = "Guardian_VoidSentinel_Model", targetId = "Guardian_VoidSentinel" },
}

local function isInsideCrucible(position: Vector3): boolean
	return position.X >= PVP_CRUCIBLE_BOUNDS.minX and position.X <= PVP_CRUCIBLE_BOUNDS.maxX
		and position.Z >= PVP_CRUCIBLE_BOUNDS.minZ and position.Z <= PVP_CRUCIBLE_BOUNDS.maxZ
		and position.Y >= PVP_CRUCIBLE_BOUNDS.minY and position.Y <= PVP_CRUCIBLE_BOUNDS.maxY
end

local function findNearestCombatTarget(root: BasePart): string?
	local world = Workspace:FindFirstChild("RelicRushWorld")
	if not world then
		return nil
	end

	local nearestTarget: string? = nil
	local nearestDistance = math.huge

	for _, spec in ipairs(BOSS_TARGETS) do
		local region = world:FindFirstChild(spec.folder)
		local boss = region and region:FindFirstChild(spec.model)
		local prompt = boss and boss:FindFirstChildWhichIsA("ProximityPrompt", true)
		if boss and boss:IsA("Model") and prompt and prompt.Enabled then
			local distance = (root.Position - boss:GetPivot().Position).Magnitude
			if distance <= math.min(prompt.MaxActivationDistance + 2, 20) and distance < nearestDistance then
				nearestDistance = distance
				nearestTarget = spec.targetId
			end
		end
	end

	if isInsideCrucible(root.Position) then
		for _, targetPlayer in ipairs(Players:GetPlayers()) do
			if targetPlayer ~= player then
				local character = targetPlayer.Character
				local targetRoot = character and character:FindFirstChild("HumanoidRootPart")
				local targetHumanoid = character and character:FindFirstChildOfClass("Humanoid")
				if targetRoot and targetRoot:IsA("BasePart") and targetHumanoid and targetHumanoid.Health > 0
					and isInsideCrucible(targetRoot.Position) then
					local distance = (root.Position - targetRoot.Position).Magnitude
					if distance <= 18 and distance < nearestDistance then
						nearestDistance = distance
						nearestTarget = tostring(targetPlayer.UserId)
					end
				end
			end
		end
	end

	return nearestTarget
end

local function onCombatAction(_actionName: string, inputState: Enum.UserInputState): Enum.ContextActionResult
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end

	local now = os.clock()
	if now - lastCombatInputAt < CLIENT_COMBAT_INPUT_COOLDOWN then
		return Enum.ContextActionResult.Sink
	end
	lastCombatInputAt = now

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return Enum.ContextActionResult.Sink
	end

	local targetId = findNearestCombatTarget(root)
	if not targetId then
		return Enum.ContextActionResult.Pass
	end

	task.spawn(function()
		local attackFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.RequestCombatAttack)
		local ok, result = pcall(function()
			return attackFn:InvokeServer(targetId)
		end)
		if not ok then
			HUDController.ShowToast("Strike Unavailable", "Combat request could not reach the server.", "Warning")
		elseif result and not result.success and result.message ~= "Recover before your next strike." then
			HUDController.ShowToast("Strike Blocked", result.message or "Target is no longer in range.", "Info")
		end
	end)

	return Enum.ContextActionResult.Sink
end

ContextActionService:BindAction(
	COMBAT_ACTION_NAME,
	onCombatAction,
	true,
	Enum.KeyCode.F,
	Enum.KeyCode.ButtonR2
)
ContextActionService:SetTitle(COMBAT_ACTION_NAME, "Strike")
ContextActionService:SetPosition(COMBAT_ACTION_NAME, UDim2.new(0.82, 0, 0.7, 0))

-- 5. Keybind Listeners ([B] Collection, [J] Quests, [M] Settings, [Q] Smoke Capsule)
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end

	-- Multiplatform Controls (Keyboard & Gamepad)
	if input.KeyCode == Enum.KeyCode.B or input.KeyCode == Enum.KeyCode.ButtonX then
		CollectionController.OpenShowcase(currentProfile)
	elseif input.KeyCode == Enum.KeyCode.J or input.KeyCode == Enum.KeyCode.ButtonY then
		QuestController.Toggle(currentProfile)
	elseif input.KeyCode == Enum.KeyCode.P or input.KeyCode == Enum.KeyCode.ButtonL1 then
		RebirthController.Toggle(currentProfile)
	elseif input.KeyCode == Enum.KeyCode.M or input.KeyCode == Enum.KeyCode.ButtonSelect then
		SettingsController.Toggle()
	elseif input.KeyCode == Enum.KeyCode.Q or input.KeyCode == Enum.KeyCode.ButtonR1 then
		HeistController.DeployGadget()
	end
end)

-- 5. Lightweight Region Tracking Loop (Updates Top-Left Region Badge & Zone Ambience)
task.spawn(function()
	local lastDetectedRegion = ""
	while task.wait(1.0) do
		local char = player.Character
		if char then
			local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hrp then
				local pos = hrp.Position
				local bounds = WorldCoordinates.RegionDetection
				local rName = "Forgotten Market"
				local rSub = "Sanctum Base District"

				if pos.X >= bounds.Hollow.minX and pos.Y >= bounds.Hollow.minY then
					rName = "Celestial Rift"
					rSub = "Astral Void & Crown Spire"
				elseif pos.Z >= bounds.Sunken.minZ
					and pos.X >= bounds.Sunken.minX and pos.X <= bounds.Sunken.maxX then
					rName = "Sunken Vault"
					rSub = "Submerged Catacombs & Fortress"
				elseif pos.Z <= bounds.Ashen.maxZ
					and pos.X >= bounds.Ashen.minX and pos.X <= bounds.Ashen.maxX then
					rName = "Ashen Domain"
					rSub = "Scorched Imperial Ruins"
				elseif pos.X <= bounds.Wilds.maxX then
					rName = "Forgotten Wilds"
					rSub = "Overgrown Forest Ruins"
				end

				if rName ~= lastDetectedRegion then
					lastDetectedRegion = rName
					HUDController.SetCurrentRegion(rName, rSub)
					local zoneKey = rName:gsub("%s+", "")
					SoundEffects.PlayZoneAmbience(zoneKey)
				end
			end
		end
	end
end)

-- 6. Fetch Initial Profile on Client Boot
task.spawn(function()
	local getProfileFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.GetPlayerProfile)
	local initial = getProfileFn:InvokeServer()
	if initial then
		currentProfile = initial
		HUDController.UpdateProfile(initial)
		OnboardingController.UpdateProfile(initial)
		print(string.format("[ClientInit] Initialized profile for %s (Cash: %d, HasStarter: %s)",
			player.Name, initial.currencies.Cash, tostring(initial.hasSelectedStarter)))

		if not initial.hasSelectedStarter then
			task.delay(1.5, function()
				if currentProfile and not currentProfile.hasSelectedStarter then
					DialogueController.OpenGuideDialogue(currentProfile)
				end
			end)
		end
	end
end)

print("[ClientInit] Relic Rush client initialized successfully.")
