--!strict
-- ProfileService.luau
-- Robust, versioned persistence manager with session locking and Studio fallback
-- Schema Version 3: 20-Player Server, Starting Cash $500, 10 Relic Base Plinths, Limited Offline Income, Safe Raids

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
local CURRENT_SCHEMA_VERSION = 3
local AUTO_SAVE_INTERVAL = 60
local SESSION_LOCK_DURATION = AUTO_SAVE_INTERVAL * 3

local ProfileService = {}

local activeProfiles: { [number]: PlayerProfile } = {}
local activeSessions: { [number]: string } = {}
local activePlayerRefs: { [number]: Player } = {}
local loadingProfiles: { [number]: boolean } = {}
local invalidSessions: { [number]: boolean } = {}
local unloadingProfiles: { [number]: boolean } = {}
local isMockMode = false

-- Fallback in-memory store for Studio sessions where DataStore API is disabled
local mockStore: { [string]: any } = {}
local dataStore: GlobalDataStore? = nil

local function initDataStore()
	local success, result = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end)

	if success and result then
		dataStore = result
		local probeSuccess, probeError = pcall(function()
			result:GetAsync("__connectivity_probe__")
		end)

		if probeSuccess then
			isMockMode = false
			print("[ProfileService] Production DataStore successfully connected.")
		elseif RunService:IsStudio() then
			-- Studio-only fallback. Never switch a live server to volatile memory.
			isMockMode = true
			warn("[ProfileService] Studio DataStore probe failed; using the isolated in-memory mock store.")
		else
			-- Keep production in persistent mode. Subsequent operations fail closed.
			isMockMode = false
			warn("[ProfileService] Production DataStore probe failed; player loading will fail closed: " .. tostring(probeError))
		end
	else
		if RunService:IsStudio() then
			isMockMode = true
			warn("[ProfileService] DataStore unavailable in Studio; using the in-memory mock store.")
		else
			isMockMode = false
			warn("[ProfileService] Production DataStore could not be obtained. Player loading will fail closed: " .. tostring(result))
		end
	end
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
		ownedTools = {},
		equippedRelicId = nil,
		baseData = {
			plotId = "plot_" .. tostring(userId),
			plotIndex = 1,
			tier = 1,
			theme = "GothicFortress",
			placedObjects = {},
			slottedRelicIds = initialSlots,
			uncollectedTributeCash = 0,
			uncollectedTributeShards = 0,
			lastIncomeTick = os.time(),
			defenseRating = 10,
		},
		discoveredRelics = {},
		hasSelectedStarter = false,
		completedHeistsCount = 0,
		completedQuests = {},
		claimedQuests = {},
		discoveredLore = {},
		discoveredCaches = {},
		-- New players begin in the Market. The starter relic unlocks the Wilds.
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
		baseVaultStorage = {},
		showcaseRelicId = nil,
		relicSynergies = {},
		collectionMilestonesClaimed = {},
		dailyQuestResetDate = "",
		lastSavedTimestamp = os.time(),
	}
end

