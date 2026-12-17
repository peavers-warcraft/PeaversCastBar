local addonName, PCB = ...

--------------------------------------------------------------------------------
-- Edit Mode
--
-- Four cast bars, each registered as its own Edit Mode frame, so selecting one
-- gives you that bar's settings rather than a picker for which bar you meant.
--
-- Two things are particular to this addon.
--
-- The bars are plain unprotected frames that already know how to drag
-- themselves, so unlike the unit frames there is no mover to register in their
-- place - the bar itself goes in, and its own drag handlers come off while Edit
-- Mode owns it.
--
-- And a bar pinned to the Cooldown Manager has no free position at all: it
-- takes its place and its width from that frame. Edit Mode cannot move such a
-- bar, so the position settings hide themselves while it is pinned rather than
-- offering a drag that would be silently undone on the next layout.
--------------------------------------------------------------------------------

local PeaversCommons = _G.PeaversCommons

local EditMode = {}
PCB.EditMode = EditMode

--------------------------------------------------------------------------------
-- Applying a change
--------------------------------------------------------------------------------

function PCB.ApplySetting()
    if PCB.Core and PCB.Core.ApplyConfig then
        PCB.Core:ApplyConfig()
    end
end

--------------------------------------------------------------------------------
-- Groups
--
-- Appearance and the cast colours are addon-wide - one look for all four bars -
-- so they are marked global and read from the config itself rather than from
-- the selected bar's slice of it. They appear on every bar's panel because they
-- are the same settings whichever bar you have selected.
--------------------------------------------------------------------------------

EditMode.SECTIONS = {
    { key = "bar", label = "Bar" },
    { key = "position", label = "Position" },
    { key = "cooldown", label = "Cooldown Manager" },
    { key = "contents", label = "Contents" },
    { key = "appearance", label = "Appearance (All Bars)" },
    { key = "colors", label = "Colours (All Bars)" },
    -- The rows docked under your own bar.
    { key = "docked", label = "Under Your Cast Bar" },
}

-- A bar taking its place from the Cooldown Manager has no position of its own.
--
-- Only where there IS a Cooldown Manager, though. On a client without one -
-- Forever, or Classic - the section that would untick these is dropped (see
-- SectionsForClient), and the bar already falls back to its own width and
-- position at runtime. Hiding the rows there too would leave an empty Position
-- box and a missing Width slider with no way to get either back, which is what
-- a PeaversUI Standard layout, or a profile carried over from retail, produced.
local function CooldownManagerInEffect()
    return PCB.CooldownManager:IsSupported()
end

local function WhenFree(cfg)
    return cfg.anchorToCooldownManager and CooldownManagerInEffect()
end

local function WhenMatched(cfg)
    return cfg.matchCooldownManager and CooldownManagerInEffect()
end

