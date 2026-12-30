--[[
    Xius Frames — Core initialization, SavedVariables, presets, combat queue, and slash commands.
]]

local addonName, ns = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local floor = math.floor
local min = math.min
local max = math.max
local format = string.format
local lower = string.lower
local issecretvalue = issecretvalue
local issecrettable = issecrettable
local InCombatLockdown = InCombatLockdown
local UnitClass = UnitClass
local RegisterStateDriver = RegisterStateDriver
local UnregisterStateDriver = UnregisterStateDriver
local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
end

ns.Const = {}
ns.State = {
    initialized = false,
    testMode = false,
    testSize = 5,
    unitButtons = {},
    unitMap = {},
    headers = {},
    movers = {},
    blizzHidden = false,
    playerClass = nil,
    svc = {},
}
ns.Fn = {}
ns.ClickCast = {}
ns.Auras = {}
ns.Frames = {}
ns.ReadyCheck = {}
ns.Options = {}

local Const = ns.Const
local State = ns.State
local Fn = ns.Fn

Const.CLASS_DEFAULT_HOTS = {
    PRIEST  = { "Renew", "Power Word: Shield", "Prayer of Mending", "Weakened Soul" },
    DRUID   = { "Rejuvenation", "Regrowth", "Lifebloom", "Wild Growth", "Abolish Poison" },
    SHAMAN  = { "Riptide", "Earth Shield", "Ancestral Fortitude" },
    PALADIN = { "Beacon of Light", "Sacred Shield", "Blessing of Protection", "Blessing of Freedom" },
    MAGE    = { "Amplify Magic", "Dampen Magic" },
    WARLOCK = { "Soulstone Resurrection" },
}

Const.CLASS_REZ_SPELLS = {
    PRIEST  = { normal = "Resurrection" },
    PALADIN = { normal = "Redemption" },
    SHAMAN  = { normal = "Ancestral Spirit" },
    DRUID   = { normal = "Revive", combat = "Rebirth" },
}

Const.CLASS_DISPEL_TYPES = {
    PRIEST  = { Magic = true, Disease = true },
    PALADIN = { Magic = true, Disease = true, Poison = true },
    SHAMAN  = { Disease = true, Poison = true, Curse = true },
    DRUID   = { Curse = true, Poison = true },
    MAGE    = { Curse = true },
    WARLOCK = { Magic = true },
}

Const.DISPEL_COLORS = {
    Magic   = { 0.20, 0.60, 1.00 },
    Curse   = { 0.65, 0.20, 1.00 },
    Disease = { 0.60, 0.40, 0.15 },
    Poison  = { 0.15, 0.78, 0.25 },
}

Const.DEFAULTS = {
    enabled = true,
    hideBlizzardFrames = true,
    locked = true,
    preset = "healer",
    testSize = 5,

    width = 96,
    height = 44,
    spacing = 4,
    groupsPerRow = 5,
    growth = "RIGHT_DOWN",
    scale = 1.0,

    showSolo = true,
    showParty = true,
    showRaid = true,
    showPets = false,
    showTanks = false,
    showPowerBar = true,
    showDruidMana = true,
    druidEnergyMode = "stored",
    powerHeight = 5,
    showRoleIcon = true,
    showRaidMark = true,
    colorMode = "class",
    barTexture = "bantobar",

    anchor = { point = "CENTER", x = 0, y = -160 },
    tankAnchor = { point = "CENTER", x = -280, y = -160 },
    petAnchor = { point = "CENTER", x = 280, y = -160 },

    clickCast = {
        ["none:1"] = { action = "target", value = "" },
        ["none:2"] = { action = "menu", value = "" },
    },
    smartRez = true,
    combatTooltip = false,

    trackedHots = nil,
    debuffMode = "dispellable",
    dispelGlow = {
        Magic = true,
        Curse = true,
        Disease = true,
        Poison = true,
    },
    showHotTimers = true,
    auraNumberSize = 8,
    maxHots = 4,
    maxDebuffs = 2,

    showIncomingHeals = true,
    showAbsorbs = true,
    showAggroGlow = true,
    showRangeFade = true,
    rangeAlpha = 0.40,
    healthText = "percent",
    nameMode = "first",
    nameFontSize = 10,
    hpFontSize = 9,
    nameLength = 16,
    showReadyCheck = true,
    showRezIcon = true,
    readyPanel = true,
    readyKeep = 8,
    readyFood = true,
    readyFlask = true,
    readyElixir = true,
    readyFort = true,
    readyMotw = true,
    readyIntellect = true,
    readyKings = true,
    readyMight = true,
    readyWisdom = true,
    readyShadow = false,
    readySpirit = false,
}

