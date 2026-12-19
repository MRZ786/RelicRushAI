--!strict
-- ProfileService.luau
-- Robust, versioned persistence manager with session locking and Studio fallback
-- Schema Version 4: 20-Player Server, Starting Cash $500, 10 Relic Base Plinths, Limited Offline Income, Safe Raids

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local CommonTypes = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("types"):WaitForChild("CommonTypes"))
local EconomyConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("EconomyConfig"))
local RelicDefinitions = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("RelicDefinitions"))
local NetworkUtil = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
local RemoteRegistry = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("RemoteRegistry"))

type PlayerProfile = CommonTypes.PlayerProfile
type RelicInstance = CommonTypes.RelicInstance

local DATASTORE_NAME = "RelicRush_PlayerData_v3"
local SESSION_LOCK_STORE_NAME = "RelicRush_PlayerSessions_v1"
local SESSION_LOCK_LEASE_SECONDS = 180
local SESSION_LOCK_ATTEMPTS = 5
local CURRENT_SCHEMA_VERSION = 5
local AUTO_SAVE_INTERVAL = 60

local ProfileService = {}

local activeProfiles: { [number]: PlayerProfile } = {}
local activeSessions: { [number]: string } = {}
local loadingProfiles: { [number]: boolean } = {}
local savingProfiles: { [number]: boolean } = {}
local unloadingProfiles: { [number]: boolean } = {}
local isMockMode = false

-- Fallback in-memory store for Studio sessions where DataStore API is disabled
local mockStore: { [string]: any } = {}
local dataStore: GlobalDataStore? = nil
local sessionStore: GlobalDataStore? = nil

local function initDataStore()
	-- Studio always uses an isolated mock store so automated tests never touch real player data.
	if RunService:IsStudio() then
		dataStore = nil
		sessionStore = nil
		isMockMode = true
		print("[ProfileService] Studio session detected. Using isolated in-memory profiles; production DataStores are untouched.")
		return
	end

	-- Published servers must never silently switch to volatile storage.
	local success, result = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end)
	if not success or not result then
		error(string.format(
			"[ProfileService] Production profile DataStore could not be acquired (%s). Refusing to start with volatile player data.",
			tostring(result)
		), 0)
	end

	local sessionSuccess, sessionResult = pcall(function()
		return DataStoreService:GetDataStore(SESSION_LOCK_STORE_NAME)
	end)
	if not sessionSuccess or not sessionResult then
		error(string.format(
			"[ProfileService] Production session-lock DataStore could not be acquired (%s). Refusing to start without cross-server session protection.",
			tostring(sessionResult)
		), 0)
	end

	local profileProbeSuccess, profileProbeError = pcall(function()
		(result :: GlobalDataStore):GetAsync("__connectivity_probe__")
	end)
	if not profileProbeSuccess then
		error(string.format(
			"[ProfileService] Production profile DataStore connectivity probe failed (%s). Refusing to start with volatile player data.",
			tostring(profileProbeError)
		), 0)
	end

	local sessionProbeSuccess, sessionProbeError = pcall(function()
		(sessionResult :: GlobalDataStore):GetAsync("__connectivity_probe__")
	end)
	if not sessionProbeSuccess then
		error(string.format(
			"[ProfileService] Production session-lock DataStore connectivity probe failed (%s). Refusing to start without cross-server session protection.",
			tostring(sessionProbeError)
		), 0)
	end

	-- Read access alone is insufficient: verify that the exact write primitives
	-- used by profile saves and session locking are available before admitting players.
	local probeKey = "__write_probe_" .. HttpService:GenerateGUID(false)
	local profileWriteSuccess, profileWriteResult = pcall(function()
		return (result :: GlobalDataStore):UpdateAsync(probeKey, function()
			return {
				createdAt = os.time(),
				jobId = game.JobId,
				probeToken = probeKey,
			}
		end)
	end)
	if not profileWriteSuccess or type(profileWriteResult) ~= "table" or profileWriteResult.probeToken ~= probeKey then
		error(string.format(
			"[ProfileService] Production profile DataStore UpdateAsync probe failed (%s). Refusing to start.",
			tostring(profileWriteResult)
		), 0)
	end
	pcall(function()
		(result :: GlobalDataStore):RemoveAsync(probeKey)
	end)

	local lockProbeToken = HttpService:GenerateGUID(false)
	local lockProbeKey = "__write_probe_" .. lockProbeToken
	local lockWriteSuccess, lockWriteResult = pcall(function()
		return (sessionResult :: GlobalDataStore):UpdateAsync(lockProbeKey, function()
			return {
				token = lockProbeToken,
				jobId = game.JobId,
				expiresAt = os.time() + 30,
			}
		end)
	end)
	if not lockWriteSuccess or type(lockWriteResult) ~= "table" or lockWriteResult.token ~= lockProbeToken then
		error(string.format(
			"[ProfileService] Production session-lock write probe failed (%s). Refusing to start without cross-server session protection.",
			tostring(lockWriteResult)
		), 0)
	end
	pcall(function()
		(sessionResult :: GlobalDataStore):RemoveAsync(lockProbeKey)
	end)

	dataStore = result :: GlobalDataStore
	sessionStore = sessionResult :: GlobalDataStore
	isMockMode = false
	print("[ProfileService] Production profile and session-lock DataStores successfully connected.")
