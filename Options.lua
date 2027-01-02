--[[
    Xius Frames — Simplified 5-Tab Settings UI integrated into XiusCore.
    Tabs: General | Layout & Size | Click-Casting | Buffs & Debuffs | Indicators
]]

local _, ns = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local pcall = pcall
local floor = math.floor
local lower = string.lower
local CreateFrame = CreateFrame
local GetCursorInfo = GetCursorInfo
local ClearCursor = ClearCursor

local Const = ns.Const
local State = ns.State
local Fn = ns.Fn
local CC = ns.ClickCast
local Auras = ns.Auras
local Options = ns.Options

local SUB_TABS = {
    { id = "general",    text = "General" },
    { id = "layout",     text = "Layout & Size" },
    { id = "clickcast",  text = "Click-Casting" },
    { id = "auras",      text = "Buffs & Debuffs" },
    { id = "indicators", text = "Indicators" },
}

local GROWTH_ITEMS = {
    { value = "RIGHT_DOWN", text = "Horizontal, then Right" },
    { value = "LEFT_DOWN",  text = "Horizontal, then Left" },
    { value = "DOWN_RIGHT", text = "Vertical, then Right" },
    { value = "DOWN_LEFT",  text = "Vertical, then Left" },
}

local function CurrentGrowth(db)
    local growth = db.growth or "RIGHT_DOWN"
    if growth == "UP_RIGHT" then
        return "DOWN_RIGHT"
    end
    if growth == "LEFT_DOWN" or growth == "DOWN_LEFT" or growth == "DOWN_RIGHT" or growth == "RIGHT_DOWN" then
        return growth
    end
    return "RIGHT_DOWN"
end

local COLOR_MODE_ITEMS = {
    { value = "class",    text = "Class Colors" },
    { value = "dark",     text = "Dark Health (Class Name)" },
    { value = "gradient", text = "Solid Green/Red Gradient" },
}

local BAR_TEXTURE_ITEMS = {
    { value = "bantobar", text = "BantoBar" },
    { value = "blizzard", text = "Blizzard Classic" },
}

local DEBUFF_MODE_ITEMS = {
    { value = "dispellable", text = "Dispellable Debuffs Only" },
    { value = "all",         text = "All Debuffs" },
    { value = "none",        text = "Hidden" },
}

local HEALTH_TEXT_ITEMS = {
    { value = "percent", text = "Percent (85%)" },
    { value = "deficit", text = "Deficit (-1.5k)" },
    { value = "current", text = "Current (8.5k)" },
    { value = "none",    text = "None" },
}

local NAME_MODE_ITEMS = {
    { value = "first", text = "First Name Only" },
    { value = "full",  text = "First & Last Name" },
}

local DRUID_ENERGY_MODE_ITEMS = {
    { value = "stored",   text = "Track Stored Energy" },
    { value = "cat_only", text = "Cat Form Only" },
    { value = "raw",      text = "Always Show Raw" },
}

local MOD_ITEMS = {
    { value = "none",  text = "No Modifier" },
    { value = "shift", text = "Shift" },
    { value = "ctrl",  text = "Ctrl" },
    { value = "alt",   text = "Alt" },
}

local activeMod = "none"

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function RefreshPage(subTab)
    local Lib = SettingsLib()
    if not (Lib and Lib.ShowPage and Lib.page == "Frames" and Lib.frame and Lib.frame:IsShown()) then
        return
    end
    local spec = Lib.modules and Lib.modules["Frames"]
    local targetTab = subTab or (spec and spec.activeSubTab) or "general"
    if Lib.pageCache and Lib.pageCache["Frames"] then
        local stale = Lib.pageCache["Frames"]
        if stale.Hide then stale:Hide() end
        if stale.SetParent then stale:SetParent(nil) end
        Lib.pageCache["Frames"] = nil
    end
    Lib:ShowPage("Frames", targetTab)
end

