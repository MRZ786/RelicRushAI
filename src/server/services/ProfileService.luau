--!strict
-- ProfileService.luau
-- Robust, versioned persistence manager with session locking and Studio fallback
-- Schema Version 4: adds persisted tool charges for raid and heist gadget purchases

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
local CURRENT_SCHEMA_VERSION = 5
local AUTO_SAVE_INTERVAL = 60
local SESSION_LOCK_TTL = 180
local PROFILE_ENVELOPE_FORMAT = "RelicRush.ProfileEnvelope.v1"

local ProfileService = {}

local activeProfiles: { [number]: PlayerProfile } = {}
local activeSessions: { [number]: string } = {}
local loadingProfiles: { [number]: boolean } = {}
local isMockMode = false
local dataStoreError: string? = nil

-- Studio always uses an isolated in-memory store. Synthetic QA players must
-- never read or overwrite real experience DataStore records.
local mockStore: { [string]: any } = {}
local dataStore: GlobalDataStore? = nil

local function isProfileEnvelope(value: any): boolean
	return type(value) == "table" and value._format == PROFILE_ENVELOPE_FORMAT
end

local function serializeProfile(profile: PlayerProfile): any
	-- DataStore records must contain JSON-compatible primitives and tables.
	-- Base decoration positions are Vector3 values at runtime, so encode them
	-- as numeric x/y/z records before writing the profile envelope.
	local serializedProfile = table.clone(profile) :: any
	local serializedBaseData = table.clone(profile.baseData) :: any
	local serializedObjects = {}

	for index, placedObject in ipairs(profile.baseData.placedObjects) do
		local serializedObject = table.clone(placedObject) :: any
		local position = placedObject.position
		if typeof(position) == "Vector3" then
			serializedObject.position = {
				x = position.X,
				y = position.Y,
				z = position.Z,
			}
		end
		serializedObjects[index] = serializedObject
	end

	serializedBaseData.placedObjects = serializedObjects
	serializedProfile.baseData = serializedBaseData
	return serializedProfile
end

local function makeProfileEnvelope(profile: PlayerProfile, token: string, now: number)
	return {
		_format = PROFILE_ENVELOPE_FORMAT,
		profile = serializeProfile(profile),
		session = {
			token = token,
			expiresAt = now + SESSION_LOCK_TTL,
		},
	}
end

local function initDataStore()
	local liveStudioDataStoreEnabled = RunService:IsStudio()
		and game:GetAttribute("RelicRushEnableStudioDataStore") == true

	if RunService:IsStudio() and not liveStudioDataStoreEnabled then
		isMockMode = true
		dataStore = nil
		dataStoreError = nil
		print("[ProfileService] Studio QA isolation enabled; using an in-memory store.")
		return
	end

	if liveStudioDataStoreEnabled then
		print("[ProfileService] Explicit Studio live-DataStore test mode enabled.")
	end

	local success, result = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end)

	if not success or not result then
		isMockMode = false
		dataStore = nil
		dataStoreError = tostring(result)
		warn("[ProfileService] Production DataStore unavailable: " .. dataStoreError)
		return
	end

	local testSuccess, testResult = pcall(function()
		result:GetAsync("__connectivity_probe__")
	end)

	if testSuccess then
		dataStore = result
		isMockMode = false
		dataStoreError = nil
		print("[ProfileService] Production DataStore successfully connected.")
	else
		isMockMode = false
		dataStore = nil
		dataStoreError = tostring(testResult)
		warn("[ProfileService] Production DataStore probe failed: " .. dataStoreError)
	end
end
local function notifyProfileLoaded(player: Player, profile: PlayerProfile)
	-- Automated QA uses table-shaped synthetic players; only actual Player
	-- instances receive a replicated profile snapshot.
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end

	local updateEvent = NetworkUtil.GetEvent(RemoteRegistry.Events.ProfileUpdated)
	NetworkUtil.FireClient(updateEvent, player, profile)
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
		toolInventory = {},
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
		},
		discoveredRelics = {},
		hasSelectedStarter = false,
		completedHeistsCount = 0,
		completedQuests = {},
		claimedQuests = {},
		discoveredLore = {},
		discoveredCaches = {},
		unlockedRegions = {
			["ForgottenMarket"] = true,
			["ForgottenWilds"] = true,
		},
		unlockedZones = {
			["ForgottenWilds"] = true,
		},
		rebirthData = {
			rebirthCount = 0,
			prestigeMultiplier = 1.0,
			totalRebirthSpentCash = 0,
		},
		tutorialStep = 0,
		tutorialMilestones = {},
		completedTutorial = false,
		baseVaultStorage = {},
		showcaseRelicId = nil,
		relicSynergies = {},
		collectionMilestonesClaimed = {},
		lastSavedTimestamp = os.time(),
	}