Const.PRESETS = {
    compact = {
        width = 128,
        height = 44,
        spacing = 5,
        groupsPerRow = 1,
        growth = "DOWN_RIGHT",
        scale = 1.0,
        showSolo = true,
        showParty = true,
        showRaid = true,
        showPets = true,
        showTanks = false,
        showPowerBar = true,
        showRoleIcon = true,
        showRaidMark = true,
        colorMode = "class",
        healthText = "percent",
    },
    healer = {
        width = 88,
        height = 42,
        spacing = 3,
        groupsPerRow = 5,
        growth = "RIGHT_DOWN",
        scale = 1.0,
        showSolo = true,
        showParty = true,
        showRaid = true,
        showPets = false,
        showTanks = true,
        showPowerBar = true,
        showRoleIcon = true,
        showRaidMark = true,
        colorMode = "class",
        healthText = "deficit",
    },
    tank = {
        width = 114,
        height = 42,
        spacing = 4,
        groupsPerRow = 4,
        growth = "RIGHT_DOWN",
        scale = 1.0,
        showSolo = true,
        showParty = true,
        showRaid = true,
        showPets = false,
        showTanks = true,
        showPowerBar = true,
        showRoleIcon = true,
        showRaidMark = true,
        colorMode = "dark",
        healthText = "current",
    },
}

---------------------------------------------------------------------------
-- XiusCore Shared Services & Secret-Value Helpers
---------------------------------------------------------------------------

function Fn.Service(name)
    local cached = State.svc[name]
    if cached ~= nil then
        return cached or nil
    end
    local core = _G.XiusCore or _G.XiusUI
    if core and type(core.UseService) == "function" then
        local ok, svc = pcall(core.UseService, core, name)
        if ok and svc then
            State.svc[name] = svc
            return svc
        end
    end
    State.svc[name] = false
    return nil
end

function Fn.Wipe(t)
    if type(t) == "table" then
        wipe(t)
    end
    return t
end

function Fn.IsCombatLocked()
    local gate = Fn.Service("CombatGate")
    if gate and type(gate.InLockdown) == "function" then
        return gate:InLockdown()
    end
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok or Fn.IsSecret(locked) then
        return true
    end
    return locked and true or false
end

function Fn.IsSecret(val)
    if val == nil then
        return false
    end
    local sv = Fn.Service("SecretValue")
    if sv and type(sv.IsSecret) == "function" then
        return sv:IsSecret(val)
    end
    if issecretvalue then
        local ok, s = pcall(issecretvalue, val)
        if not ok or s then
            return true
        end
    end
    if issecrettable and type(val) == "table" then
        local ok, s = pcall(issecrettable, val)
        if not ok or s then
            return true
        end
    end
    return false
end

function Fn.SafeTable(val)
    local sv = Fn.Service("SecretValue")
    if sv and type(sv.SafeTable) == "function" then
        return sv:SafeTable(val)
    end
    if type(val) ~= "table" or Fn.IsSecret(val) then
        return nil
    end
    return val
end

function Fn.SafeNumber(val, fallback)
    local sv = Fn.Service("SecretValue")
    if sv and type(sv.ReadableNumber) == "function" then
        return sv:ReadableNumber(val, fallback)
    end
    if Fn.IsSecret(val) or type(val) ~= "number" then
        return fallback
    end
    return val