local function CursorSpellOrMacro()
    if type(GetCursorInfo) ~= "function" then
        return nil, nil
    end
    local ok, kind, a, b, c = pcall(GetCursorInfo)
    if not ok or not kind then
        return nil, nil
    end
    if kind == "spell" then
        local spellName
        local spellID = Fn.SafeNumber(c) or Fn.SafeNumber(a)
        if spellID then
            spellName = Fn.SafeSpellInfo(spellID)
        end
        if not spellName and _G.C_SpellBook and _G.C_SpellBook.GetSpellBookItemName and type(a) == "number" then
            local bank = (b == "pet" and _G.Enum and _G.Enum.SpellBookSpellBank and _G.Enum.SpellBookSpellBank.Pet)
                or (_G.Enum and _G.Enum.SpellBookSpellBank and _G.Enum.SpellBookSpellBank.Player) or 0
            local okN, n = pcall(_G.C_SpellBook.GetSpellBookItemName, a, bank)
            spellName = okN and Fn.SafeString(n) or nil
        elseif not spellName and type(_G.GetSpellBookItemName) == "function" and type(a) == "number" then
            local okN, n = pcall(_G.GetSpellBookItemName, a, b or "spell")
            spellName = okN and Fn.SafeString(n) or nil
        end
        if spellName and spellName ~= "" then
            return "spell", spellName
        end
    elseif kind == "macro" and type(_G.GetMacroInfo) == "function" and type(a) == "number" then
        local okM, name = pcall(_G.GetMacroInfo, a)
        name = okM and Fn.SafeString(name) or nil
        if name and name ~= "" then
            return "macro", name
        end
    end
    return nil, nil
end

local function HookDragTarget(frame, onDrop)
    if not (frame and frame.SetScript) then
        return
    end
    local function TryDrop()
        local kind, name = CursorSpellOrMacro()
        if kind and name then
            if type(ClearCursor) == "function" then
                pcall(ClearCursor)
            end
            onDrop(kind, name)
            return true
        end
        return false
    end
    if not frame then
        return
    end
    if frame.HookScript then
        frame:HookScript("OnReceiveDrag", TryDrop)
        frame:HookScript("OnMouseUp", TryDrop)
    else
        frame:SetScript("OnReceiveDrag", TryDrop)
    end
end

---------------------------------------------------------------------------
-- Tab 1: General
---------------------------------------------------------------------------

local function BuildGeneralTab(api, db)
    api:AddSection("General")
    api:AddCheckbox("Enable Xius Frames", function()
        return db.enabled ~= false
    end, function(v)
        db.enabled = v and true or false
        Fn.ApplyAll()
    end, "Turns the Xius party, raid, tank, and pet frames on or off.")

    api:AddCheckbox("Hide Blizzard party & raid frames", function()
        return db.hideBlizzardFrames == true
    end, function(v)
        db.hideBlizzardFrames = v and true or false
        Fn.SyncBlizzardFrames()
    end, "Hides Blizzard's default party and raid frames cleanly out of combat.")

    api:AddSection("Position & Live Preview")
    api:AddButtonGroup({
        {
            text = State.testMode and "Exit Test Mode" or "Test 5-Man",
            onClick = function()
                if State.testMode and State.testSize == 5 then
                    Fn.SetTestMode(false)
                else
                    Fn.SetTestMode(true, 5)
                end
                RefreshPage("general")
            end,
        },
        {
            text = "Test 25-Man",
            onClick = function()
                Fn.SetTestMode(true, 25)
                RefreshPage("general")
            end,
        },
        {
            text = "Test 40-Man",
            onClick = function()
                Fn.SetTestMode(true, 40)
                RefreshPage("general")
            end,
        },
    })

    api:AddSection("Quick Presets")
    api:AddButtonRow("Solo / Party Compact", "Apply", function()
        Fn.ApplyPreset("compact")
        RefreshPage("general")
    end, "Wider 1-column layout with pets and power bars for solo and 5-man dungeons.")
    api:AddButtonRow("Healer Grid (25/40)", "Apply", function()
        Fn.ApplyPreset("healer")
        RefreshPage("general")
    end, "Compact 5-column raid grid with deficit health text, HoT timers, and main tanks.")
    api:AddButtonRow("Tank Focus", "Apply", function()
        Fn.ApplyPreset("tank")
        RefreshPage("general")
    end, "Dark health bars with class-colored names, current HP, and prominent main tanks.")
end

---------------------------------------------------------------------------
-- Tab 2: Layout & Size
---------------------------------------------------------------------------