end

local function migrateProfile(raw: any, userId: number): PlayerProfile
	if type(raw) ~= "table" then
		return createDefaultProfile(userId)
	end

	local version = if type(raw.schemaVersion) == "number" then raw.schemaVersion else 0
	if version < CURRENT_SCHEMA_VERSION then
		raw.schemaVersion = CURRENT_SCHEMA_VERSION
	end

	-- Normalize every persisted table even when a record claims the latest
	-- schema. This protects the loader from interrupted/partial legacy writes.
	if type(raw.currencies) ~= "table" then raw.currencies = {} end
	if type(raw.currencies.Cash) ~= "number" then
		raw.currencies.Cash = EconomyConfig.STARTING_CASH
	elseif version < CURRENT_SCHEMA_VERSION and raw.currencies.Cash < EconomyConfig.STARTING_CASH then
		raw.currencies.Cash = EconomyConfig.STARTING_CASH
	end
	if type(raw.currencies.RelicShards) ~= "number" then
		raw.currencies.RelicShards = EconomyConfig.STARTING_SHARDS
	end

	if type(raw.inventory) ~= "table" then raw.inventory = {} end
	if type(raw.toolInventory) ~= "table" then raw.toolInventory = {} end
	for itemId, count in pairs(raw.toolInventory) do
		if type(itemId) ~= "string" or type(count) ~= "number"
			or count ~= count or count < 0 or count == math.huge then
			raw.toolInventory[itemId] = nil
		else
			raw.toolInventory[itemId] = math.floor(count)
			if raw.toolInventory[itemId] <= 0 then
				raw.toolInventory[itemId] = nil
			end
		end
	end
	if type(raw.baseData) ~= "table" then raw.baseData = {} end
	if type(raw.baseData.plotId) ~= "string" then raw.baseData.plotId = "plot_" .. tostring(userId) end
	if type(raw.baseData.plotIndex) ~= "number" then raw.baseData.plotIndex = 1 end
	if type(raw.baseData.tier) ~= "number" then raw.baseData.tier = 1 end
	if type(raw.baseData.placedObjects) ~= "table" then raw.baseData.placedObjects = {} end
	if type(raw.baseData.slottedRelicIds) ~= "table" then raw.baseData.slottedRelicIds = {} end
	if type(raw.baseData.uncollectedTributeCash) ~= "number" then raw.baseData.uncollectedTributeCash = 0 end
	if type(raw.baseData.uncollectedTributeShards) ~= "number" then raw.baseData.uncollectedTributeShards = 0 end
	if type(raw.baseData.lastIncomeTick) ~= "number" then raw.baseData.lastIncomeTick = os.time() end
	if type(raw.baseData.defenseRating) ~= "number" then raw.baseData.defenseRating = 10 end

	if type(raw.discoveredRelics) ~= "table" then raw.discoveredRelics = {} end
	if type(raw.completedQuests) ~= "table" then raw.completedQuests = {} end
	if type(raw.claimedQuests) ~= "table" then raw.claimedQuests = {} end
	if type(raw.discoveredLore) ~= "table" then raw.discoveredLore = {} end
	if type(raw.discoveredCaches) ~= "table" then raw.discoveredCaches = {} end
	if type(raw.unlockedRegions) ~= "table" then
		raw.unlockedRegions = { ["ForgottenMarket"] = true, ["ForgottenWilds"] = true }
	end
	if type(raw.unlockedZones) ~= "table" then
		raw.unlockedZones = { ["ForgottenWilds"] = true }
	end
	if type(raw.rebirthData) ~= "table" then
		raw.rebirthData = { rebirthCount = 0, prestigeMultiplier = 1.0, totalRebirthSpentCash = 0 }
	end
	if type(raw.rebirthData.rebirthCount) ~= "number" then raw.rebirthData.rebirthCount = 0 end
	if type(raw.rebirthData.prestigeMultiplier) ~= "number" then raw.rebirthData.prestigeMultiplier = 1.0 end
	if type(raw.rebirthData.totalRebirthSpentCash) ~= "number" then raw.rebirthData.totalRebirthSpentCash = 0 end
	if type(raw.baseVaultStorage) ~= "table" then raw.baseVaultStorage = {} end
	if type(raw.relicSynergies) ~= "table" then raw.relicSynergies = {} end
	if type(raw.collectionMilestonesClaimed) ~= "table" then raw.collectionMilestonesClaimed = {} end
	if type(raw.tutorialStep) ~= "number" or raw.tutorialStep ~= raw.tutorialStep then raw.tutorialStep = 0 end
	raw.tutorialStep = math.clamp(math.floor(raw.tutorialStep), 0, 9)
	if type(raw.tutorialMilestones) ~= "table" then raw.tutorialMilestones = {} end
	for stepKey, milestoneComplete in pairs(raw.tutorialMilestones) do
		local stepNumber = tonumber(stepKey)
		if not stepNumber or stepNumber % 1 ~= 0 or stepNumber < 1 or stepNumber > 9 or type(milestoneComplete) ~= "boolean" then
			raw.tutorialMilestones[stepKey] = nil
		else
			raw.tutorialMilestones[tostring(stepNumber)] = milestoneComplete
			if stepKey ~= tostring(stepNumber) then
				raw.tutorialMilestones[stepKey] = nil
			end
		end
	end
	if type(raw.completedTutorial) ~= "boolean" then raw.completedTutorial = false end
	if type(raw.hasSelectedStarter) ~= "boolean" then raw.hasSelectedStarter = false end
	if type(raw.completedHeistsCount) ~= "number" then raw.completedHeistsCount = 0 end
	if type(raw.lastSavedTimestamp) ~= "number" then raw.lastSavedTimestamp = os.time() end
	if type(raw.playerId) ~= "number" then raw.playerId = userId end

	return raw :: PlayerProfile