local function migrateProfile(raw: any, userId: number): PlayerProfile
	if raw == nil then
		return createDefaultProfile(userId)
	end
	if type(raw) ~= "table" then
		error(string.format("[ProfileService] Invalid profile record type for UserId %d.", userId))
	end

	local defaults = createDefaultProfile(userId)
	local function ensureTableField(container: any, fieldName: string, fallback: any): any
		local value = container[fieldName]
		if value == nil then
			value = fallback
			container[fieldName] = value
		elseif type(value) ~= "table" then
			error(string.format("[ProfileService] Invalid profile field '%s' for UserId %d; expected table.", fieldName, userId))
		end
		return value
	end

	local version = raw.schemaVersion or 0
	if type(version) ~= "number" then
		error(string.format("[ProfileService] Invalid schema version for UserId %d.", userId))
	end

	-- Ensure the complete schema before any nested field access. Missing fields
	-- are safely defaulted; malformed non-table fields fail closed (never wipe data).
	local currencies = ensureTableField(raw, "currencies", defaults.currencies)
	local baseData = ensureTableField(raw, "baseData", defaults.baseData)
	ensureTableField(raw, "inventory", defaults.inventory)
	ensureTableField(raw, "ownedTools", defaults.ownedTools)
	ensureTableField(raw, "discoveredRelics", defaults.discoveredRelics)
	ensureTableField(raw, "completedQuests", defaults.completedQuests)
	ensureTableField(raw, "claimedQuests", defaults.claimedQuests)
	ensureTableField(raw, "discoveredLore", defaults.discoveredLore)
	ensureTableField(raw, "discoveredCaches", defaults.discoveredCaches)
	ensureTableField(raw, "unlockedRegions", defaults.unlockedRegions)
	ensureTableField(raw, "unlockedZones", defaults.unlockedZones)
	ensureTableField(raw, "rebirthData", defaults.rebirthData)
	ensureTableField(raw, "baseVaultStorage", defaults.baseVaultStorage)
	ensureTableField(raw, "relicSynergies", defaults.relicSynergies)
	ensureTableField(raw, "collectionMilestonesClaimed", defaults.collectionMilestonesClaimed)

	if raw.dailyQuestResetDate == nil then
		raw.dailyQuestResetDate = ""
	elseif type(raw.dailyQuestResetDate) ~= "string" then
		error(string.format("[ProfileService] Invalid daily quest reset date for UserId %d.", userId))
	end

	if version < CURRENT_SCHEMA_VERSION then
		-- Preserve the existing legacy migration rule for minimum starting cash.
		if (currencies.Cash or 0) < EconomyConfig.STARTING_CASH then
			currencies.Cash = EconomyConfig.STARTING_CASH
		end
		raw.schemaVersion = CURRENT_SCHEMA_VERSION
	end

	currencies.Cash = currencies.Cash or defaults.currencies.Cash
	currencies.RelicShards = currencies.RelicShards or defaults.currencies.RelicShards

	baseData.plotId = baseData.plotId or defaults.baseData.plotId
	baseData.plotIndex = baseData.plotIndex or defaults.baseData.plotIndex
	baseData.tier = baseData.tier or defaults.baseData.tier
	if baseData.theme == nil then
		baseData.theme = defaults.baseData.theme
	elseif type(baseData.theme) ~= "string" then
		error(string.format("[ProfileService] Invalid base theme for UserId %d.", userId))
	end
	baseData.placedObjects = ensureTableField(baseData, "placedObjects", defaults.baseData.placedObjects)
	baseData.slottedRelicIds = ensureTableField(baseData, "slottedRelicIds", defaults.baseData.slottedRelicIds)
	baseData.uncollectedTributeCash = baseData.uncollectedTributeCash or defaults.baseData.uncollectedTributeCash
	baseData.uncollectedTributeShards = baseData.uncollectedTributeShards or defaults.baseData.uncollectedTributeShards
	baseData.lastIncomeTick = baseData.lastIncomeTick or defaults.baseData.lastIncomeTick
	baseData.defenseRating = baseData.defenseRating or defaults.baseData.defenseRating

	raw.unlockedRegions["ForgottenMarket"] = true
	raw.rebirthData.rebirthCount = raw.rebirthData.rebirthCount or defaults.rebirthData.rebirthCount
	raw.rebirthData.prestigeMultiplier = raw.rebirthData.prestigeMultiplier or defaults.rebirthData.prestigeMultiplier
	raw.rebirthData.totalRebirthSpentCash = raw.rebirthData.totalRebirthSpentCash or defaults.rebirthData.totalRebirthSpentCash

	raw.hasSelectedStarter = raw.hasSelectedStarter == true
	raw.completedHeistsCount = raw.completedHeistsCount or 0
	raw.tutorialStep = raw.tutorialStep or 0
	raw.completedTutorial = raw.completedTutorial == true
	raw.equippedRelicId = raw.equippedRelicId
	raw.showcaseRelicId = raw.showcaseRelicId
	raw.lastSavedTimestamp = raw.lastSavedTimestamp or os.time()

	return raw :: PlayerProfile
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
				notif:FireClient(
					player,
					"Sanctum Tribute Awaits!",
					string.format("Your base plinths generated $%d Cash and %d Shards while you were away! Collect at your vault coffer.", offlineCash, offlineShards),
					"Success"
				)
			end
		end)
	end
end

function ProfileService.IsMockMode(): boolean
	return isMockMode
end

function ProfileService.GetProfile(player: Player): PlayerProfile?
	if invalidSessions[player.UserId] then
		return nil
	end
	return activeProfiles[player.UserId]
end

