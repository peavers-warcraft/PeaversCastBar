local addonName, PCB = ...

--------------------------------------------------------------------------------
-- CombatBar
--
-- A docked row under the player's cast bar (see DockBar), under the five-second
-- rule and the swing timers, shown for exactly as long as the player is in
-- combat. Its going away is the point: that is the moment you can drink, eat or
-- mount again.
--
-- "In combat" is the player's combat flag, the same one that blocks mounting
-- and drinking. It is followed from three places, because on WoW Forever the
-- combat-lockdown pair is not always delivered:
--   PLAYER_REGEN_DISABLED  combat starts (UnitAffectingCombat can still read
--                          false inside this handler, so the event is trusted)
--   PLAYER_REGEN_ENABLED   combat ends
--   UNIT_FLAGS (player)    the flags changed; UnitAffectingCombat says which way
-- A flag that reads as secret falls back to InCombatLockdown().
--
-- Costs nothing per frame: the row is a full strip that is shown or hidden, with
-- no OnUpdate, and the events are registered only while the row is turned on.
--------------------------------------------------------------------------------

local Secret = PCB.Secret
local IsSecret = Secret.IsSecret
local DockBar = PCB.DockBar

local CombatBar = {}
PCB.CombatBar = CombatBar

CombatBar.supported = true

local FILL_HEIGHT = 3
local DEFAULT_COLOR = { r = 0.85, g = 0.25, b = 0.25 }
local LABEL = "In combat"

-- Whether the player is in combat right now, as of `event` (nil when asked
-- outside an event).
function CombatBar.ReadCombat(event)
    if event == "PLAYER_REGEN_DISABLED" then return true end

    local affecting = _G.UnitAffectingCombat
    if type(affecting) == "function" then
        local ok, flag = pcall(affecting, "player")
        if ok and not IsSecret(flag) and flag ~= nil then
            return flag and true or false
        end
    end

    if event == "PLAYER_REGEN_ENABLED" then return false end

    local lockdown = _G.InCombatLockdown
    if type(lockdown) == "function" then
        local ok, locked = pcall(lockdown)
        if ok and not IsSecret(locked) then return locked and true or false end
    end
    return false
end

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

function CombatBar:Create()
    if self.row then return end

    local row = DockBar.New("PeaversCastBarCombat")
    row.strip:SetMinMaxValues(0, 1)
    row.strip:SetValue(1)
    self.row = row
    self.frame, self.strip, self.text = row.frame, row.strip, row.text

    local events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(_, event)
        self:OnCombatEvent(event)
    end)
    self.events = events
end

--------------------------------------------------------------------------------
-- Config
--------------------------------------------------------------------------------

-- Lay the row out `offset` pixels under the player cast bar. Returns the height
-- it takes (0 when it is off).
function CombatBar:Apply(appearance, bar, unitCfg, unlocked, offset)
    if not self.supported then return 0 end
    self:Create()

    local active = appearance.showCombatBar ~= false
        and bar ~= nil and unitCfg ~= nil and unitCfg.enabled == true
    self.active = active
    self.unlocked = unlocked and true or false

    self.events:UnregisterAllEvents()
    if not active then
        self.inCombat = false
        self.frame:Hide()
        return 0
    end
    self.events:RegisterEvent("PLAYER_REGEN_DISABLED")
    self.events:RegisterEvent("PLAYER_REGEN_ENABLED")
    self.events:RegisterUnitEvent("UNIT_FLAGS", "player")

    local used = self.row:Place(bar.frame, offset or 0, FILL_HEIGHT)
    local r, g, b = DockBar.Color(appearance.combatBarColor, DEFAULT_COLOR)
    self.row:Style(appearance, r, g, b, appearance.showCombatBarText ~= false)
    self.text:SetText(LABEL)

    -- A /reload or a settings change mid-fight picks the fight up where it is.
    self.inCombat = self.ReadCombat(nil)
    self:Refresh()
    return used
end

--------------------------------------------------------------------------------
-- Combat
--------------------------------------------------------------------------------

function CombatBar:OnCombatEvent(event)
    if not self.active then return end
    local inCombat = self.ReadCombat(event)
    if inCombat == self.inCombat then return end
    self.inCombat = inCombat
    self:Refresh()
end

-- Shown while in combat, and while unlocked so it can be seen where it goes.
function CombatBar:Refresh()
    if not self.frame then return end
    self.frame:SetShown(self.active and (self.inCombat or self.unlocked) and true or false)
end

return CombatBar