end

local function getSessionLockKey(userId: number): string
	return "player_" .. tostring(userId)
end

local function acquireSessionLock(userId: number, sessionToken: string): (boolean, string?)
	local store = sessionStore
	if not store then
		return false, "Session-lock DataStore unavailable."
	end

	local lastError = "Another active session owns this profile."
	for attempt = 1, SESSION_LOCK_ATTEMPTS do
		local now = os.time()
		local success, result = pcall(function()
			return store:UpdateAsync(getSessionLockKey(userId), function(current)
				if type(current) == "table"
					and type(current.expiresAt) == "number"
					and current.expiresAt > now
					and current.token ~= sessionToken then
					return nil
				end

				return {
					token = sessionToken,
					jobId = game.JobId,
					expiresAt = now + SESSION_LOCK_LEASE_SECONDS,
				}
			end)
		end)

		if success and type(result) == "table" and result.token == sessionToken then
			return true, nil
		end
		if not success then
			lastError = tostring(result)
		end

		if attempt < SESSION_LOCK_ATTEMPTS then
			task.wait(math.min(attempt * 1.5, 5))
		end
	end

	return false, lastError
end

local function renewSessionLock(userId: number, sessionToken: string): boolean
	local store = sessionStore
	if not store then
		return false
	end

	local now = os.time()
	local success, result = pcall(function()
		return store:UpdateAsync(getSessionLockKey(userId), function(current)
			if type(current) ~= "table" or current.token ~= sessionToken then
				return nil
			end

			return {
				token = sessionToken,
				jobId = game.JobId,
				expiresAt = now + SESSION_LOCK_LEASE_SECONDS,
			}
		end)
	end)

	return success and type(result) == "table" and result.token == sessionToken
end

local function setProfileSessionFence(userId: number, sessionToken: string): boolean
	local store = dataStore
	if not store then
		return false
	end

	local success, result = pcall(function()
		return store:UpdateAsync(getSessionLockKey(userId), function(current)
			local updated = if type(current) == "table" then table.clone(current) else {}
			updated._sessionToken = sessionToken
			return updated
		end)
	end)

	return success and type(result) == "table" and result._sessionToken == sessionToken
end

local function clearProfileSessionFence(userId: number, sessionToken: string): boolean
	local store = dataStore
	if not store then
		return false
	end

	local success, result = pcall(function()
		return store:UpdateAsync(getSessionLockKey(userId), function(current)
			if type(current) ~= "table" or current._sessionToken ~= sessionToken then
				return nil
			end

			local updated = table.clone(current)
			updated._sessionToken = nil
			return updated
		end)
	end)

	return success and type(result) == "table" and result._sessionToken == nil
end

local function releaseSessionLock(userId: number, sessionToken: string): boolean
	local store = sessionStore
	if not store then
		return false
	end

	-- Clear the profile-store fencing token before releasing the lease. This keeps
	-- any delayed writer from the old session from overwriting the next owner's data.
	if not clearProfileSessionFence(userId, sessionToken) then
		warn(string.format("[ProfileService] Could not clear the profile fencing token for UserId %d; keeping the lease until expiry.", userId))
		return false
	end

	local now = os.time()
	local success, result = pcall(function()
		return store:UpdateAsync(getSessionLockKey(userId), function(current)
			if type(current) ~= "table" or current.token ~= sessionToken then
				return nil
			end

			-- Returning nil from UpdateAsync cancels the write; persist an expired lease instead.
			return {
				token = "",
				jobId = "",
				expiresAt = now,
			}
		end)
	end)

	return success and type(result) == "table" and result.token == "" and result.expiresAt == now