EditMode.ENTRIES = {
    ------------------------------------------------------------------- bar ---
    {
        key = "enabled", label = "Enabled", kind = "checkbox", section = "bar",
        desc = "Off leaves this unit's cast bar to Blizzard.",
    },
    {
        key = "width", label = "Width", kind = "slider", section = "bar",
        min = 80, max = 500, step = 2, unit = "px",
        -- Width comes from the Cooldown Manager when matched to it.
        hidden = WhenMatched,
    },
    {
        key = "height", label = "Height", kind = "slider", section = "bar",
        min = 8, max = 60, step = 1, unit = "px",
    },
    {
        key = "hideBlizzard", label = "Hide Blizzard's Cast Bar", kind = "checkbox",
        section = "bar", default = true,
    },

    -------------------------------------------------------------- position ---
    {
        key = "framePoint", label = "Anchor", kind = "dropdown", section = "position",
        fallback = "CENTER", hidden = WhenFree,
        values = {
            { value = "CENTER", label = "Centre" },
            { value = "TOP", label = "Top" },
            { value = "BOTTOM", label = "Bottom" },
            { value = "TOPLEFT", label = "Top left" },
            { value = "TOPRIGHT", label = "Top right" },
            { value = "BOTTOMLEFT", label = "Bottom left" },
            { value = "BOTTOMRIGHT", label = "Bottom right" },
        },
    },
    { key = "frameX", label = "X Offset", kind = "number", section = "position",
      default = 0, hidden = WhenFree },
    { key = "frameY", label = "Y Offset", kind = "number", section = "position",
      default = 0, hidden = WhenFree },

    -------------------------------------------------------------- cooldown ---
    {
        key = "matchCooldownManager", label = "Match Its Width", kind = "checkbox",
        section = "cooldown", default = false, revealsOthers = true,
        desc = "Takes the bar's width from the Cooldown Manager so the two line up.",
    },
    {
        key = "anchorToCooldownManager", label = "Pin To It", kind = "checkbox",
        section = "cooldown", default = false, revealsOthers = true,
        desc = "Pins the bar to the Cooldown Manager. Edit Mode cannot move a bar "
            .. "that is pinned.",
    },
    {
        key = "cooldownManagerFrame", label = "Which Viewer", kind = "dropdown",
        section = "cooldown", fallback = "EssentialCooldownViewer",
        hidden = function(cfg)
            return not (cfg.matchCooldownManager or cfg.anchorToCooldownManager)
        end,
        values = {
            { value = "EssentialCooldownViewer", label = "Essential" },
            { value = "UtilityCooldownViewer", label = "Utility" },
            { value = "BuffIconCooldownViewer", label = "Buff icons" },
            { value = "BuffBarCooldownViewer", label = "Buff bars" },
        },
    },
    {
        key = "anchorSide", label = "Which Side", kind = "dropdown", section = "cooldown",
        fallback = "BOTTOM",
        hidden = function(cfg) return not cfg.anchorToCooldownManager end,
        values = {
            { value = "TOP", label = "Above it" },
            { value = "BOTTOM", label = "Below it" },
        },
    },
    {
        key = "anchorGap", label = "Gap", kind = "slider", section = "cooldown",
        min = 0, max = 40, step = 1, unit = "px", default = 6,
        hidden = function(cfg) return not cfg.anchorToCooldownManager end,
    },

    -------------------------------------------------------------- contents ---
    {
        key = "showIcon", label = "Show The Spell Icon", kind = "checkbox",
        section = "contents", default = true, revealsOthers = true,
    },
    {
        key = "iconSide", label = "Icon Side", kind = "dropdown", section = "contents",
        fallback = "LEFT", hidden = function(cfg) return not cfg.showIcon end,
        values = {
            { value = "LEFT", label = "Left of the bar" },
            { value = "RIGHT", label = "Right of the bar" },
        },
    },
    {
        key = "showSpellName", label = "Show The Spell Name", kind = "checkbox",
        section = "contents", default = true,
    },
    {
        key = "showCastTime", label = "Show The Cast Time", kind = "checkbox",
        section = "contents", default = true,
    },

    ------------------------------------------------------------ appearance ---
    -- One look for all four bars.
    { key = "barTexture", section = "appearance", global = true, height = 300 },
    { key = "fontFace", section = "appearance", global = true, height = 300 },
    { key = "fontSize", section = "appearance", global = true },
    { key = "fontOutline", section = "appearance", global = true },
    { key = "bgColor", section = "appearance", global = true },
    { key = "bgAlpha", section = "appearance", global = true },
    {
        key = "barBgColor", label = "Empty Bar Colour", kind = "color",
        section = "appearance", global = true, default = { r = 0.10, g = 0.10, b = 0.12 },
    },
    {
        key = "barBgAlpha", label = "Empty Bar Opacity", kind = "slider",
        section = "appearance", global = true,
        min = 0, max = 1, step = 0.05, unit = "percent", default = 0.6,
    },
    {
        key = "borderColor", label = "Border Colour", kind = "color",
        section = "appearance", global = true, default = { r = 0, g = 0, b = 0 },
    },
    {
        key = "borderAlpha", label = "Border Opacity", kind = "slider",
        section = "appearance", global = true,
        min = 0, max = 1, step = 0.05, unit = "percent", default = 1,
    },
    {
        key = "textColor", label = "Text Colour", kind = "color",
        section = "appearance", global = true, default = { r = 1, g = 1, b = 1 },
    },
    {
        key = "frameStrata", label = "Layer", kind = "dropdown",
        section = "appearance", global = true, fallback = "MEDIUM",
        desc = "Which layer the bars sit on, if something else is covering them.",
        values = {
            { value = "LOW", label = "Low" },
            { value = "MEDIUM", label = "Medium" },
            { value = "HIGH", label = "High" },
            { value = "DIALOG", label = "Dialog" },
        },
    },

    ---------------------------------------------------------------- colors ---
    {
        key = "castColor", label = "Casting", kind = "color", section = "colors",
        global = true, default = { r = 0.35, g = 0.55, b = 0.95 },
    },
    {
        key = "channelColor", label = "Channelling", kind = "color", section = "colors",
        global = true, default = { r = 0.30, g = 0.70, b = 0.90 },
    },
    {
        key = "uninterruptibleColor", label = "Uninterruptible", kind = "color",
        section = "colors", global = true, default = { r = 0.60, g = 0.60, b = 0.60 },
    },
    {
        key = "failedColor", label = "Failed", kind = "color", section = "colors",
        global = true, default = { r = 0.85, g = 0.25, b = 0.25 },
    },
    {
        key = "showSpark", label = "Show The Spark", kind = "checkbox",
        section = "colors", global = true, default = true,
    },
    {
        key = "showLatency", label = "Show Latency", kind = "checkbox",
        section = "colors", global = true, default = true, revealsOthers = true,
        desc = "The band at the end of your own cast bar showing where the spell "
            .. "is already committed.",
    },
    {
        key = "latencyColor", label = "Latency Colour", kind = "color",
        section = "colors", global = true, default = { r = 0.90, g = 0.20, b = 0.20 },
        hidden = function(cfg) return not cfg.showLatency end,
    },
    {
        key = "latencyAlpha", label = "Latency Opacity", kind = "slider",
        section = "colors", global = true,
        min = 0, max = 1, step = 0.05, unit = "percent", default = 0.5,
        hidden = function(cfg) return not cfg.showLatency end,
    },
    {
        key = "showFlightTimer", label = "Show Flight Paths", kind = "checkbox",
        section = "colors", global = true, default = true, revealsOthers = true,
        needs = "FlightTimer",
        desc = "Your own cast bar shows the destination and the time left while "
            .. "you are on a flight path. A route you have not flown yet counts "
            .. "down from an estimate, marked with a ~, until you land.",
    },
    {
        key = "flightColor", label = "Flight Colour", kind = "color",
        section = "colors", global = true, default = { r = 0.85, g = 0.70, b = 0.30 },
        needs = "FlightTimer",
        hidden = function(cfg) return not cfg.showFlightTimer end,
    },

    ---------------------------------------------------------------- docked ---
    -- Rows under your own cast bar. Each entry names the module that has to be
    -- supported on this client for it to be offered (see EntriesForClient).
    {
        key = "showFiveSecondRule", label = "Show The Five-Second Rule", kind = "checkbox",
        section = "docked", global = true, default = true, revealsOthers = true,
        needs = "FiveSecondRule",
        desc = "A thin bar under your own cast bar that runs out over "
            .. "the five seconds after a spell that costs mana, while your mana "
            .. "regen is down.",
    },
    {
        key = "showFiveSecondRuleTime", label = "Five-Second Rule Seconds", kind = "checkbox",
        section = "docked", global = true, default = true, needs = "FiveSecondRule",
        desc = "The seconds left, beside the bar.",
        hidden = function(cfg) return not cfg.showFiveSecondRule end,
    },
    {
        key = "fiveSecondRuleColor", label = "Five-Second Rule Colour", kind = "color",
        section = "docked", global = true, default = { r = 1, g = 0.82, b = 0.2 },
        needs = "FiveSecondRule",
        hidden = function(cfg) return not cfg.showFiveSecondRule end,
    },
    {
        key = "showSwingTimer", label = "Show The Swing Timer", kind = "checkbox",
        section = "docked", global = true, default = true, revealsOthers = true,
        needs = "SwingTimer",
        desc = "Thin bars under your own cast bar that fill up to your next "
            .. "auto attack, one for each weapon.",
    },
    {
        key = "showSwingTimerOffHand", label = "Off Hand", kind = "checkbox",
        section = "docked", global = true, default = true, needs = "SwingTimer",
        desc = "A row for your off-hand weapon, when you have one.",
        hidden = function(cfg) return not cfg.showSwingTimer end,
    },
    {
        key = "showSwingTimerRanged", label = "Ranged", kind = "checkbox",
        section = "docked", global = true, default = true, needs = "SwingTimer",
        desc = "A row for your ranged weapon or wand, when you have one.",
        hidden = function(cfg) return not cfg.showSwingTimer end,
    },
    {
        key = "showSwingTimerTime", label = "Swing Timer Seconds", kind = "checkbox",
        section = "docked", global = true, default = false, needs = "SwingTimer",
        desc = "The seconds to the next swing, beside each row.",
        hidden = function(cfg) return not cfg.showSwingTimer end,
    },
    {
        key = "swingTimerColor", label = "Melee Swing Colour", kind = "color",
        section = "docked", global = true, default = { r = 0.85, g = 0.85, b = 0.85 },
        needs = "SwingTimer",
        desc = "The off hand uses a darker shade of it.",
        hidden = function(cfg) return not cfg.showSwingTimer end,
    },
    {
        key = "swingTimerRangedColor", label = "Ranged Swing Colour", kind = "color",
        section = "docked", global = true, default = { r = 0.55, g = 0.80, b = 0.45 },
        needs = "SwingTimer",
        hidden = function(cfg) return not cfg.showSwingTimer end,
    },
    {
        key = "showCombatBar", label = "Show In Combat", kind = "checkbox",
        section = "docked", global = true, default = true, revealsOthers = true,
        needs = "CombatBar",
        desc = "A thin bar under your own cast bar for as long as you are in "
            .. "combat. When it goes, you can drink or mount.",
    },
    {
        key = "showCombatBarText", label = "In Combat Label", kind = "checkbox",
        section = "docked", global = true, default = true, needs = "CombatBar",
        desc = "\"In combat\" beside the bar.",
        hidden = function(cfg) return not cfg.showCombatBar end,
    },
    {
        key = "combatBarColor", label = "In Combat Colour", kind = "color",
        section = "docked", global = true, default = { r = 0.85, g = 0.25, b = 0.25 },
        needs = "CombatBar",
        hidden = function(cfg) return not cfg.showCombatBar end,
    },
}

