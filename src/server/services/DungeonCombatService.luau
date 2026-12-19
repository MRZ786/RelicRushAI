--!strict
-- DungeonCombatService.luau
-- Authoritative Dungeon Complexes, Environmental Traps, Puzzles, Guardian PvE Action Combat,
-- and Designated Low-Risk Contested PvP Zones for Relic Rush.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CommonTypes = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("types"):WaitForChild("CommonTypes"))
local EconomyConfig = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("EconomyConfig"))
local RelicDefinitions = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("RelicDefinitions"))
local NetworkUtil = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
local RemoteRegistry = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("RemoteRegistry"))

local ProfileService = require(script.Parent.ProfileService)
local EconomyService = require(script.Parent.EconomyService)
local QuestService = require(script.Parent.QuestService)
local InventoryService = require(script.Parent.InventoryService)
local RegionService = require(script.Parent.RegionService)

export type GuardianData = {
	id: string,
	name: string,
	dungeonId: string,
	model: Model?,
	maxHealth: number,
	currentHealth: number,
	position: Vector3,
	isAlive: boolean,
	respawnTimestamp: number,
	lootGranted: boolean,
}

local DungeonCombatService = {}

-- 3 Signature Regional Dungeons
local DUNGEONS = {
	["Dungeon_Wilds_Crypt"] = {
		id = "Dungeon_Wilds_Crypt",
		name = "Sunken Crypt of the Druids",
		zoneId = "ForgottenWilds",
		entrancePos = Vector3.new(-6200, 10, -500),
		exitPos = Vector3.new(-6100, 12, -500),
		puzzleSequence = { "Earth", "Water", "Flora", "Sun" },
		playerPuzzleProgress = {} :: { [number]: number }, -- [userId] = nextExpectedIndex
		guardianId = "Guardian_DruidGolem",
		bossDefeated = {} :: { [number]: boolean },
	},
	["Dungeon_Ashen_Catacombs"] = {
		id = "Dungeon_Ashen_Catacombs",
		name = "Catacombs of the Praetors",
		zoneId = "AshenDomain",
		entrancePos = Vector3.new(-1200, 10, -5200),
		exitPos = Vector3.new(-1150, 12, -5200),
		plateTimers = {} :: { [number]: number }, -- [userId] = expiryTimestamp
		platesActive = {} :: { [number]: { [number]: boolean } },
		guardianId = "Guardian_PraetorCenturion",
		bossDefeated = {} :: { [number]: boolean },
	},
	["Dungeon_Hollow_Sanctum"] = {
		id = "Dungeon_Hollow_Sanctum",
		name = "Astral Sanctum of the Void",
		zoneId = "CelestialRift",
		entrancePos = Vector3.new(6500, 290, 800),
		exitPos = Vector3.new(6400, 292, 800),
		lightPathIndex = {} :: { [number]: number },
		guardianId = "Guardian_VoidSentinel",
		bossDefeated = {} :: { [number]: boolean },
	},
}

-- Dungeon Boss Guardians
local GUARDIANS: { [string]: GuardianData } = {
	["Guardian_DruidGolem"] = {
		id = "Guardian_DruidGolem",
		name = "Ancient Ironwood Golem",
		dungeonId = "Dungeon_Wilds_Crypt",
		maxHealth = 250,
		currentHealth = 250,
		position = Vector3.new(-6200, 10, -700),
		isAlive = true,
		respawnTimestamp = 0,
		lootGranted = false,
	},
	["Guardian_PraetorCenturion"] = {
		id = "Guardian_PraetorCenturion",
		name = "Praetorian Centurion Shade",
		dungeonId = "Dungeon_Ashen_Catacombs",
		maxHealth = 350,
		currentHealth = 350,
		position = Vector3.new(-1200, 10, -5400),
		isAlive = true,
		respawnTimestamp = 0,
		lootGranted = false,
	},
	["Guardian_VoidSentinel"] = {
		id = "Guardian_VoidSentinel",
		name = "Void Singularity Sentinel",
		dungeonId = "Dungeon_Hollow_Sanctum",
		maxHealth = 450,
		currentHealth = 450,
		position = Vector3.new(6500, 290, 1000),
		isAlive = true,
		respawnTimestamp = 0,
		lootGranted = false,
	},
}

