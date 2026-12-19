# Relic Rush — Engineering Recovery & Delivery Control Plan

**Status:** Active recovery baseline  
**Branch:** `recovery/engineering-control-plan`  
**Purpose:** Convert the existing Relic Rush source project into a reproducible, tested, playable Roblox experience.  
**Control principle:** Preserve existing work; make small, reviewable, evidence-backed changes; do not claim runtime verification without Roblox runtime evidence.

## 1. Executive decision

Relic Rush will be delivered through a verified vertical-slice-first strategy. No expansion of secondary regions or non-essential features is allowed until the first complete gameplay loop passes the acceptance gates below.

The first target slice is Forgotten Market + Forgotten Wilds:
1. Player joins and receives a valid profile.
2. Starter selection works.
3. Player reaches the Wilds through the region/portal system.
4. Relic nodes spawn at the intended locations and can be discovered/collected.
5. Inventory and currency update on the server.
6. Player returns to the Market and interacts with their base.
7. Progress persists across leave/rejoin.
8. A quest or encounter can be completed and rewarded.
9. A second player cannot duplicate, steal, or corrupt the first player's progression through ordinary race conditions.

## 2. SWOT remediation register

### Strengths — preserve and leverage

| Finding | Required action | Completion evidence |
|---|---|---|
| S1: Distinct dark-fantasy identity | Freeze the core fantasy, relic-hunting, base-building and heist pillars for the first release slice. | Approved product brief and in-game slice. |
| S2: Modular service architecture | Preserve service boundaries; refactor only where a concrete defect or testability issue exists. | Dependency map, successful build and runtime logs. |
| S3: Existing models and visual assets | Inventory assets, map each to an in-game use, validate scale/collision/materials and remove duplicates only after review. | Asset manifest and Studio evidence. |
| S4: Existing gameplay systems | Integrate the minimum end-to-end loop before adding new systems. | Vertical-slice acceptance report. |
| S5: Existing QA runner | Isolate test execution from normal server startup; make results observable and repeatable. | Test report with pass/fail/skip and captured errors. |
| S6: Existing tool ecosystem | Use one accountable implementation owner per task and bounded specialist reviews. | Task ownership and handoff records. |

### Weaknesses — corrective engineering work

| ID | Finding | Required remediation | Acceptance gate |
|---|---|---|---|
| W1 | Scope exceeds verified delivery capacity | Freeze scope to the first vertical slice; defer secondary regions/features until slice passes. | Every in-scope user journey passes in Studio. |
| W2 | World, travel and loot coordinates drift | Establish one shared region-coordinate definition; migrate builders, portals, region service and loot tables to it. Add automated bounds/consistency checks. | All travel destinations land inside their intended playable region; all node spawns lie within their region bounds. |
| W3 | Profile persistence risks data loss | Implement atomic profile updates, real cross-server session locking, safe load-failure handling, retry/backoff, save-failure retention and production-safe DataStore mode. Never replace an existing profile with defaults after a failed read. | Multi-client Studio tests, simulated failures and live-like DataStore tests pass without data loss or duplicate sessions. |
| W4 | QA runner is not a reliable release gate | Remove unconditional test execution from production startup; add explicit Studio/test-mode entry point; propagate failures and emit structured reports. | Test failures produce a non-zero/failed gate and are visible in logs/artifacts. |
| W5 | Tooling setup consumed implementation time | Freeze the tool stack; no new tool/MCP setup unless it removes a measured blocker. Prioritise code, build and runtime evidence. | Weekly work log shows shipped/tested game changes, not setup-only progress. |
| W6 | Command Centre is mostly local UI state | Treat it as a planning UI until it is backed by real GitHub/build/test data. Do not present local records as remote operations. | Every displayed integration status links to a real successful API response or is labelled local/mock. |
| W7 | Disconnected agent contexts | Use task briefs with exact files, constraints, acceptance tests, branch, owner and handoff summary. One writer per file set. | No untracked parallel edits; every task has reviewable diff and evidence. |
| W8 | Round 4 scope and acceptance unclear | Derive scope from existing master roadmap and execution ledger; document explicit acceptance criteria before coding. | Each Round 4 task has definition of done and test method. |
| W9 | Large modules raise change risk | Split modules only when needed to isolate a responsibility or enable tests; preserve public APIs and behaviour. | Refactor has parity tests and no unrelated behaviour changes. |
| W10 | Weak remote engineering safety net | Use feature branches, PRs, automated validation and protected release path where permissions allow. Preserve main and release refs. | PR checks pass; no unreviewed direct release changes. |

### Opportunities — execution plan

| ID | Opportunity | Delivery action | Success measure |
|---|---|---|---|
| O1 | Complete vertical slice | Deliver the Forgotten Market/Wilds loop described in Section 1. | A new player can complete the loop without developer intervention. |
| O2 | Canonical world configuration | Introduce typed region definitions for bounds, spawn, portal and points of interest. | No duplicated hard-coded region destinations. |
| O3 | Persistence hardening | Make profile lifecycle and transaction operations safe under retries, disconnects and concurrent sessions. | No data loss/duplication in failure-injection tests. |
| O4 | Real QA pipeline | Build, static checks, unit/service tests, Studio smoke tests and report artifacts. | Repeatable green pipeline on every PR. |
| O5 | Specialised AI workflow | Assign one implementation owner; use other agents for bounded review, research or asset tasks. | Less duplicate work and clear handoffs. |
| O6 | Evidence-driven Command Centre | Integrate real repository, CI and test data when supported; clearly label local-only data. | No false green or invented integration states. |
| O7 | Release scope discipline | Maintain launch-critical, post-launch and deferred feature lists. | No new launch feature without an explicit dependency/benefit case. |
| O8 | Early player validation | Run small structured playtests after vertical-slice stability. | Measured task completion, retention signals and actionable feedback. |

