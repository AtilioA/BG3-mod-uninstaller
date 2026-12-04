local ITEM_TEMPLATE_TYPE = "item"
local DATA_PUBLIC = "Data/Public/"

--- One formatted item template row
---@class MUFormattedTemplate
---@field Description string|nil
---@field DisplayName string|nil
---@field Icon FixedString
---@field Id FixedString
---@field Name string
---@field Stats FixedString
---@field Rarity string|nil

--- Modded item rows keyed by mod UUID
---@alias MUTemplatesByMod table<FixedString, MUFormattedTemplate[]>

--- Plain copy of a modded item template, safe to keep across yields
---@class MUTemplateSnapshot
---@field ModId string
---@field Id FixedString
---@field Name string
---@field Icon FixedString
---@field Stats FixedString
---@field TechnicalDescriptionHandle string
---@field DescriptionHandle string

---@return string[]
local function generateVanillaPatterns()
    local folderNames = { "Public", "Mods", "Shared", "SharedDev" }
    local modNames =
        { "GustavX", "Gustav", "GustavDev", "Shared", "SharedDev", "Honour", "HonourX", "MainUI", "ModBrowser" }
    local vanillaPatterns = {}

    for _, folder in ipairs(folderNames) do
        for _, mod in ipairs(modNames) do
            table.insert(vanillaPatterns, folder .. "/" .. mod)
        end
    end

    return vanillaPatterns
end

local VANILLA_PATTERNS = generateVanillaPatterns()

---@param filename string
---@return boolean
local function isVanillaFilename(filename)
    for _, pattern in ipairs(VANILLA_PATTERNS) do
        if string.find(filename, pattern, 1, true) then return true end
    end
    return false
end

--- Folder right after "Data/Public/" in a template file path
---@param filePath string
---@return string|nil
local function getPublicFolder(filePath)
    local normalizedFilePath = filePath:gsub("\\", "/")
    local _, endIndex = normalizedFilePath:find(DATA_PUBLIC, 1, true)
    if not endIndex then return nil end
    return normalizedFilePath:sub(endIndex + 1):match("([^/]+)")
end

---@param onlyModId string|nil Limit the map to this mod
---@return table<string, string> modIdByFolder
local function getModIdByFolder(onlyModId)
    ---@type table<string, string>
    local modIdByFolder = {}
    for _, modId in ipairs(Ext.Mod.GetLoadOrder()) do
        local mod = Ext.Mod.GetMod(modId)
        if mod and (not onlyModId or modId == onlyModId) then modIdByFolder[mod.Info.Directory] = modId end
    end
    return modIdByFolder
end

--- Copies modded item templates into plain tables in one pass; no yields, because template userdata expires
---@param modIdByFolder table<string, string>
---@return MUTemplateSnapshot[]
local function snapshotModdedTemplates(modIdByFolder)
    local startTime = Ext.Timer.MonotonicTime()
    ---@type MUTemplateSnapshot[]
    local snapshots = {}

    for _, templateData in pairs(Ext.Template.GetAllRootTemplates()) do
        if templateData.TemplateType == ITEM_TEMPLATE_TYPE then
            ---@cast templateData ItemTemplate
            local fileName = templateData.FileName
            local folder = getPublicFolder(fileName)
            local modId = folder and modIdByFolder[folder]
            if modId and not VanillaTemplatesIDs[templateData.Id] and not isVanillaFilename(fileName) then
                table.insert(snapshots, {
                    ModId = modId,
                    Id = templateData.Id,
                    Name = templateData.Name,
                    Icon = templateData.Icon,
                    Stats = templateData.Stats,
                    TechnicalDescriptionHandle = templateData.TechnicalDescription.Handle.Handle,
                    DescriptionHandle = templateData.Description.Handle.Handle,
                })
            end
        end
    end

    MUPrint(1, string.format("Template snapshot took %d ms", Ext.Timer.MonotonicTime() - startTime))
    return snapshots
end

