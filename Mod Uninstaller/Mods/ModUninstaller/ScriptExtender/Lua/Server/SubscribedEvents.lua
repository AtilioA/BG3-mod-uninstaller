local UninstalledChannel = Ext.Net.CreateChannel(ModuleUUID, "MU_Uninstalled_Mod")
local UninstallFailedChannel = Ext.Net.CreateChannel(ModuleUUID, "MU_Uninstall_Mod_Failed")

-- One uninstall at a time; each one scans and changes game state
local isUninstalling = false

Ext.Net.CreateChannel(ModuleUUID, "MU_Request_Server_Uninstall_Mod"):SetHandler(function(data)
    ---@type Guid
    local uuid = data.modUUID
    UninstallMod(uuid)
end)

--- Scans the mod's items and stats over several ticks, then removes them
---@param modUUID Guid
function UninstallMod(modUUID)
    local mod = Ext.Mod.GetMod(modUUID)
    if not mod or not Ext.Mod.IsModLoaded(modUUID) then
        UninstallFailedChannel:Broadcast({ modUUID = modUUID, error = "Mod is not loaded" })
        return
    end
    local modName = mod.Info.Name
    if isUninstalling then
        UninstallFailedChannel:Broadcast({ modUUID = modUUID, error = "Another mod is being uninstalled" })
        return
    end
    isUninstalling = true

    TaskRunner.Run(function()
        if MCM.Get("delete_items") then
            ModsTemplates = GetModsTemplates(modUUID)
            ModsTemplates[modUUID] = ModsTemplates[modUUID] or {}
            MUWarn(0, "Deleting " .. #ModsTemplates[modUUID] .. " item templates from mod " .. modName)
            DeleteTemplatesForMod(modUUID)
            MUSuccess(0, "Deleted all item templates from mod " .. modName)
        end
        if MCM.Get("remove_stats") then
            ModsStats = GetStatsEntriesByMod(MU_STAT_TYPES, modUUID)
            MUWarn(0, "Removing statuses from mod " .. modName)
            RemoveStatusesForMod(modUUID)
            MUWarn(0, "Removing spells from mod " .. modName)
            RemoveSpellsForMod(modUUID)
            MUWarn(0, "Removing passives from mod " .. modName)
            RemovePassivesForMod(modUUID)
        end
    end, {
        OnComplete = function()
            isUninstalling = false
            Osi.OpenMessageBox(
                Osi.GetHostCharacter() or "",
                "Mod '" .. modName .. "' was uninstalled successfully!\nYou may now disable it in your mod manager."
            )

            VCHelpers.Feedback:PlayEffect("a0157444-7bde-6338-b0ce-7659d7fe6ed0")
            UninstalledChannel:Broadcast({ modUUID = modUUID })
        end,
        OnError = function(err)
            isUninstalling = false
            UninstallFailedChannel:Broadcast({ modUUID = modUUID, error = err })
        end,
    })
end

Ext.RegisterConsoleCommand("MU_Uninstall_Mod", function(cmd, modId)
    if not modId then
        MUWarn(0, "No mod ID provided.\nUsage: !" .. cmd .. " <modGuid>")
        return
    end

    if not Ext.Mod.GetMod(modId) then
        MUWarn(0, "Mod not found for UUID: " .. modId .. ". Are you sure you have informed the correct mod UUID?")
        return
    end

    UninstallMod(modId)
end)
