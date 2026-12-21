--!strict
-- ServerAuthorityContractTest.luau
-- Focused, non-mutating Studio tests for requests that must fail closed when
-- the caller is not physically present at the relevant world interaction.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ProfileService = require(script.Parent.Parent.services.ProfileService)
local InteractionService = require(script.Parent.Parent.services.InteractionService)
local RegionService = require(script.Parent.Parent.services.RegionService)
local HeistService = require(script.Parent.Parent.services.HeistService)
local BaseService = require(script.Parent.Parent.services.BaseService)
local ExplorationService = require(script.Parent.Parent.services.ExplorationService)
local DungeonCombatService = require(script.Parent.Parent.services.DungeonCombatService)
local InventoryService = require(script.Parent.Parent.services.InventoryService)
local EconomyService = require(script.Parent.Parent.services.EconomyService)

type TestReport = {
	passed: number,
	failed: number,
	results: { string },
}

local ServerAuthorityContractTest = {}

function ServerAuthorityContractTest.Run(): TestReport
	local report: TestReport = {
		passed = 0,
		failed = 0,
		results = {},
	}

	local function check(name: string, condition: boolean, detail: string)
		if condition then
			report.passed += 1
			table.insert(report.results, "[PASS] " .. name)
			print("[ServerAuthorityContractTest][PASS] " .. name)
		else
			report.failed += 1
			local message = name .. " — " .. detail
			table.insert(report.results, "[FAIL] " .. message)
			warn("[ServerAuthorityContractTest][FAIL] " .. message)
		end
	end

	if not RunService:IsStudio() then
		check("Studio-only execution", false, "This suite may only run in Roblox Studio.")
		return report
	end
	if not ProfileService.IsMockMode() then
		check("Mock profile store required", false, "Refusing to run unless ProfileService uses the in-memory Studio mock.")
		return report
	end

	local world = Workspace:FindFirstChild("RelicRushWorld")
	check("World build is complete", world ~= nil and Workspace:GetAttribute("RelicRushServerReady") == true,
		"The server has not published Workspace.RelicRushServerReady=true after startup.")
	-- ServerReady is published only after WorldBuilder.Build and all critical
	-- subsystem initialization complete; no separate world attribute is needed.
	if not world or Workspace:GetAttribute("RelicRushServerReady") ~= true then
		return report
	end

	-- Deliberately has no Character/Humanoid/root. This models a remote-only
	-- request from a client that has not performed the required world interaction.
	local remoteOnlyPlayer = {
		UserId = 987654321,
		Name = "QA_RemoteOnly",
		DisplayName = "QA Remote Only",
		Character = nil,
	} :: any

	local starterOk = InteractionService.SelectStarterRelic(
		remoteOnlyPlayer,
		"relic_scavenger_compass",
		"qa_remote_starter"
	)
	check("Starter selection rejects remote-only callers", starterOk == false,
		"A starter relic was granted without proximity to Elder Corvus.")

	local npcOk = InteractionService.InteractNPC(remoteOnlyPlayer, "Valeria")
	check("NPC rewards reject remote-only callers", npcOk == false,
		"An NPC interaction succeeded without proximity to its physical prompt.")

	local travelOk = RegionService.TravelToRegion(remoteOnlyPlayer, "ForgottenMarket")
	check("Region travel rejects remote-only callers", travelOk == false,
		"A caller was teleported without standing at a real gateway/return prompt.")

	local heistStartOk = HeistService.StartHeist(
		remoteOnlyPlayer,
		"heist_obsidian_outpost",
		"tool_smoke_capsule"
	)
	check("Heist start rejects remote-only callers", heistStartOk == false,
		"A heist started without physical proximity to Vance.")

	local terminalOk = HeistService.HackSecurityTerminal(remoteOnlyPlayer)
	check("Security terminal rejects callers without an active nearby session", terminalOk == false,
		"Laser defenses were disabled without an active heist at the terminal.")

	local raidStartOk = BaseService.StartRaid(remoteOnlyPlayer, remoteOnlyPlayer.UserId + 1)
	check("Raid start rejects callers without an owned Sanctum", raidStartOk == false,
		"A caller without a loaded profile/plot started a rival raid.")

	local siphonOk = BaseService.SiphonCoffer(remoteOnlyPlayer)
	check("Coffer siphon rejects callers without a raid session", siphonOk == false,
		"Tribute was siphoned without an active raid session.")

	local extractionOk = BaseService.ExtractRaid(remoteOnlyPlayer)
	check("Raid extraction rejects callers without a raid session", extractionOk == false,
		"A caller received a remote teleport without an active raid session.")

	local harvestOk = ExplorationService.HarvestRelicNode(remoteOnlyPlayer, "qa_nonexistent_node")
	check("Relic harvest rejects unknown node IDs", harvestOk == false,
		"An unknown relic node produced a reward.")

	local puzzleOk = DungeonCombatService.InteractPuzzle(remoteOnlyPlayer, "Dungeon_Wilds_Crypt", "Earth")
	check("Dungeon puzzle rejects remote-only callers", puzzleOk == false,
		"A dungeon puzzle advanced without a loaded profile and nearby rune prompt.")

	local treasureOk = DungeonCombatService.ClaimDungeonTreasure(remoteOnlyPlayer, "Dungeon_Wilds_Crypt")
	check("Dungeon treasure rejects unearned remote claims", treasureOk == false,
		"A dungeon reward was claimed without defeating the guardian.")

	local attackOk = DungeonCombatService.PlayerAttack(remoteOnlyPlayer, "Guardian_DruidGolem")
	check("Dungeon combat rejects callers without a live character", attackOk == false,
		"Combat accepted an attack from a caller with no live character.")

	local slotOk = BaseService.SlotRelic(remoteOnlyPlayer, 1, "qa_remote_relic")
	check("Relic slotting rejects callers without an owned profile", slotOk == false,
		"A caller without a loaded profile changed a Sanctum plinth.")

	local unslotOk = BaseService.UnslotRelic(remoteOnlyPlayer, 1)
	check("Relic unslotting rejects callers without an owned profile", unslotOk == false,
		"A caller without a loaded profile changed a Sanctum plinth.")

	local depositOk = InventoryService.DepositToVault(remoteOnlyPlayer, "qa_remote_relic")
	check("Vault deposit rejects callers without a loaded profile", depositOk == false,
		"A caller without a loaded profile changed the Sanctum Vault.")

	local withdrawOk = InventoryService.WithdrawFromVault(remoteOnlyPlayer, "qa_remote_relic")
	check("Vault withdrawal rejects callers without a loaded profile", withdrawOk == false,
		"A caller without a loaded profile changed the Sanctum Vault.")

	local showcaseOk = InventoryService.SetShowcaseRelic(remoteOnlyPlayer, "qa_remote_relic")
	check("Showcase changes reject callers without an owned profile", showcaseOk == false,
		"A caller without a loaded profile changed the Sanctum display.")

	local transactionRuns = 0
	local firstTxOk = TransactionService.Process(
		remoteOnlyPlayer,
		"qa-idempotency-reuse",
		"QA:FirstAction",
		function()
			transactionRuns += 1
			return true, "First action completed.", nil
		end
	)
	local collisionTxOk = TransactionService.Process(
		remoteOnlyPlayer,
		"qa-idempotency-reuse",
		"QA:DifferentAction",
		function()
			transactionRuns += 1
			return true, "Different action completed.", nil
		end
	)
	check("Idempotency keys cannot be reused across actions",
		firstTxOk == true and collisionTxOk == false and transactionRuns == 1,
		"The same idempotency key executed two different actions.")

	local decorationPurchaseOk = EconomyService.BuyShopItem(remoteOnlyPlayer, "decor_market_banner", "qa_decoration_purchase")
	check("Merchant rejects base decorations", decorationPurchaseOk == false,
		"A merchant purchase inserted an unplaced decoration into the profile.")

	local consumablePurchaseOk = EconomyService.BuyShopItem(remoteOnlyPlayer, "consumable_health_elixir", "qa_unimplemented_consumable")
	check("Merchant rejects unsupported consumables", consumablePurchaseOk == false,
		"An unsupported consumable was charged without a usable effect.")

	local toolPurchaseOk = EconomyService.BuyShopItem(remoteOnlyPlayer, "tool_smoke_capsule", "qa_smoke_purchase")
	check("Smoke Capsule purchase fails closed without a profile", toolPurchaseOk == false,
		"A tool purchase succeeded without an authoritative player profile.")

	local toolUseOk = HeistService.UseHeistTool(remoteOnlyPlayer)
	check("Heist gadget use rejects callers without an active session", toolUseOk == false,
		"A caller deployed a gadget without an active heist session.")

	local themeOk = BaseService.SetBaseTheme(remoteOnlyPlayer, "GothicFortress")
	check("Base theme changes reject callers without an owned profile", themeOk == false,
		"A caller without a loaded profile changed a Sanctum theme.")

	local unlockOk = BaseService.UnlockZone(remoteOnlyPlayer, "SunkenVault")
	check("Region purchases reject callers without an owned profile", unlockOk == false,
		"A caller without a loaded profile purchased a region.")

	local nanVector = Vector3.new(0 / 0, 0, 0)
	local infiniteVector = Vector3.new(math.huge, 0, 0)
	check("Placement rejects NaN coordinates", BaseService.ValidatePlacement(nanVector) == false,
		"A NaN coordinate passed placement validation.")
	check("Placement rejects infinite coordinates", BaseService.ValidatePlacement(infiniteVector) == false,
		"An infinite coordinate passed placement validation.")
	check("Placement accepts an ordinary in-bounds coordinate", BaseService.ValidatePlacement(Vector3.new(0, 0, 0)) == true,
		"A valid placement coordinate was rejected.")

	print(string.format(
		"[ServerAuthorityContractTest] COMPLETE — %d passed, %d failed.",
		report.passed,
		report.failed
	))
	return report
end

return ServerAuthorityContractTest
