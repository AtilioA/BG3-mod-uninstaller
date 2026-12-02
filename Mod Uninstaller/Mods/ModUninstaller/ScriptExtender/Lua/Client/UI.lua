---@class MUUI
---@field HasLoadedTemplates boolean
---@field HasTemplates boolean
UI = {}
UI.HasLoadedTemplates = false

---@class MUItemInfo
---@field Icon string?
---@field Rarity string?
---@field Name string?
---@field StatName string?
---@field Description string?

---@type ExtuiCombo|nil
local comboBox
---@type ExtuiText|nil
local loadingText
---@type ExtuiInputText|nil
local searchBar
---@type string[]
local allModsToUninstallOptions = {}
local MOD_SEARCH_BAR_THRESHOLD = 50
-- Above this load order size, analysis starts only from the button
local AUTO_ANALYZE_MAX_MODS = 200
local ITEM_DESCRIPTION_WRAP_WIDTH = 33
local STATS_LIST_TOP_SPACING = 5
local UNINSTALLED_NOTICE_SPACING = 10

local RequestUninstallChannel = Ext.Net.CreateChannel(ModuleUUID, "MU_Request_Server_Uninstall_Mod")
local UninstalledChannel = Ext.Net.CreateChannel(ModuleUUID, "MU_Uninstalled_Mod")
local UninstallFailedChannel = Ext.Net.CreateChannel(ModuleUUID, "MU_Uninstall_Mod_Failed")
local LoadTemplatesChannel = Ext.Net.CreateChannel(ModuleUUID, "MU_Server_Should_Load_Templates")

-- Function to create a table with item info (Icon, Rarity, Name, StatName, Description)
-- Courtesy of Aahz
---@param tabHeader ExtuiTreeParent The parent element
---@param item MUItemInfo The item info to display
---@return ExtuiTable itemInfoTable The created item info table
local function createItemInfoTable(tabHeader, item)
    local icon, rarity, name, statName, description = item.Icon, item.Rarity, item.Name, item.StatName, item.Description
    local itemInfoTable = tabHeader:AddTable("ItemInfo", 2)

    itemInfoTable.Borders = true
    itemInfoTable.SizingStretchSame = true

    local row1 = itemInfoTable:AddRow()
    local row2 = itemInfoTable:AddRow()

    local nameCell = row1:AddCell()
    local statNameCell = row1:AddCell()
    local iconCell = row2:AddCell()
    local descriptionCell = row2:AddCell()

    local itemNameText = nameCell:AddText(name or "<Name>")
    itemNameText.IDContext = statName .. "_NameText"

    local itemStatNameText = statNameCell:AddText(statName or "<StatName>")
    itemStatNameText.IDContext = statName .. "_StatNameText"

    -- TODO: replace with some question mark icon if the game has one
    if icon and icon ~= "" then
        local itemIcon = iconCell:AddImage(icon)
        if not itemIcon.ImageData or itemIcon.ImageData.Icon == "" then
            itemIcon:Destroy()
            itemIcon = iconCell:AddImage("Item_Unknown")
            MUPrint("Setting to unknown in row: %s", icon)
        end
        -- iconCell.Children[1]:Destroy()

        local borderColor = UIHelpers:GetColorByRarity(rarity or "")
        itemIcon.Border = borderColor
        -- TODO: set size?
        if itemIcon then itemIcon.IDContext = statName .. "_Icon" end
    end

    local itemDescription =
        descriptionCell:AddText(UIHelpers:Wrap(description or "No description provided.", ITEM_DESCRIPTION_WRAP_WIDTH))
    itemDescription.IDContext = statName .. "_DescriptionText"

    return itemInfoTable
end

---@param tabHeader ExtuiTreeParent The parent element
---@return ExtuiSeparatorText separator The created separator
local function createModsToUninstallSeparator(tabHeader)
    local separator = tabHeader:AddSeparatorText(Ext.Loca.GetTranslatedString("h5f216c4172094376a5eec94db07ee93ea56d"))
    separator.IDContext = "ModsToUninstall"
    return separator
end

---@param tabHeader ExtuiTreeParent The parent element
---@return ExtuiText label The created label
local function createModsToUninstallLabel(tabHeader)
    local label = tabHeader:AddText(Ext.Loca.GetTranslatedString("hc6dae92ec2604cd097e5e6e26ac9ddb8921d"))
    label.IDContext = "ModsToUninstallLabel"
    label.SameLine = false
    return label
