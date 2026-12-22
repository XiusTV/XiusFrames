--[[
    Xius Frames — Secure Click-Casting Engine
    Configures Left/Right/Middle/Button4/Button5 x None/Shift/Ctrl/Alt on SecureUnitButtonTemplate.
    All secure attribute writes are strictly deferred out of combat.
]]

local _, ns = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local pcall = pcall
local format = string.format

local Const = ns.Const
local State = ns.State
local Fn = ns.Fn
local CC = ns.ClickCast

local rezPartsScratch = {}

CC.BUTTONS = {
    { id = "1", label = "Left Click" },
    { id = "2", label = "Right Click" },
    { id = "3", label = "Middle Click" },
    { id = "4", label = "Button 4" },
    { id = "5", label = "Button 5" },
}

CC.MODIFIERS = {
    { id = "none",  prefix = "",       label = "None" },
    { id = "shift", prefix = "shift-", label = "Shift" },
    { id = "ctrl",  prefix = "ctrl-",  label = "Ctrl" },
    { id = "alt",   prefix = "alt-",   label = "Alt" },
}

CC.ACTIONS = {
    { value = "none",   text = "None" },
    { value = "spell",  text = "Cast Spell" },
    { value = "macro",  text = "Run Macro" },
    { value = "target", text = "Target Unit" },
    { value = "focus",  text = "Focus Unit" },
    { value = "assist", text = "Assist Unit" },
    { value = "menu",   text = "Unit Menu" },
}

function CC.MakeKey(modId, btnId)
    return tostring(modId or "none") .. ":" .. tostring(btnId or "1")
end

function CC.GetBinding(modId, btnId)
    local db = Fn.DB()
    local key = CC.MakeKey(modId, btnId)
    local entry = db.clickCast and db.clickCast[key]
    if type(entry) == "table" then
        return entry.action or "none", entry.value or ""
    end
    return "none", ""
end

function CC.SetBinding(modId, btnId, action, value)
    local db = Fn.DB()
    local key = CC.MakeKey(modId, btnId)
    if not action or action == "none" then
        db.clickCast[key] = nil
    else
        db.clickCast[key] = {
            action = action,
            value = tostring(value or ""),
        }
    end
    CC.ApplyAllButtons()
end

local function BuildSmartRezMacro(spellName)
    local rez = Const.CLASS_REZ_SPELLS[Fn.PlayerClass()]
    if not rez or not spellName or spellName == "" then
        return nil
    end
    Fn.Wipe(rezPartsScratch)
    if rez.combat then
        rezPartsScratch[#rezPartsScratch + 1] = format("[@mouseover,help,dead,combat] %s", rez.combat)
    end
    if rez.normal then
        rezPartsScratch[#rezPartsScratch + 1] = format("[@mouseover,help,dead,nocombat] %s", rez.normal)
    end
    if #rezPartsScratch == 0 then
        return nil
    end
    rezPartsScratch[#rezPartsScratch + 1] = format("[@mouseover] %s", spellName)
    return "/cast " .. table.concat(rezPartsScratch, "; ")
end

local function ApplySlot(btn, prefix, btnId, action, value, smartRez)
    local typeAttr = prefix .. "type" .. btnId
    local spellAttr = prefix .. "spell" .. btnId
    local macroAttr = prefix .. "macro" .. btnId
    local macroTextAttr = prefix .. "macrotext" .. btnId

    btn:SetAttribute(spellAttr, nil)
    btn:SetAttribute(macroAttr, nil)
    btn:SetAttribute(macroTextAttr, nil)

    if action == "target" then
        btn:SetAttribute(typeAttr, "target")
    elseif action == "focus" then
        btn:SetAttribute(typeAttr, "focus")
    elseif action == "assist" then
        btn:SetAttribute(typeAttr, "assist")
    elseif action == "menu" then
        btn:SetAttribute(typeAttr, "togglemenu")
    elseif action == "spell" and value and value ~= "" then
        if smartRez then
            local macroText = BuildSmartRezMacro(value)
            if macroText then
                btn:SetAttribute(typeAttr, "macro")
                btn:SetAttribute(macroTextAttr, macroText)
                return
            end
        end
        btn:SetAttribute(typeAttr, "spell")
        btn:SetAttribute(spellAttr, value)
    elseif action == "macro" and value and value ~= "" then
        btn:SetAttribute(typeAttr, "macro")
        if value:find("\n", 1, true) or value:sub(1, 1) == "/" then
            btn:SetAttribute(macroTextAttr, value)
        else
            btn:SetAttribute(macroAttr, value)
        end
    else
        btn:SetAttribute(typeAttr, nil)
    end
end

function CC.ApplyToButton(btn)
    if not btn or not btn.SetAttribute then
        return
    end
    if Fn.IsCombatLocked() then
        Fn.RunOutOfCombat("clickCast", CC.ApplyAllButtons)
        return
    end
    local db = Fn.DB()
    local smartRez = db.smartRez == true
    btn:RegisterForClicks("AnyUp")
    for m = 1, #CC.MODIFIERS do
        local mod = CC.MODIFIERS[m]
        for b = 1, #CC.BUTTONS do
            local bInfo = CC.BUTTONS[b]
            local action, value = CC.GetBinding(mod.id, bInfo.id)
            pcall(ApplySlot, btn, mod.prefix, bInfo.id, action, value, smartRez)
        end
    end
end

function CC.ApplyAllButtons()
    Fn.RunOutOfCombat("clickCast", function()
        for btn in pairs(State.unitButtons) do
            CC.ApplyToButton(btn)
        end
    end)
end
