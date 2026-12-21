--!strict
-- init.server.luau
-- Authoritative server entry point for Relic Rush Official Release Candidate
-- Coordinates services, world generation, and automated QA diagnostics with robust step recovery

print("==================================================")
print("  STARTING RELIC RUSH SERVER (Release Candidate)  ")
print("==================================================")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

-- A client-visible readiness flag prevents false-positive "ready" states during boot.
Workspace:SetAttribute("RelicRushServerReady", false)
Workspace:SetAttribute("RelicRushStartupFailure", nil)

local totalSteps = 0
local successfulSteps = 0
local failureLog: { string } = {}

local function runSubsystem(stepName: string, isCritical: boolean, fn: () -> ()): boolean
	totalSteps += 1
	local t0 = os.clock()
	print(string.format("[ServerInit] [%d] Initializing %s...", totalSteps, stepName))
	local ok, err = pcall(fn)
	local elapsed = (os.clock() - t0) * 1000
	if ok then
		successfulSteps += 1
		print(string.format("[ServerInit] [OK] %s initialized in %.2fms", stepName, elapsed))
		return true
	else
		local errMsg = string.format("[ServerInit] [FAIL] %s failed (%.2fms): %s", stepName, elapsed, tostring(err))
		warn(errMsg)
		table.insert(failureLog, stepName .. ": " .. tostring(err))
		if isCritical then
			warn("[ServerInit] CRITICAL failure detected. Aborting startup to prevent a partially initialized game.")
			Workspace:SetAttribute("RelicRushStartupFailure", stepName)

			local kickMessage = "Relic Rush is temporarily unavailable because a core service failed to start. Please rejoin shortly."
			for _, player in ipairs(Players:GetPlayers()) do
				player:Kick(kickMessage)
			end
			Players.PlayerAdded:Connect(function(player)
				player:Kick(kickMessage)
			end)

			error("[ServerInit] Startup aborted after critical subsystem failure: " .. stepName, 0)
		end
		return false
	end
end

-- 1. Initialize Network Layer
runSubsystem("NetworkRemotes", true, function()
	local NetworkUtil = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("network"):WaitForChild("NetworkUtil"))
	NetworkUtil.InitializeServer()
end)

-- 2. Domain Services
local TransactionService = nil
runSubsystem("TransactionService", true, function()
	TransactionService = require(script.services.TransactionService)
	TransactionService.Init()
end)

local ProfileService = nil
runSubsystem("ProfileService", true, function()
	ProfileService = require(script.services.ProfileService)
	ProfileService.Init()
end)

local InventoryService = nil
runSubsystem("InventoryService", true, function()
	InventoryService = require(script.services.InventoryService)
	InventoryService.Init()
end)

local EconomyService = nil
runSubsystem("EconomyService", true, function()
	EconomyService = require(script.services.EconomyService)
	EconomyService.Init()
end)

local BaseService = nil
runSubsystem("BaseService", true, function()
	BaseService = require(script.services.BaseService)
	BaseService.Init()
end)

local HeistService = nil
runSubsystem("HeistService", true, function()
	HeistService = require(script.services.HeistService)
	HeistService.Init()
end)

local QuestService = nil
runSubsystem("QuestService", true, function()
	QuestService = require(script.services.QuestService)
	QuestService.Init()
end)

local ExplorationService = nil
runSubsystem("ExplorationService", true, function()
	ExplorationService = require(script.services.ExplorationService)
	ExplorationService.Init()
end)

local InteractionService = nil
runSubsystem("InteractionService", true, function()
	InteractionService = require(script.services.InteractionService)
	InteractionService.Init()
end)

local RegionService = nil
runSubsystem("RegionService", true, function()
	RegionService = require(script.services.RegionService)
	RegionService.Init()
end)

local DungeonCombatService = nil
runSubsystem("DungeonCombatService", true, function()
	DungeonCombatService = require(script.services.DungeonCombatService)
	DungeonCombatService.Init()
end)

-- 3. Construct Game World (All 5 Regions, Dungeons & Arenas)
runSubsystem("WorldBuilder", true, function()
	local WorldBuilder = require(script.world.WorldBuilder)
	WorldBuilder.Build(HeistService, ExplorationService, RegionService, InteractionService, DungeonCombatService)
	ExplorationService.StartWorldSystems()
end)

