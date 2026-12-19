#!/usr/bin/env python3
"""Fast source-level release guards for Relic Rush.

This does not replace Roblox Studio playtests or publish validation. It catches
repository structure and safety regressions before a build reaches Studio.
"""
from __future__ import annotations

import json
import re
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
failures: list[str] = []
checks = 0


def check(name: str, condition: bool, detail: str) -> None:
    global checks
    checks += 1
    if condition:
        print(f"[PASS] {name}")
    else:
        failures.append(f"{name}: {detail}")
        print(f"[FAIL] {name}: {detail}")


def read(path: str) -> str:
    file_path = ROOT / path
    if not file_path.is_file():
        failures.append(f"Missing required file: {path}")
        print(f"[FAIL] Required file exists: {path}")
        return ""
    return file_path.read_text(encoding="utf-8")


project_text = read("default.project.json")
try:
    project = json.loads(project_text)
    check("Rojo project JSON parses", True, "")
except json.JSONDecodeError as exc:
    project = {}
    check("Rojo project JSON parses", False, str(exc))

required_paths = [
    "src/client/init.client.luau",
    "src/client/controllers/HUDController.luau",
    "src/client/controllers/NavigationController.luau",
    "src/server/init.server.luau",
    "src/server/services/ProfileService.luau",
    "src/server/services/TransactionService.luau",
    "src/server/services/InventoryService.luau",
    "src/server/services/BaseService.luau",
    "src/server/services/HeistService.luau",
    "src/server/services/DungeonCombatService.luau",
    "src/server/world/WorldBuilder.luau",
    "src/server/tests/VerticalSliceTestRunner.luau",
    "src/shared/network/NetworkUtil.luau",
    "src/shared/network/RemoteRegistry.luau",
    "src/shared/definitions/RelicDefinitions.luau",
    "src/shared/definitions/EconomyConfig.luau",
]
for path in required_paths:
    checks += 1
    if (ROOT / path).is_file():
        print(f"[PASS] Required module exists: {path}")
    else:
        failures.append(f"Missing required module: {path}")
        print(f"[FAIL] Required module exists: {path}")

tree = project.get("tree", {}) if isinstance(project, dict) else {}
for key, expected in (
    ("ReplicatedStorage", "src/shared"),
    ("ServerScriptService", "src/server"),
    ("StarterPlayer", "src/client"),
):
    # The project uses a nested DataModel mapping; search its serialized text
    # as well as parsed JSON to avoid depending on optional Rojo schema details.
    check(
        f"Rojo mapping contains {expected}",
        expected in project_text,
        f"{key} is not mapped to {expected}",
    )

profile = read("src/server/services/ProfileService.luau")
server = read("src/server/init.server.luau")
tests = read("src/server/tests/VerticalSliceTestRunner.luau")
gitignore = read(".gitignore")
rokit = read("rokit.toml")

check(
    "Rojo build version is pinned",
    'rojo = "rojo-rbx/rojo@7.8.0"' in rokit,
    "The Rojo CLI version must be pinned for reproducible builds.",
)
check(
    "CI compiles all Luau source with pinned compiler",
    "luau-lang/luau" in read(".github/workflows/release-readiness.yml")
    and 'ref: "0.751"' in read(".github/workflows/release-readiness.yml")
    and "Luau.Compile.CLI" in read(".github/workflows/release-readiness.yml")
    and "luau-compile" in read(".github/workflows/release-readiness.yml"),
    "The release pipeline must syntax-compile every Luau source file with a pinned compiler.",
)


check(
    "Profile saves use atomic UpdateAsync",
    "store:UpdateAsync" in profile and "SetAsync" not in profile,
    "Profile persistence must use guarded atomic updates, not blind overwrites.",
)
check(
    "Profile envelopes carry session leases",
    "PROFILE_ENVELOPE_FORMAT" in profile
    and "SESSION_LOCK_TTL" in profile
    and "expiresAt" in profile
    and "sessionToken" in profile,
    "Session lock/lease metadata is incomplete.",
)
check(
    "Profile lock ownership is verified before save",
    "raw.session.token ~= sessionToken" in profile,
    "A server must never overwrite a profile after losing its session lock.",
)
check(
    "Duplicate concurrent profile loads are serialized",
    "loadingProfiles" in profile and "while loadingProfiles[userId] do" in profile,
    "The same user must not race two profile acquisitions during startup.",
)
check(
    "Legacy profile sub-tables are normalized",
    'if type(raw.baseData) ~= "table" then raw.baseData = {} end' in profile
    and 'if type(raw.currencies) ~= "table" then raw.currencies = {} end' in profile,
    "A partial legacy record must be repaired before fields are accessed.",
)
check(
    "Base placement Vector3 values are DataStore-safe",
    "serializeProfile" in profile
    and "Vector3.new(x, y, z)" in profile
    and "serializedObject.position" in profile,
    "Runtime Vector3 placement positions must be encoded as numeric x/y/z records.",
)
check(
    "Studio mock storage is isolated",
    "RunService:IsStudio()" in profile
    and "In-memory profile storage is forbidden outside Roblox Studio." in profile,
    "The in-memory store must never be used in a published server.",
)
check(
    "Studio live DataStore testing requires explicit opt-in",
    'game:GetAttribute("RelicRushEnableStudioDataStore") == true' in profile,
    "Studio should default to mocks and require an explicit attribute for real DataStore tests.",
)
check(
    "Synthetic QA is skipped when Studio live DataStore mode is enabled",
    "ProfileService.IsMockMode()" in server
    and "synthetic mutating QA was skipped" in server,
    "Synthetic test users must never be run against real player DataStore records.",
)
check(
    "Production startup fails when persistence is unavailable",
    "Production startup blocked: persistent player-data storage is not available." in profile,
    "Do not start a production server with temporary player-data storage.",
)
check(
    "Server readiness defaults to false",
    'game:SetAttribute("RelicRushServerReady", false)' in server,
    "Readiness must remain false until required subsystems initialize.",
)
check(
    "Server publishes a profile snapshot after successful load",
    "notifyProfileLoaded(player, profile)" in profile
    and "RemoteRegistry.Events.ProfileUpdated" in profile,
    "The client must be notified when a real player profile finishes loading.",
)
client = read("src/client/init.client.luau")
hud = read("src/client/controllers/HUDController.luau")
for event_name, display_check in (
    ("BaseRaidAlert", 'ShowToast('),
    ("CombatDamageDealt", "ShowCombatDamage"),
    ("PvPZoneStateChanged", "SetPvPState"),
):
    event_pattern = rf"local (\w+) = NetworkUtil\.GetEvent\(RemoteRegistry\.Events\.{event_name}\)\s*\n\s*\1\.OnClientEvent:Connect"
    has_listener = re.search(event_pattern, client) is not None
    check(
        f"Client handles {event_name}",
        has_listener and display_check in (client + hud),
        f"The {event_name} event needs a client listener and visible UI handling.",
    )
