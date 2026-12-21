--!strict
-- ReleaseGateTestRunner.luau
-- Focused Studio release checks. Run manually after the complete world is built.
-- This runner avoids legacy mock-player tests whose fixtures predate server proximity validation.

local RunService = game:GetService("RunService")
local ProfileService = require(script.Parent.Parent.services.ProfileService)
local WorldCoordinateContractTest = require(script.Parent.WorldCoordinateContractTest)
local ServerAuthorityContractTest = require(script.Parent.ServerAuthorityContractTest)

type TestReport = {
	passed: number,
	failed: number,
	results: { string },
}

local ReleaseGateTestRunner = {}

function ReleaseGateTestRunner.Run(): TestReport
	if not RunService:IsStudio() then
		return {
			passed = 0,
			failed = 1,
			results = { "[FAIL] Release-gate tests may only run in Roblox Studio." },
		}
	end
	if not ProfileService.IsMockMode() then
		return {
			passed = 0,
			failed = 1,
			results = { "[FAIL] Release-gate tests require the isolated in-memory Studio mock store." },
		}
	end

	print("==================================================")
	print("  RELIC RUSH — FOCUSED STUDIO RELEASE GATES")
	print("==================================================")

	local coordinateReport = WorldCoordinateContractTest.Run()
	local authorityReport = ServerAuthorityContractTest.Run()

	local report: TestReport = {
		passed = coordinateReport.passed + authorityReport.passed,
		failed = coordinateReport.failed + authorityReport.failed,
		results = {},
	}
	-- WorldCoordinateContractTest exposes failures (not a per-check results
	-- array); normalize its report here instead of indexing a nonexistent field.
	for _, failure in ipairs(coordinateReport.failures) do
		table.insert(report.results, "[FAIL] World coordinates: " .. failure)
	end
	if coordinateReport.failed == 0 then
		table.insert(report.results, string.format(
			"[PASS] World coordinate contract: %d checks passed.",
			coordinateReport.passed
		))
	end
	for _, result in ipairs(authorityReport.results) do
		table.insert(report.results, result)
	end

	print(string.format(
		"[ReleaseGateTestRunner] COMPLETE — %d passed, %d failed.",
		report.passed,
		report.failed
	))
	return report
end

return ReleaseGateTestRunner