end

local function createDefaultProfile(userId: number): PlayerProfile
	-- Initialize 10 empty base relic slots
	local initialSlots: { [number]: string? } = {}
	for i = 1, EconomyConfig.BASE_RELIC_SLOTS do
		initialSlots[i] = nil
	end

	return {
		schemaVersion = CURRENT_SCHEMA_VERSION,
		playerId = userId,
		currencies = {
			Cash = EconomyConfig.STARTING_CASH, -- $500 per specification
			RelicShards = EconomyConfig.STARTING_SHARDS,
		},
		inventory = {},
		ownedItems = {},
		equippedRelicId = nil,
		baseData = {
			plotId = "plot_" .. tostring(userId),
			plotIndex = 1,
			tier = 1,
			placedObjects = {},
			slottedRelicIds = initialSlots,
			uncollectedTributeCash = 0,
			uncollectedTributeShards = 0,
			lastIncomeTick = os.time(),
			defenseRating = 10,
			plotAssigned = false,
			hasCollectedTribute = false,
			hasPlacedDefense = false,
		},
		discoveredRelics = {},
		hasSelectedStarter = false,
		hasHarvestedWildsNode = false,
		completedHeistsCount = 0,
		completedQuests = {},
		claimedQuests = {},
		discoveredLore = {},
		discoveredCaches = {},
		unlockedRegions = {
			["ForgottenMarket"] = true,
		},
		unlockedZones = {},
		rebirthData = {
			rebirthCount = 0,
			prestigeMultiplier = 1.0,
			totalRebirthSpentCash = 0,
		},
		tutorialStep = 0,
		completedTutorial = false,
		dailyQuestDay = math.floor(os.time() / 86400),
		dailyRelicNodesHarvested = 0,
		baseVaultStorage = {},
		showcaseRelicId = nil,
		relicSynergies = {},
		collectionMilestonesClaimed = {},
		lastSavedTimestamp = os.time(),
	}
end

