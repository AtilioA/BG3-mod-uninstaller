--- One mod's grouped stat entries
---@class ModStatsEntry
---@field ModName string
---@field Entries table<string, string[]>

--- Stats entries keyed by mod UUID
---@alias ModStatsEntriesByMod table<string, ModStatsEntry>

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

--- Process a stat entry and add it to the statsEntriesByMod table
---@param statsEntriesByMod ModStatsEntriesByMod - The table to store stats entries by mod
---@param statEntry string - The name of the stat entry
---@param statType string - The type of the stat
---@return nil
local function processStatEntry(statsEntriesByMod, statEntry, statType)
    local stat = Ext.Stats.Get(statEntry)
    if not stat then return end

    local modId = stat.OriginalModId
    local mod = Ext.Mod.GetMod(modId)
    local modName = (mod and mod.Info.Name) or "Unknown"

    if modName == "Unknown" then logUnknownMod(statEntry, stat, mod) end

    if isVanillaPak(modName) then return end

    addModEntry(statsEntriesByMod, modId, modName, statType, statEntry)
end

---@param statsEntriesByMod ModStatsEntriesByMod
---@param statType string
---@return nil
local function processStatsType(statsEntriesByMod, statType)
    local statsEntries = Ext.Stats.GetStats(statType)
    for _, statEntry in ipairs(statsEntries) do
        processStatEntry(statsEntriesByMod, statEntry, statType)
    end
end

---@param types string[]
---@return ModStatsEntriesByMod
function GetStatsEntriesByMod(types)
    ---@type ModStatsEntriesByMod
    local statsEntriesByMod = {}
    for _, statType in ipairs(types) do
        processStatsType(statsEntriesByMod, statType)
    end

    for _, modData in pairs(statsEntriesByMod) do
        for _, statEntries in pairs(modData.Entries) do
            ---@param a string
            ---@param b string
            ---@return boolean
            table.sort(statEntries, function(a, b)
                local statA = Ext.Stats.Get(a) --[[@as StatusData|SpellData|PassiveData|nil]]
                local statB = Ext.Stats.Get(b) --[[@as StatusData|SpellData|PassiveData|nil]]
                if not statA or not statB then return a < b end
                local aName = Ext.Loca.GetTranslatedString(statA.DisplayName) or statA.Name
                local bName = Ext.Loca.GetTranslatedString(statB.DisplayName) or statB.Name
                return aName < bName
            end)
        end
    end

    return statsEntriesByMod
end

---@param modGuid string
---@param statsType string
---@return string[]
function GetStatsFromMod(modGuid, statsType)
    if not ModsStats or table.isEmpty(ModsStats) then
        ---@type ModStatsEntriesByMod
        ModsStats = GetStatsEntriesByMod({ "StatusData", "SpellData", "PassiveData" })
    end

    local modStatsEntries = ModsStats[modGuid]

    if not modStatsEntries or table.isEmpty(modStatsEntries) then return {} end

    if not modStatsEntries.Entries or table.isEmpty(modStatsEntries.Entries) then return {} end

    return modStatsEntries.Entries[statsType]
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
