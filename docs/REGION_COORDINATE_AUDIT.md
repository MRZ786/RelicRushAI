# RR-REC-001 — World Coordinate Contract Audit

**Status:** Static source audit complete; canonical-coordinate implementation integrated on the release-candidate branch. Roblox Studio coordinate-gate execution remains pending.  
**Target slice:** Forgotten Market → Forgotten Wilds → relic discovery/collection → return to Market.  
**Audit baseline:** `main` source as inspected; do not interpret this report as a runtime test.

## 1. Executive result

The game currently mixes three spatial conventions:
1. The large-world layout documented in `WORLD_ARCHITECTURE_AND_LAYOUT.md`.
2. Local prototype coordinates used by several region builders and exploration definitions.
3. Absolute arrival/return/dungeon coordinates used by `RegionService` and parts of the builders.

This creates regions whose arrival point, main geometry, NPC/cache/lore positions and relic-node positions do not describe one continuous playable area.

The release-candidate integration aligns the Forgotten Wilds forest, lore/cache interactions, relic nodes, and arrival/return route to the documented Region 2 anchor while preserving the distant crypt. It adds a 40-stud Emerald Highway segment and canonical coordinate configuration. The focused Studio test runner checks this and the other regional POI contracts; the test has not yet been executed in Roblox Studio.

## 2. Canonical coordinate contract — first slice

All positions below are absolute Roblox world-space coordinates. Region geometry and gameplay interactions must use the same coordinate source.

| Element | Canonical position / extent | Source of truth |
|---|---|---|
| Forgotten Market spawn | `(0, 12, 52)` | Existing spawn and world layout |
| Forgotten Wilds documented region center | `(-5000, 10, 0)` | `WORLD_ARCHITECTURE_AND_LAYOUT.md`, Region 2 |
| Forgotten Wilds arrival | `(-3000, 12, 0)` | Existing RegionService destination and layout arrival |
| Wilds threshold / return portal | `(-2985, 18.5, 0)` | Existing `WhisperingWildsBuilder` |
| Wilds floor center | `(-5000, 9, 0)`, size `(190, 2, 210)` | Builder-local floor geometry translated to region center |
| Emerald Highway | From `X=-2985` to `X=-4905`, centered at `(-3945, 9.5, 0)`, size `(1920, 1, 40)` | Connect arrival gate to western edge of forest floor |
| Sunken Crypt origin | `(-6200, 10, -500)` | Existing builder and architecture dungeon entrance |

The forest floor occupies X `[-5095, -4905]` and Z `[-105, 105]`. The highway terminates at the forest-floor edge and begins at the existing threshold. The crypt remains a separate point of interest inside the Forgotten Wilds region and must not be moved with the forest-center correction.

## 3. Verified source mismatches

### 3.1 Forgotten Wilds — release-blocking for the first slice

| Concern | Existing source value | Evidence | Required correction |
|---|---|---|---|
| Main forest center | `(-280, 1, -150)` | `WhisperingWildsBuilder.luau:53` | Use canonical center `(-5000, 10, 0)`. |
| Travel arrival | `(-3000, 12, 0)` | `RegionService.luau:21,24` | Preserve; it matches the documented arrival. |
| Threshold / return portal | X `-2985`, Y `18.5`, Z `0` | `WhisperingWildsBuilder.luau:72-88` | Preserve; connect it to the forest with a highway. |
| Starter relic nodes | X values `-230` to `-310`, Z values `-180` to `-260` | `ZoneLootTables.luau:58-65` | Rebase from the old forest center to the canonical center, preserving each node's local offset. |
| Wilds lore stele | `(-280, 5, -130)` | `ExplorationService.luau:55-60` | Rebase relative to the Wilds center and align with `WildsLoreMonolith`. |
| Wilds offering cache | `(-272, 4, -224)` | `ExplorationService.luau:78-84` | Rebase relative to the Wilds center and align with `DruidicOfferingUrn`. |
| Crypt | `(-6200, 10, -500)` | `WhisperingWildsBuilder.luau:375-380` | Preserve; this is already in the documented region. |
| Road connection | No connecting 40-stud highway between threshold and forest floor in the builder | Builder geometry audit | Add a single anchored highway surface from the threshold to the forest floor. |

The old builder center is `(-280, 1, -150)`; the canonical center is `(-5000, 10, 0)`. The migration delta for geometry-relative data is therefore `(-4720, +9, +150)`. Keep absolute portal and crypt coordinates unchanged.

### 3.2 Other regions — confirmed follow-up work, not part of this first code change