end

---@param IMGUIElement ExtuiStyledRenderable The element to attach the tooltip to
local function createModsToUninstallDisclaimer(IMGUIElement)
    local comboTooltip = IMGUIElement:Tooltip()
    local modListDisclaimer = comboTooltip:AddText(
        UIHelpers:ReplaceBrWithNewlines(Ext.Loca.GetTranslatedString("hb94283896cc041b1a1cdaa0dba833fd5a026"))
    )
    modListDisclaimer.IDContext = "ModsToUninstallDisclaimer"
    modListDisclaimer.SameLine = false
end

---@param tabHeader ExtuiTreeParent The parent element
---@param modsToUninstallOptions string[] The mod options to count
---@return ExtuiInputText|nil searchBar The created search bar, or nil when hidden
local function createSearchBar(tabHeader, modsToUninstallOptions)
    local showSearchBarSetting = MCM.Get("show_search_bar")
    local shouldShowSearchBar = showSearchBarSetting and #modsToUninstallOptions > MOD_SEARCH_BAR_THRESHOLD

    if not shouldShowSearchBar then return nil end

    local searchBarTitle = tabHeader:AddText(Ext.Loca.GetTranslatedString("h39a2b05c06c64cf99a65c287804520a7d3ca"))
    searchBarTitle.IDContext = "SearchBarTitle"
    searchBarTitle.SameLine = false

    searchBar = tabHeader:AddInputText("")
    searchBar.IDContext = "ModSearchBar"
    searchBar.SameLine = false
    searchBar.Text = ""

    local _searchBarSeparator = tabHeader:AddSeparator()
    _searchBarSeparator.IDContext = "SearchBarSeparator"

    return searchBar
end

---@param tabHeader ExtuiTreeParent The parent element
---@param modsToUninstallOptions string[] The mod options for the combo box
---@return ExtuiCombo comboBox The created combo box
local function createModsComboBox(tabHeader, modsToUninstallOptions)
    -- Insert placeholder at the beginning of the options
    table.insert(modsToUninstallOptions, 1, Ext.Loca.GetTranslatedString("hd1c4fca19088449c9f3b63396070802e7213"))

    comboBox = tabHeader:AddCombo("")
    createModsToUninstallDisclaimer(comboBox)

    comboBox.IDContext = "ModsToUninstallComboBox"
    comboBox.Options = modsToUninstallOptions
    comboBox.SelectedIndex = 0
    return comboBox
end

---Update the progress label with the given message and color
---@param progressLabel ExtuiText|nil The progress label to update
---@param message string The message to display
---@param color string The color of the text in hex format
local function updateProgressLabel(progressLabel, message, color)
    -- xpcall: the label can be destroyed before the progress update runs
    xpcall(function()
        if progressLabel then
            progressLabel.Label = message
            progressLabel:SetColor("Text", VCHelpers.Color:hex_to_rgba(color))
        end
    end, function(err)
        -- except pass lmao (this is a hack cause IMGUI is dumb, the label actually exists)
    end)
end

---Update the progress label based on the server response
---@param progressLabel ExtuiText|nil The progress label to update
---@param data table The parsed JSON data from the server
---@param modName string The name of the mod
local function updateProgressLabelBasedOnResponse(progressLabel, data, modName)
    if data.error then
        updateProgressLabel(
            progressLabel,
            VCHelpers.Loca:InterpolateLocalizedMessage("h68949eaf89f44339a89600a38bde25b2c12g", modName, data.error),
            "#FF0000"
        )
    else
        updateProgressLabel(
            progressLabel,
            VCHelpers.Loca:InterpolateLocalizedMessage("h58a9425318654c08953bb78cbe8ef6c1egee", modName),
            "#00FF00"
        )
    end
end

---Update the modsToUninstallOptions to mark the mod as uninstalled
---@param uninstalledModUUID string The name of the mod that was uninstalled
---@param error string|nil The error message if any
local function updateModsToUninstallOptions(uninstalledModUUID, error)
    if error then return end
    if not comboBox then return end

    for i, option in ipairs(comboBox.Options) do
        local optionUUID = UIHelpers:GetModToUninstallUUID(option)
        -- I just want to release this, ok?
        if optionUUID and uninstalledModUUID == optionUUID and not option:find("%(UNINSTALLED%)") then
            comboBox.Options[i] = "(UNINSTALLED) " .. option
            table.remove(allModsToUninstallOptions, i)

            ---@type table<string, table<string, boolean>>
            local userData = comboBox.UserData or {}
            userData["Uninstalled"] = userData["Uninstalled"] or {}
            userData["Uninstalled"][optionUUID] = true
            comboBox.UserData = userData
            break
        end
    end
