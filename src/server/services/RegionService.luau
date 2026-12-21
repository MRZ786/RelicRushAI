--!strict
-- RegionService.luau
-- Authoritative server service managing region access requirements, unlocked regions,
-- and secure teleportation / gateway traversal across all 5 game regions.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local CommonTypes = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("types"):WaitForChild("CommonTypes"))
local NetworkUtil = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
local RemoteRegistry = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("RemoteRegistry"))
local ProfileService = require(script.Parent.ProfileService)
local EconomyService = require(script.Parent.EconomyService)
local WorldCoordinates = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("WorldCoordinates"))

export type RegionId = CommonTypes.RegionId

local RegionService = {}

local REGION_SPAWNS: { [string]: Vector3 } = WorldCoordinates.RegionSpawns

local REGION_GATE_PROMPTS: { [string]: PromptConfig } = {
	EmpireDistrict = { folderName = "EmpireDistrict", promptName = "Prompt_Gate_EmpireDistrict" },
	AshenDomain = { folderName = "EmpireDistrict", promptName = "Prompt_Gate_EmpireDistrict" },
	WhisperingWilds = { folderName = "WhisperingWilds", promptName = "Prompt_Gate_WhisperingWilds" },
	ForgottenWilds = { folderName = "WhisperingWilds", promptName = "Prompt_Gate_WhisperingWilds" },
	HollowRealm = { folderName = "HollowRealm", promptName = "Prompt_Gate_HollowRealm" },
	CelestialRift = { folderName = "HollowRealm", promptName = "Prompt_Gate_HollowRealm" },
	SunkenVault = { folderName = "SunkenVault", promptName = "Prompt_Gate_SunkenVault" },
	ObsidianVaults = { folderName = "SunkenVault", promptName = "Prompt_Gate_SunkenVault" },
}

local MARKET_RETURN_PROMPTS: { PromptConfig } = {
	{ folderName = "EmpireDistrict", promptName = "Prompt_ReturnMarket_Empire" },
	{ folderName = "WhisperingWilds", promptName = "Prompt_ReturnMarket_Wilds" },
	{ folderName = "HollowRealm", promptName = "Prompt_ReturnMarket_Hollow" },
	{ folderName = "ObsidianOutpost", promptName = "Prompt_ReturnMarket_Vault" },
}

local function isPlayerNearPrompt(player: Player, rootFolder: Instance, promptName: string): boolean
	local prompt = rootFolder:FindFirstChild(promptName, true)
	if not prompt or not prompt:IsA("ProximityPrompt") or not prompt.Enabled then
		return false
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return false
	end

	local parent = prompt.Parent
	local position: Vector3
	if parent and parent:IsA("Attachment") then
		position = parent.WorldPosition
	elseif parent and parent:IsA("BasePart") then
		position = parent.Position
	elseif parent and parent:IsA("Model") then
		position = parent:GetPivot().Position
	else
		return false
	end

	return ((root :: BasePart).Position - position).Magnitude <= prompt.MaxActivationDistance + 2
end

local function isNearRegionGateway(player: Player, targetRegion: string): boolean
	local world = Workspace:FindFirstChild("RelicRushWorld")
	if not world then
		return false
	end

	if targetRegion == "ForgottenMarket" then
		for _, entry in ipairs(MARKET_RETURN_PROMPTS) do
			local regionFolder = world:FindFirstChild(entry.folderName)
			if regionFolder and isPlayerNearPrompt(player, regionFolder, entry.promptName) then
				return true
			end
		end
		return false
	end

	local entry = REGION_GATE_PROMPTS[targetRegion]
	if not entry then
		return false
	end
	local market = world:FindFirstChild("ForgottenMarket")
	if not market then
		return false
	end
	return isPlayerNearPrompt(player, market, entry.promptName)
end


