# ROGUEZOMBIE — Milestone 1 Specification (`M1_SPEC.md`)

**Status:** Approved for implementation (once M0 checklist passes)
**Goal:** Playable greybox vertical slice (Waves 1–10+) validating over-the-shoulder combat, wave progression, the Wave 10 Boss, and the Extract vs. Continue loop on a multiplayer-ready server foundation.

---

## 1. Scope Boundaries

### Included in M1
- 1 greybox arena map with zombie spawn points and clear sightlines.
- **R15 player characters** with standardized invisible hurtbox bounds (consistent across avatar bundles) and capped accessory protrusion.
- **Third-person over-the-shoulder camera** (mobile-friendly baseline) with **two-stage raycast** shooting (camera crosshair target -> validated server muzzle ray to prevent shooting through walls).
- **1 starter firearm** defined in `ReplicatedStorage/Data/Weapons.luau` (server-validated fire rate, ammo, reload, hit detection, damage).
- **1 basic zombie type** + **1 Wave 10 Boss** defined in `ReplicatedStorage/Data/Enemies.luau`.
- **Multiplayer-ready state from day one:** All run state keyed by `UserId`; services iterate over active player lists (tested solo in M1, ready for 4-player co-op in M2).
- **Shared run currency tracking:** Unbanked `Scrap` and `Zombie Eyes` held in memory inside `RunService` (credited to all active players).
- **Wave 9 (pre-boss) & Wave 10 (post-boss) hybrid extraction prompt** + Wave 11+ continuation loop.

### Explicitly Cut / Deferred (Do NOT Build in M1)
- First-person toggle, **melee weapons** (cut from M1 core).
- Downed/30s revive UI, zombie aggro-switching, Tab scoreboard, full 4-player co-op balancing (M2).
- Stat Shards, Augments, Zombie Mutations, Boss Mutations (M3).
- Lobby place, `TeleportService` reserved servers, Weapon Bay, Rituals, Scrap-bought perk armor like Hazmat/Spiked Rig (M4).
- Custom Blender models/maps, Global Leaderboards, Robux self-revive, purely cosmetic Robux skins, Pets/Trading (M5 / post-launch).

---

## 2. Locked Gameplay & Economy Rules

### Run Difficulty & Bravery Bonus (Option A — Voluntary Extracts Only)
- **`StartingSquadSize` (1–4):** Snapshotted once when the run starts. Enemy HP/spawn budgets scale strictly to `StartingSquadSize` and **do not scale down** when players extract, die, or disconnect.
- **Bravery Bonus Trigger:** Increments `VoluntaryExtractsCount` **only** when a player leaves via a valid **Extract** vote (`LeaveReason == "Extracted"`).
  - Disconnects, crashes, rage quits, and permanent deaths **do not** increment `VoluntaryExtractsCount`.
  - Applies **only to subsequent waves** (never retroactively to unbanked loot already held).
- **Multipliers (per voluntarily extracted teammate, capped at 3):**
  - `ScrapMultiplier = 1.00 + 0.20 * math.min(VoluntaryExtractsCount, 3)` → `1.00x / 1.20x / 1.40x / 1.60x`
  - `BossEyesMultiplier = 1.00 + 0.15 * math.min(VoluntaryExtractsCount, 3)` → `1.00x / 1.15x / 1.30x / 1.45x`

### Extraction Cadence & Hybrid Vote
- **Trigger windows:** Between cleared waves only — specifically **Pre-Boss** (Waves 9, 19, 29, …) and **Post-Boss** (Waves 10, 20, 30, …). No mid-wave extraction.
- **Hybrid Vote:** Prompt every active, non-permadead player with `Extract` or `Continue` (countdown timer; default behavior on timeout configurable in data).
  - If all vote `Extract`: commit unbanked loot for survivors and end the run.
  - If mixed votes: **only** players who voted `Extract` bank their unbanked loot and leave the run (in M1, freeze them on an end-of-run summary screen; in M4, teleport back to Lobby). Remaining players continue to the next wave with `VoluntaryExtractsCount` incremented.
- **Pre-Boss vs. Post-Boss Payouts:**
  - Pre-boss (e.g., Wave 9): banks unbanked **Scrap only** (no boss Zombie Eyes, no Stat Shards). UI must make this distinction explicit.
  - Post-boss (e.g., Wave 10): banks unbanked **Scrap + Zombie Eyes**.
- **Boss-Kill Downed Rule (hook prepared for M2):** When boss HP hits `0`, immediately freeze active bleed-out timers; `Downed` players auto-revive for the Extract/Continue vote (`Permanently Dead` players stay dead and receive nothing).
- **Reconnect / Active Presence Rules (full `MemoryStoreService` routing wired with Lobby in M4):**
  - Disconnected players earn **zero** shared Scrap/Eyes while offline and cannot be extracted by teammates.
  - `StartingSquadSize` remains saved in the run snapshot so M5 leaderboards can partition `Solo / Duo / Trio / Quad`.

---

## 3. Data & Authority Flow
- **Pure Data Tables:** `Weapons.luau`, `Enemies.luau`, and `WaveConfig.luau` live in `ReplicatedStorage/Data`.
- **Single-Commit Extraction Guard:** `RunService` generates a unique `RunId` per run (e.g., `HttpService:GenerateGUID(false)`). When a player extracts, `RunService` calls `DataService.CommitExtraction(player, runId, scrap, eyes)` and waits for `DataService.SaveAndWait(player)` before finalizing extraction.
- **Clean Entity Cleanup:** Every spawned zombie, projectile/FX helper, and connection must be destroyed or disconnected on death or run end.

---

## 4. M1 Acceptance Criteria & Sanity Checks
1. **Combat feel:** Player spawns in R15 with TPS shoulder camera, shoots greybox zombies cleanly without shooting through cover, reloads, and kills enemies using server-validated hits.
2. **Wave 1–10 loop:** Wave transitions complete cleanly without skipped waves, stuck enemies, or lingering enemy parts.
3. **Extraction logic:**
   - Pre-boss Wave 9 extract banks Scrap only and does **not** award Zombie Eyes.
   - Post-boss Wave 10 extract banks both Scrap and Zombie Eyes and persists after rejoining (when API/real DataStore testing is enabled).
   - Double-clicking Extract or retrying the remote cannot grant duplicate rewards (verified by `RunId` deduping).
4. **Bravery multiplier math:** Verified via a simulated 2+ player local Studio test that voluntary extraction raises *next-wave* Scrap by `+20%` and does not retroactively multiply prior waves; simulated disconnect yields `+0%`.
5. **Performance sanity bar:** `30–40` active zombies with 1–2 players in Studio local test maintains smooth frame pacing, zero recurring server error spam, and stable instance count across multiple wave resets.
