local addonName, PCB = ...

--------------------------------------------------------------------------------
-- SwingTimer
--
-- Main hand, off hand and ranged auto-attack timers, each a docked row under
-- the player's cast bar (see DockBar), under the five-second rule's row.
--
-- WoW Forever only. Addons cannot read the combat log there, which is what a
-- swing timer is normally built on, but the client has its own swing API for
-- exactly this (Blizzard_SwingTimer, its own Edit Mode swing timer): the
-- PLAYER_SWING event fires as each swing lands, with that swing's duration and
-- whether it was the main hand, off hand or ranged one. UnitAttackSpeed says
-- which of those the player has a weapon for. Classic Era and Anniversary have
-- neither, and retail has no swing timer to show.
--
-- Rows are given to the weapons the player has, not to the swings running, so
-- nothing moves in a fight: a row is only re-placed when the weapons change.
-- A row is drawn only while its swing runs, with one SetValue a frame, and the
-- OnUpdate is attached only for that time; nothing runs between swings.
--------------------------------------------------------------------------------

local Secret = PCB.Secret
local IsSecret = Secret.IsSecret
local Number = Secret.Number
local Safe = Secret.Safe
local DockBar = PCB.DockBar

local SwingTimer = {}
PCB.SwingTimer = SwingTimer

SwingTimer.supported = type(_G.C_SwingTimer) == "table"

local FILL_HEIGHT = 4
local DEFAULT_COLOR = { r = 0.85, g = 0.85, b = 0.85 }
local DEFAULT_RANGED_COLOR = { r = 0.55, g = 0.80, b = 0.45 }
local OFF_HAND_SHADE = 0.75 -- the off hand is the main hand's colour, darker

local SwingType = (Enum and rawget(Enum, "PlayerSwingType")) or {}

-- In row order. `speed` is the UnitAttackSpeed return for the weapon;
-- `setting` is the switch for the row, nil for the main hand, which has its
-- row whenever the swing timer is on (an unarmed character still swings).
SwingTimer.TYPES = {
    { key = "mainhand", swingType = SwingType.MainHand or 0, speed = 1 },
    { key = "offhand", swingType = SwingType.OffHand or 1, speed = 2,
      setting = "showSwingTimerOffHand" },
    { key = "ranged", swingType = SwingType.Ranged or 2, speed = 3,
      setting = "showSwingTimerRanged" },
}
local TYPES = SwingTimer.TYPES

--------------------------------------------------------------------------------
-- Weapons
--------------------------------------------------------------------------------

-- Which weapons the player has, and their speeds, from UnitAttackSpeed. In
-- combat the speeds can be secret; then the last readable answer stands.
SwingTimer.equipped = { mainhand = true }
SwingTimer.speeds = {}

function SwingTimer:ReadWeapons()
    local speeds = { Safe(UnitAttackSpeed, "player") }
    local changed = false
    for _, kind in ipairs(TYPES) do
        local raw = speeds[kind.speed]
        if not IsSecret(raw) then
            local speed = Number(raw)
            local has = kind.key == "mainhand" or (speed ~= nil and speed > 0)
            if speed and speed > 0 then self.speeds[kind.key] = speed end
            if self.equipped[kind.key] ~= has then
                self.equipped[kind.key] = has
                changed = true
            end
        end
    end
    return changed
end

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

function SwingTimer:Create()
    if self.rows then return end

    self.rows = {}
    for _, kind in ipairs(TYPES) do
        local row = DockBar.New(nil)
        row.kind = kind
        row.onUpdate = function() self:UpdateRow(row, GetTime()) end
        self.rows[kind.key] = row
    end

    local events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_SWING" then
            self:OnSwing(...)
        elseif self:ReadWeapons() and PCB.Core and PCB.Core.ApplyDocked then
            -- A weapon came or went: the rows are given out again.
            PCB.Core:ApplyDocked()
        end
    end)
    self.events = events
end

--------------------------------------------------------------------------------
-- Config
--------------------------------------------------------------------------------

