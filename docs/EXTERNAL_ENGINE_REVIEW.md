# External Game-Technology Review

**Reviewed:** 2026-12-23  
**Target:** Relic Rush (Roblox Studio, Luau, Rojo)  
**Decision:** Use compatible ideas and Roblox-native APIs; do not bundle incompatible engine runtimes.

## Executive decision

The five linked repositories are primarily engine libraries or editor extensions, not drop-in Roblox asset packs. Relic Rush is a Roblox experience whose scripts are compiled and packaged by Rojo. It cannot load Godot GDExtensions, arbitrary C++ libraries, Rhino plugins, or standalone desktop editor runtimes as Roblox modules.

The review therefore separates useful engineering concepts from code that cannot run in this project. No third-party source files, binaries, or assets from the reviewed repositories have been copied into Relic Rush.

## Repository decisions

| Repository | What it provides | License observed in its repository | Relic Rush decision |
| --- | --- | --- | --- |
| [Effekseer](https://github.com/effekseer/Effekseer) | Particle-effect authoring tool plus application runtimes and integrations for several engines. | The core `LICENSE` is MIT; `LICENSE_TOOL` contains additional third-party notices and differing terms. | Do not bundle the desktop tool or its native runtimes. Use its effect-authoring approach as a visual reference and build effects with Roblox `ParticleEmitter`, `Beam`, `Trail`, `Attachment`, and lighting APIs. |
| [Jolt Physics](https://github.com/jrouwe/joltphysics) | C++17 rigid-body simulation, collision detection, constraints, vehicles, soft bodies, and character simulation. | MIT. | Do not attempt to embed the C++ engine into Luau. Use Roblox physics, constraints, raycasts, collision groups, and server-authoritative validation for equivalent gameplay needs. |
| [VoxelTools](https://github.com/arendvw/voxeltools) | Rhino/Grasshopper voxel geometry tools for converting and analyzing CAD geometry. | MIT. | It is not a Roblox asset pack or runtime dependency. Only consider externally exported, rights-cleared geometry if a specific world asset needs it; no plugin code is used. |
| [Recast Navigation](https://github.com/recastnavigation/recastnavigation) | C++ navigation-mesh generation and runtime pathfinding, including Detour and crowd modules. | zlib license. | The navigation-mesh/path/blocked-route design is relevant. Implemented sentry patrol routing with Roblox `PathfindingService`; no Recast source or native binary is included. |
| [Terrain3D](https://github.com/TokisanGames/Terrain3D) | A C++ GDExtension terrain editor/system for Godot 4, including sculpting, texture painting, regions, and foliage LOD. | MIT. | Cannot be installed in Roblox. Use Roblox Terrain, heightmaps, MeshParts, and streaming-aware foliage instead. |

## Implemented integration

### Recast-inspired sentry navigation using Roblox-native services

`src/server/services/SentryService.luau` now:

- Computes patrol routes through Roblox `PathfindingService` instead of moving directly toward each patrol target through intervening geometry.
- Uses a non-jumping agent profile sized for the sentry models.
- Follows generated path waypoints at the existing sentry movement speed.
- Recomputes paths when Roblox reports a blocked route and retries failed route generation with a delay.
- Moves the complete anchored sentry model with `Model:PivotTo`, rather than moving only its root part.
- Disconnects blocked-path listeners when sentries are respawned.

The static repository validator now checks that this integration remains wired. The publish checklist adds a Roblox Studio obstacle-navigation acceptance test.

## What remains intentionally unbundled

- Effekseer runtime/editor binaries and the editor's third-party dependencies.
- Jolt C++ engine sources and compiled binaries.
- Rhino/Grasshopper VoxelTools assemblies and plugin files.
- Recast C++ libraries and Detour binaries.
- Terrain3D's Godot GDExtension and Godot project assets.

Those libraries are not dependencies of the Roblox project and copying them into `src/` or `assets/` would not make their functionality available in game.

## Licensing and asset provenance

License labels above were read from each repository's license file on the review date. This change imports no third-party implementation code or art, so it does not redistribute those projects. Any future copied or adapted code, model, texture, audio, or other asset must be reviewed at the individual file/package level; repository-level license labels do not automatically cover separately licensed submodules, examples, or bundled media.

## Verification boundary

GitHub Actions can verify Luau syntax, source contracts, and the Rojo place build. It cannot prove that Roblox's navigation mesh finds the intended route in the live generated world. The added obstacle, full-model movement, and blocked-route checks must still be completed in Roblox Studio before treating the navigation improvement as runtime-accepted.
