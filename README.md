# Relic Rush

<p align="center">
  <strong>A dark-fantasy Roblox game project built with Luau.</strong><br/>
  Mythical relics, ancient ruins, dangerous vaults, and a world designed around discovery and risk.
</p>

<p align="center">
  <a href="https://github.com/MRZ786/RelicRushAI"><img alt="Repository" src="https://img.shields.io/badge/project-Roblox%20%7C%20Luau-00A2FF?logo=roblox&logoColor=white"></a>
  <img alt="Status" src="https://img.shields.io/badge/status-release%20candidate%20%7C%20Studio%20validation%20pending-orange">
  <img alt="License" src="https://img.shields.io/badge/license-not%20yet%20specified-lightgrey">
</p>

Relic Rush is an independent Roblox game-development project. Its creative direction blends dark fantasy environments with a relic-hunting adventure: explore mysterious locations, uncover powerful artifacts, and build a world where discovery and danger go hand in hand.

**Current state: release candidate under verification.** The repository now has a reproducible Rojo place build, pinned Luau syntax compilation, and automated source/persistence/network safety checks. Roblox Studio runtime QA, two-client multiplayer verification, live DataStore testing in a dedicated test experience, and owner-account publishing checks are still required. It is not yet a verified production release.

## Visual direction

<p align="center">
  <img src="assets/evidence/scene_ashen_domain_avenue.png" alt="Ashen Domain environment concept" width="49%">
  <img src="assets/evidence/scene_celestial_rift_apex.png" alt="Celestial Rift environment concept" width="49%">
</p>
<p align="center">
  <img src="assets/evidence/relic_hollow_crown_render.png" alt="Hollow Crown relic render" width="49%">
  <img src="assets/evidence/obsidian_vault_door_render.png" alt="Obsidian Vault door render" width="49%">
</p>

These images are visual development assets and concept renders, not screenshots of a finished live game.

## Project structure

| Path | Purpose |
| --- | --- |
| `src/client/` | Client controllers and UI |
| `src/server/` | Server services, world builders, and test runner |
| `src/shared/` | Shared definitions, networking utilities, types, and audio configuration |
| `assets/models/` | Exported OBJ/MTL models |
| `assets/evidence/` | Environment concepts and rendered asset previews |
| `tools/` | Asset generation, world generation, and development utilities |
| `default.project.json` | Rojo DataModel mapping |

## Getting started

### Requirements

- Roblox Studio
- [Rojo](https://rojo.space/) and its Roblox Studio plugin
- Git

Some asset-generation utilities may additionally require Blender and Python packages. Check each tool's source and prerequisites before running it.

### Connect the project with Rojo

1. Clone this repository.
2. Open a terminal in the repository root.
3. Run:

   ```bash
   rojo serve default.project.json
   ```

4. Open Roblox Studio and connect using the Rojo plugin.

The game world is assembled by `src/server/world/WorldBuilder.luau` during server startup. The Rojo mapping includes the client, server, shared modules, lighting, and market spawn location.

## Release-candidate verification

The `release-readiness-hardening` branch has a CI pipeline that:
- runs source-level release guards for persistence, remote wiring, and gameplay input invariants;
- builds the pinned Luau 0.751 compiler and syntax-compiles all `.luau` files;
- builds a `.rbxlx` place using the pinned Rojo toolchain; and
- parses the built place and verifies critical server, client, shared, and test scripts are embedded.

These checks validate source and build integrity; they do not execute Roblox physics, UI rendering, DataStore operations, live multiplayer, or the Roblox publishing workflow. See `docs/STUDIO_TESTING.md` and `docs/RELEASE_CANDIDATE_CHECKLIST.md` before treating the experience as publish-ready.

## Contributing

There is no formal contribution process yet. If you want to discuss an idea or report a reproducible issue, open a GitHub Issue with clear steps, expected behavior, and relevant logs or screenshots. Please do not post credentials, private player data, or personal information.

## Security

Never commit API keys, access tokens, credentials, private keys, personal machine paths, local backups, or generated environment files. Keep local configuration in ignored files and use environment variables or a secrets manager for credentials. Report suspected vulnerabilities privately to the repository owner rather than publishing exploit details.

## License and asset rights

No open-source license has been declared. Unless a license is added, all rights remain with the project owner. Public visibility does not grant permission to reuse, modify, redistribute, or commercially exploit the code or assets.
