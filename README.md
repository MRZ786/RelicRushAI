# Relic Rush

<p align="center">
  <strong>A dark-fantasy Roblox game project built with Luau.</strong><br/>
  Mythical relics, ancient ruins, dangerous vaults, and a world designed around discovery and risk.
</p>

<p align="center">
  <a href="https://github.com/MRZ786/RelicRushAI"><img alt="Repository" src="https://img.shields.io/badge/project-Roblox%20%7C%20Luau-00A2FF?logo=roblox&logoColor=white"></a>
  <img alt="Status" src="https://img.shields.io/badge/status-internal%20release%20candidate-yellow">
  <img alt="License" src="https://img.shields.io/badge/license-not%20yet%20specified-lightgrey">
</p>

Relic Rush is an independent Roblox game-development project. Its creative direction blends dark fantasy environments with a relic-hunting adventure: explore mysterious locations, uncover powerful artifacts, and build a world where discovery and danger go hand in hand.

**Current status: internal Release Candidate.** The repository has an automated source-contract, Luau-compilation, and Rojo-build pipeline. A generated place artifact is available from successful GitHub Actions runs. This does not yet constitute a public release: real Roblox Studio runtime, published DataStore, multiplayer, device, and experience-settings acceptance must be completed before the experience is made public. See [PUBLISH_CHECKLIST.md](PUBLISH_CHECKLIST.md).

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

## Build and release validation

The GitHub Actions workflow validates remote contracts and server/client wiring, compiles every Luau source file, builds a `RelicRush.rbxlx` place with the pinned Rojo toolchain, and uploads that place as a workflow artifact. The workflow is a source/build gate; it does not launch Roblox Studio or prove live gameplay, multiplayer, DataStore, or device behavior.

Every build also passes a post-build XML/hierarchy check that confirms the required server, client, shared modules, and non-empty script payloads are present. Before public release, use the generated artifact in a private staging experience and complete [PUBLISH_CHECKLIST.md](PUBLISH_CHECKLIST.md), the [release-candidate checklist](docs/RELEASE_CANDIDATE_CHECKLIST.md), the [Studio testing guide](docs/STUDIO_TESTING.md), and the [focused Studio release-gate procedure](docs/STUDIO_RELEASE_GATE_PROCEDURE.md).

## Contributing

There is no formal contribution process yet. If you want to discuss an idea or report a reproducible issue, open a GitHub Issue with clear steps, expected behavior, and relevant logs or screenshots. Please do not post credentials, private player data, or personal information.

## Security

Never commit API keys, access tokens, credentials, private keys, personal machine paths, local backups, or generated environment files. Keep local configuration in ignored files and use environment variables or a secrets manager for credentials. Report suspected vulnerabilities privately to the repository owner rather than publishing exploit details.

## License and asset rights

No open-source license has been declared. Unless a license is added, all rights remain with the project owner. Public visibility does not grant permission to reuse, modify, redistribute, or commercially exploit the code or assets.
