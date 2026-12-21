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

	-- Sunken Vault: regional arrival, causeway, fortress and heist relic nodes.
	local vaultCoordinates = WorldCoordinates.SunkenVault
	local vault = world:FindFirstChild("ObsidianOutpost")
	check("Sunken Vault builder folder exists", vault ~= nil,
		"Workspace.RelicRushWorld.ObsidianOutpost was not found.")

	check("Sunken Vault spawn matches shared entrance", nearVector(
		WorldCoordinates.RegionSpawns.SunkenVault,
		vaultCoordinates.Entrance
	), "Sunken Vault region spawn and arrival anchor differ.")

	if vault then
		local returnPad = vault:FindFirstChild("ReturnPad_Market")
		check("Sunken Vault return pad exists", returnPad ~= nil and returnPad:IsA("BasePart"),
			"ReturnPad_Market is missing or is not a BasePart.")
		if returnPad and returnPad:IsA("BasePart") then
			check("Sunken Vault return pad matches canonical anchor", nearVector(returnPad.Position, vaultCoordinates.ReturnPortal),
				string.format("Expected %s, got %s.", tostring(vaultCoordinates.ReturnPortal), tostring(returnPad.Position)))
			local returnPrompt = returnPad:FindFirstChild("Prompt_ReturnMarket_Vault")
			check("Sunken Vault return prompt exists", returnPrompt ~= nil and returnPrompt:IsA("ProximityPrompt"),
				"Prompt_ReturnMarket_Vault is missing.")
		end

		local citadelFloor = vault:FindFirstChild("CitadelFloor")
		check("Sunken Vault citadel floor exists", citadelFloor ~= nil and citadelFloor:IsA("BasePart"),
			"CitadelFloor is missing or is not a BasePart.")
		if citadelFloor and citadelFloor:IsA("BasePart") then
			check("Sunken Vault citadel uses canonical center", nearVector(citadelFloor.Position, vaultCoordinates.Center),
				string.format("Expected %s, got %s.", tostring(vaultCoordinates.Center), tostring(citadelFloor.Position)))
			check("Sunken Vault citadel dimensions", nearVector(citadelFloor.Size, Vector3.new(204, 4, 204)),
				string.format("Expected (204, 4, 204), got %s.", tostring(citadelFloor.Size)))
		end

		local causeway = vault:FindFirstChild("BastionCauseway")
		check("Southern Bastion Causeway exists", causeway ~= nil and causeway:IsA("BasePart"),
			"BastionCauseway is missing or is not a BasePart.")
		if causeway and causeway:IsA("BasePart") then
			check("Causeway uses canonical center and dimensions",
				nearVector(causeway.Position, vaultCoordinates.CausewayCenter)
					and nearVector(causeway.Size, vaultCoordinates.CausewaySize),
				"Causeway position or dimensions differ from WorldCoordinates.")

			local causewayStart = causeway.CFrame:PointToWorldSpace(
				Vector3.new(0, causeway.Size.Y / 2, -causeway.Size.Z / 2)
			)
			local causewayEnd = causeway.CFrame:PointToWorldSpace(
				Vector3.new(0, causeway.Size.Y / 2, causeway.Size.Z / 2)
			)
			if returnPad and returnPad:IsA("BasePart") then
				local returnSurfaceY = returnPad.Position.Y + returnPad.Size.Y / 2
				check("Causeway meets the return platform", math.abs(causewayStart.Y - returnSurfaceY) <= 0.05
					and math.abs(causewayStart.Z - vaultCoordinates.ReturnPortal.Z) <= 0.05,
					"Causeway start does not meet the return platform surface.")
			end

			local drawbridge = vault:FindFirstChild("DrawbridgeDeck")
			check("Sunken Vault drawbridge exists", drawbridge ~= nil and drawbridge:IsA("BasePart"),
				"DrawbridgeDeck is missing or is not a BasePart.")
			if drawbridge and drawbridge:IsA("BasePart") then
				local drawbridgeSurfaceY = drawbridge.Position.Y + drawbridge.Size.Y / 2
				local drawbridgeEdgeZ = drawbridge.Position.Z - drawbridge.Size.Z / 2
				check("Causeway meets the fortress drawbridge", math.abs(causewayEnd.Y - drawbridgeSurfaceY) <= 0.05
					and math.abs(causewayEnd.Z - drawbridgeEdgeZ) <= 0.05,
					"Causeway end does not meet the drawbridge surface.")
			end
		end

		check("Causeway has both safety rails",
			vault:FindFirstChild("CausewayRailWest") ~= nil and vault:FindFirstChild("CausewayRailEast") ~= nil,
			"One or both Southern Causeway safety rails are missing.")

		local vaultNodesFolder = vault:FindFirstChild("RelicSpawnNodes")
		check("Sunken Vault relic nodes use the actual builder folder",
			vaultNodesFolder ~= nil and vaultNodesFolder.Parent == vault,
			"RelicSpawnNodes must be parented under ObsidianOutpost, not the empty SunkenVault alias.")

		local vaultZoneConfig = ZoneLootTables.Get("SunkenVault")
		if not vaultZoneConfig then
			check("Sunken Vault loot configuration exists", false, "ZoneLootTables.Get('SunkenVault') returned nil.")
		elseif vaultNodesFolder then
			for _, nodeDefinition in ipairs(vaultZoneConfig.spawnNodes) do
				local nodeModel = vaultNodesFolder:FindFirstChild(nodeDefinition.nodeId)
				local nodeBase = nodeModel and nodeModel:FindFirstChild("NodeBase")
				local nodeExists = nodeBase ~= nil and nodeBase:IsA("BasePart")
				check("Sunken Vault relic node exists: " .. nodeDefinition.nodeId, nodeExists,
					"Expected NodeBase under ObsidianOutpost.RelicSpawnNodes.")
				if nodeExists and nodeBase and nodeBase:IsA("BasePart") then
					check("Sunken Vault relic node uses configured position: " .. nodeDefinition.nodeId,
						nearVector(nodeBase.Position, nodeDefinition.position),
						string.format("Expected %s, got %s.", tostring(nodeDefinition.position), tostring(nodeBase.Position)))
					local prompt = nodeBase:FindFirstChild("ExcavatePrompt")
					check("Sunken Vault relic node has excavation prompt: " .. nodeDefinition.nodeId,
						prompt ~= nil and prompt:IsA("ProximityPrompt"),
						"ExcavatePrompt is missing from NodeBase.")
					if citadelFloor and citadelFloor:IsA("BasePart") then
						local localPosition = nodeBase.Position - citadelFloor.Position
						local topY = citadelFloor.Position.Y + citadelFloor.Size.Y / 2
						local withinCitadel = math.abs(localPosition.X) <= citadelFloor.Size.X / 2
							and math.abs(localPosition.Z) <= citadelFloor.Size.Z / 2
							and nodeBase.Position.Y >= topY - 0.1
							and nodeBase.Position.Y <= topY + 2
						check("Sunken Vault relic node is on accessible citadel floor: " .. nodeDefinition.nodeId,
							withinCitadel, "Node is outside CitadelFloor bounds or below/above its surface.")
					end
				end
			end
		end
	end

	-- Ashen Domain: local city, arrival highway and the preserved global arena/dungeon.
	local ashenCoordinates = WorldCoordinates.AshenDomain
	local empire = world:FindFirstChild("EmpireDistrict")
	check("Ashen Domain builder folder exists", empire ~= nil,
		"Workspace.RelicRushWorld.EmpireDistrict was not found.")
	check("Ashen Domain spawn matches shared entrance", nearVector(
		WorldCoordinates.RegionSpawns.AshenDomain,
		ashenCoordinates.Entrance
	), "Ashen Domain region spawn and arrival anchor differ.")

	if empire then
		local empireGround = empire:FindFirstChild("EmpireGround")
		check("Ashen Domain ground exists", empireGround ~= nil and empireGround:IsA("BasePart"),
			"EmpireGround is missing or is not a BasePart.")
		if empireGround and empireGround:IsA("BasePart") then
			local expectedGround = ashenCoordinates.Center + Vector3.new(0, -1, 0)
			check("Ashen Domain ground matches canonical center", nearVector(empireGround.Position, expectedGround),
				string.format("Expected %s, got %s.", tostring(expectedGround), tostring(empireGround.Position)))
			check("Ashen Domain ground dimensions", nearVector(empireGround.Size, Vector3.new(180, 2, 220)),
				string.format("Expected (180, 2, 220), got %s.", tostring(empireGround.Size)))
		end

		local returnPad = empire:FindFirstChild("ReturnPad_Market")
		check("Ashen Domain return pad exists", returnPad ~= nil and returnPad:IsA("BasePart"),
			"ReturnPad_Market is missing or is not a BasePart.")
		if returnPad and returnPad:IsA("BasePart") then
			check("Ashen Domain return pad matches canonical anchor", nearVector(returnPad.Position, ashenCoordinates.ReturnPortal),
				string.format("Expected %s, got %s.", tostring(ashenCoordinates.ReturnPortal), tostring(returnPad.Position)))
			local returnPrompt = returnPad:FindFirstChild("Prompt_ReturnMarket_Empire")
			check("Ashen Domain return prompt exists", returnPrompt ~= nil and returnPrompt:IsA("ProximityPrompt"),
				"Prompt_ReturnMarket_Empire is missing.")
		end

		local highway = empire:FindFirstChild("NorthernImperialHighway")
		check("Northern Imperial Highway exists", highway ~= nil and highway:IsA("BasePart"),
			"NorthernImperialHighway is missing or is not a BasePart.")
		if highway and highway:IsA("BasePart") then
			check("Northern Imperial Highway canonical dimensions and center",
				nearVector(highway.Position, ashenCoordinates.HighwayCenter)
					and nearVector(highway.Size, ashenCoordinates.HighwaySize),
				"Highway dimensions or center differ from WorldCoordinates.")

			local highPoint = highway.CFrame:PointToWorldSpace(
				Vector3.new(0, highway.Size.Y / 2, highway.Size.Z / 2)
			)
			local lowPoint = highway.CFrame:PointToWorldSpace(
				Vector3.new(0, highway.Size.Y / 2, -highway.Size.Z / 2)
			)
			if returnPad and returnPad:IsA("BasePart") then
				check("Imperial Highway meets return-platform surface",
					math.abs(highPoint.Y - (returnPad.Position.Y + returnPad.Size.Y / 2)) <= 0.05
						and math.abs(highPoint.Z - ashenCoordinates.ReturnPortal.Z) <= 0.05,
					"Highway high end does not meet the return platform.")
			end
			if empireGround and empireGround:IsA("BasePart") then
				check("Imperial Highway meets city-ground surface",
					math.abs(lowPoint.Y - (empireGround.Position.Y + empireGround.Size.Y / 2)) <= 0.05
						and math.abs(lowPoint.Z - (ashenCoordinates.Center.Z + 105)) <= 0.05,
					"Highway low end does not meet the city ground.")
			end
		end

		check("Imperial Highway has both basalt curbs",
			empire:FindFirstChild("ImperialHighwayCurbWest") ~= nil
				and empire:FindFirstChild("ImperialHighwayCurbEast") ~= nil,
			"One or both Imperial Highway curbs are missing.")

		local annals = empire:FindFirstChild("ImperialAnnalsStele")
		check("Imperial Annals stele matches canonical interaction anchor",
			annals ~= nil and annals:IsA("BasePart")
				and nearVector((annals :: BasePart).Position, ashenCoordinates.LoreStele),
			"ImperialAnnalsStele is missing or was not moved with the city.")

		local tribute = empire:FindFirstChild("ImperialTributeChest")
		check("Imperial Tribute chest matches canonical interaction anchor",
			tribute ~= nil and tribute:IsA("BasePart")
				and nearVector((tribute :: BasePart).Position, ashenCoordinates.TributeCache),
			"ImperialTributeChest is missing or was not moved with the city.")

		local avenue = empire:FindFirstChild("AvenuePavement")
		local empireNodes = empire:FindFirstChild("RelicSpawnNodes")
		check("Ashen relic nodes are parented to EmpireDistrict",
			empireNodes ~= nil and empireNodes.Parent == empire,
			"RelicSpawnNodes must be parented under EmpireDistrict, not its empty alias folder.")
		local ashenZoneConfig = ZoneLootTables.Get("AshenDomain")
		if not ashenZoneConfig then
			check("Ashen Domain loot configuration exists", false, "ZoneLootTables.Get('AshenDomain') returned nil.")
		elseif empireNodes then
			for _, nodeDefinition in ipairs(ashenZoneConfig.spawnNodes) do
				local nodeModel = empireNodes:FindFirstChild(nodeDefinition.nodeId)
				local nodeBase = nodeModel and nodeModel:FindFirstChild("NodeBase")
				local nodeExists = nodeBase ~= nil and nodeBase:IsA("BasePart")
				check("Ashen relic node exists: " .. nodeDefinition.nodeId, nodeExists,
					"Expected NodeBase under EmpireDistrict.RelicSpawnNodes.")
				if nodeExists and nodeBase and nodeBase:IsA("BasePart") then
					check("Ashen relic node uses configured position: " .. nodeDefinition.nodeId,
						nearVector(nodeBase.Position, nodeDefinition.position),
						string.format("Expected %s, got %s.", tostring(nodeDefinition.position), tostring(nodeBase.Position)))
					local prompt = nodeBase:FindFirstChild("ExcavatePrompt")
					check("Ashen relic node has excavation prompt: " .. nodeDefinition.nodeId,
						prompt ~= nil and prompt:IsA("ProximityPrompt"),
						"ExcavatePrompt is missing from NodeBase.")
					if avenue and avenue:IsA("BasePart") then
						local relative = avenue.CFrame:PointToObjectSpace(nodeBase.Position)
						local onAvenue = math.abs(relative.X) <= avenue.Size.X / 2
							and math.abs(relative.Z) <= avenue.Size.Z / 2
							and math.abs(relative.Y - (avenue.Size.Y / 2 + 0.4)) <= 0.1
						check("Ashen relic node is on accessible avenue: " .. nodeDefinition.nodeId,
							onAvenue, "Node is outside AvenuePavement bounds or is not placed at the surface.")
					end
				end
			end
		end

		-- These are intentionally global POIs and must never be shifted with the city cluster.
		local crucible = empire:FindFirstChild("CrucibleFloor")
		check("Scorched Crucible remains at its global location",
			crucible ~= nil and crucible:IsA("BasePart")
				and nearVector((crucible :: BasePart).Position, Vector3.new(0, 0.4, -4500)),
			"CrucibleFloor is missing or moved with the local city cluster.")

		local catacombsPortal = empire:FindFirstChild("PraetorCatacombsPortal")
		check("Praetor Catacombs remain at their global location",
			catacombsPortal ~= nil and catacombsPortal:IsA("BasePart")
				and nearVector((catacombsPortal :: BasePart).Position, Vector3.new(-1200, 17, -5200)),
			"PraetorCatacombsPortal is missing or moved with the local city cluster.")
	end

	-- Celestial Rift: arrival, floating island chain, landmark anchors and exploration nodes.
	local hollowCoordinates = WorldCoordinates.HollowRealm
	local hollow = world:FindFirstChild("HollowRealm")
	check("Hollow Realm builder folder exists", hollow ~= nil,
		"Workspace.RelicRushWorld.HollowRealm was not found.")
	check("Celestial Rift spawn matches shared arrival", nearVector(
		WorldCoordinates.RegionSpawns.CelestialRift,
		hollowCoordinates.Arrival + Vector3.new(0, 2, 0)
	), "Celestial Rift region spawn does not align with the arrival island.")

	if hollow then
		local arrivalIsland = hollow:FindFirstChild("ArrivalIsland")
		check("Hollow arrival island exists", arrivalIsland ~= nil and arrivalIsland:IsA("BasePart"),
			"ArrivalIsland is missing or is not a BasePart.")
		if arrivalIsland and arrivalIsland:IsA("BasePart") then
			check("Hollow arrival island matches shared anchor", nearVector(arrivalIsland.Position, hollowCoordinates.Arrival),
				string.format("Expected %s, got %s.", tostring(hollowCoordinates.Arrival), tostring(arrivalIsland.Position)))
			check("Hollow arrival island dimensions", nearVector(arrivalIsland.Size, Vector3.new(34, 6, 34)),
				string.format("Expected (34, 6, 34), got %s.", tostring(arrivalIsland.Size)))
		end

		local returnPortal = hollow:FindFirstChild("ReturnPortal_Market")
		check("Hollow return portal exists", returnPortal ~= nil and returnPortal:IsA("BasePart"),
			"ReturnPortal_Market is missing or is not a BasePart.")
		if returnPortal and returnPortal:IsA("BasePart") then
			check("Hollow return portal matches shared anchor", nearVector(returnPortal.Position, hollowCoordinates.ReturnPortal),
				string.format("Expected %s, got %s.", tostring(hollowCoordinates.ReturnPortal), tostring(returnPortal.Position)))
			local prompt = returnPortal:FindFirstChild("Prompt_ReturnMarket_Hollow")
			check("Hollow return prompt exists", prompt ~= nil and prompt:IsA("ProximityPrompt"),
				"Prompt_ReturnMarket_Hollow is missing.")
		end

		local midIsland = hollow:FindFirstChild("MidIsland")
		check("Hollow mid island exists", midIsland ~= nil and midIsland:IsA("BasePart"),
			"MidIsland is missing or is not a BasePart.")
		if midIsland and midIsland:IsA("BasePart") then
			local expectedMid = hollowCoordinates.MidIslandCenter + Vector3.new(0, 3, 0)
			check("Hollow mid island position", nearVector(midIsland.Position, expectedMid),
				string.format("Expected %s, got %s.", tostring(expectedMid), tostring(midIsland.Position)))
			check("Hollow mid island dimensions", nearVector(midIsland.Size, Vector3.new(28, 6, 28)),
				string.format("Expected (28, 6, 28), got %s.", tostring(midIsland.Size)))
		end

		local apexIsland = hollow:FindFirstChild("ApexIsland")
		check("Hollow apex island exists", apexIsland ~= nil and apexIsland:IsA("BasePart"),
			"ApexIsland is missing or is not a BasePart.")
		if apexIsland and apexIsland:IsA("BasePart") then
			check("Hollow apex island matches shared anchor", nearVector(apexIsland.Position, hollowCoordinates.ApexIslandCenter),
				string.format("Expected %s, got %s.", tostring(hollowCoordinates.ApexIslandCenter), tostring(apexIsland.Position)))
			check("Hollow apex island dimensions", nearVector(apexIsland.Size, Vector3.new(52, 8, 52)),
				string.format("Expected (52, 8, 52), got %s.", tostring(apexIsland.Size)))
		end

		local voidCache = hollow:FindFirstChild("VoidEssenceCache")
		check("Void Essence Cache matches exploration anchor",
			voidCache ~= nil and voidCache:IsA("BasePart")
				and nearVector((voidCache :: BasePart).Position, hollowCoordinates.MidIslandCache),
			"VoidEssenceCache is missing or not at its canonical interaction anchor.")

		local prophecyStele = hollow:FindFirstChild("HollowProphecyStele")
		check("Hollow Prophecy Stele matches exploration anchor",
			prophecyStele ~= nil and prophecyStele:IsA("BasePart")
				and nearVector((prophecyStele :: BasePart).Position, hollowCoordinates.LoreStele),
			"HollowProphecyStele is missing or not at its canonical interaction anchor.")

		local hollowNodes = hollow:FindFirstChild("RelicSpawnNodes")
		check("Celestial relic nodes are parented to HollowRealm",
			hollowNodes ~= nil and hollowNodes.Parent == hollow,
			"RelicSpawnNodes must be parented under HollowRealm, not the empty alias folder.")

		local celestialZoneConfig = ZoneLootTables.Get("CelestialRift")
		if not celestialZoneConfig then
			check("Celestial Rift loot configuration exists", false, "ZoneLootTables.Get('CelestialRift') returned nil.")
		elseif hollowNodes then
			for _, nodeDefinition in ipairs(celestialZoneConfig.spawnNodes) do
				local nodeModel = hollowNodes:FindFirstChild(nodeDefinition.nodeId)
				local nodeBase = nodeModel and nodeModel:FindFirstChild("NodeBase")
				local nodeExists = nodeBase ~= nil and nodeBase:IsA("BasePart")
				check("Celestial relic node exists: " .. nodeDefinition.nodeId, nodeExists,
					"Expected NodeBase under HollowRealm.RelicSpawnNodes.")
				if nodeExists and nodeBase and nodeBase:IsA("BasePart") then
					check("Celestial relic node uses configured position: " .. nodeDefinition.nodeId,
						nearVector(nodeBase.Position, nodeDefinition.position),
						string.format("Expected %s, got %s.", tostring(nodeDefinition.position), tostring(nodeBase.Position)))
					local prompt = nodeBase:FindFirstChild("ExcavatePrompt")
					check("Celestial relic node has excavation prompt: " .. nodeDefinition.nodeId,
						prompt ~= nil and prompt:IsA("ProximityPrompt"),
						"ExcavatePrompt is missing from NodeBase.")
					local expectedSurface: number? = nil
					local island: BasePart? = nil
					if nodeDefinition.nodeId == "celestial_node_1" then
						island = arrivalIsland :: BasePart?
					elseif nodeDefinition.nodeId == "celestial_node_2" or nodeDefinition.nodeId == "celestial_node_3" then
						island = midIsland :: BasePart?
					else
						island = apexIsland :: BasePart?
					end
					if island then
						expectedSurface = island.Position.Y + island.Size.Y / 2
						local localPosition = island.CFrame:PointToObjectSpace(nodeBase.Position)
						local withinIsland = math.abs(localPosition.X) <= island.Size.X / 2
							and math.abs(localPosition.Z) <= island.Size.Z / 2
							and math.abs(nodeBase.Position.Y - expectedSurface - 0.4) <= 0.1
						check("Celestial relic node is on accessible island: " .. nodeDefinition.nodeId,
							withinIsland, "Node is outside its assigned island or not positioned at the surface.")
					end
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