local function migrateProfile(raw: any, userId: number): PlayerProfile
	if not raw or type(raw) ~= "table" then
		return createDefaultProfile(userId)
	end

	local version = tonumber(raw.schemaVersion) or 0
	-- Normalize containers before version-specific migrations so partial or older
	-- records cannot cause nil-index errors during player admission.
	if type(raw.currencies) ~= "table" then raw.currencies = {} end
	if type(raw.inventory) ~= "table" then raw.inventory = {} end
	if type(raw.baseData) ~= "table" then raw.baseData = {} end
	if version < CURRENT_SCHEMA_VERSION then
		raw.schemaVersion = CURRENT_SCHEMA_VERSION
		
		-- Ensure starting cash is at least $500 for legacy profiles with less
		raw.currencies = raw.currencies or {}
		if (tonumber(raw.currencies.Cash) or 0) < EconomyConfig.STARTING_CASH then
			raw.currencies.Cash = EconomyConfig.STARTING_CASH
		end
		raw.currencies.RelicShards = tonumber(raw.currencies.RelicShards) or 0

		raw.inventory = raw.inventory or {}
		raw.baseData = raw.baseData or {}
		raw.baseData.plotId = raw.baseData.plotId or ("plot_" .. tostring(userId))
		raw.baseData.plotIndex = raw.baseData.plotIndex or 1
		raw.baseData.tier = raw.baseData.tier or 1
		raw.baseData.placedObjects = raw.baseData.placedObjects or {}

		-- Initialize 10 slots if absent
		if not raw.baseData.slottedRelicIds then
			raw.baseData.slottedRelicIds = {}
			for i = 1, EconomyConfig.BASE_RELIC_SLOTS do
				raw.baseData.slottedRelicIds[i] = nil
			end
		end

		raw.baseData.uncollectedTributeCash = raw.baseData.uncollectedTributeCash or 0
		raw.baseData.uncollectedTributeShards = raw.baseData.uncollectedTributeShards or 0
		raw.baseData.lastIncomeTick = raw.baseData.lastIncomeTick or os.time()
		raw.baseData.defenseRating = raw.baseData.defenseRating or 10

		raw.unlockedZones = raw.unlockedZones or {}
		raw.rebirthData = raw.rebirthData or { rebirthCount = 0, prestigeMultiplier = 1.0, totalRebirthSpentCash = 0 }
		raw.collectionMilestonesClaimed = raw.collectionMilestonesClaimed or {}
	end

	-- Ensure all sub-tables and required scalar fields are populated.
	raw.schemaVersion = CURRENT_SCHEMA_VERSION
	raw.playerId = userId
	raw.currencies.Cash = tonumber(raw.currencies.Cash) or EconomyConfig.STARTING_CASH
	raw.currencies.RelicShards = tonumber(raw.currencies.RelicShards) or EconomyConfig.STARTING_SHARDS
	raw.baseData.plotId = raw.baseData.plotId or ("plot_" .. tostring(userId))
	raw.baseData.plotIndex = tonumber(raw.baseData.plotIndex) or 1
	raw.baseData.tier = tonumber(raw.baseData.tier) or 1
	raw.baseData.placedObjects = if type(raw.baseData.placedObjects) == "table" then raw.baseData.placedObjects else {}
	if type(raw.inventory) ~= "table" then raw.inventory = {} end
	if type(raw.ownedItems) ~= "table" then raw.ownedItems = {} end
	for itemId, quantity in pairs(raw.ownedItems) do
		if type(itemId) ~= "string" or type(quantity) ~= "number" then
			raw.ownedItems[itemId] = nil
		else
			local normalizedQuantity = math.max(0, math.floor(quantity))
			if normalizedQuantity == 0 then
				raw.ownedItems[itemId] = nil
			else
				raw.ownedItems[itemId] = normalizedQuantity
			end
		end
	end
	if type(raw.baseData.slottedRelicIds) ~= "table" then
		raw.baseData.slottedRelicIds = {}
		for i = 1, EconomyConfig.BASE_RELIC_SLOTS do
			raw.baseData.slottedRelicIds[i] = nil
		end
	end
	if raw.baseData.uncollectedTributeCash == nil then raw.baseData.uncollectedTributeCash = 0 end
	if raw.baseData.uncollectedTributeShards == nil then raw.baseData.uncollectedTributeShards = 0 end
	if not raw.unlockedZones then raw.unlockedZones = {} end
	if not raw.rebirthData then raw.rebirthData = { rebirthCount = 0, prestigeMultiplier = 1.0, totalRebirthSpentCash = 0 } end
	if type(raw.discoveredRelics) ~= "table" then raw.discoveredRelics = {} end
	if type(raw.completedQuests) ~= "table" then raw.completedQuests = {} end
	if type(raw.claimedQuests) ~= "table" then raw.claimedQuests = {} end
	if type(raw.discoveredLore) ~= "table" then raw.discoveredLore = {} end
	if type(raw.discoveredCaches) ~= "table" then raw.discoveredCaches = {} end
	if type(raw.unlockedRegions) ~= "table" then
		raw.unlockedRegions = { ForgottenMarket = true }
	end
	if type(raw.unlockedZones) ~= "table" then raw.unlockedZones = {} end
	if type(raw.rebirthData) ~= "table" then
		raw.rebirthData = { rebirthCount = 0, prestigeMultiplier = 1.0, totalRebirthSpentCash = 0 }
	end
	raw.rebirthData.rebirthCount = tonumber(raw.rebirthData.rebirthCount) or 0
	raw.rebirthData.prestigeMultiplier = tonumber(raw.rebirthData.prestigeMultiplier) or 1.0
	raw.rebirthData.totalRebirthSpentCash = tonumber(raw.rebirthData.totalRebirthSpentCash) or 0
	if type(raw.collectionMilestonesClaimed) ~= "table" then raw.collectionMilestonesClaimed = {} end
	if type(raw.baseVaultStorage) ~= "table" then raw.baseVaultStorage = {} end
	if type(raw.relicSynergies) ~= "table" then raw.relicSynergies = {} end
	if type(raw.hasSelectedStarter) ~= "boolean" then raw.hasSelectedStarter = false end
	if type(raw.hasHarvestedWildsNode) ~= "boolean" then raw.hasHarvestedWildsNode = false end
	-- The Wilds must never be implicitly unlocked by a default or legacy profile.
	-- RegionService grants these aliases only after a server-verified starter bond.
	if not raw.hasSelectedStarter then
		raw.unlockedRegions.ForgottenWilds = nil
		raw.unlockedRegions.WhisperingWilds = nil
		raw.unlockedZones.ForgottenWilds = nil
	end
	if type(raw.completedTutorial) ~= "boolean" then raw.completedTutorial = false end
	raw.dailyQuestDay = tonumber(raw.dailyQuestDay) or -1
	raw.dailyRelicNodesHarvested = math.max(0, math.floor(tonumber(raw.dailyRelicNodesHarvested) or 0))
	raw.completedHeistsCount = tonumber(raw.completedHeistsCount) or 0
	raw.tutorialStep = math.clamp(tonumber(raw.tutorialStep) or 0, 0, 9)
	raw.lastSavedTimestamp = tonumber(raw.lastSavedTimestamp) or os.time()
	raw.baseData.uncollectedTributeCash = tonumber(raw.baseData.uncollectedTributeCash) or 0
	raw.baseData.uncollectedTributeShards = tonumber(raw.baseData.uncollectedTributeShards) or 0
	raw.baseData.lastIncomeTick = tonumber(raw.baseData.lastIncomeTick) or os.time()
	raw.baseData.defenseRating = tonumber(raw.baseData.defenseRating) or 10
	if type(raw.baseData.plotAssigned) ~= "boolean" then raw.baseData.plotAssigned = false end
	if type(raw.baseData.hasCollectedTribute) ~= "boolean" then raw.baseData.hasCollectedTribute = false end
	if type(raw.baseData.hasPlacedDefense) ~= "boolean" then
		raw.baseData.hasPlacedDefense = false
		for _, placedObject in ipairs(raw.baseData.placedObjects) do
			local item = if type(placedObject) == "table" and type(placedObject.itemId) == "string"
				then EconomyConfig.GetItem(placedObject.itemId)
				else nil
			if item and item.category == "Defense" then
				raw.baseData.hasPlacedDefense = true
				break
			end
		end
	end
	if type(raw.baseData) ~= "table" then raw.baseData = {} end
	if type(raw.baseData.placedObjects) ~= "table" then raw.baseData.placedObjects = {} end

	-- DataStores do not persist Roblox Vector3 values. Restore positions from the
	-- numeric-table representation written by serializeProfileForDataStore().
	for _, placedObject in ipairs(raw.baseData.placedObjects) do
		if type(placedObject) == "table" then
			local position = placedObject.position
			if typeof(position) ~= "Vector3" then
				if type(position) == "table" then
					local x = position.x or position.X or position[1]
					local y = position.y or position.Y or position[2]
					local z = position.z or position.Z or position[3]
					if type(x) == "number" and type(y) == "number" and type(z) == "number" then
						placedObject.position = Vector3.new(x, y, z)
					else
						warn("[ProfileService] Invalid persisted base-object position; restoring object at plot origin.")
						placedObject.position = Vector3.zero
					end
				else
					placedObject.position = Vector3.zero
				end
			end
		end
	end

	return raw :: PlayerProfile