-- Lay the rows out `offset` pixels under the player cast bar. Returns the
-- height they take.
function SwingTimer:Apply(appearance, bar, unitCfg, unlocked, offset)
    if not self.supported then return 0 end
    self:Create()

    local active = appearance.showSwingTimer ~= false
        and bar ~= nil and unitCfg ~= nil and unitCfg.enabled == true
    self.active = active
    self.showTime = appearance.showSwingTimerTime == true

    self.events:UnregisterAllEvents()
    if not active then
        for _, row in pairs(self.rows) do self:StopRow(row) end
        return 0
    end
    self.events:RegisterEvent("PLAYER_SWING")
    self.events:RegisterUnitEvent("UNIT_ATTACK_SPEED", "player")
    self.events:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
    self:ReadWeapons()

    local mr, mg, mb = DockBar.Color(appearance.swingTimerColor, DEFAULT_COLOR)
    local rr, rg, rb = DockBar.Color(appearance.swingTimerRangedColor, DEFAULT_RANGED_COLOR)

    local used = 0
    for _, kind in ipairs(TYPES) do
        local row = self.rows[kind.key]
        local wanted = (kind.setting == nil or appearance[kind.setting] ~= false)
            and self.equipped[kind.key] == true
        row.inUse = wanted

        if wanted then
            used = used + row:Place(bar.frame, (offset or 0) + used, FILL_HEIGHT)
            if kind.key == "ranged" then
                row:Style(appearance, rr, rg, rb, self.showTime)
            elseif kind.key == "offhand" then
                row:Style(appearance, mr * OFF_HAND_SHADE, mg * OFF_HAND_SHADE,
                    mb * OFF_HAND_SHADE, self.showTime)
            else
                row:Style(appearance, mr, mg, mb, self.showTime)
            end

            if unlocked then
                self:PreviewRow(row)
            elseif row.previewing then
                self:StopRow(row)
            end
        else
            self:StopRow(row)
        end
    end
    return used
end

--------------------------------------------------------------------------------
-- Swings
--------------------------------------------------------------------------------

function SwingTimer:RowFor(swingType)
    if IsSecret(swingType) then return nil end
    for _, kind in ipairs(TYPES) do
        if kind.swingType == swingType then return self.rows[kind.key] end
    end
    return nil
end

-- PLAYER_SWING: a swing just went off; the next one is `duration` away.
function SwingTimer:OnSwing(duration, swingType)
    if not self.active then return false end
    local row = self:RowFor(swingType)
    if not row or not row.inUse or row.previewing then return false end

    -- A duration that cannot be read falls back to the weapon's last readable
    -- speed rather than to a guess.
    local seconds = Number(duration) or self.speeds[row.kind.key]
    if not seconds or seconds <= 0 then return false end

    self:StartRow(row, GetTime(), seconds)
    return true
end

function SwingTimer:StartRow(row, now, seconds)
    row.duration = seconds
    row.endTime = now + seconds
    row.lastTenths = nil
    row.frame:Show()
    if not row.running then
        row.running = true
        row.frame:SetScript("OnUpdate", row.onUpdate)
    end
    self:UpdateRow(row, now)
end

-- Fills as the next swing comes up. Returns false once the swing has landed.
function SwingTimer:UpdateRow(row, now)
    local remaining = (row.endTime or 0) - now
    if remaining <= 0 or not row.duration then
        self:StopRow(row)
        return false
    end

    row.strip:SetValue((row.duration - remaining) / row.duration)
    if self.showTime then
        local tenths = math.floor(remaining * 10)
        if tenths ~= row.lastTenths then
            row.lastTenths = tenths
            row.text:SetText(string.format("%.1f", tenths / 10))
        end
    end
    return true
end

function SwingTimer:StopRow(row)
    row.previewing = false
    row.duration = nil
    row.endTime = nil
    row.lastTenths = nil
    if row.running then
        row.running = false
        row.frame:SetScript("OnUpdate", nil)
    end
    row.frame:Hide()
end

function SwingTimer:PreviewRow(row)
    self:StopRow(row)
    row.previewing = true
    row.strip:SetValue(0.4)
    row.text:SetText("1.6")
    row.frame:Show()
end

return SwingTimer
