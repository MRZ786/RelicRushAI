--!strict
-- NetworkUtil.luau
-- Safe retrieval and initialization of network communication endpoints

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local RemoteRegistry = require(script.Parent.RemoteRegistry)

local REMOTES_FOLDER_NAME = "Remotes"

local NetworkUtil = {}

local function getRemotesFolder(): Folder
	local rootFolder = ReplicatedStorage:FindFirstChild("RelicRush")
	if not rootFolder then
		if RunService:IsServer() then
			rootFolder = Instance.new("Folder")
			rootFolder.Name = "RelicRush"
			rootFolder.Parent = ReplicatedStorage
		else
			-- Clients must wait for the replicated server-owned folder; creating a
			-- local copy would hide the real remotes and cause permanent startup failure.
			rootFolder = ReplicatedStorage:WaitForChild("RelicRush")
		end
	end

	local remotesFolder = rootFolder:FindFirstChild(REMOTES_FOLDER_NAME)
	if not remotesFolder then
		if RunService:IsServer() then
			remotesFolder = Instance.new("Folder")
			remotesFolder.Name = REMOTES_FOLDER_NAME
			remotesFolder.Parent = rootFolder
		else
			remotesFolder = rootFolder:WaitForChild(REMOTES_FOLDER_NAME)
		end
	end

	return remotesFolder :: Folder
end

function NetworkUtil.FireClient(remoteEvent: RemoteEvent, player: any, ...: any): boolean
	-- Service logic is exercised with mock-player tables in the Studio QA runner.
	-- Ignore client-only delivery for mocks; never pass non-Player values to Roblox's RemoteEvent API.
	if not RunService:IsServer() then
		return false
	end
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return false
	end
	if player.Parent ~= game:GetService("Players") then
		return false
	end

	remoteEvent:FireClient(player, ...)
	return true
end

function NetworkUtil.InitializeServer()
	assert(RunService:IsServer(), "NetworkUtil.InitializeServer can only be called from server.")
	local folder = getRemotesFolder()

	for _, name in pairs(RemoteRegistry.Functions) do
		if not folder:FindFirstChild(name) then
			local rf = Instance.new("RemoteFunction")
			rf.Name = name
			rf.Parent = folder
		end
	end

	for _, name in pairs(RemoteRegistry.Events) do
		if not folder:FindFirstChild(name) then
			local re = Instance.new("RemoteEvent")
			re.Name = name
			re.Parent = folder
		end
	end
end

function NetworkUtil.GetFunction(name: string): RemoteFunction
	local folder = getRemotesFolder()
	local rf = folder:WaitForChild(name, 10)
	assert(rf and rf:IsA("RemoteFunction"), "Missing RemoteFunction: " .. name)
	return rf
end

function NetworkUtil.GetEvent(name: string): RemoteEvent
	local folder = getRemotesFolder()
	local re = folder:WaitForChild(name, 10)
	assert(re and re:IsA("RemoteEvent"), "Missing RemoteEvent: " .. name)
	return re
end

return NetworkUtil