end

---Handle the response from the server after attempting to uninstall a mod
---@param progressLabel ExtuiText|nil The progress label to update
---@param data table The payload from the server
local function handleUninstallResponse(progressLabel, data)
    local mod = Ext.Mod.GetMod(data.modUUID)
    if not mod then return end

    local modName = mod.Info.Name
    local modUUID = mod.Info.ModuleUUID
    updateProgressLabelBasedOnResponse(progressLabel, data, modName)
    updateModsToUninstallOptions(modUUID, data.error)
end

---@param tabHeader ExtuiTreeParent The parent element
---@param modsToUninstallOptions string[] The mod options to uninstall
---@param modsComboBox ExtuiCombo The combo box holding the selected mod
---@return ExtuiButton button The created uninstall button
local function createUninstallButton(tabHeader, modsToUninstallOptions, modsComboBox)
    local button = tabHeader:AddButton("") -- Initialize with an empty label
    button:SetColor("Text", VCHelpers.Color:hex_to_rgba("#FFFFFF"))
    button:SetColor("Button", VCHelpers.Color:hex_to_rgba("#B21919"))
    button.IDContext = "UninstallButton"

    local progressLabel = tabHeader:AddText("")
    progressLabel.IDContext = "UninstallProgressLabel"
    progressLabel.SameLine = false

    local function updateButtonLabel()
        local selectedMod = modsComboBox.Options[modsComboBox.SelectedIndex + 1]
        local uninstallText = Ext.Loca.GetTranslatedString("ha2482b4c47ce4044bf3acd25a08a1401fbd6")
        if selectedMod == Ext.Loca.GetTranslatedString("hd1c4fca19088449c9f3b63396070802e7213") then
            button.Label = uninstallText
        else
            local selectedModUUID = UIHelpers:GetModToUninstallUUID(selectedMod)
            if selectedModUUID then
                local mod = Ext.Mod.GetMod(selectedModUUID)
                if mod and mod.Info and mod.Info.Name then
                    button.Label = string.format("%s '%s'", uninstallText, mod.Info.Name)
                else
                    button.Label = uninstallText
                end
            else
                button.Label = uninstallText
            end
        end
    end

    -- Initial update (to set the button label to the placeholder text)
    updateButtonLabel()

    button.OnClick = function()
        local selectedMod = modsComboBox.Options[modsComboBox.SelectedIndex + 1]
        if selectedMod == Ext.Loca.GetTranslatedString("hd1c4fca19088449c9f3b63396070802e7213") then return end

        local selectedModUUID = UIHelpers:GetModToUninstallUUID(selectedMod)
        if not selectedModUUID then return end
        button.Visible = false
        progressLabel.SameLine = false

        -- It's a bit gross, but Lua is even more
        local modName = Ext.Mod.GetMod(selectedModUUID).Info.Name
        if ModsStats[selectedModUUID] and not table.isEmpty(ModsStats[selectedModUUID]) then
            updateProgressLabel(
                progressLabel,
                VCHelpers.Loca:InterpolateLocalizedMessage("hcf9dfc16974d47588d47d561d3bfef79d35a", modName),
                "#FFA500"
            )
        else
            updateProgressLabel(
                progressLabel,
                VCHelpers.Loca:InterpolateLocalizedMessage("h734ab10ba7df492aa740bf47051db188a79c", modName),
                "#FFA500"
            )
        end

        -- Request the server to take actions to help uninstalling the mod
        RequestUninstallChannel:SendToServer({
            modUUID = selectedModUUID,
        })
    end

    -- Each new button replaces the handlers of the previous one
    UninstalledChannel:SetHandler(function(payload)
        -- xpcall: the button can be destroyed before the uninstall reply arrives
        xpcall(function()
            if button then button.Visible = false end
            if progressLabel then progressLabel.SameLine = false end
        end, function(err)
            -- except pass lmao (this is a hack cause IMGUI is dumb, the button actually exists)
        end)
        handleUninstallResponse(progressLabel, payload)
    end)

    UninstallFailedChannel:SetHandler(function(payload)
        if button then button.Visible = true end
        if progressLabel then progressLabel.SameLine = true end
        handleUninstallResponse(progressLabel, payload)
    end)

    return button