### Threats — risk controls

| ID | Threat | Preventive control | Detection/response |
|---|---|---|---|
| T1 | Player-data loss | Safe profile lifecycle, session locks, versioned migrations, backups and no default overwrite after failed load. | Failure-injection tests, telemetry and rollback/recovery procedure. |
| T2 | Economy exploits | Server-authoritative transactions, validation, idempotency, rate limits and audit logs. | Adversarial multiplayer tests and transaction anomaly logs. |
| T3 | World performance | StreamingEnabled strategy, instance budgets, LOD/asset discipline and server profiling. | 20-player target tests; memory, frame-time and server-heartbeat budgets. |
| T4 | AI quota exhaustion | Small task batches, prioritised work, saved handoffs and no redundant parallel agents. | Track quota and blocked tasks; continue with local deterministic tools. |
| T5 | Agent conflicts | Single writer per file set, isolated branches/worktrees and PR review. | Detect overlapping diffs; stop conflicting work before integration. |
| T6 | Repository/release mistakes | Keep main and public-release untouched by experiments; feature branches and review gates. | Verify branch head and diff before merge/release. |
| T7 | Scope creep | Feature freeze and change-control record. | Reject or defer non-critical work until slice gate passes. |
| T8 | Unverified generated code | Static checks, code review and runtime tests; never infer correctness from generated output. | Test evidence required for every acceptance claim. |
| T9 | Roblox platform dependency | Use supported APIs and isolate platform services behind modules. | Monitor deprecations and run platform smoke tests. |
| T10 | No player validation | Schedule structured playtests after stable slice. | Record usability defects and prioritise by severity. |

## 3. Mandatory engineering gates

A feature may not be marked complete merely because code exists.

Use these statuses consistently:
- **PLANNED** — defined but not implemented.
- **IMPLEMENTED** — code changes exist.
- **STATIC-TESTED** — static analysis/build checks pass.
- **RUNTIME-TESTED** — tested in Roblox Studio or a live-like server.
- **VERIFIED** — acceptance criteria and evidence reviewed.
- **BLOCKED** — dependency or access prevents progress.
- **NOT TESTED** — no valid test evidence exists.

Release gate:
1. Rojo build succeeds from the intended branch and workspace.
2. No unresolved critical startup errors.
3. Vertical-slice tests pass in Studio.
4. Two-client multiplayer smoke test passes.
5. Profile load/save/rejoin tests pass, including simulated failures.
6. Region travel and loot spawn coordinates are validated.
7. Economy and inventory transactions are server-authoritative and idempotent.
8. Performance is measured with representative content and player count.
9. No known critical/high-severity defects remain open.
10. Release candidate is backed up and reviewed before publishing.

## 4. Execution sequence

### Phase A — Repository and environment truth
- Record actual branch heads and working-tree state.
- Confirm the intended Rojo project file and every referenced asset exists.
- Build from the worker branch only; never overwrite main or release assets.
- Confirm Roblox Studio is connected to the intended Rojo server and source path.
- Preserve existing Antigravity task/session state.

### Phase B — Architecture consistency
- Audit region definitions, travel destinations, world builder origins and loot-node coordinates.
- Produce one coordinate map and automated consistency test.
- Fix the first vertical slice regions before touching other regions.

### Phase C — Data safety
- Review profile lifecycle, transaction flow and all currency/inventory mutation paths.
- Implement safe session locking and atomic update semantics.
- Add failure-injection tests and migration coverage.

### Phase D — Vertical slice integration
- Integrate join, starter selection, travel, exploration, relic collection, inventory, base, quest/reward and persistence.
- Test each step in Studio and with two clients.
- Capture output and screenshots/video as evidence.

### Phase E — Reliability and content expansion
- Resolve critical defects.
- Profile memory, frame time and server heartbeat.
- Expand remaining regions and systems in dependency order.
- Add player feedback and balance iteration.

### Phase F — Release
- Create a release candidate from a reviewed commit.
- Run full QA gates.
- Verify data safety, permissions, monetisation disclosures and platform compliance.
- Publish only after the release checklist passes.

## 5. Non-negotiable operating rules

1. Do not overwrite, force-push, delete or reset main/public-release or user assets.
2. Do not merge or publish without an explicit release approval.
3. Do not change the preserved Antigravity task/session.
4. Do not start Rojo against an unverified project file or missing asset.
5. Do not copy assets between worktrees unless source existence, hashes and intended ownership are verified.
6. Do not claim an app is integrated merely because its browser tab is open.
7. Do not claim tests pass without test output.
8. Do not expand scope while a critical data-loss, startup or coordinate defect remains.
9. One accountable writer per task/file set; all changes must be reviewable.
10. Prefer the smallest safe change that moves a release gate forward.

## 6. First active work package

**RR-REC-001 — Coordinate and vertical-slice integrity audit**

Deliverables:
- Canonical map of Forgotten Market and Forgotten Wilds.
- Table of builder origins, travel targets, portals, loot nodes and region bounds.
- List of mismatches with file/line evidence.
- Proposed canonical coordinate definitions.
- Automated consistency test design.
- No production code changes until the coordinate contract is documented.

**Definition of done:** Every player-facing travel and loot location in the first slice is accounted for, has a clear intended region, and can be validated against one canonical coordinate source.

## 7. Current limitations and evidence policy

The connected GitHub integration can inspect and modify repository files and branches. It cannot run Roblox Studio, inspect the user's live local processes, or provide runtime evidence from the user's machine. Those actions require the local Roblox Studio/Rojo environment or a supported remote execution setup.

Until runtime evidence is available, implementation work must be labelled honestly as static-tested or not tested. No feature is release-ready solely because a repository commit exists.