| Region | Travel arrival / return marker | Main builder or loot coordinates | Finding |
|---|---|---|---|
| Ashen Domain / Empire District | Arrival `(0, 12, -3000)`; return pad `(0, 12.3, -2985)` | Main district center `(0, 1, -220)`; separate arena at Z `-4500`; catacombs at `(-1200, 10, -5200)`; loot nodes around Z `-180` to `-315` | Main district and loot are still in local prototype coordinates while the travel/side-dungeon points are global. |
| Sunken Vault / Obsidian Outpost | Arrival `(0, 14, 3000)`; return pad `(0, 14.3, 2985)` | Citadel origin `(500, 50, 500)`; loot nodes around X `440` to `530`, Z `420` to `540` | Main fortress and loot are not at the documented Region 4 center near `(0, 10, 5000)`. |
| Celestial Rift / Hollow Realm | Arrival `(3200, 252, 0)`, matching arrival island at `(3200, 250, 0)` | Mid-island center `(3200, 250, -200)`; relic nodes around X `245` to `310`, Y `105` to `118` | Arrival island is aligned, but zone loot definitions are not aligned with the floating-island geometry. |

Evidence:
- `RegionService.luau:18-27` defines the travel destinations.
- `EmpireDistrictBuilder.luau:53` defines the main district center; lines 452-508 define a distant arena and catacombs.
- `OutpostHeistBuilder.luau:165-181` defines the return pad and citadel origin.
- `HollowRealmBuilder.luau:50-70` defines the main center and arrival island.
- `ZoneLootTables.luau:89-158` contains the other regions' absolute gateway and node coordinates.
- `ExplorationService.luau:110-168` creates nodes directly at their configured absolute positions; it does not transform them according to the zone folder.

These are not to be “fixed” by blindly shifting whole builder folders: some builders intentionally include already-global gateways, dungeons, arenas, return portals and bridges. Each region requires a point-of-interest map and explicit migration rules.

## 4. Cross-system observations

1. `WorldBuilder.luau:268-355` connects the market gateway prompts and regional return prompts to `RegionService.TravelToRegion`.
2. `RegionService.luau:94-126` teleports the character to a hard-coded spawn position and marks the destination region unlocked; it does not locate the player relative to region geometry.
3. `ExplorationService.luau:110-168` creates relic nodes at the absolute positions in `ZoneLootTables`; folder placement does not transform these coordinates.
4. `ExplorationService.luau:45-92` separately hard-codes lore/cache positions, so correcting only the loot table would leave important interactions behind.
5. `ZoneLootTables` also contains `gatewayPosition` and `returnPortalPosition` fields. The code audit did not find a confirmed consumer for those fields; they should not be mistaken for the actual connected portal parts until usage is revalidated.

## 5. Corrective implementation plan

### First-slice implementation
- Introduce a shared `WorldCoordinates` module for the first-slice travel and Wilds anchors.
- Make `RegionService` read its spawn map from the shared module rather than duplicate literals.
- Move the Wilds builder's forest center to the documented region center while preserving the threshold and crypt.
- Add the Emerald Highway surface between the entry threshold and the forest floor.
- Express Wilds loot nodes, lore stele and offering cache as offsets from the same canonical forest center.
- Add an on-demand Studio coordinate-contract test module which checks the built floor, highway, portal, crypt, lore/cache objects and generated relic nodes.

### Follow-up region implementation
- Extend the shared coordinate contract only after each region's builder origins, absolute POIs, travel spawns, return portals, loot nodes and documented bounds have been reconciled.
- Keep special global points (arena, dungeon, bridge, return gate) explicit; never translate an entire region folder without classifying these exceptions.
- Run the coordinate test in Studio after world build and after exploration-node generation.

## 6. Acceptance gates for RR-REC-001

| Gate | Expected result | Current status |
|---|---|---|
| Wilds arrival aligns with threshold | Spawn at `(-3000, 12, 0)`, next to the entrance portal | Static source aligned; runtime not tested |
| Forest is in documented Wilds region | Floor center at `(-5000, 9, 0)` | Implementation pending |
| Highway connects arrival to forest | Continuous 40-stud surface from X `-2985` to `-4905` | Implementation pending |
| Wilds relic nodes are on the forest floor | Every starter node falls within the Wilds bounds and on accessible terrain | Implementation pending |
| Lore and offering interactions align | Stele/cache positions match their builder objects | Implementation pending |
| Crypt remains in-region | Crypt stays at `(-6200, 10, -500)` | Static source aligned; runtime not tested |
| Studio contract test passes | No missing objects or out-of-contract coordinates | Test implementation pending; Studio runtime required |

## 7. Verification limits

This is a static repository audit. It has not run Rojo, Roblox Studio, a live server, DataStore operations or a two-client session. Do not mark the region or first slice runtime-tested until those checks have produced evidence.