end

local function serializeProfileForDataStore(profile: PlayerProfile): any
	local serialized: any = table.clone(profile)
	local baseData: any = table.clone(profile.baseData)
	local serializedObjects = {}

	for index, placedObject in ipairs(profile.baseData.placedObjects) do
		local serializedObject: any = table.clone(placedObject)
		local position = placedObject.position
		if typeof(position) == "Vector3" then
			serializedObject.position = {
				x = position.X,
				y = position.Y,
				z = position.Z,
			}
		elseif type(position) == "table" then
			serializedObject.position = {
				x = position.x or position.X or position[1] or 0,
				y = position.y or position.Y or position[2] or 0,
				z = position.z or position.Z or position[3] or 0,
			}
		else
			serializedObject.position = { x = 0, y = 0, z = 0 }
		end
		serializedObjects[index] = serializedObject
	end

	baseData.placedObjects = serializedObjects
	serialized.baseData = baseData
	return serialized
end

-- Calculate limited offline income from slotted relics when player returns
function ProfileService.CalculateOfflineIncome(profile: PlayerProfile, currentTime: number?): (number, number, number)
	local now = currentTime or os.time()
	local lastSaved = profile.lastSavedTimestamp or now
	local elapsed = now - lastSaved

	-- Guard against negative elapsed time or too brief session
	if elapsed <= 30 or elapsed < 0 then
		return 0, 0, 0
	end

	-- Cap offline earnings per specification (6 hours max)
	local maxSeconds = EconomyConfig.MAX_OFFLINE_INCOME_HOURS * 3600
	local eligibleSeconds = math.clamp(elapsed, 0, maxSeconds)
	local ticks = math.floor(eligibleSeconds / EconomyConfig.INCOME_TICK_SECONDS)

	if ticks <= 0 then
		return 0, 0, eligibleSeconds
	end

	-- Find all slotted relics in player's inventory
	local slottedInstances: { RelicInstance } = {}
	if profile.baseData and profile.baseData.slottedRelicIds then
		for slotIdx = 1, EconomyConfig.BASE_RELIC_SLOTS do
			local instId = profile.baseData.slottedRelicIds[slotIdx]
			if instId then
				for _, inst in ipairs(profile.inventory) do
					if inst.instanceId == instId then
						table.insert(slottedInstances, inst)
						break
					end
				end
			end
		end
	end

	if #slottedInstances == 0 then
		return 0, 0, eligibleSeconds
	end

	local offlineCash = 0
	local offlineShards = 0
	local prestigeMult = if profile.rebirthData then profile.rebirthData.prestigeMultiplier else 1.0

	for _, inst in ipairs(slottedInstances) do
		local relicDef = RelicDefinitions.Get(inst.definitionId)
		if relicDef then
			local upgradeMult = if inst.upgradeLevel == 2 then 1.3 elseif inst.upgradeLevel >= 3 then 1.6 else 1.0
			local cashYield = math.floor(relicDef.incomeRateCash * upgradeMult * prestigeMult * EconomyConfig.OFFLINE_INCOME_EFFICIENCY)
			local shardYield = math.floor(relicDef.incomeRateShards * upgradeMult * prestigeMult * EconomyConfig.OFFLINE_INCOME_EFFICIENCY)

			offlineCash += (cashYield * ticks)
			offlineShards += (shardYield * ticks)
		end
	end

	return offlineCash, offlineShards, eligibleSeconds
