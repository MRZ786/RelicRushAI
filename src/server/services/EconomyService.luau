--!strict
-- EconomyService.luau
-- Authoritative currency transactions, pricing, and shop operations

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CommonTypes = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("types"):WaitForChild("CommonTypes"))
local EconomyConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("EconomyConfig"))
local RelicDefinitions = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("RelicDefinitions"))
local NetworkUtil = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
local RemoteRegistry = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("RemoteRegistry"))

local ProfileService = require(script.Parent.ProfileService)
local TransactionService = require(script.Parent.TransactionService)

local EconomyService = {}

local function validateMerchantProximity(player: Player): (boolean, string)
	-- Synthetic players are used only by the isolated in-memory Studio QA runner.
	if RunService:IsStudio() and ProfileService.IsMockMode() and typeof(player) ~= "Instance" then
		return true, "Studio mock QA."
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false, "Your character must be present at Brimstone Bob's shop."
	end

	local world = Workspace:FindFirstChild("RelicRushWorld")
	local merchant = world and world:FindFirstChild("NPC_BrimstoneBob", true)
	if not merchant or not merchant:IsA("Model") then
		return false, "Brimstone Bob's shop is not currently available."
	end

	local distance = (root.Position - merchant:GetPivot().Position).Magnitude
	if distance > 20 then
		return false, string.format("Visit Brimstone Bob to trade (Distance: %.1f studs).", distance)
	end
	return true, ""
end


function EconomyService.GetBalance(player: Player): (number, number)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return 0, 0
	end
	return profile.currencies.Cash, profile.currencies.RelicShards
end

function EconomyService.AddCash(player: Player, amount: number, reason: string?, idempotencyKey: string?): (boolean, string)
	if amount <= 0 then
		return false, "Invalid cash amount."
	end

	local reasonCode = reason or "AddCash"
	return TransactionService.Process(player, idempotencyKey, reasonCode, function()
		local profile = ProfileService.GetProfile(player)
		if not profile then
			return false, "Profile unavailable.", nil
		end

		profile.currencies.Cash += amount
		EconomyService.SyncProfileToClient(player)
		return true, "Cash added successfully.", profile.currencies.Cash
	end)
end

function EconomyService.SubtractCash(player: Player, amount: number, reason: string?, idempotencyKey: string?): (boolean, string)
	if amount <= 0 then
		return false, "Invalid cash amount."
	end

	local reasonCode = reason or "SubtractCash"
	return TransactionService.Process(player, idempotencyKey, reasonCode, function()
		local profile = ProfileService.GetProfile(player)
		if not profile then
			return false, "Profile unavailable.", nil
		end

		if profile.currencies.Cash < amount then
			return false, "Insufficient funds.", nil
		end

		profile.currencies.Cash -= amount
		EconomyService.SyncProfileToClient(player)
		return true, "Cash deducted successfully.", profile.currencies.Cash
	end)
end

function EconomyService.AddShards(player: Player, amount: number, reason: string?, idempotencyKey: string?): (boolean, string)
	if amount <= 0 then
		return false, "Invalid shard amount."
	end

	local reasonCode = reason or "AddShards"
	return TransactionService.Process(player, idempotencyKey, reasonCode, function()
		local profile = ProfileService.GetProfile(player)
		if not profile then
			return false, "Profile unavailable.", nil
		end

		profile.currencies.RelicShards += amount
		EconomyService.SyncProfileToClient(player)
		return true, "Relic Shards added successfully.", profile.currencies.RelicShards
	end)
end

function EconomyService.SubtractShards(player: Player, amount: number, reason: string?, idempotencyKey: string?): (boolean, string)
	if amount <= 0 then
		return false, "Invalid shard amount."
	end

	local reasonCode = reason or "SubtractShards"
	return TransactionService.Process(player, idempotencyKey, reasonCode, function()
		local profile = ProfileService.GetProfile(player)
		if not profile then
			return false, "Profile unavailable.", nil
		end

		if profile.currencies.RelicShards < amount then
			return false, "Insufficient Relic Shards.", nil
		end

		profile.currencies.RelicShards -= amount
		EconomyService.SyncProfileToClient(player)
		return true, "Relic Shards deducted successfully.", profile.currencies.RelicShards
	end)
end

function EconomyService.CalculateRelicSellValue(player: Player, definitionId: string, upgradeLevel: number?): number
	local relicDef = RelicDefinitions.Get(definitionId)
	if not relicDef then
		return 0
	end

	local baseValue = relicDef.baseValue
	local lvl = upgradeLevel or 1
	if lvl == 2 then
		baseValue = math.floor(baseValue * 1.35)
	elseif lvl >= 3 then
		baseValue = math.floor(baseValue * 1.75)
	end

	local profile = ProfileService.GetProfile(player)
	if profile and profile.equippedRelicId then
		for _, inst in ipairs(profile.inventory) do
			if inst.instanceId == profile.equippedRelicId then
				local equippedDef = RelicDefinitions.Get(inst.definitionId)
				if equippedDef and equippedDef.buff.buffType == "SaleBonus" then
					local eqLvl = inst.upgradeLevel or 1
					local mult = if eqLvl == 2 then 1.5 elseif eqLvl >= 3 then 2.0 else 1.0
					baseValue = math.floor(baseValue * (1 + (equippedDef.buff.magnitude * mult)))
				end
				break
			end
		end
	end

	return baseValue
end