check(
    "Client retries the initial profile fetch and remote acquisition",
    "maxAttempts = 15" in read("src/client/init.client.luau")
    and "getProfileFn: RemoteFunction? = nil" in read("src/client/init.client.luau")
    and "RemoteFunction):InvokeServer()" in read("src/client/init.client.luau"),
    "A transient missing remote or nil profile response must not permanently leave the HUD uninitialized.",
)
check(
    "Critical startup errors block the server",
    "if criticalFailure then" in server
    and 'game:SetAttribute("RelicRushServerReady", true)' in server,
    "Critical subsystem failures must prevent readiness.",
)
check(
    "Synthetic QA is restricted to isolated Studio mock mode",
    "if RunService:IsStudio() and ProfileService and ProfileService.IsMockMode() then" in server
    and "VerticalSliceTestRunner" in server,
    "The mutating synthetic-player QA suite must not run in public servers.",
)
check(
    "QA suite includes serialization round-trip invariant",
    "Check 101: DataStore Profile Serialization Round-Trip (Vector3 Base Placement)" in tests,
    "The expected profile serialization round-trip check is missing.",
)
check(
    "QA suite validates every registered remote",
    "Check 1b: Every Registered Remote Has the Correct Class" in tests,
    "The complete RemoteRegistry integration check is missing.",
)
test_user_ids = re.findall(r"UserId\s*=\s*(\d+)", tests)
check(
    "Synthetic QA players use unique UserIds",
    len(test_user_ids) == len(set(test_user_ids)),
    "Two synthetic QA players share a UserId and may overwrite each other's mock profiles.",
)

check(
    "Sensitive local configuration is ignored",
    ".env" in gitignore and "*.pem" in gitignore and "credentials.*" in gitignore,
    "Credential and environment files are not comprehensively ignored.",
)

registry = read("src/shared/network/RemoteRegistry.luau")
registry_functions = registry.split("Functions = {", 1)[1].split("},", 1)[0]
registry_events = registry.split("Events = {", 1)[1].split("},", 1)[0]
declared_functions = set(re.findall(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=", registry_functions, re.M))
declared_events = set(re.findall(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=", registry_events, re.M))
client_source_text = "\\n".join(
    path.read_text(encoding="utf-8")
    for path in (ROOT / "src" / "client").rglob("*.luau")
)
client_event_references = set(
    re.findall(r"NetworkUtil\\.GetEvent\\(RemoteRegistry\\.Events\\.([A-Za-z_][A-Za-z0-9_]*)\\)", client_source_text)
)
missing_client_events = sorted(declared_events - client_event_references)
check(
    "Every registered RemoteEvent is consumed by a client",
    not missing_client_events,
    "Missing client event references: " + ", ".join(missing_client_events),
)
remote_references: set[tuple[str, str]] = set()
for source_path in (ROOT / "src").rglob("*.luau"):
    source_text = source_path.read_text(encoding="utf-8")
    remote_references.update(re.findall(r"RemoteRegistry\.(Functions|Events)\.([A-Za-z_][A-Za-z0-9_]*)", source_text))
missing_references = sorted(
    f"{namespace}.{name}"
    for namespace, name in remote_references
    if (name not in (declared_functions if namespace == "Functions" else declared_events))
)

server_function_wirings: set[str] = set()
for source_path in (ROOT / "src" / "server").rglob("*.luau"):
    source_text = source_path.read_text(encoding="utf-8")
    server_function_wirings.update(
        re.findall(r"NetworkUtil\.GetFunction\(RemoteRegistry\.Functions\.([A-Za-z_][A-Za-z0-9_]*)\)", source_text)
    )
missing_handlers = sorted(declared_functions - server_function_wirings)
check(
    "All RemoteRegistry references are declared",
    not missing_references,
    "Missing registry entries: " + ", ".join(missing_references),
)
check(
    "Every registered RemoteFunction has a server handler",
    not missing_handlers,
    "Missing server handlers: " + ", ".join(missing_handlers),
)
check(
    "QA suite verifies RemoteFunction handlers at runtime",
    "Check 1c: Every RemoteFunction Has a Server Handler" in tests,
    "The runtime RemoteFunction handler assertion is missing.",
)

print(f"\nRelease guard: {checks - len(failures)}/{checks} checks passed.")
if failures:
    print("\nBlocking findings:")
    for failure in failures:
        print(f" - {failure}")
    sys.exit(1)

print("Static source guards passed. Roblox Studio runtime, multiplayer, DataStore, and publish checks are still required.")