end

---@param modDataGroup ExtuiGroup|nil The group whose children are destroyed
local function clearModDataGroup(modDataGroup)
    if not modDataGroup then return end
    for _, child in ipairs(modDataGroup.Children or {}) do
        child:Destroy()
    end
end

---@param modDataGroup ExtuiGroup The group that holds the template elements
---@param selectedModUUID string The UUID of the selected mod
---@return boolean rendered True when templates were rendered
local function renderTemplates(modDataGroup, selectedModUUID)
    local templates = ModsTemplates[selectedModUUID]
    if not templates or table.isEmpty(templates) then
        local templateText = modDataGroup:AddText(Ext.Loca.GetTranslatedString("hb0be1d2d0151411c9707bce520dd319fc0g1"))
        templateText:SetColor("Text", VCHelpers.Color:hex_to_rgba("#00FF00"))
        return false
    end

    local templateText = modDataGroup:AddText(Ext.Loca.GetTranslatedString("ha7a78a2aa8244ae882559699c1e9e2febffd"))
    templateText:SetColor("Text", VCHelpers.Color:hex_to_rgba("#FF2525"))
    templateText.IDContext = "TemplateText" .. selectedModUUID

    local templateCollapsing =
        modDataGroup:AddCollapsingHeader(Ext.Loca.GetTranslatedString("h311204758fa4422395e190b764354040g23b"))
    templateCollapsing.IDContext = "TemplatesCollapsing" .. selectedModUUID
    templateCollapsing.DefaultOpen = true

    for _, template in ipairs(templates) do
        createItemInfoTable(templateCollapsing, {
            Icon = template.Icon or "",
            Rarity = template.Rarity,
            Name = template.DisplayName or template.Name or "<Name>",
            StatName = template.Stats or "<StatName>",
            Description = template.Description or Ext.Loca.GetTranslatedString("h11d60dd3992446e8ba94662af4dbef3a0036"),
        })
    end

    return true
end

---@param entryType string The stat entry type (StatusData, SpellData, PassiveData)
---@return string text The localized label for the entry type
local function getStatTypeText(entryType)
    local texts = {
        StatusData = Ext.Loca.GetTranslatedString("h75a77c7fd500445b8ed105b43a2eafe58e98"),
        SpellData = Ext.Loca.GetTranslatedString("ha7af21bff6354ed6a9370c35804785afff6a"),
        PassiveData = Ext.Loca.GetTranslatedString("hdc09f83707854627afe4f861f4a6a95c2g38"),
    }
    return texts[entryType] or Ext.Loca.GetTranslatedString("ha39ba2327d8f44f08efbfb6b762009990f80")
end

---@param modDataGroup ExtuiGroup The group that holds the stat elements
---@param selectedModUUID string The UUID of the selected mod
---@return boolean rendered True when stat entries were rendered
local function renderStatEntries(modDataGroup, selectedModUUID)
    local stats = ModsStats[selectedModUUID]
    -- MUDebug(1, "Stats for mod " .. selectedModUUID .. ":")
    -- MUDebug(1, stats)
    modDataGroup:AddDummy(0, STATS_LIST_TOP_SPACING)
    if not stats or table.isEmpty(stats) then
        local statText = modDataGroup:AddText(Ext.Loca.GetTranslatedString("h5141a574bfeb4a058691f0e1f86ccb43ebff"))
        statText:SetColor("Text", VCHelpers.Color:hex_to_rgba("#00FF00"))
        return false
    end

    for entryType, statEntries in pairs(stats.Entries) do
        local statText = modDataGroup:AddText(getStatTypeText(entryType))
        statText:SetColor("Text", VCHelpers.Color:hex_to_rgba("#FF2525"))
        statText.IDContext = "StatText" .. selectedModUUID

        local statCollapsing = modDataGroup:AddCollapsingHeader(entryType)
        statCollapsing.DefaultOpen = true
        statCollapsing.IDContext = entryType .. "StatCollapsing" .. selectedModUUID

        for _, statEntry in ipairs(statEntries) do
            local stat = Ext.Stats.Get(statEntry) --[[@as StatusData|SpellData|PassiveData|nil]]
            if stat then
                createItemInfoTable(statCollapsing, {
                    Icon = stat.Icon or "",
                    Name = Ext.Loca.GetTranslatedString(stat.DisplayName) or stat.Name or "<Name>",
                    StatName = stat.Name or "<StatName>",
                    Description = Ext.Loca.GetTranslatedString(stat.Description)
                        or Ext.Loca.GetTranslatedString("h11d60dd3992446e8ba94662af4dbef3a0036"),
                })
            end
        end
    end

    return true