function RegionService.CanAccessRegion(player: Player, regionId: string): (boolean, string)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Player profile unavailable."
	end

	-- Forgotten Market is the default hub open to all
	if regionId == "ForgottenMarket" then
		return true, "Authorized"
	end

	-- The starter bond is the sole prerequisite for the free Wilds region.
	-- Apply this before consulting saved unlock aliases so stale/forged flags
	-- cannot bypass the progression gate.
	if regionId == "ForgottenWilds" or regionId == "WhisperingWilds" then
		if not profile.hasSelectedStarter or #profile.inventory < 1 then
			profile.unlockedZones.ForgottenWilds = nil
			profile.unlockedRegions.ForgottenWilds = nil
			profile.unlockedRegions.WhisperingWilds = nil
			return false, "Locked: Bond with a starter relic from Elder Corvus first."
		end
	end

	-- If already unlocked in profile, access is granted
	if profile.unlockedRegions and profile.unlockedRegions[regionId] then
		return true, "Authorized"
	end
	if profile.unlockedZones and profile.unlockedZones[regionId] then
		return true, "Authorized"
	end

	-- Check unlock prerequisites and zone aliases
	if regionId == "ForgottenWilds" or regionId == "WhisperingWilds" then
		if profile.hasSelectedStarter and #profile.inventory >= 1 then
			profile.unlockedRegions["ForgottenWilds"] = true
			profile.unlockedRegions["WhisperingWilds"] = true
			profile.unlockedZones["ForgottenWilds"] = true
			return true, "Verdant veil traversed! Welcome to the Forgotten Wilds."
		else
			return false, "Locked: Bond with a starter relic from Elder Corvus first."
		end

	elseif regionId == "SunkenVault" or regionId == "ObsidianVaults" then
		-- Sunken Vault is a paid permanent unlock ($350). A starter bond is
		-- not sufficient; BaseService.UnlockZone is the only purchase path.
		local isUnlocked = (profile.unlockedZones and profile.unlockedZones["SunkenVault"] == true)
			or (profile.unlockedRegions and (
				profile.unlockedRegions["SunkenVault"] == true
				or profile.unlockedRegions["ObsidianVaults"] == true
			))
		if isUnlocked then
			profile.unlockedZones["SunkenVault"] = true
			profile.unlockedRegions["SunkenVault"] = true
			profile.unlockedRegions["ObsidianVaults"] = true
			return true, "Submerged catacombs breached! Welcome to the Sunken Vault."
		end
		return false, "Locked: Purchase permanent Sunken Vault access for $350 from the Zone Map."

	elseif regionId == "AshenDomain" or regionId == "EmpireDistrict" then
		if profile.baseData.tier >= 2 or profile.completedHeistsCount >= 1 or (profile.unlockedZones and profile.unlockedZones["AshenDomain"]) then
			profile.unlockedZones["AshenDomain"] = true
			profile.unlockedRegions["AshenDomain"] = true
			profile.unlockedRegions["EmpireDistrict"] = true
			return true, "Imperial volcanic gates breached! Welcome to the Ashen Domain."
		else
			return false, "Locked: Requires Codex Tier 2 (Upgrade Base Workshop to Tier 2 or complete an Infiltration)."
		end

	elseif regionId == "CelestialRift" or regionId == "HollowRealm" then
		if (profile.completedHeistsCount >= 2 and #profile.inventory >= 2) or (profile.unlockedZones and profile.unlockedZones["CelestialRift"]) then
			profile.unlockedZones["CelestialRift"] = true
			profile.unlockedRegions["CelestialRift"] = true
			profile.unlockedRegions["HollowRealm"] = true
			return true, "The Astral Void recognizes your mastery. Entering the Celestial Rift."
		else
			return false, "Locked: The Void Rift rejects you. Requires at least 2 completed Infiltrations and 2 bonded Relics."
		end
	end

	return false, "Unknown region ID: " .. tostring(regionId)
end

function RegionService.TravelToRegion(player: Player, targetRegion: string): (boolean, string)
	if not isNearRegionGateway(player, targetRegion) then
		return false, "You must be beside the correct regional gateway or return portal to travel."
	end

	local canAccess, reason = RegionService.CanAccessRegion(player, targetRegion)
	if not canAccess then
		local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
		NetworkUtil.FireClient(notif, player, "Gateway Sealed", reason, "Warning")
		return false, reason
	end

	local spawnPos = REGION_SPAWNS[targetRegion]
	if not spawnPos then
		return false, "Invalid spawn position for region: " .. tostring(targetRegion)
	end

	-- Do not report successful travel when the character/root is unavailable.
	local character = player.Character
	if not character then
		return false, "Character unavailable. Please try travelling again."
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false, "Character root unavailable. Please try travelling again."
	end

	-- Teleport Player Safely
	(root :: BasePart).CFrame = CFrame.new(spawnPos)

	local profile = ProfileService.GetProfile(player)
	if profile then
		profile.unlockedRegions[targetRegion] = true
		EconomyService.SyncProfileToClient(player)

		local questServiceModule = script.Parent:FindFirstChild("QuestService")
		if questServiceModule then
			local QuestService = require(questServiceModule :: ModuleScript) :: any
			QuestService.EvaluateQuests(player)
		end
	end

	local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
	NetworkUtil.FireClient(notif, player, "Region Entered", "Traveled to " .. targetRegion .. "!", "Success")

	return true, "Traveled to " .. targetRegion
end

function RegionService.Init()
	local travelFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.RequestTravelRegion)
	travelFn.OnServerInvoke = function(player: Player, targetRegion: any)
		if type(targetRegion) ~= "string" then
			return { success = false, message = "Invalid region parameter." }
		end
		local ok, msg = RegionService.TravelToRegion(player, targetRegion)
		return { success = ok, message = msg }
	end

	print("[RegionService] Authoritative region progression service initialized.")
end

return RegionService