end

function Fn.SafeString(val, fallback)
    local sv = Fn.Service("SecretValue")
    if sv and type(sv.SafeString) == "function" then
        return sv:SafeString(val, fallback)
    end
    if Fn.IsSecret(val) or type(val) ~= "string" then
        return fallback
    end
    return val
end

function Fn.SafeBool(val, fallback)
    local sv = Fn.Service("SecretValue")
    if sv and type(sv.ReadableBool) == "function" then
        return sv:ReadableBool(val, fallback)
    end
    if Fn.IsSecret(val) or type(val) ~= "boolean" then
        return fallback
    end
    return val
end

function Fn.SafeSpellInfo(spell)
    if not spell or Fn.IsSecret(spell) then
        return nil, nil, nil
    end
    local sc = Fn.Service("SpellCache")
    if sc then
        local hit = (type(spell) == "number" and sc.GetSpell and sc:GetSpell(spell))
            or (type(spell) == "string" and sc.GetSpellByName and sc:GetSpellByName(spell))
        if type(hit) == "table" and hit.name then
            return hit.name, hit.icon, hit.spellID or hit.id
        end
    end
    if _G.C_Spell and _G.C_Spell.GetSpellInfo then
        local ok, info = pcall(_G.C_Spell.GetSpellInfo, spell)
        info = ok and Fn.SafeTable(info) or nil
        if info then
            local name = Fn.SafeString(info.name)
            local icon = Fn.SafeNumber(info.iconID) or Fn.SafeString(info.iconID)
            local id = Fn.SafeNumber(info.spellID)
            if name then
                return name, icon, id
            end
        end
    end
    if type(_G.GetSpellInfo) == "function" then
        local ok, name, _, icon, _, _, _, id = pcall(_G.GetSpellInfo, spell)
        if ok then
            name = Fn.SafeString(name)
            icon = Fn.SafeNumber(icon) or Fn.SafeString(icon)
            id = Fn.SafeNumber(id)
            if name then
                return name, icon, id
            end
        end
    end
    return nil, nil, nil
end

function Fn.PlayerClass()
    if State.playerClass then
        return State.playerClass
    end
    local spec = Fn.Service("SpecTracker")
    if spec and type(spec.GetSnapshot) == "function" then
        local ok, snap = pcall(spec.GetSnapshot, spec)
        local cf = ok and type(snap) == "table" and Fn.SafeString(snap.classFile) or nil
        if cf and cf ~= "" then
            State.playerClass = cf
            return cf
        end
    end
    if type(UnitClass) == "function" then
        local ok, _, classFile = pcall(UnitClass, "player")
        classFile = ok and Fn.SafeString(classFile) or nil
        if classFile and classFile ~= "" then
            State.playerClass = classFile
        end
    end
    return State.playerClass or "PRIEST"
end

function Fn.Print(msg)
    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100Xius Frames:|r " .. tostring(msg))
    end
end

function Fn.DeepCopy(src)
    if type(src) ~= "table" then
        return src
    end
    local dst = {}
    for k, v in pairs(src) do
        dst[k] = Fn.DeepCopy(v)
    end
    return dst
end

local function FillDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil then
            dst[k] = Fn.DeepCopy(v)
        elseif type(v) == "table" and type(dst[k]) == "table" then
            if k ~= "clickCast" and k ~= "trackedHots" then
                FillDefaults(dst[k], v)
            end
        end
    end
end

function Fn.DB()
    if type(_G.XiusFramesDB) ~= "table" then
        _G.XiusFramesDB = {}
    end
    local db = _G.XiusFramesDB
    FillDefaults(db, Const.DEFAULTS)
    if type(db.trackedHots) ~= "table" then
        local defaults = Const.CLASS_DEFAULT_HOTS[Fn.PlayerClass()] or { "Renew", "Rejuvenation", "Riptide" }
        db.trackedHots = Fn.DeepCopy(defaults)
    end
    if type(db.clickCast) ~= "table" then
        db.clickCast = Fn.DeepCopy(Const.DEFAULTS.clickCast)
    end
    return db
