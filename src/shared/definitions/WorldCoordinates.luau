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

	-- Client region badge/ambience bounds derived from the relocated world layout.
	RegionDetection = {
		Hollow = { minX = 2500, minY = 200 },
		Sunken = { minZ = 2500, minX = -1500, maxX = 1500 },
		Ashen = { maxZ = -2500, minX = -1800, maxX = 1500 },
		Wilds = { maxX = -2500 },
	},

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

	SunkenVault = {
		Center = Vector3.new(0, 10, 5000),
		Entrance = Vector3.new(0, 14, 3000),
		ReturnPortal = Vector3.new(0, 14.3, 2985),
		CausewayCenter = Vector3.new(0, 12.9, 3935.5),
		CausewaySize = Vector3.new(36, 1, 1901),
		CausewayAngle = math.atan2(2.4, 1901),
		HeistSpawn = Vector3.new(0, 12, 4945),
		VaultPedestal = Vector3.new(0, 12, 5052),
		ExtractionPoints = {
			exit_alpha = Vector3.new(0, 12, 4925),
			exit_beta = Vector3.new(65, 12, 5020),
			exit_gamma = Vector3.new(-65, 12, 5020),
		},
		RelicNodes = {
			Vector3.new(-65, 12.5, 4940),
			Vector3.new(65, 12.5, 4940),
			Vector3.new(-65, 12.5, 5060),
			Vector3.new(65, 12.5, 5060),
			Vector3.new(0, 12.5, 5000),
		},
		Sentries = {
			Courtyard = {
				initialPos = Vector3.new(0, 12, 4940),
				waypoints = {
					Vector3.new(0, 12, 4935),
					Vector3.new(18, 12, 4952),
					Vector3.new(-18, 12, 4952),
				},
			},
			Corridor = {
				initialPos = Vector3.new(0, 12, 4980),
				waypoints = {
					Vector3.new(0, 12, 4975),
					Vector3.new(0, 12, 5015),
				},
			},
			Vault = {
				initialPos = Vector3.new(-12, 12, 5035),
				waypoints = {
					Vector3.new(-12, 12, 5035),
					Vector3.new(12, 12, 5035),
				},
			},
		},
	},

	AshenDomain = {
		Center = Vector3.new(0, 10, -5000),
		Entrance = Vector3.new(0, 12, -3000),
		ReturnPortal = Vector3.new(0, 12.3, -2985),
		HighwayCenter = Vector3.new(0, 10.8, -3940),
		HighwaySize = Vector3.new(28, 1, 1910),
		HighwayAngle = -math.atan2(2.6, 1910),
		LoreStele = Vector3.new(0, 16.6, -4986),
		TributeCache = Vector3.new(61, 12.8, -5000),
		RelicNodes = {
			Vector3.new(-8, 10.8, -4925),
			Vector3.new(8, 10.8, -4955),
			Vector3.new(-8, 10.8, -5045),
			Vector3.new(8, 10.8, -5075),
			Vector3.new(0, 10.8, -4910),
		},
		EmpireSentry = {
			initialPos = Vector3.new(0, 12, -4965),
			waypoints = {
				Vector3.new(0, 12, -4965),
				Vector3.new(16, 12, -4980),
				Vector3.new(0, 12, -4995),
				Vector3.new(-16, 12, -4980),
			},
		},
	},

	HollowRealm = {
		Arrival = Vector3.new(3200, 250, 0),
		ReturnPortal = Vector3.new(3200, 258, 10),
		MidIslandCenter = Vector3.new(3200, 250, -200),
		MidIslandCache = Vector3.new(3200, 257.5, -200),
		ApexIslandCenter = Vector3.new(3200, 265, -270),
		LoreStele = Vector3.new(3200, 269, -256),
		RelicNodes = {
			Vector3.new(3200, 253.5, -7),
			Vector3.new(3191, 256.5, -208),
			Vector3.new(3209, 256.5, -192),
			Vector3.new(3187, 269.5, -270),
			Vector3.new(3213, 269.5, -270),
		},
	},
}

return WorldCoordinates
