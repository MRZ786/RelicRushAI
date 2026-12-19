--!strict
-- TransactionService.luau
-- Authoritative transaction manager with bounded idempotency and in-flight protection.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local CommonTypes = require(game:GetService("ReplicatedStorage"):WaitForChild("RelicRush"):WaitForChild("types"):WaitForChild("CommonTypes"))

type TransactionReceipt = CommonTypes.TransactionReceipt
type CachedTransaction = {
	receipt: TransactionReceipt,
	data: any,
	message: string,
	reasonCode: string,
}

local TransactionService = {}
local MAX_IDEMPOTENCY_KEY_LENGTH = 128
local MAX_CACHED_TRANSACTIONS_PER_PLAYER = 256

local processedTransactions: { [number]: { [string]: CachedTransaction } } = {}
local processingTransactions: { [number]: { [string]: boolean } } = {}

local function createReceipt(player: Player, key: string, success: boolean, reasonCode: string): TransactionReceipt
	return {
		transactionId = HttpService:GenerateGUID(false),
		idempotencyKey = key,
		playerId = player.UserId,
		success = success,
		reasonCode = reasonCode,
		timestamp = os.time(),
	}
end

local function isValidIdempotencyKey(key: string): boolean
	if #key == 0 or #key > MAX_IDEMPOTENCY_KEY_LENGTH then
		return false
	end
	return string.match(key, "^[%w%-%_%.:]+$") ~= nil
end

local function trimTransactionCache(cache: { [string]: CachedTransaction })
	local count = 0
	for _ in pairs(cache) do
		count += 1
	end

	while count > MAX_CACHED_TRANSACTIONS_PER_PLAYER do
		local oldestKey: string? = nil
		local oldestTimestamp = math.huge
		for key, value in pairs(cache) do
			if value.receipt.timestamp < oldestTimestamp then
				oldestTimestamp = value.receipt.timestamp
				oldestKey = key
			end
		end
		if not oldestKey then
			break
		end
		cache[oldestKey] = nil
		count -= 1
	end
end

function TransactionService.Init()
	Players.PlayerRemoving:Connect(function(player)
		processedTransactions[player.UserId] = nil
		processingTransactions[player.UserId] = nil
	end)
end

function TransactionService.Process<T>(
	player: Player,
	idempotencyKey: string?,
	reasonCode: string,
	operation: () -> (boolean, string, T?)
): (boolean, string, T?, TransactionReceipt)
	local userId = player.UserId
	local key = idempotencyKey
	if key == nil or key == "" then
		key = HttpService:GenerateGUID(false)
	elseif not isValidIdempotencyKey(key) then
		local invalidReceipt = createReceipt(player, "invalid-key", false, "Invalid idempotency key.")
		return false, "Invalid idempotency key.", nil, invalidReceipt
	end

	if type(reasonCode) ~= "string" or #reasonCode == 0 or #reasonCode > 96 then
		local invalidReceipt = createReceipt(player, key, false, "Invalid transaction reason.")
		return false, "Invalid transaction reason.", nil, invalidReceipt
	end

	local cache = processedTransactions[userId]
	if not cache then
		cache = {}
		processedTransactions[userId] = cache
	end

	local cached = cache[key]
	if cached then
		if cached.reasonCode ~= reasonCode then
			local collisionReceipt = createReceipt(player, key, false, "Idempotency key is already bound to a different action.")
			return false, "This idempotency key was already used for a different transaction.", nil, collisionReceipt
		end
		return cached.receipt.success, cached.message, cached.data, cached.receipt
	end

	local inFlight = processingTransactions[userId]
	if not inFlight then
		inFlight = {}
		processingTransactions[userId] = inFlight
	end

	-- A yielding operation must not be executed twice while the first request is running.
	if inFlight[key] then
		local busyReceipt = createReceipt(player, key, false, "Duplicate request is already processing.")
		return false, "This transaction is already being processed.", nil, busyReceipt
	end

	inFlight[key] = true
	local callOk, success, message, resultData = pcall(operation)
	inFlight[key] = nil

	if not callOk then
		warn(string.format("[TransactionService] Operation '%s' failed for %s: %s", reasonCode, player.Name, tostring(success)))
		success = false
		message = "Transaction failed safely. Please try again."
		resultData = nil
	end

	if type(success) ~= "boolean" then
		success = false
		message = "Transaction returned an invalid result."
		resultData = nil
	end
	if type(message) ~= "string" then
		message = if success then "Transaction completed." else "Transaction could not be completed."
	end

	local receipt = createReceipt(player, key, success, if success then reasonCode else message)
	cache[key] = {
		receipt = receipt,
		data = resultData,
		message = message,
		reasonCode = reasonCode,
	}
	trimTransactionCache(cache)

	return success, message, resultData, receipt
end

return TransactionService