end
local function deserializeProfile(raw: any, userId: number): PlayerProfile
	local profile = migrateProfile(raw, userId)
	for _, placedObject in ipairs(profile.baseData.placedObjects) do
		local position = (placedObject :: any).position
		if typeof(position) == "Vector3" then
			continue
		end

		if type(position) == "table" then
			local x = position.x or position.X
			local y = position.y or position.Y
			local z = position.z or position.Z
			if type(x) == "number" and type(y) == "number" and type(z) == "number" then
				(placedObject :: any).position = Vector3.new(x, y, z)
				continue
			end
		end

		-- Malformed legacy placement coordinates must not crash player loading.
		(placedObject :: any).position = Vector3.zero
		warn("[ProfileService] Repaired malformed saved base placement coordinates.")
	end
	return profile
end

-- Studio QA exercises the same conversion used by production persistence.
function ProfileService.SerializeProfileForStorage(profile: PlayerProfile): any
	return serializeProfile(profile)
end

function ProfileService.RestoreProfileFromStorage(raw: any, userId: number): PlayerProfile
	return deserializeProfile(raw, userId)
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

function ProfileService.IsMockMode(): boolean
	return isMockMode
end

function ProfileService.GetProfile(player: Player): PlayerProfile?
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

local function loadProfileInternal(player: Player): PlayerProfile
	local userId = player.UserId

	-- One Roblox user can only have one active profile in a live server.
	if not isMockMode and activeProfiles[userId] then
		return activeProfiles[userId]
	end

	if isMockMode then
		assert(RunService:IsStudio(), "In-memory profile storage is forbidden outside Roblox Studio.")
		local profile = deserializeProfile(mockStore[tostring(userId)], userId)
		activeProfiles[userId] = profile
		processOfflineIncome(player, profile)
		notifyProfileLoaded(player, profile)
		print(string.format("[ProfileService] Loaded isolated Studio profile for %s (UserId: %d).", player.Name, userId))
		return profile
	end

	local store = dataStore
	if not store then
		error("[ProfileService] Refusing to create a temporary profile because production persistence is unavailable: "
			.. tostring(dataStoreError))
	end

	local sessionToken = HttpService:GenerateGUID(false)
	local now = os.time()
	local observedLockConflict = false
	local success, storedValue = pcall(function()
		return store:UpdateAsync("player_" .. tostring(userId), function(raw: any)
			observedLockConflict = false
			local existingProfile = raw

			if isProfileEnvelope(raw) then
				local currentSession = raw.session
				if type(currentSession) == "table"
					and type(currentSession.token) == "string"
					and type(currentSession.expiresAt) == "number"
					and currentSession.expiresAt > now
					and currentSession.token ~= sessionToken then
					observedLockConflict = true
					return nil
				end
				existingProfile = raw.profile
			end

			local profile = deserializeProfile(existingProfile, userId)
			return makeProfileEnvelope(profile, sessionToken, now)
		end)
	end)

	if not success then
		error(string.format("[ProfileService] Failed to acquire profile session for %d: %s", userId, tostring(storedValue)))
	end

	if not isProfileEnvelope(storedValue)
		or type(storedValue.session) ~= "table"
		or storedValue.session.token ~= sessionToken
		or type(storedValue.profile) ~= "table" then
		if observedLockConflict then
			error(string.format("[ProfileService] Profile for user %d is already active on another server. Refusing a second session.", userId))
		end
		error(string.format("[ProfileService] Could not confirm ownership of the profile session for user %d.", userId))
	end

	local profile = deserializeProfile(storedValue.profile, userId)
	activeSessions[userId] = sessionToken
	activeProfiles[userId] = profile

	-- Process limited offline income only after the profile lock is owned.
	processOfflineIncome(player, profile)
	notifyProfileLoaded(player, profile)

	print(string.format("[ProfileService] Loaded profile for %s (UserId: %d, Cash: $%d, Items: %d, MockMode: false)",
		player.Name, userId, profile.currencies.Cash, #profile.inventory))

	return profile
end

function ProfileService.LoadProfile(player: Player): PlayerProfile
	local userId = player.UserId
	if isMockMode then
		-- Repeated test access to the same synthetic player reuses its local profile.
		if activeProfiles[userId] then
			return activeProfiles[userId]
		end
		return loadProfileInternal(player)
	end

	while loadingProfiles[userId] do
		task.wait(0.05)
	end
	if activeProfiles[userId] then
		return activeProfiles[userId]
	end

	loadingProfiles[userId] = true
	local ok, result = pcall(function()
		return loadProfileInternal(player)
	end)
	loadingProfiles[userId] = nil

	if not ok then
		error(result)
	end

	local profile = result :: PlayerProfile
	-- A player may disconnect while the DataStore acquisition yields. Persist
	-- and release the lock rather than leaving an orphaned local session.
	if not player.Parent then
		task.spawn(function()
			ProfileService.UnloadProfile(player)
		end)
	end
	return profile
end

function ProfileService.SaveProfile(player: Player): boolean
	local userId = player.UserId
	local profile = activeProfiles[userId]
	if not profile then
		return false
	end

	if isMockMode then
		if not RunService:IsStudio() then
			warn("[ProfileService] Blocked an in-memory save outside Studio.")
			return false
		end
		profile.lastSavedTimestamp = os.time()
		mockStore[tostring(userId)] = profile
		return true
	end

	local store = dataStore
	local sessionToken = activeSessions[userId]
	if not store or not sessionToken then
		warn(string.format("[ProfileService] Cannot save %s: DataStore or active session token is missing.", player.Name))
		if not isMockMode and player.Parent then
			player:Kick("Your saved-data session could not be verified. Please rejoin.")
		end
		return false
	end

	local previousSavedTimestamp = profile.lastSavedTimestamp
	profile.lastSavedTimestamp = os.time()

	for attempt = 1, 3 do
		local now = os.time()
		local success, storedValue = pcall(function()
			return store:UpdateAsync("player_" .. tostring(userId), function(raw: any)
				if not isProfileEnvelope(raw)
					or type(raw.session) ~= "table"
					or raw.session.token ~= sessionToken then
					return nil
				end

				return makeProfileEnvelope(profile, sessionToken, now)
			end)
		end)

		if success and isProfileEnvelope(storedValue)
			and type(storedValue.session) == "table"
			and storedValue.session.token == sessionToken then
			return true
		end

		if success then
			-- UpdateAsync returned without our session token: another server may
			-- own the record. Never continue gameplay with a profile we no longer own.
			profile.lastSavedTimestamp = previousSavedTimestamp
			activeSessions[userId] = nil
			warn(string.format("[ProfileService] Session ownership was lost for %s; refusing further profile writes.", player.Name))
			if player.Parent then
				player:Kick("Your saved-data session moved to another server. Please rejoin.")
			end
			return false
		end

		if attempt < 3 then
			task.wait(1.5 * attempt)
		else
			warn(string.format("[ProfileService] Error saving profile for %s after 3 attempts: %s", player.Name, tostring(storedValue)))
		end
	end

	profile.lastSavedTimestamp = previousSavedTimestamp
	activeSessions[userId] = nil
	warn(string.format("[ProfileService] Ending %s's session because persistent saving failed after 3 attempts.", player.Name))
	if player.Parent then
		player:Kick("Your progress could not be saved safely. Please rejoin when data services are available.")
	end
	return false
end
function ProfileService.UnloadProfile(player: Player)
	local userId = player.UserId
	local saved = ProfileService.SaveProfile(player)
	local sessionToken = activeSessions[userId]

	-- Release only the session lock we own, and only after a successful save.
	-- A failed save deliberately leaves the lock to expire, preventing a
	-- different server from loading stale data immediately.
	if saved and not isMockMode and dataStore and sessionToken then
		local success, result = pcall(function()
			return (dataStore :: GlobalDataStore):UpdateAsync("player_" .. tostring(userId), function(raw: any)
				if not isProfileEnvelope(raw)
					or type(raw.session) ~= "table"
					or raw.session.token ~= sessionToken then
					return nil
				end
				return {
					_format = PROFILE_ENVELOPE_FORMAT,
					profile = raw.profile,
				}
			end)
		end)
		if not success then
			warn(string.format("[ProfileService] Could not release profile session for %s: %s", player.Name, tostring(result)))
		end
	end

	activeProfiles[userId] = nil
	activeSessions[userId] = nil
end
function ProfileService.Init()
	initDataStore()

	if not isMockMode and not dataStore then
		error("[ProfileService] Production startup blocked: persistent player-data storage is not available.")
	end

	Players.PlayerAdded:Connect(function(player)
		local ok, result = pcall(function()
			return ProfileService.LoadProfile(player)
		end)
		if not ok then
			warn(string.format("[ProfileService] Safe profile load failed for %s: %s", player.Name, tostring(result)))
			if player.Parent then
				player:Kick("Your saved data could not be loaded safely. Please rejoin in a moment.")
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		local ok, err = pcall(function()
			ProfileService.UnloadProfile(player)
		end)
		if not ok then
			warn(string.format("[ProfileService] Profile unload failed for %s: %s", player.Name, tostring(err)))
		end
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			local ok, result = pcall(function()
				return ProfileService.LoadProfile(player)
			end)
			if not ok then
				warn(string.format("[ProfileService] Safe profile load failed for %s: %s", player.Name, tostring(result)))
				if player.Parent then
					player:Kick("Your saved data could not be loaded safely. Please rejoin in a moment.")
				end
			end
		end)
	end

	-- Autosaves renew the 3-minute profile lease every 60 seconds.
	task.spawn(function()
		while true do
			task.wait(AUTO_SAVE_INTERVAL)
			for _, player in ipairs(Players:GetPlayers()) do
				task.spawn(function()
					ProfileService.SaveProfile(player)
				end)
				task.wait(0.25)
			end
		end
	end)

	game:BindToClose(function()
		print("[ProfileService] Server shutting down, saving all active profiles...")
		local players = Players:GetPlayers()
		local pending = #players
		for _, player in ipairs(players) do
			task.spawn(function()
				local ok, err = pcall(function()
					ProfileService.UnloadProfile(player)
				end)
				if not ok then
					warn(string.format("[ProfileService] Shutdown save failed for %s: %s", player.Name, tostring(err)))
				end
				pending -= 1
			end)
		end

		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
		if pending > 0 then
			warn(string.format("[ProfileService] Shutdown deadline reached with %d profile save(s) unfinished.", pending))
		end
	end)
end
return ProfileService