end

---@type ExtuiTreeParent
local localTabHeader
---@type ExtuiGroup
local parseGroup
---@type ExtuiButton
local parseButton

---@param modsComboBox ExtuiCombo The combo box holding the options
---@param value ExtuiCombo The combo box that fired the change
---@param modDataGroup ExtuiGroup The group that holds the selected mod elements
---@param modsToUninstallOptions string[] The mod options to uninstall
---@param uninstallButton ExtuiButton|nil The existing uninstall button, if any
local function handleComboBoxChange(modsComboBox, value, modDataGroup, modsToUninstallOptions, uninstallButton)
    ---@param options string[] The option list to clean
    ---@param comboBox ExtuiCombo The combo box to update
    ---@return boolean|nil removed True when the placeholder was removed
    local function removePlaceholder(options, comboBox)
        if options[1] == Ext.Loca.GetTranslatedString("hd1c4fca19088449c9f3b63396070802e7213") then
            table.remove(options, 1)
            comboBox.Options = options
            return true
        end
    end

    -- Check if the selected option is the placeholder and do nothing if it is
    if
        value.SelectedIndex == 0
        and value.Options[1] == Ext.Loca.GetTranslatedString("hd1c4fca19088449c9f3b63396070802e7213")
    then
        if uninstallButton then uninstallButton.Visible = false end
        return
    else
        if removePlaceholder(modsToUninstallOptions, modsComboBox) then
            value.SelectedIndex = value.SelectedIndex - 1
        end
    end

    local selectedMod = value.Options[value.SelectedIndex + 1]
    local selectedModUUID = UIHelpers:GetModToUninstallUUID(selectedMod) or ""

    -- Create the uninstall button if it doesn't exist
    if not uninstallButton then
        uninstallButton = createUninstallButton(modDataGroup, modsToUninstallOptions, value)
    else
        uninstallButton.Visible = true
    end

    -- Make uninstallButton not visible if mod is already uninstalled
    if
        modsComboBox
        and modsComboBox.UserData
        and modsComboBox.UserData["Uninstalled"]
        and selectedModUUID
        and modsComboBox.UserData["Uninstalled"][selectedModUUID]
    then
        uninstallButton.Visible = false
        local alreadyUninstalledText =
            modDataGroup:AddText(Ext.Loca.GetTranslatedString("h2d2b7288bbe147dd891a4af46a99b881aefb"))
        alreadyUninstalledText:SetColor("Text", VCHelpers.Color:hex_to_rgba("#00DD00"))
        modDataGroup:AddDummy(0, UNINSTALLED_NOTICE_SPACING)
    end

    local resultsSeparator = modDataGroup:AddSeparator()
    resultsSeparator:SetColor("Separator", VCHelpers.Color:hex_to_rgba("#808080"))

    local renderedTemplates = renderTemplates(modDataGroup, selectedModUUID)
    local renderedStats = renderStatEntries(modDataGroup, selectedModUUID)

    if not renderedTemplates and not renderedStats then
        modDataGroup:AddText(
            UIHelpers:ReplaceBrWithNewlines(Ext.Loca.GetTranslatedString("h657bb402f5f1479abcac2c774eba5bf15633"))
        )
        uninstallButton.Visible = false
    end
end

---@param modsComboBox ExtuiCombo The combo box to update
---@param filteredOptions string[] The filtered mod options
local function updateComboBoxWithFilteredOptions(modsComboBox, filteredOptions)
    if not comboBox then return end
    local placeholder = Ext.Loca.GetTranslatedString("hd1c4fca19088449c9f3b63396070802e7213")

    -- Create a copy of filtered options and add placeholder
    local optionsWithPlaceholder = {}
    for _, option in ipairs(filteredOptions) do
        table.insert(optionsWithPlaceholder, option)
    end
    table.insert(optionsWithPlaceholder, 1, placeholder)

    -- Update combobox options
    comboBox.Options = optionsWithPlaceholder
    comboBox.SelectedIndex = 1
