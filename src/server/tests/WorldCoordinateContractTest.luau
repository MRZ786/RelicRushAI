--!strict
-- WorldCoordinateContractTest.luau
-- Explicit, on-demand Studio verification for the Forgotten Market -> Forgotten Wilds slice.
-- Does not mutate profiles, currencies, inventory, or DataStores.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WorldCoordinates = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("WorldCoordinates"))
local ZoneLootTables = require(ReplicatedStorage:WaitForChild("RelicRush"):WaitForChild("definitions"):WaitForChild("ZoneLootTables"))

type TestReport = {
	passed: number,
	failed: number,
	failures: { string },
}

local WorldCoordinateContractTest = {}

local POSITION_TOLERANCE = 0.05

local function nearVector(a: Vector3, b: Vector3): boolean
	return (a - b).Magnitude <= POSITION_TOLERANCE
end

function WorldCoordinateContractTest.Run(): TestReport
	local report: TestReport = {
		passed = 0,
		failed = 0,
		failures = {},
	}

	local function check(name: string, condition: boolean, detail: string)
		if condition then
			report.passed += 1
			print("[WorldCoordinateContractTest][PASS] " .. name)
		else
			report.failed += 1
			local message = name .. ": " .. detail
			table.insert(report.failures, message)
			warn("[WorldCoordinateContractTest][FAIL] " .. message)
		end
	end

	if not RunService:IsStudio() then
		check("Studio-only execution", false, "This contract test may only be run in Roblox Studio.")
		return report
	end

	local world = Workspace:FindFirstChild("RelicRushWorld")
	if not world then
		check("World container exists", false, "Workspace.RelicRushWorld was not found.")
		return report
	end

	local wilds = world:FindFirstChild("WhisperingWilds")
	if not wilds then
		check("Wilds builder folder exists", false, "Workspace.RelicRushWorld.WhisperingWilds was not found.")
		return report
	end

	local wildsConfig = WorldCoordinates.ForgottenWilds
	local zoneConfig = ZoneLootTables.Get("ForgottenWilds")
	check("Forgotten Wilds alias arrival matches shared entry", nearVector(
		WorldCoordinates.RegionSpawns.ForgottenWilds,
		wildsConfig.Entrance
	), "ForgottenWilds spawn and Wilds entry anchors differ.")
	check("Whispering Wilds builder arrival matches shared entry", nearVector(
		WorldCoordinates.RegionSpawns.WhisperingWilds,
		wildsConfig.Entrance
	), "WhisperingWilds spawn and Wilds entry anchors differ.")

	local floor = wilds:FindFirstChild("WildsFloor")
	check("Wilds floor exists", floor ~= nil and floor:IsA("BasePart"), "WildsFloor is missing or is not a BasePart.")
	if floor and floor:IsA("BasePart") then
		local expectedFloorCenter = wildsConfig.Center + Vector3.new(0, -1, 0)
		check("Wilds floor matches canonical center", nearVector(floor.Position, expectedFloorCenter),
			string.format("Expected %s, got %s.", tostring(expectedFloorCenter), tostring(floor.Position)))
		check("Wilds floor dimensions", nearVector(floor.Size, Vector3.new(190, 2, 210)),
			string.format("Expected (190, 2, 210), got %s.", tostring(floor.Size)))
	end

	local highway = wilds:FindFirstChild("EmeraldHighway")
	check("Emerald Highway exists", highway ~= nil and highway:IsA("BasePart"), "EmeraldHighway is missing or is not a BasePart.")
	if highway and highway:IsA("BasePart") then
		check("Emerald Highway center", nearVector(highway.Position, wildsConfig.HighwayCenter),
			string.format("Expected %s, got %s.", tostring(wildsConfig.HighwayCenter), tostring(highway.Position)))
		check("Emerald Highway dimensions", nearVector(highway.Size, wildsConfig.HighwaySize),
			string.format("Expected %s, got %s.", tostring(wildsConfig.HighwaySize), tostring(highway.Size)))
		local highwayStart = highway.Position.X - highway.Size.X / 2
		local highwayEnd = highway.Position.X + highway.Size.X / 2
		local forestEastEdge = wildsConfig.Center.X + 95
		check("Emerald Highway joins the return threshold", math.abs(highwayEnd - wildsConfig.ReturnPortal.X) <= POSITION_TOLERANCE,
			"Highway end does not meet the return portal.")
		check("Emerald Highway reaches the forest floor", math.abs(highwayStart - forestEastEdge) <= POSITION_TOLERANCE,
			"Highway does not reach the eastern edge of the forest floor.")
		local forestTopY = if floor and floor:IsA("BasePart")
			then floor.Position.Y + floor.Size.Y / 2
			else highway.Position.Y + highway.Size.Y / 2
		local highwayTopY = highway.Position.Y + highway.Size.Y / 2
		check("Emerald Highway remains level with the forest", math.abs(highwayTopY - forestTopY) <= POSITION_TOLERANCE,
			"Highway surface is not level with the forest surface.")
	end

	local portal = wilds:FindFirstChild("WildsPortalVeil")
	check("Wilds return portal exists", portal ~= nil and portal:IsA("BasePart"), "WildsPortalVeil is missing or is not a BasePart.")
	if portal and portal:IsA("BasePart") then
		check("Wilds portal matches canonical anchor", nearVector(portal.Position, wildsConfig.ReturnPortal),
			string.format("Expected %s, got %s.", tostring(wildsConfig.ReturnPortal), tostring(portal.Position)))
		local prompt = portal:FindFirstChild("Prompt_ReturnMarket_Wilds")
		check("Wilds return prompt exists", prompt ~= nil and prompt:IsA("ProximityPrompt"),
			"Prompt_ReturnMarket_Wilds was not found beneath WildsPortalVeil.")
	end

	local lore = wilds:FindFirstChild("WildsLoreMonolith")
	check("Wilds lore object matches canonical anchor", lore ~= nil and lore:IsA("BasePart")
		and nearVector((lore :: BasePart).Position, wildsConfig.LoreStele),
		"WildsLoreMonolith is missing or does not match the configured lore interaction position.")

	local urn = wilds:FindFirstChild("DruidicOfferingUrn")
	check("Wilds offering urn matches canonical anchor", urn ~= nil and urn:IsA("BasePart")
		and nearVector((urn :: BasePart).Position, wildsConfig.OfferingUrn),
		"DruidicOfferingUrn is missing or does not match the configured cache interaction position.")

	local cryptArch = wilds:FindFirstChild("SunkenCryptArch")
	local expectedCryptArch = Vector3.new(-6200, 16, -500)
	check("Sunken Crypt remains at its explicit POI", cryptArch ~= nil and cryptArch:IsA("BasePart")
		and nearVector((cryptArch :: BasePart).Position, expectedCryptArch),
		"SunkenCryptArch is missing or was unintentionally translated with the forest.")

	local nodesFolder = wilds:FindFirstChild("RelicSpawnNodes")
	check("Relic nodes are parented to the actual Wilds builder folder",
		nodesFolder ~= nil and nodesFolder.Parent == wilds,
		"RelicSpawnNodes must be a child of WhisperingWilds, not an empty alias folder.")

	if not zoneConfig then
		check("Forgotten Wilds loot configuration exists", false, "ZoneLootTables.Get('ForgottenWilds') returned nil.")
	elseif nodesFolder then
		for _, nodeDefinition in ipairs(zoneConfig.spawnNodes) do
			local nodeModel = nodesFolder:FindFirstChild(nodeDefinition.nodeId)
			local nodeBase = nodeModel and nodeModel:FindFirstChild("NodeBase")
			local nodeExists = nodeBase ~= nil and nodeBase:IsA("BasePart")
			check("Relic node exists: " .. nodeDefinition.nodeId, nodeExists,
				"Expected a node model with a BasePart named NodeBase under WhisperingWilds.RelicSpawnNodes.")

			if nodeExists and nodeBase and nodeBase:IsA("BasePart") then
				check("Relic node uses configured position: " .. nodeDefinition.nodeId,
					nearVector(nodeBase.Position, nodeDefinition.position),
					string.format("Expected %s, got %s.", tostring(nodeDefinition.position), tostring(nodeBase.Position)))
				local excavatePrompt = nodeBase:FindFirstChild("ExcavatePrompt")
				check("Relic node has a working excavation prompt: " .. nodeDefinition.nodeId,
					excavatePrompt ~= nil and excavatePrompt:IsA("ProximityPrompt"),
					"ExcavatePrompt is missing from NodeBase.")

				if floor and floor:IsA("BasePart") then
					local localPosition = nodeBase.Position - floor.Position
					local withinFloor = math.abs(localPosition.X) <= (floor.Size.X / 2)
						and math.abs(localPosition.Z) <= (floor.Size.Z / 2)
						and nodeBase.Position.Y >= floor.Position.Y + (floor.Size.Y / 2) - 0.1
						and nodeBase.Position.Y <= floor.Position.Y + (floor.Size.Y / 2) + 2
					check("Relic node inside accessible forest bounds: " .. nodeDefinition.nodeId,
						withinFloor, "Node is outside the Wilds floor bounds or not positioned at its surface.")
				end
			end
		end
	end

	print(string.format(
		"[WorldCoordinateContractTest] COMPLETE — %d passed, %d failed.",
		report.passed,
		report.failed
	))
	return report
end

return WorldCoordinateContractTest
