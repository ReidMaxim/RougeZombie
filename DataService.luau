--!strict
--[[
	ServerStorage/Services/DataService.luau
	Server-authoritative persistence wrapper around ProfileStore.

	Placement:
		- Put the ProfileStore ModuleScript at: ServerStorage/Packages/ProfileStore
		- Initialize once from ServerScriptService/ServerMain.server.luau via DataService.Init()

	M0 Safety:
		- Uses ProfileStore.Mock in Studio when USE_MOCK_IN_STUDIO = true so tests never hit live keys.
		- Flip USE_MOCK_IN_STUDIO = false only on a dedicated Studio test place with API Services enabled.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local ProfileStore = require(ServerStorage:WaitForChild("Packages"):WaitForChild("ProfileStore"))

-- =========================
-- Types
-- =========================

export type RitualBuff = {
	Id: string,
	Stat: string,
	Rarity: "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary",
	Value: number,
}

export type WeaponSaveEntry = {
	Level: number, -- 1..3 (controls unlocked ritual slots)
	Rituals: { RitualBuff }, -- Length <= Level
}

export type PlayerProfileData = {
	SchemaVersion: number,
	Scrap: number,
	ZombieEyes: number,
	EquippedLoadout: { string },
	Weapons: { [string]: WeaponSaveEntry },
	EquippedArmorId: string?, -- Scrap-earned gameplay gear (M4, non-P2W)
	UnlockedArmorIds: { string },
	EquippedCosmeticIds: { [string]: string }, -- Purely visual cosmetics (M5)
	HighestWaveBySquadSize: {
		Solo: number,
		Duo: number,
		Trio: number,
		Quad: number,
	},
	Stats: {
		TotalRunsExtracted: number,
		TotalZombiesKilled: number,
		TotalBossesDefeated: number,
	},
	-- Bounded history of recently banked RunIds to prevent duplicate extraction payouts
	ProcessedRunIds: { string },
}

-- If your ProfileStore version exports Profile<T>, you can swap `any` for that exact generic type.
type LoadedProfile = any

-- =========================
-- Constants & Template
-- =========================

local STORE_NAME = "RogueZombie_PlayerData_v1"
local CURRENT_SCHEMA_VERSION = 1
local MAX_RECEIPT_HISTORY = 25
local USE_MOCK_IN_STUDIO = true -- Set false on a dedicated test place to test real DataStores

local PROFILE_TEMPLATE: PlayerProfileData = {
	SchemaVersion = CURRENT_SCHEMA_VERSION,
	Scrap = 0,
	ZombieEyes = 0,
	EquippedLoadout = { "StarterPistol" },
	Weapons = {
		StarterPistol = {
			Level = 1,
			Rituals = {},
		},
	},
	EquippedArmorId = nil,
	UnlockedArmorIds = {},
	EquippedCosmeticIds = {},
	HighestWaveBySquadSize = {
		Solo = 0,
		Duo = 0,
		Trio = 0,
		Quad = 0,
	},
	Stats = {
		TotalRunsExtracted = 0,
		TotalZombiesKilled = 0,
		TotalBossesDefeated = 0,
	},
	ProcessedRunIds = {},
}

-- Add future step-by-step schema upgrades here, e.g. [1] = function(data) ... end
local MIGRATIONS: { [number]: (data: any) -> () } = {}

-- =========================
-- Internal State
-- =========================

local DataService = {}

local RawStore = ProfileStore.New(STORE_NAME, PROFILE_TEMPLATE)
local PlayerStore = if RunService:IsStudio() and USE_MOCK_IN_STUDIO then RawStore.Mock else RawStore

local Profiles: { [Player]: LoadedProfile } = {}
local ProfileLoadFinished: { [Player]: boolean } = {}
local Initialized = false

-- =========================
-- Helpers
-- =========================

local function deepCopy<T>(value: T): T
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for k, v in value :: any do
		copy[k] = deepCopy(v)
	end
	return (copy :: any) :: T
end

local function isValidNonNegativeInt(n: number): boolean
	return type(n) == "number" and n == n and n >= 0 and n < math.huge and n == math.floor(n)
end

local function runMigrations(data: any)
	local version = if type(data.SchemaVersion) == "number" then data.SchemaVersion else 0
	while version < CURRENT_SCHEMA_VERSION do
		local migrator = MIGRATIONS[version]
		if migrator then
			migrator(data)
		end
		version += 1
		data.SchemaVersion = version
	end
end

local function getActiveProfile(player: Player): LoadedProfile?
	local profile = Profiles[player]
	if profile ~= nil and profile:IsActive() then
		return profile
	end
	return nil
end

local function loadProfile(player: Player)
	local profileKey = `Player_{player.UserId}`
	local profile = PlayerStore:StartSessionAsync(profileKey, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})

	if profile == nil then
		ProfileLoadFinished[player] = true
		if player.Parent == Players then
			warn(`[DataService] Failed to start session for {player.Name} ({player.UserId})`)
			player:Kick("Could not load your save data. Please rejoin.")
		end
		return
	end

	profile:AddUserId(player.UserId)
	runMigrations(profile.Data)
	profile:Reconcile()

	profile.OnSessionEnd:Connect(function()
		if Profiles[player] == profile then
			Profiles[player] = nil
		end
		if player.Parent == Players then
			player:Kick("Your save session ended. Please rejoin.")
		end
	end)

	if player.Parent == Players then
		Profiles[player] = profile
		ProfileLoadFinished[player] = true
		local modeLabel = if RunService:IsStudio() and USE_MOCK_IN_STUDIO then "MOCK" else "LIVE"
		print(`[DataService] Loaded ({modeLabel}) profile for {player.Name} | Scrap={profile.Data.Scrap} | Eyes={profile.Data.ZombieEyes}`)
	else
		-- Player left while StartSessionAsync was yielding
		ProfileLoadFinished[player] = true
		profile:EndSession()
	end
end

-- =========================
-- Public API
-- =========================

function DataService.Init()
	assert(not Initialized, "[DataService] Init() called more than once")
	Initialized = true

	Players.PlayerAdded:Connect(loadProfile)

	Players.PlayerRemoving:Connect(function(player: Player)
		local profile = Profiles[player]
		ProfileLoadFinished[player] = nil
		if profile ~= nil then
			Profiles[player] = nil
			profile:EndSession()
		end
	end)

	-- Catch players already present when Init() runs
	for _, player in Players:GetPlayers() do
		task.spawn(loadProfile, player)
	end
end

function DataService.WaitForProfile(player: Player, timeoutSeconds: number?): PlayerProfileData?
	local timeout = timeoutSeconds or 15
	local startTime = os.clock()
	while not ProfileLoadFinished[player] and player.Parent == Players do
		if os.clock() - startTime >= timeout then
			warn(`[DataService] WaitForProfile timed out for {player.Name}`)
			return nil
		end
		task.wait(0.1)
	end
	local profile = getActiveProfile(player)
	return if profile then (profile.Data :: PlayerProfileData) else nil
end

function DataService.GetProfileData(player: Player): PlayerProfileData?
	local profile = getActiveProfile(player)
	return if profile then (profile.Data :: PlayerProfileData) else nil
end

--[[
	Idempotent extraction payout.
	Returns (true, nil) if banked, or (false, reason) if rejected or already processed.
]]
function DataService.CommitExtraction(
	player: Player,
	runId: string,
	scrapEarned: number,
	eyesEarned: number
): (boolean, string?)
	assert(type(runId) == "string" and #runId > 0, "[DataService] Invalid runId")

	if not isValidNonNegativeInt(scrapEarned) or not isValidNonNegativeInt(eyesEarned) then
		warn(`[DataService] Rejected invalid extraction payload for {player.Name}: scrap={scrapEarned}, eyes={eyesEarned}`)
		return false, "invalid_amount"
	end

	local profile = getActiveProfile(player)
	if not profile then
		return false, "session_inactive"
	end

	local data = profile.Data :: PlayerProfileData
	if table.find(data.ProcessedRunIds, runId) ~= nil then
		warn(`[DataService] Duplicate extraction blocked for {player.Name} (runId={runId})`)
		return false, "already_processed"
	end

	data.Scrap += scrapEarned
	data.ZombieEyes += eyesEarned
	data.Stats.TotalRunsExtracted += 1

	table.insert(data.ProcessedRunIds, runId)
	if #data.ProcessedRunIds > MAX_RECEIPT_HISTORY then
		table.remove(data.ProcessedRunIds, 1)
	end

	return true, nil
end

--[[
	Example mutation helper for Weapon Bay / Armor purchases (M4).
]]
function DataService.SpendScrap(player: Player, cost: number): (boolean, string?)
	if not isValidNonNegativeInt(cost) or cost <= 0 then
		return false, "invalid_cost"
	end
	local profile = getActiveProfile(player)
	if not profile then
		return false, "session_inactive"
	end
	local data = profile.Data :: PlayerProfileData
	if data.Scrap < cost then
		return false, "insufficient_scrap"
	end
	data.Scrap -= cost
	return true, nil
end

--[[
	Forces a save and waits for Profile.OnAfterSave (e.g., before TeleportAsync back to Lobby).
	Note: Profile:Save() does not auto-retry on a single DataStore failure, so callers
	must handle a `false` return without granting duplicate teleports or wiping UI locks.
]]
function DataService.SaveAndWait(player: Player, timeoutSeconds: number?): boolean
	local profile = getActiveProfile(player)
	if not profile then
		return false
	end

	local timeout = timeoutSeconds or 8
	local saved = false
	local connection = profile.OnAfterSave:Connect(function()
		saved = true
	end)

	profile:Save()

	local startTime = os.clock()
	while not saved and profile:IsActive() and (os.clock() - startTime) < timeout do
		task.wait(0.1)
	end

	connection:Disconnect()
	return saved
end

--[[
	Studio-only helper to wipe a player's active profile back to PROFILE_TEMPLATE during testing.
]]
function DataService.DevResetProfile(player: Player): boolean
	if not RunService:IsStudio() then
		warn("[DataService] DevResetProfile is blocked outside Studio")
		return false
	end
	local profile = getActiveProfile(player)
	if not profile then
		return false
	end
	local fresh = deepCopy(PROFILE_TEMPLATE)
	for key in profile.Data do
		profile.Data[key] = nil
	end
	for key, value in fresh do
		profile.Data[key] = value
	end
	print(`[DataService] Reset profile data for {player.Name} to template`)
	return true
end

return DataService