end

local function processOfflineIncome(player: Player, profile: PlayerProfile)
	local now = os.time()
	local lastSaved = profile.lastSavedTimestamp or now
	local elapsed = now - lastSaved

	-- Guard against clock manipulation
	if elapsed < 0 then
		profile.lastSavedTimestamp = now
		return
	end

	local offlineCash, offlineShards, eligibleSeconds = ProfileService.CalculateOfflineIncome(profile, now)

	-- Immediately record timestamps to prevent duplicate payouts or double-claim
	profile.lastSavedTimestamp = now
	profile.baseData.lastIncomeTick = now

	if offlineCash > 0 or offlineShards > 0 then
		profile.baseData.uncollectedTributeCash += offlineCash
		profile.baseData.uncollectedTributeShards += offlineShards

		print(string.format("[ProfileService] Processed offline income for %s: +$%d Cash, +%d Shards (Offline duration: %d min, capped at %d hrs)",
			player.Name, offlineCash, offlineShards, math.floor(eligibleSeconds / 60), EconomyConfig.MAX_OFFLINE_INCOME_HOURS))

		task.delay(3, function()
			if player.Parent then
				local notif = NetworkUtil.GetEvent(RemoteRegistry.Events.Notification)
				NetworkUtil.FireClient(notif, 
					player,
					"Sanctum Tribute Awaits!",
					string.format("Your base plinths generated $%d Cash and %d Shards while you were away! Collect at your vault coffer.", offlineCash, offlineShards),
					"Success"
				)
			end
		end)
	end
end

-- Exposed as pure profile-shape helpers so the Studio QA suite can verify
-- persistence encoding without writing to a live DataStore.
function ProfileService.SerializeProfileForDataStore(profile: PlayerProfile): any
	return serializeProfileForDataStore(profile)
end

function ProfileService.DeserializeProfileFromDataStore(raw: any, userId: number): PlayerProfile
	return migrateProfile(raw, userId)
end

function ProfileService.IsMockMode(): boolean
	return isMockMode
end

function ProfileService.GetProfile(player: Player): PlayerProfile?
	return activeProfiles[player.UserId]
end

-- Studio-only profile lookup supports isolated QA fixtures that cannot be
-- inserted into Players:GetPlayers(). Production raid admission remains online-only.
function ProfileService.GetProfileByUserId(userId: number): PlayerProfile?
	if not RunService:IsStudio() then
		return nil
	end
	return activeProfiles[userId]
end

function ProfileService.UpdateProfile(player: Player, updater: (PlayerProfile) -> PlayerProfile): boolean
	local current = activeProfiles[player.UserId]
	if not current then
		return false
	end

	local updated = updater(current)
	activeProfiles[player.UserId] = updated
	return true
end