local function BuildLayoutTab(api, db)
    api:AddSection("Bar Dimensions")
    api:AddSlider("Frame Width", 32, 200, 2, function()
        return db.width or 96
    end, function(v)
        db.width = floor(v + 0.5)
        Fn.ApplyAll()
    end)

    api:AddSlider("Frame Height", 18, 80, 2, function()
        return db.height or 44
    end, function(v)
        db.height = floor(v + 0.5)
        Fn.ApplyAll()
    end)

    api:AddSlider("Spacing", 0, 16, 1, function()
        return db.spacing or 4
    end, function(v)
        db.spacing = floor(v + 0.5)
        Fn.ApplyAll()
    end)

    api:AddSlider("How Many Columns", 1, 8, 1, function()
        return db.groupsPerRow or 5
    end, function(v)
        db.groupsPerRow = floor(v + 0.5)
        Fn.ApplyAll()
    end, "How many groups sit across. 1 grows the groups down. 8 grows them across and is the maximum.")

    api:AddDropdown("Group 1 Layout", GROWTH_ITEMS, function()
        return CurrentGrowth(db)
    end, function(v)
        db.growth = v
        Fn.ApplyAll()
    end, "Choose whether Group 1 is horizontal or vertical, then whether the next groups go left or right.")

    api:AddSlider("Scale", 0.6, 1.5, 0.05, function()
        return db.scale or 1.0
    end, function(v)
        db.scale = floor(v * 20 + 0.5) / 20
        Fn.ApplyAll()
    end)

    api:AddDropdown("Health Color Mode", COLOR_MODE_ITEMS, function()
        return db.colorMode or "class"
    end, function(v)
        db.colorMode = v
        Fn.ApplyAll()
    end)

    api:AddDropdown("Bar Texture", BAR_TEXTURE_ITEMS, function()
        return db.barTexture or "bantobar"
    end, function(v)
        db.barTexture = v
        Fn.ApplyAll()
    end, "Switch between the BantoBar satin texture and Blizzard Classic.")

    api:AddSection("Visible Groups & Elements")
    api:AddCheckbox("Show Solo", function() return db.showSolo == true end, function(v) db.showSolo = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Show Party", function() return db.showParty ~= false end, function(v) db.showParty = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Show Raid", function() return db.showRaid ~= false end, function(v) db.showRaid = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Show Pets", function() return db.showPets == true end, function(v) db.showPets = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Show Main Tanks", function() return db.showTanks == true end, function(v) db.showTanks = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Show Power Bar (Mana / Rage / Energy)", function() return db.showPowerBar ~= false end, function(v) db.showPowerBar = v and true or false; Fn.ApplyAll() end, "Shows each unit's primary resource bar (Mana, Rage, or Energy) at the bottom of the frame.")
    api:AddCheckbox("Show Druid Mana Bar in Form", function() return db.showDruidMana ~= false end, function(v) db.showDruidMana = v and true or false; Fn.ApplyAll() end, "Displays a second Mana bar above Rage/Energy for Druids in Bear or Cat form.")
    api:AddDropdown("Druid Energy Bar", DRUID_ENERGY_MODE_ITEMS, function()
        return db.druidEnergyMode or "stored"
    end, function(v)
        db.druidEnergyMode = v or "stored"
        if ns.Frames and ns.Frames.SyncDruidEnergyTicker then
            ns.Frames.SyncDruidEnergyTicker()
        end
        Fn.ApplyAll()
    end, "Controls the player Druid Energy bar outside Cat Form: Track Stored Energy (Furor bank), Cat Form Only (hidden outside Cat), or Always Show Raw.")
    api:AddCheckbox("Show Role Icons", function() return db.showRoleIcon ~= false end, function(v) db.showRoleIcon = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Show Raid Marks", function() return db.showRaidMark ~= false end, function(v) db.showRaidMark = v and true or false; Fn.ApplyAll() end)
end

---------------------------------------------------------------------------
-- Tab 3: Click-Casting
---------------------------------------------------------------------------

local function BuildClickCastTab(api, db)
    api:AddSection("Modifier & Combat Behavior")
    api:AddDropdown("Editing Modifier", MOD_ITEMS, function()
        return activeMod
    end, function(v)
        activeMod = v or "none"
        RefreshPage("clickcast")
    end, "Choose which modifier key (None, Shift, Ctrl, Alt) to configure below.")

    api:AddCheckbox("Smart Combat Rez", function()
        return db.smartRez == true
    end, function(v)
        db.smartRez = v and true or false
        CC.ApplyAllButtons()
    end, "Automatically casts your class resurrection (or combat rez in combat) when click-casting a spell on a dead ally.")

    api:AddCheckbox("Show Tooltip in Combat", function()
        return db.combatTooltip == true
    end, function(v)
        db.combatTooltip = v and true or false
    end, "Allows unit tooltips to appear while hovering frames in combat.")

    api:AddSection("Mouse Bindings (Drag a Spell from Spellbook onto any Spell Box)")
    for i = 1, #CC.BUTTONS do
        local bInfo = CC.BUTTONS[i]
        local bId = bInfo.id
        local action, value = CC.GetBinding(activeMod, bId)
        api:AddDropdown(bInfo.label .. " Action", CC.ACTIONS, function()
            local a = CC.GetBinding(activeMod, bId)
            return a
        end, function(newAction)
            local _, curVal = CC.GetBinding(activeMod, bId)
            CC.SetBinding(activeMod, bId, newAction, (newAction == "spell" or newAction == "macro") and curVal or "")
            RefreshPage("clickcast")
        end)

        if action == "spell" or action == "macro" then
            local row = api:AddEditBox(bInfo.label .. (action == "spell" and " Spell" or " Macro"), function()
                local _, curVal = CC.GetBinding(activeMod, bId)
                return curVal
            end, function(newVal)
                CC.SetBinding(activeMod, bId, action, newVal)
            end, "Type a name or drag a spell/macro directly from your Spellbook and click here.")
            if row then
                HookDragTarget(row, function(kind, name)
                    CC.SetBinding(activeMod, bId, kind, name)
                    RefreshPage("clickcast")
                end)
                if row.editBox then
                    HookDragTarget(row.editBox, function(kind, name)
                        CC.SetBinding(activeMod, bId, kind, name)
                        RefreshPage("clickcast")
                    end)
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Tab 4: Buffs & Debuffs
---------------------------------------------------------------------------

local function AddTrackedHot(name)
    if type(name) ~= "string" then
        return
    end
    name = name:match("^%s*(.-)%s*$")
    if not name or name == "" then
        return
    end
    local db = Fn.DB()
    local target = lower(name)
    for i = 1, #db.trackedHots do
        if lower(db.trackedHots[i]) == target then
            return
        end
    end
    db.trackedHots[#db.trackedHots + 1] = name
    Auras.MarkDirty()
    Fn.ApplyAll()
end

local function BuildAurasTab(api, db)
    api:AddSection("Tracked HoTs & Buffs")
    local addRow = api:AddEditBox("Add HoT / Buff (or drag from Spellbook)", function()
        return ""
    end, function(v)
        AddTrackedHot(v)
        RefreshPage("auras")
    end, "Type a buff name and press Enter, or drag a spell straight from your Spellbook and click here.")
    if addRow then
        HookDragTarget(addRow, function(_, name)
            AddTrackedHot(name)
            RefreshPage("auras")
        end)
        if addRow.editBox then
            HookDragTarget(addRow.editBox, function(_, name)
                AddTrackedHot(name)
                RefreshPage("auras")
            end)
        end
    end

    api:AddButtonRow("Class Defaults", "Load Class HoTs", function()
        local defaults = Const.CLASS_DEFAULT_HOTS[Fn.PlayerClass()] or { "Renew", "Rejuvenation", "Riptide" }
        db.trackedHots = Fn.DeepCopy(defaults)
        Auras.MarkDirty()
        Fn.ApplyAll()
        RefreshPage("auras")
    end, "Resets the tracked HoTs list to sensible defaults for your class.")

    for i = 1, #db.trackedHots do
        local idx = i
        local hotName = db.trackedHots[idx]
        api:AddButtonRow(hotName, "Remove", function()
            table.remove(db.trackedHots, idx)
            Auras.MarkDirty()
            Fn.ApplyAll()
            RefreshPage("auras")
        end)
    end

    api:AddSlider("Max HoT Icons", 0, 6, 1, function()
        return db.maxHots or 4
    end, function(v)
        db.maxHots = floor(v + 0.5)
        Fn.ApplyAll()
    end)

    api:AddCheckbox("Show HoT Cooldown Timers", function()
        return db.showHotTimers ~= false
    end, function(v)
        db.showHotTimers = v and true or false
        Fn.ApplyAll()
    end)

    api:AddSlider("HoT / Debuff Number Size", 6, 14, 1, function()
        return db.auraNumberSize or 8
    end, function(v)
        db.auraNumberSize = floor(v + 0.5)
        Fn.ApplyAll()
    end, "Size of stack counts and cooldown numbers on HoT and debuff icons.")

    api:AddSection("Debuffs & Dispel Border Glows")
    api:AddDropdown("Debuff Display", DEBUFF_MODE_ITEMS, function()
        return db.debuffMode or "dispellable"
    end, function(v)
        db.debuffMode = v
        Fn.ApplyAll()
    end)

    api:AddSlider("Max Debuff Icons", 0, 3, 1, function()
        return db.maxDebuffs or 2
    end, function(v)
        db.maxDebuffs = floor(v + 0.5)
        Fn.ApplyAll()
    end)

    api:AddCheckbox("Magic Glow (Blue)", function() return db.dispelGlow.Magic ~= false end, function(v) db.dispelGlow.Magic = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Curse Glow (Purple)", function() return db.dispelGlow.Curse ~= false end, function(v) db.dispelGlow.Curse = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Disease Glow (Brown)", function() return db.dispelGlow.Disease ~= false end, function(v) db.dispelGlow.Disease = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Poison Glow (Green)", function() return db.dispelGlow.Poison ~= false end, function(v) db.dispelGlow.Poison = v and true or false; Fn.ApplyAll() end)
end

---------------------------------------------------------------------------
-- Tab 5: Indicators
---------------------------------------------------------------------------

local function BuildIndicatorsTab(api, db)
    api:AddSection("Health & Combat Indicators")
    api:AddCheckbox("Incoming Heals", function() return db.showIncomingHeals ~= false end, function(v) db.showIncomingHeals = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Absorb Shields", function() return db.showAbsorbs ~= false end, function(v) db.showAbsorbs = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Aggro / Threat Glow", function() return db.showAggroGlow ~= false end, function(v) db.showAggroGlow = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Out-of-Range Fade", function() return db.showRangeFade ~= false end, function(v) db.showRangeFade = v and true or false; Fn.ApplyAll() end)

    api:AddSlider("Out-of-Range Opacity", 0.15, 0.85, 0.05, function()
        return db.rangeAlpha or 0.40
    end, function(v)
        db.rangeAlpha = floor(v * 20 + 0.5) / 20
        Fn.ApplyAll()
    end)

    api:AddSection("Text & Status Icons")
    api:AddDropdown("Name Display", NAME_MODE_ITEMS, function()
        return db.nameMode or "first"
    end, function(v)
        db.nameMode = v
        Fn.ApplyAll()
    end, "Choose whether to show only the character's first name or both first and last names.")

    api:AddSlider("Name Font Size", 7, 18, 1, function()
        return db.nameFontSize or 10
    end, function(v)
        db.nameFontSize = floor(v + 0.5)
        Fn.ApplyAll()
    end, "Adjusts the font size of player names on the bars.")

    api:AddSlider("Max Name Length", 4, 24, 1, function()
        return db.nameLength or 16
    end, function(v)
        db.nameLength = floor(v + 0.5)
        Fn.ApplyAll()
    end, "Maximum characters shown before abbreviating with '...'. Narrow bars also auto-abbreviate with '...'.")

    api:AddDropdown("Health Text Format", HEALTH_TEXT_ITEMS, function()
        return db.healthText or "percent"
    end, function(v)
        db.healthText = v
        Fn.ApplyAll()
    end)

    api:AddSlider("Health Text Font Size", 7, 16, 1, function()
        return db.hpFontSize or 9
    end, function(v)
        db.hpFontSize = floor(v + 0.5)
        Fn.ApplyAll()
    end, "Adjusts the font size of health/status text on the bars.")

    api:AddCheckbox("Ready Check Icons", function() return db.showReadyCheck ~= false end, function(v) db.showReadyCheck = v and true or false; Fn.ApplyAll() end)
    api:AddCheckbox("Resurrection Icons", function() return db.showRezIcon ~= false end, function(v) db.showRezIcon = v and true or false; Fn.ApplyAll() end)

    api:AddSection("Ready Check Panel")
    api:AddCheckbox("Show Ready Check Panel", function() return db.readyPanel ~= false end, function(v)
        db.readyPanel = v and true or false
        if not db.readyPanel and ns.ReadyCheck and ns.ReadyCheck.Hide then
            ns.ReadyCheck.Hide()
        end
    end, "Opens a compact panel during a ready check with each member's answer and missing food, flask, elixir, and raid buffs.")
    api:AddCheckbox("Check Utility Trinkets", function() return db.readyTrinkets ~= false end, function(v)
        db.readyTrinkets = v and true or false
        if ns.ReadyCheck then ns.ReadyCheck.UpdateTrinketSetting() end
    end, "Flags selected reputation and utility trinkets in the panel and report.")
    api:AddCheckbox("Check Food", function() return db.readyFood ~= false end, function(v) db.readyFood = v and true or false end, "Flags members who do not have a Well Fed food buff.")
    api:AddCheckbox("Check Flask", function() return db.readyFlask ~= false end, function(v) db.readyFlask = v and true or false end, "Flags members who do not have a flask buff.")
    api:AddCheckbox("Check Elixir", function() return db.readyElixir ~= false end, function(v) db.readyElixir = v and true or false end, "Flags members with no elixir when they also have no flask.")
    api:AddCheckbox("Check Fortitude", function() return db.readyFort ~= false end, function(v) db.readyFort = v and true or false end, "Flags missing Power Word: Fortitude when a priest is in the group.")
    api:AddCheckbox("Check Mark of the Wild", function() return db.readyMotw ~= false end, function(v) db.readyMotw = v and true or false end, "Flags missing Mark of the Wild when a druid is in the group.")
    api:AddCheckbox("Check Arcane Intellect", function() return db.readyIntellect ~= false end, function(v) db.readyIntellect = v and true or false end, "Flags missing Arcane Intellect on mana users when a mage is in the group.")
    api:AddCheckbox("Check Blessing of Kings", function() return db.readyKings ~= false end, function(v) db.readyKings = v and true or false end, "Flags missing Blessing of Kings when a paladin is in the group.")
    api:AddCheckbox("Check Blessing of Might", function() return db.readyMight ~= false end, function(v) db.readyMight = v and true or false end, "Flags missing Blessing of Might when a paladin is in the group.")
    api:AddCheckbox("Check Blessing of Wisdom", function() return db.readyWisdom ~= false end, function(v) db.readyWisdom = v and true or false end, "Flags missing Blessing of Wisdom on mana users when a paladin is in the group.")
    api:AddCheckbox("Check Shadow Protection", function() return db.readyShadow == true end, function(v) db.readyShadow = v and true or false end, "Optional. Flags missing Shadow Protection when a priest is in the group.")
    api:AddCheckbox("Check Divine Spirit", function() return db.readySpirit == true end, function(v) db.readySpirit = v and true or false end, "Optional. Flags missing Divine Spirit on mana users when a priest is in the group.")
    api:AddButtonRow("Preview the ready check panel with the current group", "Preview", function()
        if ns.ReadyCheck and ns.ReadyCheck.Start then
            ns.ReadyCheck.Start(true)
        end
    end, "Opens the ready check panel now. Type /xf ready for the same preview.")
end

---------------------------------------------------------------------------
-- XiusCore Registration
---------------------------------------------------------------------------

function Options.Setup()
    if Options.ready then
        return
    end
    local Lib = SettingsLib()
    if not (Lib and Lib.RegisterModule) then
        return
    end
    Lib:RegisterModule({
        id = "Frames",
        title = "Xius Frames",
        menuTitle = "Frames",
        group = "HUD & Combat",
        order = 34,
        slashCommands = { "/xf", "/xframes" },
        hidePageTitle = true,
        noCache = true,
        activeSubTab = "general",
        subTabs = SUB_TABS,
        defaults = Const.DEFAULTS,
        getDB = function()
            return Fn.DB()
        end,
        onResetDefaults = function()
            Fn.ResetDefaults()
            RefreshPage()
        end,
        buildContent = function(_, api, spec, tabId)
            local db = Fn.DB()
            local subTab = tabId or (spec and spec.activeSubTab) or "general"
            if subTab == "layout" then
                BuildLayoutTab(api, db)
            elseif subTab == "clickcast" then
                BuildClickCastTab(api, db)
            elseif subTab == "auras" then
                BuildAurasTab(api, db)
            elseif subTab == "indicators" then
                BuildIndicatorsTab(api, db)
            else
                BuildGeneralTab(api, db)
            end
        end,
    })
    Options.ready = true
end

function Options.Open(subTab)
    local Lib = SettingsLib()
    if Lib and Lib.OpenModule then
        if not Options.ready then
            Options.Setup()
        end
        Lib:OpenModule("Frames", subTab or "general")
    end
end

function Options.OnLoaded()
    Options.Setup()
end