end

function Fn.ResetDefaults()
    _G.XiusFramesDB = Fn.DeepCopy(Const.DEFAULTS)
    local defaults = Const.CLASS_DEFAULT_HOTS[Fn.PlayerClass()] or { "Renew", "Rejuvenation", "Riptide" }
    _G.XiusFramesDB.trackedHots = Fn.DeepCopy(defaults)
    Fn.ApplyAll()
    Fn.Print("Settings reset to defaults.")
end

function Fn.ApplyPreset(presetKey)
    local p = Const.PRESETS[presetKey]
    if not p then
        return
    end
    local db = Fn.DB()
    db.preset = presetKey
    for k, v in pairs(p) do
        db[k] = Fn.DeepCopy(v)
    end
    Fn.ApplyAll()
end

---------------------------------------------------------------------------
-- Combat-Safe Update Queue (delegated to XiusCore CombatGate)
---------------------------------------------------------------------------

function Fn.RunOutOfCombat(key, fn)
    if type(fn) ~= "function" then
        return
    end
    local gate = Fn.Service("CombatGate")
    if gate and type(gate.Defer) == "function" then
        gate:Defer("XiusFrames:" .. tostring(key or "work"), fn)
        return
    end
    if not Fn.IsCombatLocked() then
        fn()
    end
end

---------------------------------------------------------------------------
-- Blizzard Party/Raid Frame Hiding (Combat-Safe)
---------------------------------------------------------------------------

local BLIZZ_GROUP_FRAMES = {
    "CompactRaidFrameManager",
    "CompactRaidFrameContainer",
    "CompactPartyFrame",
    "PartyFrame",
    "PartyMemberFrame1",
    "PartyMemberFrame2",
    "PartyMemberFrame3",
    "PartyMemberFrame4",
}

function Fn.SyncBlizzardFrames()
    Fn.RunOutOfCombat("blizzFrames", function()
        local db = Fn.DB()
        local hide = db.enabled ~= false and db.hideBlizzardFrames == true
        if not hide and not State.blizzHidden then
            return
        end
        for i = 1, #BLIZZ_GROUP_FRAMES do
            local frame = _G[BLIZZ_GROUP_FRAMES[i]]
            if frame then
                if hide then
                    if type(RegisterStateDriver) == "function" then
                        pcall(RegisterStateDriver, frame, "visibility", "hide")
                    end
                    if frame.SetAlpha then
                        pcall(frame.SetAlpha, frame, 0)
                    end
                else
                    if type(UnregisterStateDriver) == "function" then
                        pcall(UnregisterStateDriver, frame, "visibility")
                    end
                    if frame.SetAlpha then
                        pcall(frame.SetAlpha, frame, 1)
                    end
                end
            end
        end
        State.blizzHidden = hide
    end)
end

---------------------------------------------------------------------------
-- Unified Refresh & Test Mode
---------------------------------------------------------------------------

function Fn.SetTestMode(enabled, size)
    State.testMode = enabled and true or false
    if size then
        State.testSize = size
        Fn.DB().testSize = size
    else
        State.testSize = Fn.DB().testSize or 5
    end
    if ns.Frames and ns.Frames.RefreshTestMode then
        ns.Frames.RefreshTestMode()
    end
end

function Fn.SetLocked(locked)
    local db = Fn.DB()
    db.locked = locked and true or false
    if ns.Frames and ns.Frames.UpdateMovers then
        ns.Frames.UpdateMovers()
    end
end