---@param snapshot MUTemplateSnapshot
---@return MUFormattedTemplate
local function formatTemplateData(snapshot)
    local description = Ext.Loca.GetTranslatedString(snapshot.TechnicalDescriptionHandle)
    if not description or description == "" then
        description = Ext.Loca.GetTranslatedString(snapshot.DescriptionHandle)
    end

    local templateStats = Ext.Stats.Get(snapshot.Stats) --[[@as Armor|Weapon|Object|nil]]
    ---@type string|nil
    local rarity = nil
    -- Guards a failed stat read, for example a StatsObject with no rarity row.
    xpcall(function()
        if templateStats and templateStats.Rarity then
            rarity = templateStats.Rarity --[[@as string|nil]]
        end
    end, function(err)
        MUWarn(0, "Error retrieving rarity: " .. tostring(err))
    end)

    return {
        Description = description,
        DisplayName = VCHelpers.Loca:GetTranslatedStringFromTemplateUUID(snapshot.Id),
        Icon = snapshot.Icon,
        Id = snapshot.Id,
        Name = snapshot.Name,
        Stats = snapshot.Stats,
        Rarity = rarity,
    }
end

--- Snapshots modded item templates into plain tables in one synchronous pass
---@param onlyModId string|nil Limit the snapshot to this mod
---@return MUTemplateSnapshot[]
function SnapshotModdedTemplates(onlyModId)
    return snapshotModdedTemplates(getModIdByFolder(onlyModId))
end

--- Formats and sorts snapshotted item templates by mod; yields inside a TaskRunner task
---@param snapshots MUTemplateSnapshot[]
---@return MUTemplatesByMod
function FormatModdedTemplates(snapshots)
    ---@type MUTemplatesByMod
    local templatesByMod = {}
    for i, snapshot in ipairs(snapshots) do
        local modTemplates = templatesByMod[snapshot.ModId]
        if not modTemplates then
            modTemplates = {}
            templatesByMod[snapshot.ModId] = modTemplates
        end
        table.insert(modTemplates, formatTemplateData(snapshot))
        MaybeYield(1, 2, i, #snapshots)
    end

    for _, templates in pairs(templatesByMod) do
        ---@param a MUFormattedTemplate
        ---@param b MUFormattedTemplate
        ---@return boolean
        table.sort(templates, function(a, b)
            return (a.DisplayName or a.Name) < (b.DisplayName or b.Name)
        end)
    end

    return templatesByMod
end

--- Modded item templates grouped by mod and sorted by name; yields inside a TaskRunner task
---@param onlyModId string|nil Scan only this mod
---@return MUTemplatesByMod
function GetModsTemplates(onlyModId)
    return FormatModdedTemplates(SnapshotModdedTemplates(onlyModId))
end

---@return nil
local function dumpAllVanillaTemplates()
    local vanillaTemplateTable = {}
    for _, templateData in pairs(Ext.Template.GetAllRootTemplates()) do
        if templateData.TemplateType == ITEM_TEMPLATE_TYPE and isVanillaFilename(templateData.FileName) then
            table.insert(vanillaTemplateTable, templateData.Id)
        end
    end
    Ext.IO.SaveFile("VanillaTemplates.json", Ext.DumpExport(vanillaTemplateTable))
end

---@return nil
local function dumpAllVanillaStatuses()
    local statuses = Ext.Stats.GetStats()
    Ext.IO.SaveFile("VanillaStatuses.json", Ext.DumpExport(statuses))
end

---@param cmd string
Ext.RegisterConsoleCommand("MU_DVT", function(cmd)
    dumpAllVanillaTemplates()
end)
---@param cmd string
Ext.RegisterConsoleCommand("MU_DVS", function(cmd)
    dumpAllVanillaStatuses()
end)

-- function GetTemplatesByStats(modData)
--     local templates = Ext.Template.GetAllRootTemplates()
--     local filteredTemplates = {}

--     for _, templateData in pairs(templates) do
--         if templateData.TemplateType == 'item' then
--             for statType, statEntries in pairs(modData) do
--                 if type(statEntries) == "table" then
--                     for _, statName in ipairs(statEntries) do
--                         if templateData.Stats == statName then
--                             table.insert(filteredTemplates, templateData)
--                         end
--                     end
--                 end
--             end
--         end
--     end

--     return formatTemplateData(filteredTemplates)
-- end

-- local statsEntriesByMod = GetStatsEntriesByMod({ "Armor", "Weapon", "Shield", "StatusData" })

-- for modId, modData in pairs(statsEntriesByMod) do
--     _D(modId)
--     _D(GetTemplatesByStats(statsEntriesByMod[modId].Entries))
-- end

-- Example usage:
-- local statNames = { ["Stat1"] = true, ["Stat2"] = true }
-- local templates = getTemplatesByStats(statNames)
