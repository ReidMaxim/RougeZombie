# ROGUEZOMBIE — AI Developer Context & Architecture Rules

## 1. Project Overview
- **Game:** RogueZombie (4-player co-op zombie survival roguelike on Roblox).
- **Core Loop:** Fight waves of zombies -> Defeat boss every 10 waves -> Choose Stat Shard (every 10) or Augment (every 15) -> Decide to **Extract** (bank unbanked Scrap/Zombie Eyes and end run) or **Continue** (risk unbanked loot for higher waves).
- **Current Milestone:** `M0: Foundation` (Update this line as milestones are completed).
- **Scope Rule:** ONLY implement features belonging to the Current Milestone. Do not prematurely build future systems (Pets, Trading, Walkable Bases, Multi-map transitions, Monetization) unless explicitly instructed.

---

## 2. Tech Stack & Coding Standards
- **Language:** Luau (`--!strict` is MANDATORY at the top of every script and ModuleScript).
- **Data Persistence:** `ProfileStore` (never write raw `DataStoreService` wrappers).
- **Workflow:** File-based sync via Roblox Studio Script Sync / Rojo + Studio MCP.
- **No Magic Strings/Numbers:** All weapon stats, zombie stats, wave configs, stat shards, augments, and mutations must live in pure data `ModuleScripts` under `ReplicatedStorage/Data`.
- **No Polling Loops:** Prefer event-driven logic (`RBXScriptSignal`, `CollectionService` tags, attributes) over `while task.wait() do` loops wherever possible.

---

## 3. Strict Folder Architecture
Follow this exact service layout. Never place gameplay logic inside `Workspace` models.

```text
src/
├── ServerScriptService/
│   └── ServerMain.server.luau       # Single entry point; initializes all Services in order
├── ServerStorage/
│   └── Services/                    # Server-authoritative logic (ModuleScripts)
│       ├── DataService.luau         # ProfileStore wrapper (banked Scrap, Eyes, Weapons)
│       ├── RunService.luau          # Run state, wave progression, Extract vs. Continue
│       ├── CombatService.luau       # Server-side hit validation, damage, kills
│       ├── EnemyService.luau        # Zombie/Boss spawning, AI targeting, mutations
│       └── ReviveService.luau       # Downed state, 30s timer, aggro-switching, permadeath
├── ReplicatedStorage/
│   ├── Data/                        # Pure configuration tables (no runtime state)
│   │   ├── Weapons.luau
│   │   ├── Enemies.luau
│   │   ├── StatShards.luau
│   │   ├── Augments.luau
│   │   └── Mutations.luau
│   ├── Shared/                      # Types, math helpers, shared constants
│   │   ├── Types.luau               # Centralized Luau type definitions
│   │   └── Remotes.luau             # Single place to create/fetch RemoteEvents & RemoteFunctions
│   └── Packages/                    # Third-party libraries (e.g., ProfileStore)
└── StarterPlayer/
    └── StarterPlayerScripts/
        ├── ClientMain.client.luau   # Single entry point; initializes all Controllers
        └── Controllers/             # Client-side input, UI, camera, VFX/SFX
            ├── WeaponController.luau
            ├── HUDController.luau
            └── ExtractUIController.luau