function Fn.ApplyAll()
    Fn.SyncBlizzardFrames()
    if ns.Frames and ns.Frames.SyncRuntimeEvents then
        ns.Frames.SyncRuntimeEvents()
    end
    if ns.Frames and ns.Frames.ApplyLayout then
        ns.Frames.ApplyLayout()
    end
    if ns.ClickCast and ns.ClickCast.ApplyAllButtons then
        ns.ClickCast.ApplyAllButtons()
    end
    if ns.Frames and ns.Frames.RefreshAllUnits then
        ns.Frames.RefreshAllUnits()
    end
    if ns.Frames and ns.Frames.UpdateMovers then
        ns.Frames.UpdateMovers()
    end
    if State.testMode and ns.Frames and ns.Frames.RefreshTestMode then
        ns.Frames.RefreshTestMode()
    end
end

---------------------------------------------------------------------------
-- Centralized XiusCore Events & Slash Commands
---------------------------------------------------------------------------

local function OnAddonLoaded(_, name)
    if name ~= addonName then
        return
    end
    Fn.DB()
    if ns.Options and ns.Options.OnLoaded then
        ns.Options.OnLoaded()
    end
end

local function OnPlayerLogin()
    State.initialized = true
    Fn.DB()
    -- Activate shared XiusCore services on login (CombatGate, RosterBus, SecretValue, AuraCache).
    Fn.Service("SecretValue")
    Fn.Service("CombatGate")
    Fn.Service("RosterBus")
    Fn.Service("AuraCache")
    if ns.Options and ns.Options.Setup then
        ns.Options.Setup()
    end
    if ns.Frames and ns.Frames.Init then
        ns.Frames.Init()
    end
    if ns.ReadyCheck and ns.ReadyCheck.Init then
        ns.ReadyCheck.Init()
    end
    local core = _G.XiusCore or _G.XiusUI
    if core and type(core.RegisterCallback) == "function" then
        core:RegisterCallback("XIUS_ROSTER_UPDATED", ns, function()
            if not State.testMode and Fn.DB().enabled ~= false and ns.Frames then
                if ns.Frames.HandleRosterUpdate then
                    ns.Frames.HandleRosterUpdate()
                else
                    if ns.Frames.ScanAllHeaders then
                        ns.Frames.ScanAllHeaders()
                    end
                    if ns.Frames.RefreshAllUnits then
                        ns.Frames.RefreshAllUnits()
                    end
                end
            end
        end)
        core:RegisterCallback("XIUS_UNIT_AURA_UPDATED", ns, function(_, unit)
            if State.testMode or Fn.DB().enabled == false or not unit or not ns.Auras then
                return
            end
            unit = Fn.SafeString(unit)
            if not unit then
                return
            end
            if ns.Frames and ns.Frames.DispatchUnitAura then
                ns.Frames.DispatchUnitAura(unit)
            end
        end)
    end
    Fn.ApplyAll()
end

local core = _G.XiusCore or _G.XiusUI
if core and type(core.RegisterEvent) == "function" then
    core:RegisterEvent("ADDON_LOADED", OnAddonLoaded)
    core:RegisterEvent("PLAYER_LOGIN", OnPlayerLogin)
end

if _G.SlashCmdList then
    _G.SLASH_XIUSFRAMES1 = "/xf"
    _G.SLASH_XIUSFRAMES2 = "/xframes"
    _G.SlashCmdList.XIUSFRAMES = function(msg)
        local cmd = lower((msg or ""):match("^%s*(%S*)") or "")
        if cmd == "test" then
            Fn.SetTestMode(not State.testMode)
            Fn.Print(State.testMode and ("Test Mode enabled (" .. tostring(State.testSize) .. " units).") or "Test Mode disabled.")
        elseif cmd == "unlock" then
            Fn.SetLocked(false)
            Fn.Print("Frame anchors unlocked. Drag to reposition, then type /xf lock.")
        elseif cmd == "lock" then
            Fn.SetLocked(true)
            Fn.Print("Frame anchors locked.")
        elseif cmd == "ready" then
            if ns.ReadyCheck and ns.ReadyCheck.Start then
                ns.ReadyCheck.Start(true)
            end
        elseif cmd == "reset" then
            Fn.ResetDefaults()
        elseif ns.Options and ns.Options.Open then
            ns.Options.Open("general")
        end
    end
end