-- 4. Dynamic Sentry AI Service
runSubsystem("SentryService", false, function()
	local SentryService = require(script.services.SentryService)
	SentryService.Init()
end)

-- Startup Summary Banner
Workspace:SetAttribute("RelicRushServerReady", true)
Workspace:SetAttribute("RelicRushStartupFailure", nil)

print("==================================================")
if #failureLog == 0 then
	print(string.format("  SERVER STARTUP SUCCESSFUL: %d/%d Subsystems OK", successfulSteps, totalSteps))
	print("  Relic Rush world and domain services are live!")
else
	warn(string.format("  SERVER STARTUP DEGRADED: %d Passed, %d Optional Subsystems Failed", successfulSteps, #failureLog))
	for _, fail in ipairs(failureLog) do
		warn("   • " .. fail)
	end
end
print("==================================================")

-- 5. Automated QA runs only in Studio with the isolated in-memory mock store.
-- Synthetic fixtures must never read/write real player DataStores, including
-- when Studio API access is enabled for a published staging universe.
task.defer(function()
	local qaEnabled = RunService:IsStudio() and ProfileService ~= nil and ProfileService.IsMockMode()

	if not qaEnabled then
		if RunService:IsStudio() then
			print("[ServerInit] Automated QA skipped because Studio is using live DataStore mode.")
		else
			print("[ServerInit] Automated QA skipped on production servers.")
		end
		return
	end

	local releaseGateFailed = false
	local gateLoadOk, ReleaseGateRunner = pcall(function()
		return require(script.tests.ReleaseGateTestRunner)
	end)
	if not gateLoadOk or not ReleaseGateRunner then
		releaseGateFailed = true
		warn("[ServerInit] ReleaseGateTestRunner module failed to load: " .. tostring(ReleaseGateRunner))
	else
		local gateRunOk, gateResult = pcall(function()
			return ReleaseGateRunner.Run()
		end)
		if not gateRunOk or type(gateResult) ~= "table"
			or type(gateResult.passed) ~= "number" or type(gateResult.failed) ~= "number" then
			releaseGateFailed = true
			warn("[ServerInit] Focused Studio release gates crashed or returned an invalid report: " .. tostring(gateResult))
		elseif gateResult.failed > 0 then
			releaseGateFailed = true
			warn(string.format("[ServerInit] Focused Studio release gates FAILED: %d passed, %d failed.", gateResult.passed, gateResult.failed))
		else
			print(string.format("[ServerInit] Focused Studio release gates PASSED: %d checks, 0 failures.", gateResult.passed))
		end
	end

	-- Keep the broader legacy vertical slice as a diagnostic after the focused,
	-- non-mutating release gates. Both suites use mock profiles only.
	local loadOk, TestRunner = pcall(function()
		return require(script.tests.VerticalSliceTestRunner)
	end)
	if not loadOk or not TestRunner then
		warn("[ServerInit] VerticalSliceTestRunner module failed to load: " .. tostring(TestRunner))
		Workspace:SetAttribute("RelicRushQAFailed", true)
		return
	end

	local runOk, result = pcall(function()
		return TestRunner.RunAllTests()
	end)
	if not runOk then
		warn("[ServerInit] Automated QA crashed: " .. tostring(result))
		Workspace:SetAttribute("RelicRushQAFailed", true)
		return
	end

	if type(result) ~= "table" or type(result.passed) ~= "number" or type(result.failed) ~= "number" then
		warn("[ServerInit] Automated QA returned an invalid result summary.")
		Workspace:SetAttribute("RelicRushQAFailed", true)
		return
	end

	if result.failed > 0 or releaseGateFailed then
		warn(string.format("[ServerInit] Automated QA FAILED: %d vertical-slice checks passed, %d failed; focused release gates failed=%s.",
			result.passed, result.failed, tostring(releaseGateFailed)))
		Workspace:SetAttribute("RelicRushQAFailed", true)
	else
		print(string.format("[ServerInit] Automated QA PASSED: %d vertical-slice checks plus focused release gates; 0 failures.", result.passed))
		Workspace:SetAttribute("RelicRushQAFailed", false)
	end
end)

if #failureLog == 0 then
	print("[ServerInit] Relic Rush server is ready and accepting player sessions.")
else
	warn("[ServerInit] Relic Rush core systems are ready; optional systems are degraded.")
end