-- Designated Contested PvP Zone: The Scorched Crucible in Ashen Domain
local PVP_CRUCIBLE_BOUNDS = {
	minX = -80, maxX = 80,
	minZ = -4580, maxZ = -4420,
	minY = 0, maxY = 60,
}

local playerPvPStates: { [number]: boolean } = {}

function DungeonCombatService.IsPlayerInPvPZone(position: Vector3): boolean
	return position.X >= PVP_CRUCIBLE_BOUNDS.minX and position.X <= PVP_CRUCIBLE_BOUNDS.maxX
		and position.Z >= PVP_CRUCIBLE_BOUNDS.minZ and position.Z <= PVP_CRUCIBLE_BOUNDS.maxZ
		and position.Y >= PVP_CRUCIBLE_BOUNDS.minY and position.Y <= PVP_CRUCIBLE_BOUNDS.maxY
end

local DUNGEON_WORLD_TARGETS: { [string]: { zoneName: string, regionId: string, guardianName: string, rewardName: string } } = {
	Dungeon_Wilds_Crypt = {
		zoneName = "WhisperingWilds",
		regionId = "WhisperingWilds",
		guardianName = "Guardian_DruidGolem_Model",
		rewardName = "DruidSarcophagus",
	},
	Dungeon_Ashen_Catacombs = {
		zoneName = "EmpireDistrict",
		regionId = "EmpireDistrict",
		guardianName = "Guardian_PraetorCenturion_Model",
		rewardName = "PraetorSarcophagus",
	},
	Dungeon_Hollow_Sanctum = {
		zoneName = "HollowRealm",
		regionId = "HollowRealm",
		guardianName = "Guardian_VoidSentinel_Model",
		rewardName = "SingularityReliquary",
	},
}

local function getPlayerRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function getDungeonTargetPosition(dungeonId: string, targetName: string): Vector3?
	local targetInfo = DUNGEON_WORLD_TARGETS[dungeonId]
	if not targetInfo then
		return nil
	end
	local world = Workspace:FindFirstChild("RelicRushWorld")
	local zone = world and world:FindFirstChild(targetInfo.zoneName)
	local target = zone and zone:FindFirstChild(targetName, true)
	if not target then
		return nil
	end
	if target:IsA("BasePart") then
		return target.Position
	elseif target:IsA("Model") then
		return target:GetPivot().Position
	end
	local part = target:FindFirstChildWhichIsA("BasePart", true)
	return if part then part.Position else nil
end

local function validateDungeonAccess(player: Player, dungeonId: string): (boolean, string)
	local targetInfo = DUNGEON_WORLD_TARGETS[dungeonId]
	if not targetInfo then
		return false, "Unknown dungeon complex."
	end
	local allowed, message = RegionService.CanAccessRegion(player, targetInfo.regionId)
	if not allowed then
		return false, message
	end
	return true, "Authorized."
end

local function validateDungeonProximity(player: Player, dungeonId: string, targetName: string, maxDistance: number): (boolean, string)
	local root = getPlayerRoot(player)
	if not root then
		return false, "Character unavailable."
	end
	local targetPosition = getDungeonTargetPosition(dungeonId, targetName)
	if not targetPosition then
		return false, targetName .. " is unavailable."
	end
	local distance = (root.Position - targetPosition).Magnitude
	if distance > maxDistance then
		return false, string.format("Move closer to %s (Distance: %.1f studs).", targetName, distance)
	end
	return true, "Authorized."
end

local function isDungeonPuzzleSolved(player: Player, dungeonId: string): boolean
	local dungeon = DUNGEONS[dungeonId]
	if not dungeon then
		return false
	end

	local userId = player.UserId
	if dungeonId == "Dungeon_Wilds_Crypt" then
		return (dungeon.playerPuzzleProgress[userId] or 1) > #dungeon.puzzleSequence
	elseif dungeonId == "Dungeon_Ashen_Catacombs" then
		local activePlates = dungeon.platesActive[userId]
		if not activePlates or (dungeon.plateTimers[userId] or 0) <= os.time() then
			return false
		end
		return activePlates[1] == true and activePlates[2] == true and activePlates[3] == true
	elseif dungeonId == "Dungeon_Hollow_Sanctum" then
		return (dungeon.lightPathIndex[userId] or 1) > 4
	end

	return false