local function loadProfileInternal(player: Player): PlayerProfile
	local userId = player.UserId
	local existingProfile = activeProfiles[userId]
	if existingProfile then
		return existingProfile
	end

	local sessionToken = HttpService:GenerateGUID(false)
	if not isMockMode then
		local acquired, lockError = acquireSessionLock(userId, sessionToken)
		if not acquired then
			warn(string.format("[ProfileService] Could not acquire session lock for %d: %s", userId, tostring(lockError)))
				player:Kick("Your profile is already active in another server, or is temporarily locked. Please try again.")
				return createDefaultProfile(userId)
		end
	end
	activeSessions[userId] = sessionToken
	if not isMockMode and not setProfileSessionFence(userId, sessionToken) then
		warn(string.format("[ProfileService] Could not set profile fencing token for %d; refusing to load an unprotected profile.", userId))
		activeSessions[userId] = nil
		releaseSessionLock(userId, sessionToken)
		player:Kick("We couldn't safely open your saved data. Please rejoin.")
		return createDefaultProfile(userId)
	end

	local rawData = nil
	if isMockMode then
		rawData = mockStore[tostring(userId)]
	else
		local attempts = 0
		local success = false
		local result = nil
		while attempts < 3 and not success do
			attempts += 1
			success, result = pcall(function()
				local store = dataStore :: GlobalDataStore
				return store:GetAsync("player_" .. tostring(userId))
			end)
			if not success and attempts < 3 then
				task.wait(1.5 * attempts)
			end
		end

		if success then
			rawData = result
		else
			local loadError = tostring(result)
			warn(string.format("[ProfileService] Failed to load data for player %d after 3 attempts: %s", userId, loadError))
			-- Do not create and later save a blank profile over data that may still exist in DataStore.
			activeSessions[userId] = nil
			if not isMockMode then
				releaseSessionLock(userId, sessionToken)
			end
			player:Kick("We couldn't safely load your saved data. No progress was changed. Please rejoin.")
			return createDefaultProfile(userId)
		end
	end

	-- Remove the internal fencing token before exposing the profile object to game code.
	if type(rawData) == "table" and rawData._sessionToken ~= nil then
		rawData = table.clone(rawData)
		rawData._sessionToken = nil
	end

	-- A player can leave while DataStore reads yield. Never install or retain a
	-- profile after its owner has gone, and release the lease acquired for that join.
	local playerIsConnected = typeof(player) == "Instance" and player:IsA("Player") and player.Parent == Players
	if activeSessions[userId] ~= sessionToken or (typeof(player) == "Instance" and not playerIsConnected) then
		if activeSessions[userId] == sessionToken then
			activeSessions[userId] = nil
		end
		if not isMockMode then
			releaseSessionLock(userId, sessionToken)
		end
		return createDefaultProfile(userId)
	end

	local profile = migrateProfile(rawData, userId)
	activeProfiles[userId] = profile

	-- Process limited offline income from slotted relics
	processOfflineIncome(player, profile)

	print(string.format("[ProfileService] Loaded profile for %s (UserId: %d, Cash: $%d, Items: %d, Slotted: %d, MockMode: %s)",
		player.Name, userId, profile.currencies.Cash, #profile.inventory,
		0, tostring(isMockMode)))

	return profile
end

function ProfileService.LoadProfile(player: Player): PlayerProfile
	local userId = player.UserId
	local existingProfile = activeProfiles[userId]
	if existingProfile then
		return existingProfile
	end

	-- PlayerAdded and the startup GetPlayers sweep can observe the same player.
	-- Serialize those calls so one server never attempts two lock acquisitions for
	-- the same UserId while the first DataStore read is still yielding.
	if loadingProfiles[userId] then
		while loadingProfiles[userId] do
			if typeof(player) == "Instance" and player.Parent ~= Players then
				return createDefaultProfile(userId)
			end
			task.wait(0.05)
		end

		local loadedProfile = activeProfiles[userId]
		if loadedProfile then
			return loadedProfile
		end
	end

	loadingProfiles[userId] = true
	local ok, result = pcall(loadProfileInternal, player)
	loadingProfiles[userId] = nil

	if not ok then
		error("[ProfileService] Unexpected profile load failure: " .. tostring(result), 0)
	end

	return result :: PlayerProfile
end