end

---@param modsComboBox ExtuiCombo The combo box holding the selection
---@param modDataGroup ExtuiGroup The group that holds the selected mod elements
---@param modsToUninstallOptions string[] The mod options to uninstall
local function updateSelectedMod(modsComboBox, modDataGroup, modsToUninstallOptions)
    clearModDataGroup(modDataGroup)
    handleComboBoxChange(modsComboBox, modsComboBox, modDataGroup, modsToUninstallOptions, nil)
end

---@param tabHeader ExtuiTreeParent The parent element
---@param modsComboBox ExtuiCombo The combo box holding the selection
---@param modsToUninstallOptions string[] The mod options to uninstall
---@return ExtuiGroup modDataGroup The group that holds the selected mod elements
local function createModDataGroup(tabHeader, modsComboBox, modsToUninstallOptions)
    -- Group that will contain the templates elements for the selected mod; useful for destroying the elements when changing the selected mod
    local modDataGroup = tabHeader:AddGroup("Templates")
    modDataGroup.IDContext = "ModDataGroup"

    -- Handle the change event for the combo box, which will display the templates for the selected mod
    modsComboBox.OnChange = function(value)
        updateSelectedMod(modsComboBox, modDataGroup, modsToUninstallOptions)
    end

    return modDataGroup
end

---@return string[] allModsToUninstallOptions The full list of mod options
local function getModsToUninstallObject()
    return allModsToUninstallOptions
end

---@param tabHeader ExtuiTreeParent The parent element
local function loadTemplates(tabHeader)
    ---@param err string The error message
    local function handleException(err)
        if tabHeader then
            local errorText = tabHeader:AddText("Error occurred in loadTemplates function:\n" .. err)
            errorText:SetColor("Text", VCHelpers.Color:hex_to_rgba("#FF2525"))
        else
            MUWarn(0, "Error occurred in loadTemplates function: " .. err)
        end
    end

    -- xpcall: template or stat loading can fail on a broken mod
    xpcall(function()
        if not UI.HasLoadedTemplates then
            local function getTemplatesAndStats()
                -- Initialize vanilla tables at runtime
                InitializeVanillaTables()
                VanillaTemplates, ModsTemplates = GetVanillaAndModsTemplates()
                ModsStats = GetStatsEntriesByMod({ "StatusData", "SpellData", "PassiveData" })
                -- Needed cause some load orders might be too big to send via net messages
                LoadTemplatesChannel:SendToServer({})
            end

            -- xpcall: Ext template and stat calls can fail on a broken mod
            xpcall(getTemplatesAndStats, handleException)

            UI.HasLoadedTemplates = true
            if loadingText then loadingText.Visible = false end

            ---@return string[] modsToUninstallOptions The mod options to uninstall
            local function populateModsToUninstallOptions()
                ---@type string[]
                local modsToUninstallOptions = UIHelpers:PopulateModsToUninstallOptions()
                if #modsToUninstallOptions == 0 then
                    local noModsToUninstallMsg = "No mods available to uninstall.\nIf you believe this is an error, please provide your SE console log to "
                        .. Ext.Mod.GetMod(ModuleUUID).Info.Author
                        .. "."
                    local noModsLabel = parseGroup:AddText(noModsToUninstallMsg)
                    noModsLabel.IDContext = "NoModsLabel"
                    MUWarn(0, noModsToUninstallMsg)
                    UI.HasTemplates = false
                else
                    UI.HasTemplates = true
                    local modsToUninstallOptionsDump = Ext.DumpExport(modsToUninstallOptions)
                    MUDebug(1, modsToUninstallOptionsDump)
                    UIHelpers:SortModUUIDTableByModName(modsToUninstallOptions)

                    -- Store the full list of mods for filtering
                    allModsToUninstallOptions = {}
                    for _, option in ipairs(modsToUninstallOptions) do
                        table.insert(allModsToUninstallOptions, option)
                    end

                    createModsToUninstallSeparator(tabHeader)
                    createModsToUninstallLabel(tabHeader)

                    -- Create search bar if applicable
                    local searchBarElement = createSearchBar(tabHeader, modsToUninstallOptions)

                    local modsComboBox = createModsComboBox(tabHeader, modsToUninstallOptions)
                    local modDataGroup = createModDataGroup(tabHeader, modsComboBox, modsToUninstallOptions)

                    -- Set up search bar filtering if it was created
                    if searchBarElement then
                        ---@param query string The search query typed by the player
                        local function handleSearchInput(query)
                            ---@type string[]
                            local filteredOptions

                            if query == "" then
                                -- If search is empty, show all mods
                                filteredOptions = getModsToUninstallObject()
                            else
                                -- Filter the mod options based on search query
                                filteredOptions = UIHelpers:FilterModOptions(getModsToUninstallObject(), query)
                            end

                            -- Update the combobox with filtered options
                            updateComboBoxWithFilteredOptions(modsComboBox, filteredOptions)

                            -- Select the first option in the filtered list if there are results
                            modsComboBox.SelectedIndex = 1
                            updateSelectedMod(modsComboBox, modDataGroup, modsToUninstallOptions)
                            if #filteredOptions == 0 then
                                -- Show a "No results found" message
                                modsComboBox.Options = {
                                    Ext.Loca.GetTranslatedString("h425c81c2ddb6461da4431033fa480aba7cc7"),
                                }
                            end
                        end

                        searchBarElement.OnChange = function(input)
                            handleSearchInput(input.Text or "")
                        end
                    end

                    if parseGroup then parseGroup:Destroy() end
                end
                return modsToUninstallOptions
            end

            -- xpcall: Ext lookups can fail while the options are collected
            xpcall(populateModsToUninstallOptions, handleException)
        elseif UI.HasTemplates then
            local alreadyLoadedLabel =
                parseGroup:AddText(Ext.Loca.GetTranslatedString("h60a7d03ee73b4af1845608fec9147d15610e"))
            alreadyLoadedLabel.IDContext = "AlreadyLoadedLabel"
            MUSuccess(0, "Templates have already been loaded. You may select a mod to uninstall.")
        end
    end, handleException)