end

-- =============================================================================
-- PUZZLE INTERACTION LOGIC
-- =============================================================================
function DungeonCombatService.InteractPuzzle(player: Player, dungeonId: string, puzzleElement: string): (boolean, string, boolean)
	local dungeon = DUNGEONS[dungeonId]
	if not dungeon then
		return false, "Unknown dungeon complex.", false
	end

	local allowed, accessMessage = validateDungeonAccess(player, dungeonId)
	if not allowed then
		return false, accessMessage, false
	end

	local targetName: string
	if dungeonId == "Dungeon_Wilds_Crypt" then
		if puzzleElement ~= "Earth" and puzzleElement ~= "Water" and puzzleElement ~= "Flora" and puzzleElement ~= "Sun" then
			return false, "Invalid elemental rune.", false
		end
		targetName = "CryptRune_" .. puzzleElement
	elseif dungeonId == "Dungeon_Ashen_Catacombs" then
		local plateNum = tonumber(puzzleElement)
		if not plateNum or plateNum % 1 ~= 0 or plateNum < 1 or plateNum > 3 then
			return false, "Invalid pressure plate.", false
		end
		targetName = "PressurePlate_" .. tostring(plateNum)
	else
		local plateNum = tonumber(puzzleElement)
		if not plateNum or plateNum % 1 ~= 0 or plateNum < 1 or plateNum > 4 then
			return false, "Invalid astral light plate.", false
		end
		targetName = "AstralLightPlate" .. tostring(plateNum)
	end

	local nearPuzzle, proximityMessage = validateDungeonProximity(player, dungeonId, targetName, 18)
	if not nearPuzzle then
		return false, proximityMessage, false
	end

	local uId = player.UserId

	if dungeonId == "Dungeon_Wilds_Crypt" then
		-- Elemental Rune Sequence: Earth (1) -> Water (2) -> Flora (3) -> Sun (4)
		local currentStep = dungeon.playerPuzzleProgress[uId] or 1
		local expectedElement = dungeon.puzzleSequence[currentStep]

		if puzzleElement == expectedElement then
			if currentStep == #dungeon.puzzleSequence then
				dungeon.playerPuzzleProgress[uId] = #dungeon.puzzleSequence + 1
				return true, "✨ The final elemental seal resonates! The crypt gate unseals!", true
			else
				dungeon.playerPuzzleProgress[uId] = currentStep + 1
				return true, string.format("Rune '%s' aligns! [%d/%d seals active]", puzzleElement, currentStep, #dungeon.puzzleSequence), false
			end
		else
			-- Mistake resets sequence
			dungeon.playerPuzzleProgress[uId] = 1
			return false, string.format("⚡ Runic backlash! '%s' disrupted the alignment. The seals reset.", puzzleElement), false
		end

	elseif dungeonId == "Dungeon_Ashen_Catacombs" then
		-- Timed Pressure Plates (Plates 1, 2, 3 must all be triggered within 18s)
		local plateNum = tonumber(puzzleElement) or 1
		local now = os.time()
		local expiry = dungeon.plateTimers[uId] or 0

		if now > expiry then
			dungeon.platesActive[uId] = {}
			dungeon.plateTimers[uId] = now + 18
		end

		dungeon.platesActive[uId] = dungeon.platesActive[uId] or {}
		dungeon.platesActive[uId][plateNum] = true

		local activeCount = 0
		for _ in pairs(dungeon.platesActive[uId]) do
			activeCount += 1
		end

		if activeCount >= 3 then
			dungeon.plateTimers[uId] = now + 9999
			return true, "⚙️ Heavy bronze gears engage! All 3 pressure plates locked! The portcullis raises!", true
		else
			local timeLeft = (dungeon.plateTimers[uId] or now) - now
			return true, string.format("Plate %d depressed! [%d/3 active • %ds remaining]", plateNum, activeCount, math.max(0, timeLeft)), false
		end

	elseif dungeonId == "Dungeon_Hollow_Sanctum" then
		-- Levitating Crystal Light-Path (Step on plates 1 to 4)
		local stepNum = tonumber(puzzleElement) or 1
		local cur = dungeon.lightPathIndex[uId] or 1

		if stepNum == cur then
			if cur == 4 then
				dungeon.lightPathIndex[uId] = 5
				return true, "🌌 Starlight bridge solidifies across the cosmic void! Passage granted!", true
			else
				dungeon.lightPathIndex[uId] = cur + 1
				return true, string.format("Void crystal %d illuminated! [%d/4]", stepNum, cur), false
			end
		else
			dungeon.lightPathIndex[uId] = 1
			return false, "The astral platform fades into shadow! Path reset.", false
		end
	end

	return false, "Unrecognized puzzle operation.", false
end

-- =============================================================================
-- ACTION COMBAT SYSTEM (PVE GUARDIANS & CONTESTED PVP)
-- =============================================================================
function DungeonCombatService.PlayerAttack(player: Player, targetEntityId: string): (boolean, string, number)
	local char = player.Character
	if not char then return false, "Character not found.", 0 end
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then return false, "RootPart not found.", 0 end

	local profile = ProfileService.GetProfile(player)
	if not profile then return false, "Profile unavailable.", 0 end

	-- Calculate Player Attack Power based on Equipped Relic
	local attackDamage = 35
	if profile.equippedRelicId then
		for _, inst in ipairs(profile.inventory) do
			if inst.instanceId == profile.equippedRelicId then
				local def = RelicDefinitions.Get(inst.definitionId)
				if def then
					if def.rarity == "Mythic" or def.id == "relic_hollow_crown" then
						attackDamage = 95
					elseif def.rarity == "Legendary" then
						attackDamage = 75
					elseif def.rarity == "Epic" then
						attackDamage = 60
					elseif def.rarity == "Rare" then
						attackDamage = 48
					end
				end
				break
			end
		end
	end

	-- 1. Check if Target is a Dungeon Guardian
	local guardian = GUARDIANS[targetEntityId]
	if guardian and guardian.isAlive then
		local allowed, accessMessage = validateDungeonAccess(player, guardian.dungeonId)
		if not allowed then
			return false, accessMessage, 0
		end
		if not isDungeonPuzzleSolved(player, guardian.dungeonId) then
			return false, "Solve the dungeon's full puzzle sequence before challenging its guardian.", 0
		end
		local guardianModelName = DUNGEON_WORLD_TARGETS[guardian.dungeonId].guardianName
		local targetPosition = getDungeonTargetPosition(guardian.dungeonId, guardianModelName) or guardian.position
		local dist = (hrp.Position - targetPosition).Magnitude
		if dist > 24 then
			return false, "Target is out of attack range.", 0
		end

		guardian.currentHealth = math.max(0, guardian.currentHealth - attackDamage)
		local event = NetworkUtil.GetEvent(RemoteRegistry.Events.CombatDamageDealt)
		NetworkUtil.FireClient(event, player, guardian.name, attackDamage, guardian.currentHealth, guardian.maxHealth)

		if guardian.currentHealth <= 0 then
			guardian.isAlive = false
			guardian.respawnTimestamp = os.time() + 180 -- 3-minute respawn timer

			local dungeon = DUNGEONS[guardian.dungeonId]
			if dungeon then
				dungeon.bossDefeated[player.UserId] = true
			end

			local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
			NetworkUtil.FireClient(notif, player, "🏆 Guardian Vanquished!", string.format("You defeated %s! The treasure vault is now accessible.", guardian.name), "Success")
			return true, string.format("Vanquished %s!", guardian.name), attackDamage
		end

		return true, string.format("Hit %s for %d damage!", guardian.name, attackDamage), attackDamage
	end

	-- 2. Check if Target is a Rival Player in Contested PvP Zone
	local targetPlayer = Players:GetPlayerByUserId(tonumber(targetEntityId) or 0)
	if targetPlayer and targetPlayer ~= player then
		local targetChar = targetPlayer.Character
		local targetHrp = targetChar and targetChar:FindFirstChild("HumanoidRootPart") :: BasePart?
		if targetHrp then
			-- Verify BOTH players are in the designated PvP Crucible
			local attackerInPvP = DungeonCombatService.IsPlayerInPvPZone(hrp.Position)
			local targetInPvP = DungeonCombatService.IsPlayerInPvPZone(targetHrp.Position)

			if not attackerInPvP or not targetInPvP then
				return false, "PvP is strictly disabled outside The Scorched Crucible.", 0
			end

			local dist = (hrp.Position - targetHrp.Position).Magnitude
			if dist > 18 then
				return false, "Rival player is out of melee range.", 0
			end

			local pvpDamage = math.floor(attackDamage * 0.4) -- Balanced PvP damage scaling
			local targetHum = targetChar:FindFirstChildOfClass("Humanoid")
			if targetHum then
				targetHum:TakeDamage(pvpDamage)

				local event = NetworkUtil.GetEvent(RemoteRegistry.Events.CombatDamageDealt)
				NetworkUtil.FireClient(event, player, targetPlayer.DisplayName, pvpDamage, math.max(0, targetHum.Health), targetHum.MaxHealth)

				-- Check for Non-Destructive PvP Knockout
				if targetHum.Health <= 0 then
					-- Reward attacker with system honor bonus
					EconomyService.AddCash(player, 50)
					EconomyService.AddShards(player, 10)

					local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
					NetworkUtil.FireClient(notif, player, "⚔️ Crucible Victory!", string.format("Defeated %s in the Crucible! Earned $50 Honor Cash & 10 Shards.", targetPlayer.DisplayName), "Success")
					NetworkUtil.FireClient(notif, targetPlayer, "🛡️ Crucible Defeat", "Fell in the Crucible. Respawning safely with zero relic or wallet losses.", "Warning")
				end

				return true, string.format("Hit %s for %d PvP damage!", targetPlayer.DisplayName, pvpDamage), pvpDamage
			end
		end
	end

	return false, "No valid combat target in range.", 0
end

-- =============================================================================
-- DUNGEON TREASURE VAULT REWARDS
-- =============================================================================
function DungeonCombatService.ClaimDungeonTreasure(player: Player, dungeonId: string): (boolean, string)
	local dungeon = DUNGEONS[dungeonId]
	if not dungeon then return false, "Unknown dungeon." end

	local allowed, accessMessage = validateDungeonAccess(player, dungeonId)
	if not allowed then
		return false, accessMessage
	end

	local targetName = DUNGEON_WORLD_TARGETS[dungeonId].rewardName
	local nearTreasure, proximityMessage = validateDungeonProximity(player, dungeonId, targetName, 18)
	if not nearTreasure then
		return false, proximityMessage
	end

	local uId = player.UserId
	if not isDungeonPuzzleSolved(player, dungeonId) then
		return false, "The dungeon puzzle sequence is incomplete."
	end
	if not dungeon.bossDefeated[uId] then
		return false, "The guardian seal remains active. Defeat the guardian to claim the vault."
	end

	local profile = ProfileService.GetProfile(player)
	if not profile then return false, "Profile unavailable." end

	-- Check cooldown or per-session claim
	dungeon.bossDefeated[uId] = false -- Reset for repeat runs

	if dungeonId == "Dungeon_Wilds_Crypt" then
		EconomyService.AddCash(player, 150)
		EconomyService.AddShards(player, 40)
		InventoryService.AddRelic(player, "relic_shadow_talisman")
		QuestService.EvaluateQuests(player)
		return true, "Ancient Druid Sarcophagus unlocked! Awarded $150 Cash, 40 Shards, and Shadow Talisman!"

	elseif dungeonId == "Dungeon_Ashen_Catacombs" then
		EconomyService.AddCash(player, 220)
		EconomyService.AddShards(player, 65)
		InventoryService.AddRelic(player, "relic_merchants_eye")
		QuestService.EvaluateQuests(player)
		return true, "Imperial Praetor Sarcophagus opened! Awarded $220 Cash, 65 Shards, and Merchant's Eye!"

	elseif dungeonId == "Dungeon_Hollow_Sanctum" then
		EconomyService.AddCash(player, 350)
		EconomyService.AddShards(player, 120)
		InventoryService.AddRelic(player, "relic_hollow_crown")
		QuestService.EvaluateQuests(player)
		return true, "🌌 Reliquary of the Void opened! Awarded $350 Cash, 120 Shards, and The Hollow Crown!"
	end

	return false, "Invalid vault claim."
end

-- =============================================================================
-- INITIALIZATION & HEARTBEAT LOOP
-- =============================================================================
function DungeonCombatService.Init()
	print("[DungeonCombatService] Initializing Dungeons, Traps, Guardian AI, and Contested PvP...")

	-- 1. Hook Remote Functions
	local attackFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.RequestCombatAttack)
	attackFn.OnServerInvoke = function(player: Player, targetId: any)
		if type(targetId) ~= "string" then
			return { success = false, message = "Invalid combat target." }
		end
		local ok, msg, dmg = DungeonCombatService.PlayerAttack(player, targetId)
		return { success = ok, message = msg, damage = dmg }
	end

	local puzzleFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.DungeonInteractPuzzle)
	puzzleFn.OnServerInvoke = function(player: Player, dungeonId: any, element: any)
		if type(dungeonId) ~= "string" or type(element) ~= "string" then
			return { success = false, message = "Invalid puzzle arguments." }
		end
		local ok, msg, solved = DungeonCombatService.InteractPuzzle(player, dungeonId, element)
		return { success = ok, message = msg, isSolved = solved }
	end

	local treasureFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.DungeonClaimTreasure)
	treasureFn.OnServerInvoke = function(player: Player, dungeonId: any)
		if type(dungeonId) ~= "string" then
			return { success = false, message = "Invalid dungeon id." }
		end
		local ok, msg = DungeonCombatService.ClaimDungeonTreasure(player, dungeonId)
		return { success = ok, message = msg }
	end

	-- 2. PvP Boundary Detection & Guardian Respawn Loop
	task.spawn(function()
		while true do
			task.wait(1.0)
			local now = os.time()

			-- Check Guardian Respawns
			for _, g in pairs(GUARDIANS) do
				if not g.isAlive and now >= g.respawnTimestamp then
					g.isAlive = true
					g.currentHealth = g.maxHealth
					local dungeon = DUNGEONS[g.dungeonId]
					if dungeon then
						-- A guardian's new life cycle must not leave an old unclaimed
						-- treasure entitlement behind for a later encounter.
						table.clear(dungeon.bossDefeated)
					end
					print(string.format("[DungeonCombat] Guardian '%s' has regenerated!", g.name))
				end
			end

			-- Check Active Players for Contested PvP State Transitions
			for _, player in ipairs(Players:GetPlayers()) do
				local char = player.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
				if hrp then
					local inPvP = DungeonCombatService.IsPlayerInPvPZone(hrp.Position)
					local wasInPvP = playerPvPStates[player.UserId] or false

					if inPvP ~= wasInPvP then
						playerPvPStates[player.UserId] = inPvP
						local pvpEvent = NetworkUtil.GetEvent(RemoteRegistry.Events.PvPZoneStateChanged)
						NetworkUtil.FireClient(pvpEvent, player, inPvP)

						local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
						if inPvP then
							NetworkUtil.FireClient(notif, player, "⚔️ The Scorched Crucible", "WARNING: Entering Contested PvP Zone. Attacks against rival players enabled!", "Warning")
						else
							NetworkUtil.FireClient(notif, player, "🛡️ Protected Zone", "Exited Contested Zone. Attacks against rival players disabled.", "Info")
						end
					end
				end
			end
		end
	end)

	print("[DungeonCombatService] Dungeons & Action Combat initialized successfully.")
end

return DungeonCombatService
