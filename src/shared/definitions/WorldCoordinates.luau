--!strict
-- WorldCoordinates.luau
-- Canonical world-space anchors shared by builders and gameplay services.
-- Keep special points of interest explicit; never translate an entire region folder
-- because some regions contain distant gateways, arenas, bridges, or dungeons.

local RegionSpawns: { [string]: Vector3 } = {
		ForgottenMarket = Vector3.new(0, 12, 52),
		EmpireDistrict = Vector3.new(0, 12, -3000),
		WhisperingWilds = Vector3.new(-3000, 12, 0),
		ObsidianVaults = Vector3.new(0, 14, 3000),
		HollowRealm = Vector3.new(3200, 252, 0),
		ForgottenWilds = Vector3.new(-3000, 12, 0),
		SunkenVault = Vector3.new(0, 14, 3000),
		AshenDomain = Vector3.new(0, 12, -3000),
		CelestialRift = Vector3.new(3200, 252, 0),
}

local WorldCoordinates = {
	RegionSpawns = RegionSpawns,

	ForgottenWilds = {
		Center = Vector3.new(-5000, 10, 0),
		Entrance = Vector3.new(-3000, 12, 0),
		ReturnPortal = Vector3.new(-2985, 18.5, 0),
		HighwayCenter = Vector3.new(-3945, 9.5, 0),
		HighwaySize = Vector3.new(1920, 1, 40),
		LoreStele = Vector3.new(-5000, 14.5, 20),
		OfferingUrn = Vector3.new(-4992, 12.8, -74),
		RelicNodes = {
			Vector3.new(-4950, 10.5, -30),
			Vector3.new(-4980, 10.5, -50),
			Vector3.new(-5010, 10.5, -90),
			Vector3.new(-4965, 10.5, -80),
			Vector3.new(-5030, 10.5, -40),
		},
	},
}

return WorldCoordinates
