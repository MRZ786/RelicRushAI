--!strict
-- Authoritative server entry point for Relic Rush.
-- A server is marked ready only after every critical subsystem initializes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

game:SetAttribute("RelicRushServerReady", false)
game:SetAttribute("RelicRushServerDegraded", false)

print("==================================================")
print("  STARTING RELIC RUSH SERVER                     ")
print("==================================================")

local totalSteps = 0
local successfulSteps = 0
local failureLog: { string } = {}
local criticalFailure = false

local function runSubsystem(stepName: string, isCritical: boolean, fn: () -> ()): boolean
	totalSteps += 1
	local startedAt = os.clock()
	print(string.format("[ServerInit] [%d] Initializing %s...", totalSteps, stepName))

	local ok, err = pcall(fn)
	local elapsed = (os.clock() - startedAt) * 1000
	if ok then
		successfulSteps += 1
		print(string.format("[ServerInit] [OK] %s initialized in %.2fms", stepName, elapsed))
		return true
	end

	local message = string.format("[ServerInit] [FAIL] %s failed (%.2fms): %s", stepName, elapsed, tostring(err))
	warn(message)
	table.insert(failureLog, stepName .. ": " .. tostring(err))
	if isCritical then
		criticalFailure = true
		warn("[ServerInit] CRITICAL failure: the experience will not accept player sessions.")
	end
	return false
end

runSubsystem("NetworkRemotes", true, function()
	local NetworkUtil = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
	NetworkUtil.InitializeServer()
end)

local TransactionService: any = nil
runSubsystem("TransactionService", true, function()
	TransactionService = require(script.services.TransactionService)
	TransactionService.Init()
end)

local ProfileService: any = nil
runSubsystem("ProfileService", true, function()
	ProfileService = require(script.services.ProfileService)
	ProfileService.Init()
end)

local InventoryService: any = nil
runSubsystem("InventoryService", true, function()
	InventoryService = require(script.services.InventoryService)
	InventoryService.Init()
end)

local EconomyService: any = nil
runSubsystem("EconomyService", true, function()
	EconomyService = require(script.services.EconomyService)
	EconomyService.Init()
end)

local BaseService: any = nil
runSubsystem("BaseService", true, function()
	BaseService = require(script.services.BaseService)
	BaseService.Init()
end)

local HeistService: any = nil
runSubsystem("HeistService", true, function()
	HeistService = require(script.services.HeistService)
	HeistService.Init()
end)

local QuestService: any = nil
runSubsystem("QuestService", true, function()
	QuestService = require(script.services.QuestService)
	QuestService.Init()
end)

local ExplorationService: any = nil
runSubsystem("ExplorationService", true, function()
	ExplorationService = require(script.services.ExplorationService)
	ExplorationService.Init()
end)

local InteractionService: any = nil
runSubsystem("InteractionService", true, function()
	InteractionService = require(script.services.InteractionService)
	InteractionService.Init()
end)

local RegionService: any = nil
runSubsystem("RegionService", true, function()
	RegionService = require(script.services.RegionService)
	RegionService.Init()
end)

local DungeonCombatService: any = nil
runSubsystem("DungeonCombatService", true, function()
	DungeonCombatService = require(script.services.DungeonCombatService)
	DungeonCombatService.Init()
end)

runSubsystem("WorldBuilder", true, function()
	local WorldBuilder = require(script.world.WorldBuilder)
	WorldBuilder.Build(HeistService, ExplorationService, RegionService, InteractionService, DungeonCombatService)
end)

runSubsystem("SentryService", false, function()
	local SentryService = require(script.services.SentryService)
	SentryService.Init()
end)

print("==================================================")
if criticalFailure then
	game:SetAttribute("RelicRushServerDegraded", true)
	warn(string.format("  SERVER STARTUP BLOCKED: %d/%d subsystems initialized.", successfulSteps, totalSteps))
	for _, failure in ipairs(failureLog) do
		warn("  - " .. failure)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		player:Kick("Relic Rush is temporarily unavailable because a required server service failed to start.")
	end
	Players.PlayerAdded:Connect(function(player)
		player:Kick("Relic Rush is temporarily unavailable because a required server service failed to start.")
	end)
	return
end

game:SetAttribute("RelicRushServerReady", true)
game:SetAttribute("RelicRushServerDegraded", #failureLog > 0)
if #failureLog == 0 then
	print(string.format("  SERVER READY: %d/%d subsystems initialized.", successfulSteps, totalSteps))
else
	warn(string.format("  SERVER READY WITH OPTIONAL DEGRADATION: %d/%d subsystems initialized.", successfulSteps, totalSteps))
	for _, failure in ipairs(failureLog) do
		warn("  - " .. failure)
	end
end
print("==================================================")

-- The invariant suite creates synthetic players and mutates test world objects.
-- Run it only with the isolated Studio mock store. When Studio live-DataStore
-- testing is explicitly enabled, do not run synthetic QA against real records.
if RunService:IsStudio() and ProfileService and ProfileService.IsMockMode() then
	task.defer(function()
		local ok, testRunnerOrError = pcall(function()
			return require(script.tests.VerticalSliceTestRunner)
		end)
		if not ok then
			warn("[ServerInit] QA runner failed to load: " .. tostring(testRunnerOrError))
			return
		end

		local runOk, summary = pcall(function()
			return testRunnerOrError.RunAllTests()
		end)
		if not runOk then
			warn("[ServerInit] QA suite crashed: " .. tostring(summary))
			return
		end
		if summary.failed > 0 then
			warn(string.format("[ServerInit] QA RESULT: %d passed, %d failed.", summary.passed, summary.failed))
		else
			print(string.format("[ServerInit] QA RESULT: %d/%d checks passed.", summary.passed, summary.passed + summary.failed))
		end
	end)
elseif RunService:IsStudio() then
	print("[ServerInit] Studio live-DataStore mode detected; synthetic mutating QA was skipped.")
end