local function saveProfileInternal(player: Player): boolean
	local userId = player.UserId
	local profile = activeProfiles[userId]
	if not profile then
		return false
	end

	profile.lastSavedTimestamp = os.time()

	if isMockMode then
		mockStore[tostring(userId)] = profile
		return true
	else
		local sessionToken = activeSessions[userId]
		if not sessionToken or not renewSessionLock(userId, sessionToken) then
			warn(string.format("[ProfileService] Session lock was lost for %s. Refusing to overwrite another server's profile.", player.Name))
			player:Kick("Your saved-data session expired. Please rejoin so your progress stays safe.")
			return false
		end

		local serializedProfile = serializeProfileForDataStore(profile)
		serializedProfile._sessionToken = sessionToken

		local attempts = 0
		local success = false
		local err = nil
		while attempts < 3 and not success do
			attempts += 1
			success, err = pcall(function()
				local store = dataStore :: GlobalDataStore
				local savedRecord = store:UpdateAsync("player_" .. tostring(userId), function(current)
					if type(current) ~= "table" or current._sessionToken ~= sessionToken then
						return nil
					end
					return serializedProfile
				end)
				if type(savedRecord) ~= "table" or savedRecord._sessionToken ~= sessionToken then
					error("Profile write rejected because its fencing token is no longer current.")
				end
			end)
			if not success and attempts < 3 then
				task.wait(1.5 * attempts)
			end
		end

		if not success then
			warn(string.format("[ProfileService] Error saving profile for %s after 3 attempts: %s", player.Name, tostring(err)))
			return false
		end
		return true
	end
end

function ProfileService.SaveProfile(player: Player): boolean
	local userId = player.UserId
	while savingProfiles[userId] do
		if not activeProfiles[userId] then
			return false
		end
		task.wait(0.05)
	end

	savingProfiles[userId] = true
	local ok, result = pcall(saveProfileInternal, player)
	savingProfiles[userId] = nil

	if not ok then
		warn(string.format("[ProfileService] Unexpected save failure for %s: %s", player.Name, tostring(result)))
		return false
	end
	return result == true
end

function ProfileService.UnloadProfile(player: Player)
	local userId = player.UserId
	if unloadingProfiles[userId] then
		while unloadingProfiles[userId] do
			task.wait(0.05)
		end
		return
	end

	unloadingProfiles[userId] = true
	local ok, err = pcall(function()
		local saved = ProfileService.SaveProfile(player)
		local sessionToken = activeSessions[userId]
		if saved and sessionToken and not isMockMode then
			if not releaseSessionLock(userId, sessionToken) then
				warn(string.format("[ProfileService] Failed to release session lock for %s; it will expire safely.", player.Name))
			end
		end
		activeProfiles[userId] = nil
		activeSessions[userId] = nil
	end)
	unloadingProfiles[userId] = nil

	if not ok then
		warn(string.format("[ProfileService] Unexpected unload failure for %s: %s", player.Name, tostring(err)))
	end
end

function ProfileService.Init()
	initDataStore()

	Players.PlayerAdded:Connect(function(player)
		ProfileService.LoadProfile(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		ProfileService.UnloadProfile(player)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			ProfileService.LoadProfile(player)
		end)
	end

	-- Auto-save loop (every 60s)
	task.spawn(function()
		while true do
			task.wait(AUTO_SAVE_INTERVAL)
			for _, player in ipairs(Players:GetPlayers()) do
				ProfileService.SaveProfile(player)
			end
		end
	end)

	-- Graceful server shutdown. Roblox gives BindToClose callbacks 30 seconds;
	-- flush players concurrently so one slow DataStore request cannot block the rest.
	game:BindToClose(function()
		local playersToSave = Players:GetPlayers()
		local pendingSaves = #playersToSave
		print(string.format("[ProfileService] Server shutting down; flushing %d profiles concurrently.", pendingSaves))
		if pendingSaves == 0 then
			return
		end

		local allSaved = Instance.new("BindableEvent")
		local completed = false
		local function signalCompletion()
			if completed then
				return
			end
			completed = true
			allSaved:Fire()
		end

		-- Leave a five-second margin inside Roblox's 30-second BindToClose limit.
		task.delay(25, function()
			if pendingSaves > 0 then
				warn(string.format("[ProfileService] Shutdown flush reached its 25-second deadline with %d profile(s) still saving.", pendingSaves))
				signalCompletion()
			end
		end)

		for _, player in ipairs(playersToSave) do
			local playerToSave = player
			task.spawn(function()
				ProfileService.UnloadProfile(playerToSave)
				pendingSaves -= 1
				if pendingSaves == 0 then
					signalCompletion()
				end
			end)
		end

		allSaved.Event:Wait()
		allSaved:Destroy()
		print(string.format("[ProfileService] Shutdown profile flush ended with %d pending save(s).", pendingSaves))
	end)
end

return ProfileService
