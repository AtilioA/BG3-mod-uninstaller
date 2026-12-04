--- One mod's grouped stat entries
---@class ModStatsEntry
---@field ModName string
---@field Entries table<string, string[]>

--- Stats entries keyed by mod UUID
---@alias ModStatsEntriesByMod table<string, ModStatsEntry>

--- Stat types the uninstaller removes
MU_STAT_TYPES = { "StatusData", "SpellData", "PassiveData" }

---@type table<string, boolean>
local vanillaPaks = {
    ["GustavX"] = true,
    ["Gustav"] = true,
    ["GustavDev"] = true,
    ["Shared"] = true,
    ["SharedDev"] = true,
    ["Honour"] = true,
    ["HonourX"] = true,
}

---@param pakName string
---@return boolean
local function isVanillaPak(pakName)
    return vanillaPaks[pakName] == true
end

---@param statEntry string
---@param stat StatsObject
---@param mod Module?
---@return nil
local function logUnknownMod(statEntry, stat, mod)
    _D("Unknown mod in stat entry:")
    _D(string.format("  Stat entry: %s", statEntry))
    _D(string.format("  Stat ModId: %s", (stat.ModId ~= "" and stat.ModId) or "?"))
    _D(string.format("  Stat OriginalModId: %s", (stat.OriginalModId ~= "" and stat.OriginalModId) or "?"))
    if mod then
        _D(string.format("  Mod Info.Name: %s", mod.Info.Name or "?"))
    else
        _D("  Mod Info Name: ?")
    end
end
--- Add a stats entry to the statsEntriesByMod table
---@param statsEntriesByMod ModStatsEntriesByMod
---@param modId string - The ID of the mod
---@param modName string - The name of the mod
---@param statType string - The type of the stat entry, e.g. "StatusData"
---@param statEntry string - The name of the stat entry
---@return nil
local function addModEntry(statsEntriesByMod, modId, modName, statType, statEntry)
    if not statsEntriesByMod[modId] then
        statsEntriesByMod[modId] = {
            ModName = modName,
            Entries = {},
        }
    end

    if not statsEntriesByMod[modId].Entries[statType] then statsEntriesByMod[modId].Entries[statType] = {} end

    table.insert(statsEntriesByMod[modId].Entries[statType], statEntry)
end

--- Groups stat entries by the mod that added them, sorted by display name; yields inside a TaskRunner task
---@param types string[]
---@param onlyModId string|nil Keep only this mod's entries
---@return ModStatsEntriesByMod
function GetStatsEntriesByMod(types, onlyModId)
    ---@type ModStatsEntriesByMod
    local statsEntriesByMod = {}
    -- Sort keys are computed during the scan, so the sort comparator stays pure Lua
    ---@type table<string, string>
    local sortKeys = {}

    ---@type string[][]
    local entriesByType = {}
    local total = 0
    for i, statType in ipairs(types) do
        entriesByType[i] = Ext.Stats.GetStats(statType)
        total = total + #entriesByType[i]
    end

    local done = 0
    for i, statType in ipairs(types) do
        for _, statEntry in ipairs(entriesByType[i]) do
            done = done + 1
            local stat = Ext.Stats.Get(statEntry) --[[@as StatusData|SpellData|PassiveData|nil]]
            if stat and (not onlyModId or stat.OriginalModId == onlyModId) then
                local modId = stat.OriginalModId
                local mod = Ext.Mod.GetMod(modId)
                local modName = (mod and mod.Info.Name) or "Unknown"

                if modName == "Unknown" then logUnknownMod(statEntry, stat, mod) end

                if not isVanillaPak(modName) then
                    sortKeys[statEntry] = Ext.Loca.GetTranslatedString(stat.DisplayName) or stat.Name
                    addModEntry(statsEntriesByMod, modId, modName, statType, statEntry)
                end
            end
            MaybeYield(2, 2, done, total)
        end
    end

    for _, modData in pairs(statsEntriesByMod) do
        for _, statEntries in pairs(modData.Entries) do
            ---@param a string
            ---@param b string
            ---@return boolean
            table.sort(statEntries, function(a, b)
                return (sortKeys[a] or a) < (sortKeys[b] or b)
            end)
        end
    end

    return statsEntriesByMod
end

--- Reads ModsStats, which the caller must fill first (see UninstallMod)
---@param modGuid string
---@param statsType string
---@return string[]
function GetStatsFromMod(modGuid, statsType)
    local modStatsEntries = ModsStats[modGuid]
    if not modStatsEntries or not modStatsEntries.Entries then return {} end
    return modStatsEntries.Entries[statsType] or {}
end

---@param modGuid string
---@return string[]
function GetStatusesFromMod(modGuid)
    return GetStatsFromMod(modGuid, "StatusData")
end

---@param modGuid string
---@return string[]
function GetSpellsFromMod(modGuid)
    return GetStatsFromMod(modGuid, "SpellData")
end

---@param modGuid string
---@return string[]
function GetPassivesFromMod(modGuid)
    return GetStatsFromMod(modGuid, "PassiveData")
end