--------------------------------------------------------------------------------
-- Registration
--------------------------------------------------------------------------------

-- Whether the module an entry or section needs works on this client.
local function Supported(moduleName)
    local module = PCB[moduleName]
    return module ~= nil and module.supported == true
end

-- The sections this client has any use for.
--
-- The Cooldown Manager section goes whole where there is no Cooldown Manager.
-- Its settings are still honoured - a bar falls back to its own width and
-- position - but the controls would be four choices that visibly do nothing.
-- Dropped rather than hidden row by row, because a schema groups rows into
-- sections before either surface asks which are hidden, so hiding all four would
-- leave an empty heading behind. Retail is untouched.
--
-- The docked section goes the same way on a client with none of its rows. The
-- in-combat row works everywhere, so in practice it always stays.
local function SectionsForClient(sections)
    local hasCooldownManager = PCB.CooldownManager:IsSupported()
    local hasDocked = Supported("FiveSecondRule") or Supported("SwingTimer")
        or Supported("CombatBar")

    local out = {}
    for _, section in ipairs(sections) do
        local keep = true
        if section.key == "cooldown" then keep = hasCooldownManager end
        if section.key == "docked" then keep = hasDocked end
        if keep then
            out[#out + 1] = section
        end
    end
    return out
end

-- The docked rows' settings, only where the client has what they show.
-- Elsewhere they would be controls for a bar that never appears.
local function EntriesForClient(entries)
    local out = {}
    for _, entry in ipairs(entries) do
        if not entry.needs or Supported(entry.needs) then
            out[#out + 1] = entry
        end
    end
    return out
end

function EditMode:BuildSchema()
    if self.schema then return self.schema end

    self.schema = PeaversCommons.SettingsSchema:New({
        config = PCB.Config,
        sections = SectionsForClient(self.SECTIONS),
        entries = EntriesForClient(self.ENTRIES),
        scope = function(config, unitKey) return config:GetUnit(unitKey) or {} end,
        scopeDefaults = function(config, unitKey)
            local units = config.defaults and config.defaults.units
            return units and units[unitKey] or {}
        end,
        apply = function() PCB.ApplySetting() end,
    })

    return self.schema
end

-- Edit Mode reports an anchor point and an offset, which is what this addon
-- already stores - including the relative point, which it keeps separately
-- because StopMovingOrSizing is free to leave a frame anchored by a different
-- corner than it started on.
local function SavePosition(unitKey)
    return function(frame, point, x, y)
        local unitCfg = PCB.Config:GetUnit(unitKey)
        if not unitCfg then return end

        local _, _, relativePoint = frame:GetPoint()
        unitCfg.framePoint = point
        unitCfg.frameRelativePoint = relativePoint or point
        unitCfg.frameX = x
        unitCfg.frameY = y
        PCB.Config:Save()
    end
end

function EditMode:Register()
    if not PeaversCommons.EditMode or not PeaversCommons.EditMode.available then
        return false
    end
    if not (PCB.Core and PCB.Core.bars) then return false end
    if self.registered then return true end

    local schema = self:BuildSchema()

    for _, unit in ipairs(PCB.Units) do
        local bar = PCB.Core.bars[unit.key]
        local unitCfg = PCB.Config:GetUnit(unit.key)

        if bar and bar.frame and unitCfg then
            PeaversCommons.EditMode:Register({
                frame = bar.frame,
                name = "Peavers Cast Bar - " .. unit.label,
                schema = schema,
                context = unit.key,
                default = {
                    point = unitCfg.framePoint or "CENTER",
                    x = unitCfg.frameX or 0,
                    y = unitCfg.frameY or 0,
                },
                onPositionChanged = SavePosition(unit.key),

                onEnter = function(frame)
                    -- The bar drags itself when unlocked, and Edit Mode drags it
                    -- through its own overlay; both at once means two systems
                    -- answering one drag.
                    frame:RegisterForDrag()
                    frame:SetScript("OnDragStart", nil)
                    frame:SetScript("OnDragStop", nil)
                    -- A bar only appears while something is casting, and a
                    -- hidden frame takes its own Edit Mode handle down with it.
                    frame:Show()
                end,
                onExit = function()
                    PCB.ApplySetting()
                end,
            })
        end
    end

    self.registered = true
    return true
end

return EditMode