function EconomyService.SellRelic(player: Player, instanceId: string, idempotencyKey: string?): (boolean, string)
	local nearMerchant, merchantMessage = validateMerchantProximity(player)
	if not nearMerchant then
		return false, merchantMessage
	end

	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Profile unavailable."
	end

	-- Check if player owns this relic
	local targetInst = nil
	for _, inst in ipairs(profile.inventory) do
		if inst.instanceId == instanceId then
			targetInst = inst
			break
		end
	end

	if not targetInst then
		return false, "Relic instance not found in your inventory."
	end

	local sellPrice = EconomyService.CalculateRelicSellValue(player, targetInst.definitionId, targetInst.upgradeLevel)
	local InventoryService = require(script.Parent.InventoryService)

	local success, message = TransactionService.Process(player, idempotencyKey, "SellRelic", function()
		local removeOk, removeMsg, removedItem = InventoryService.RemoveRelic(player, instanceId)
		if not removeOk or not removedItem then
			return false, removeMsg, nil
		end

		profile.currencies.Cash += sellPrice
		EconomyService.SyncProfileToClient(player)

		return true, string.format("Sold for %d Cash.", sellPrice), profile.currencies.Cash
	end)

	return success, message
end

function EconomyService.BuyShopItem(player: Player, itemId: string, idempotencyKey: string?): (boolean, string)
	local nearMerchant, merchantMessage = validateMerchantProximity(player)
	if not nearMerchant then
		return false, merchantMessage
	end

	local shopItem = EconomyConfig.GetItem(itemId)
	if not shopItem then
		return false, "Item does not exist in catalog."
	end

	-- Decorations and defenses are bought through the Sanctum Workshop's
	-- validated placement transaction. Brimstone Bob sells usable raid tools only.
	if shopItem.category ~= "Tool" then
		return false, "Base decorations and defenses must be purchased through the Sanctum Workshop. This merchant currently sells raid tools only."
	end

	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Profile unavailable."
	end

	if profile.currencies.Cash < shopItem.priceCash then
		return false, string.format("Insufficient Cash (Cost: %d, You have: %d).", shopItem.priceCash, profile.currencies.Cash)
	end

	local success, message = TransactionService.Process(player, idempotencyKey, "BuyShopItem:" .. itemId, function()
		profile.currencies.Cash -= shopItem.priceCash

		profile.ownedItems[itemId] = (profile.ownedItems[itemId] or 0) + 1

		EconomyService.SyncProfileToClient(player)
		local questServiceModule = script.Parent:FindFirstChild("QuestService")
		if questServiceModule then
			local QuestService = require(questServiceModule :: ModuleScript) :: any
			QuestService.RecordEvent(player, "item_purchased")
		end
		return true, string.format("Purchased %s. Owned tool charges: %d.", shopItem.name, profile.ownedItems[itemId]), nil
	end)

	return success, message
end

function EconomyService.GrantOwnedItem(player: Player, itemId: string, quantity: number?): (boolean, string)
	local definition = EconomyConfig.GetItem(itemId)
	if not definition or (definition.category ~= "Tool" and definition.category ~= "Consumable") then
		return false, "Item is not a grantable tool or consumable."
	end

	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Profile unavailable."
	end

	local amount = if type(quantity) == "number" then math.floor(quantity) else 1
	if amount < 1 or amount > 100 then
		return false, "Invalid item grant quantity."
	end

	profile.ownedItems[itemId] = (profile.ownedItems[itemId] or 0) + amount
	EconomyService.SyncProfileToClient(player)
	return true, string.format("Granted %d %s.", amount, definition.name)
end

function EconomyService.ConsumeOwnedItem(player: Player, itemId: string): (boolean, string)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return false, "Profile unavailable."
	end

	local ownedCount = profile.ownedItems[itemId] or 0
	if ownedCount < 1 then
		return false, string.format("You do not own a %s.", itemId)
	end

	if ownedCount == 1 then
		profile.ownedItems[itemId] = nil
	else
		profile.ownedItems[itemId] = ownedCount - 1
	end

	EconomyService.SyncProfileToClient(player)
	return true, "Item charge consumed."
end

function EconomyService.SyncProfileToClient(player: Player)
	local profile = ProfileService.GetProfile(player)
	if not profile then
		return
	end

	local updateEvent = NetworkUtil.GetEvent(RemoteRegistry.Events.ProfileUpdated)
	NetworkUtil.FireClient(updateEvent, player, profile)
end

function EconomyService.Init()
	-- Wire up remote functions
	local buyFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.RequestBuyItem)
	buyFn.OnServerInvoke = function(player: Player, itemId: any, idempotencyKey: any)
		if type(itemId) ~= "string" then
			return { success = false, message = "Malformed itemId." }
		end
		local ok, msg = EconomyService.BuyShopItem(player, itemId, if type(idempotencyKey) == "string" then idempotencyKey else nil)
		return { success = ok, message = msg, profile = ProfileService.GetProfile(player) }
	end

	local sellFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.RequestSellRelic)
	sellFn.OnServerInvoke = function(player: Player, instanceId: any, idempotencyKey: any)
		if type(instanceId) ~= "string" then
			return { success = false, message = "Malformed instanceId." }
		end
		local ok, msg = EconomyService.SellRelic(player, instanceId, if type(idempotencyKey) == "string" then idempotencyKey else nil)
		return { success = ok, message = msg, profile = ProfileService.GetProfile(player) }
	end

	local getProfileFn = NetworkUtil.GetFunction(RemoteRegistry.Functions.GetPlayerProfile)
	getProfileFn.OnServerInvoke = function(player: Player)
		-- Profile loading can yield on DataStore access during PlayerAdded. Wait briefly
		-- instead of returning nil and leaving the client permanently uninitialized.
		local startedAt = os.clock()
		local profile = ProfileService.GetProfile(player)
		while not profile and player.Parent ~= nil and os.clock() - startedAt < 30 do
			task.wait(0.1)
			profile = ProfileService.GetProfile(player)
		end
		return profile
	end

end

return EconomyService