function ProfileService.WaitForProfile(player: Player, timeoutSeconds: number?): PlayerProfile?
	local deadline = os.clock() + (timeoutSeconds or 30)
	repeat
		if invalidSessions[player.UserId] then
			return nil
		end
		local profile = activeProfiles[player.UserId]
		if profile then
			return profile
		end
		if not player.Parent then
			return nil
		end
		task.wait(0.1)
	until os.clock() >= deadline

	if invalidSessions[player.UserId] then
		return nil
	end
	return activeProfiles[player.UserId]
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

function ProfileService.LoadProfile(player: Player): PlayerProfile
	local userId = player.UserId
	if unloadingProfiles[userId] then
		error(string.format("[ProfileService] Previous profile session for UserId %d is still saving and releasing.", userId))
	end
	if invalidSessions[userId] then
		error(string.format("[ProfileService] Previous session for UserId %d lost its persistent lease and is still being released.", userId))
	end
	local existingProfile = activeProfiles[userId]
	if existingProfile then
		activePlayerRefs[userId] = player
		return existingProfile
	end

	-- PlayerAdded and the initial Players:GetPlayers() sweep can overlap.
	-- Coalesce duplicate loads for the same user within this server.
	if loadingProfiles[userId] then
		local deadline = os.clock() + 30
		while loadingProfiles[userId] and os.clock() < deadline do
			task.wait(0.1)
			existingProfile = activeProfiles[userId]
			if existingProfile then
				activePlayerRefs[userId] = player
				return existingProfile
			end
		end
		existingProfile = activeProfiles[userId]
		if existingProfile then
			activePlayerRefs[userId] = player
			return existingProfile
		end
		error(string.format("[ProfileService] Timed out waiting for the in-progress profile load for UserId %d.", userId))
	end

	if activeSessions[userId] then
		error(string.format("[ProfileService] Session metadata exists without a loaded profile for UserId %d.", userId))
	end

	loadingProfiles[userId] = true
	local claimedSessionToken: string? = nil
	local ok, loadResult = pcall(function()
		local sessionToken = HttpService:GenerateGUID(false)
		claimedSessionToken = sessionToken
		local rawData: any = nil

		if isMockMode then
			rawData = mockStore[tostring(userId)]
		else
			local store = dataStore
			if not store then
				error("[ProfileService] Persistent DataStore is unavailable; refusing to create a volatile profile.")
			end

			local attempts = 0
			local loadedRecord: any = nil
			local lockDenied = false
			local lastError: any = nil

			while attempts < 3 and not loadedRecord and not lockDenied do
				attempts += 1
				local requestOk, result = pcall(function()
					return store:UpdateAsync("player_" .. tostring(userId), function(current: any)
						local now = os.time()
						local nextRecord: any

						if current == nil then
							nextRecord = createDefaultProfile(userId)
						elseif type(current) == "table" then
							local currentToken = current._sessionToken
							local currentExpiry = current._sessionExpiresAt
							local lockIsActive = type(currentToken) == "string"
								and currentToken ~= sessionToken
								and (type(currentExpiry) ~= "number" or currentExpiry > now)

							if lockIsActive then
								return nil
							end

							nextRecord = table.clone(current)
						else
							-- A corrupt/non-table record must never be replaced with defaults.
							return nil
						end

						nextRecord._sessionToken = sessionToken
						nextRecord._sessionExpiresAt = now + SESSION_LOCK_DURATION
						return nextRecord
					end)
				end)

				if requestOk then
					loadedRecord = result
					if not loadedRecord then
						lockDenied = true
						lastError = "Profile session is already owned or the stored record is invalid."
					end
				else
					lastError = result
				end

				if not loadedRecord and not lockDenied and attempts < 3 then
					task.wait(1.5 * attempts)
				end
			end

			if lockDenied then
				error(string.format("[ProfileService] Could not acquire profile session for UserId %d: %s", userId, tostring(lastError)))
			end
			if not loadedRecord then
				error(string.format("[ProfileService] Failed to load/lock profile for UserId %d after %d attempts: %s", userId, attempts, tostring(lastError)))
			end
			if loadedRecord._sessionToken ~= sessionToken then
				error(string.format("[ProfileService] Session ownership verification failed for UserId %d.", userId))
			end

			rawData = table.clone(loadedRecord)
			rawData._sessionToken = nil
			rawData._sessionExpiresAt = nil
		end

		return {
			sessionToken = sessionToken,
			profile = migrateProfile(rawData, userId),
		}
	end)

	if not ok then
		-- Migration/validation can fail after the atomic lease is acquired.
		-- Release only our own token so corrupt records fail closed without a
		-- stranded lease blocking a repaired/retried profile indefinitely.
		if not isMockMode and claimedSessionToken then
			local store = dataStore
			if store then
				local released, releaseError = pcall(function()
					store:UpdateAsync("player_" .. tostring(userId), function(current: any)
						if type(current) ~= "table" or current._sessionToken ~= claimedSessionToken then
							return nil
						end
						local unlocked = table.clone(current)
						unlocked._sessionToken = nil
						unlocked._sessionExpiresAt = nil
						return unlocked
					end)
				end)
				if not released then
					warn(string.format("[ProfileService] Could not release failed-load lease for UserId %d: %s", userId, tostring(releaseError)))
				end
			end
		end
		loadingProfiles[userId] = nil
		error(loadResult)
	end

	local result = loadResult :: { sessionToken: string, profile: PlayerProfile }

	-- A player can leave while the DataStore claim is yielding. Release the
	-- just-acquired token instead of leaving an orphaned active profile session.
	if not isMockMode and not player.Parent then
		local store = dataStore
		if store then
			pcall(function()
				store:UpdateAsync("player_" .. tostring(userId), function(current: any)
					if type(current) ~= "table" or current._sessionToken ~= result.sessionToken then
						return nil
					end
					local unlocked = table.clone(current)
					unlocked._sessionToken = nil
					unlocked._sessionExpiresAt = nil
					return unlocked
				end)
			end)
		end
		loadingProfiles[userId] = nil
		error(string.format("[ProfileService] Player %d left before profile loading completed.", userId))
	end

	activeSessions[userId] = result.sessionToken
	activeProfiles[userId] = result.profile
	activePlayerRefs[userId] = player
	loadingProfiles[userId] = nil

	-- Process limited offline income after the profile is safely attached to this session.
	processOfflineIncome(player, result.profile)
	-- Persist the offline-income timestamp/payout immediately so an abrupt server
	-- crash cannot replay the same offline interval on the next join.
	if not ProfileService.SaveProfile(player) then
		warn(string.format("[ProfileService] Initial post-load save failed for %s; autosave/unload retries remain active.", player.Name))
	end

	print(string.format("[ProfileService] Loaded profile for %s (UserId: %d, Cash: $%d, Items: %d, MockMode: %s)",
		player.Name, userId, result.profile.currencies.Cash, #result.profile.inventory, tostring(isMockMode)))

	return result.profile
end

local function releaseSessionLock(userId: number, sessionToken: string): boolean
	local store = dataStore
	if not store then
		return false
	end

	local ok, result = pcall(function()
		return store:UpdateAsync("player_" .. tostring(userId), function(current: any)
			if type(current) ~= "table" or current._sessionToken ~= sessionToken then
				return nil
			end
			local unlocked = table.clone(current)
			unlocked._sessionToken = nil
			unlocked._sessionExpiresAt = nil
			return unlocked
		end)
	end)

	return ok and type(result) == "table" and result._sessionToken == nil
end

local function finalizeUnload(userId: number, sessionToken: string)
	if activeSessions[userId] ~= sessionToken then
		return
	end
	activeProfiles[userId] = nil
	activeSessions[userId] = nil
	activePlayerRefs[userId] = nil
	invalidSessions[userId] = nil
	unloadingProfiles[userId] = nil
end

function ProfileService.SaveProfile(player: Player): boolean
	local userId = player.UserId
	if invalidSessions[userId] then
		return false
	end
	local profile = activeProfiles[userId]
	local sessionToken = activeSessions[userId]
	if not profile or not sessionToken then
		return false
	end

	if isMockMode then
		profile.lastSavedTimestamp = os.time()
		mockStore[tostring(userId)] = profile
		return true
	end

	local store = dataStore
	if not store then
		warn("[ProfileService] Refusing to save without a persistent DataStore.")
		return false
	end

	local previousTimestamp = profile.lastSavedTimestamp
	local saveTimestamp = os.time()
	profile.lastSavedTimestamp = saveTimestamp

	local attempts = 0
	local savedRecord: any = nil
	local lastError: any = nil
	local ownershipLost = false
	while attempts < 3 and not savedRecord do
		attempts += 1
		local ok, result = pcall(function()
			return store:UpdateAsync("player_" .. tostring(userId), function(current: any)
				if type(current) ~= "table" or current._sessionToken ~= sessionToken then
					return nil
				end

				local nextRecord = table.clone(profile)
				nextRecord._sessionToken = sessionToken
				nextRecord._sessionExpiresAt = os.time() + SESSION_LOCK_DURATION
				return nextRecord
			end)
		end)

		if ok then
			savedRecord = result
			if not savedRecord then
				ownershipLost = true
				lastError = "Session ownership was lost; save was cancelled."
			end
		else
			lastError = result
		end

		if not savedRecord and attempts < 3 then
			task.wait(1.5 * attempts)
		end
	end

	if not savedRecord or savedRecord._sessionToken ~= sessionToken then
		profile.lastSavedTimestamp = previousTimestamp
		warn(string.format("[ProfileService] Save refused/failed for %s after %d attempts: %s", player.Name, attempts, tostring(lastError)))

		if ownershipLost then
			-- This server no longer owns the persistent record. Stop returning
			-- the stale in-memory profile to gameplay services and remove the
			-- player from the server before they can accumulate unsaved changes.
			invalidSessions[userId] = true
			if player.Parent then
				player:Kick("Your Relic Rush data session is no longer active. Please rejoin to safely reload your progress.")
			end
		end
		return false
	end

	return true
end

function ProfileService.UnloadProfile(player: Player)
	local userId = player.UserId
	local sessionToken = activeSessions[userId]
	if invalidSessions[userId] then
		activeProfiles[userId] = nil
		activeSessions[userId] = nil
		activePlayerRefs[userId] = nil
		loadingProfiles[userId] = nil
		invalidSessions[userId] = nil
		unloadingProfiles[userId] = nil
		return
	end
	if not sessionToken then
		activeProfiles[userId] = nil
		activePlayerRefs[userId] = nil
		return
	end

	unloadingProfiles[userId] = true

	local function tryFinalize(): boolean
		-- If ownership was lost, this local copy is stale and must be discarded;
		-- never try to release a lease that now belongs to another server.
		if invalidSessions[userId] then
			finalizeUnload(userId, sessionToken)
			return true
		end
		if not ProfileService.SaveProfile(player) then
			return false
		end
		if not isMockMode and not releaseSessionLock(userId, sessionToken) then
			warn(string.format("[ProfileService] Save succeeded but session release failed for UserId %d; lock will expire safely.", userId))
			return false
		end
		finalizeUnload(userId, sessionToken)
		return true
	end

	if tryFinalize() then
		return
	end

	-- Keep the unsaved profile and lock in memory; retry rather than discarding data.
	-- The bounded interval avoids tight loops while allowing recovery after a prolonged
	-- DataStore outage. A successful save releases the lease; lost ownership discards
	-- only this server's stale in-memory copy.
	task.spawn(function()
		local attempt = 0
		while unloadingProfiles[userId] and activeSessions[userId] == sessionToken do
			attempt += 1
			task.wait(math.min(5 * attempt, 30))
			if tryFinalize() then
				return
			end
		end
	end)
end

function ProfileService.Init()
	initDataStore()

	local function loadPlayerSafely(player: Player)
		local ok, result = pcall(ProfileService.LoadProfile, player)
		if not ok then
			warn(string.format("[ProfileService] Refusing player session for %s because profile loading failed: %s", player.Name, tostring(result)))
			if player.Parent then
				player:Kick("Your Relic Rush data could not be loaded safely. Please rejoin in a moment.")
			end
		end
	end

	Players.PlayerAdded:Connect(function(player)
		loadPlayerSafely(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		ProfileService.UnloadProfile(player)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(loadPlayerSafely, player)
	end

	-- Auto-save active and pending-unload profiles; successful saves renew their leases.
	task.spawn(function()
		while true do
			task.wait(AUTO_SAVE_INTERVAL)
			for userId, player in pairs(activePlayerRefs) do
				if activeProfiles[userId] then
					ProfileService.SaveProfile(player)
				end
			end
		end
	end)

	game:BindToClose(function()
		print("[ProfileService] Server shutting down, performing final save on all retained profiles...")
		for userId, player in pairs(activePlayerRefs) do
			local sessionToken = activeSessions[userId]
			if sessionToken and ProfileService.SaveProfile(player) then
				if isMockMode or releaseSessionLock(userId, sessionToken) then
					finalizeUnload(userId, sessionToken)
				end
			end
		end
	end)
end

return ProfileService