end

---@param tabHeader ExtuiTreeParent The parent element
local function loadTemplatesWithMessage(tabHeader)
    if not parseGroup then
        MUWarn(1, "parseGroup not found")
        return
    end
    -- Hidden button means analysis already started; prevents duplicate runs
    if not parseButton.Visible then return end
    parseButton.Visible = false

    loadingText = parseGroup:AddText(Ext.Loca.GetTranslatedString("h444ecd5201e246eab95edf6541363fd338e5"))
    loadingText:SetColor("Text", VCHelpers.Color:hex_to_rgba("#ADD8E6"))

    -- Add a small delay so the loading text is displayed before processing starts
    VCHelpers.Timer:OnTicks(2, function()
        loadTemplates(tabHeader)
    end)
end

---@param tabHeader ExtuiTreeParent The parent element
local function createLoadTemplatesButton(tabHeader)
    parseGroup = tabHeader:AddGroup(Ext.Loca.GetTranslatedString("h5872505ffa094434bf65b4b17b94e8bcg1d1"))
    parseGroup.IDContext = "LoadModDataGroup"
    local buttonSeparator =
        parseGroup:AddSeparatorText(Ext.Loca.GetTranslatedString("h72312e32006341e69d760806936bbfff5121"))
    buttonSeparator.IDContext = "LoadTemplatesSeparator"
    local buttonLabel = parseGroup:AddText(Ext.Loca.GetTranslatedString("h58685c08a5d4413b916ac83e1cd96c2719c4"))
    buttonLabel.IDContext = "LoadTemplatesLabel"
    parseButton = parseGroup:AddButton(Ext.Loca.GetTranslatedString("h5872505ffa094434bf65b4b17b94e8bcg1d1"))
    parseButton.IDContext = "LoadTemplatesButton"

    parseButton.OnClick = function()
        loadTemplatesWithMessage(tabHeader)
    end
end

MCM.InsertModMenuTab("Features", function(tabHeader)
    localTabHeader = tabHeader
    createLoadTemplatesButton(localTabHeader)
end)

Ext.ModEvents.BG3MCM["MCM_Mod_Tab_Activated"]:Subscribe(function(eventData)
    if
        eventData.modUUID == ModuleUUID
        and not UI.HasLoadedTemplates
        and #Ext.Mod.GetLoadOrder() <= AUTO_ANALYZE_MAX_MODS
    then
        loadTemplatesWithMessage(localTabHeader)
    end
end)

return UI
