local addonName, PCB = ...

--------------------------------------------------------------------------------
-- FiveSecondRule
--
-- For five seconds after a spell that costs mana, mana regen drops to the
-- casting rate (0 without talents). WoW Forever keeps the rule, as did vanilla
-- and The Burning Crusade, so Classic Era and Anniversary have it too; retail
-- and Mists do not, and there this module does nothing at all.
--
-- Shown as a docked row under the player's cast bar (see DockBar) that drains
-- over the five seconds, with the seconds left beside it. The cast bar fades
-- the moment its cast ends, which is exactly when the rule starts, so the row
-- is a bar of its own rather than a strip on the cast bar's edge - that was
-- left floating once the cast bar had gone.
--
-- The rule starts on UNIT_SPELLCAST_SUCCEEDED when the spell has a mana cost.
-- On Forever the player's casts and their costs stay readable in combat, where
-- the regen figures themselves turn secret; each field is still checked.
--
-- Costs nothing while the rule is not running: the OnUpdate is attached only
-- for those five seconds, and the cast event is registered only while the
-- row is turned on.
--------------------------------------------------------------------------------

local PeaversCommons = _G.PeaversCommons

local Secret = PCB.Secret
local IsSecret = Secret.IsSecret
local DockBar = PCB.DockBar

local FiveSecondRule = {}
PCB.FiveSecondRule = FiveSecondRule

FiveSecondRule.SECONDS = 5
local SECONDS = FiveSecondRule.SECONDS

local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local FILL_HEIGHT = 3
local DEFAULT_COLOR = { r = 1, g = 0.82, b = 0.2 }

-- Classes with no mana never start the rule, so they get no row for it.
local NO_MANA = { WARRIOR = true, ROGUE = true, DEATHKNIGHT = true, DEMONHUNTER = true }

-- Which clients have the rule at all.
do
    local Client = PeaversCommons.Client
    FiveSecondRule.supported = (Client and (Client.isForever or Client.isClassicEra
        or Client.isAnniversary)) and true or false
end

--------------------------------------------------------------------------------
-- Does this spell cost mana?
--------------------------------------------------------------------------------

function FiveSecondRule.CostsMana(spellID)
    if spellID == nil or IsSecret(spellID) then return false end
    local getCost = (C_Spell and C_Spell.GetSpellPowerCost) or _G.GetSpellPowerCost
    if type(getCost) ~= "function" then return false end

    local ok, costs = pcall(getCost, spellID)
    if not ok or IsSecret(costs) or type(costs) ~= "table" then return false end

    for _, cost in ipairs(costs) do
        local kind, amount = cost.type, cost.cost
        if not IsSecret(kind) and not IsSecret(amount)
            and kind == MANA and type(amount) == "number" and amount > 0 then
            return true
        end
    end
    return false
end

local function HasMana()
    local ok, _, classToken = pcall(UnitClass, "player")
    if not ok or IsSecret(classToken) or type(classToken) ~= "string" then return true end
    return not NO_MANA[classToken]
end

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

function FiveSecondRule:Create()
    if self.row then return end

    local row = DockBar.New("PeaversCastBarFiveSecondRule")
    row.strip:SetMinMaxValues(0, SECONDS)
    self.row = row
    self.frame, self.strip, self.text = row.frame, row.strip, row.text

    self.onUpdate = function() self:Update(GetTime()) end

    local events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(_, _, _, _, spellID)
        self:OnSpellCast(spellID)
    end)
    self.events = events
end

--------------------------------------------------------------------------------
-- Config
--------------------------------------------------------------------------------

-- Lay the row out `offset` pixels under the player cast bar and decide whether
-- it is in use. `bar` is the player CastBar, `unitCfg` its settings,
-- `appearance` the config. Returns the height the row takes (0 when it has no
-- row), so the swing timers can go under it.
function FiveSecondRule:Apply(appearance, bar, unitCfg, unlocked, offset)
    if not self.supported then return 0 end
    self:Create()

    local active = appearance.showFiveSecondRule ~= false
        and bar ~= nil and unitCfg ~= nil and unitCfg.enabled == true
        and HasMana()
    self.active = active
    self.showTime = appearance.showFiveSecondRuleTime ~= false

    self.events:UnregisterAllEvents()
    if not active then
        self:Stop()
        return 0
    end
    self.events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")

    local used = self.row:Place(bar.frame, offset or 0, FILL_HEIGHT)
    local r, g, b = DockBar.Color(appearance.fiveSecondRuleColor, DEFAULT_COLOR)
    self.row:Style(appearance, r, g, b, self.showTime)

    if unlocked then
        self:ShowPreview()
    elseif self.previewing then
        self:Stop()
    end
    return used
end

--------------------------------------------------------------------------------
-- Running the rule
--------------------------------------------------------------------------------

function FiveSecondRule:OnSpellCast(spellID)
    if not self.active or self.previewing then return false end
    if not self.CostsMana(spellID) then return false end
    self:Start(GetTime())
    return true
end

function FiveSecondRule:Start(now)
    self.endTime = now + SECONDS
    self.lastSeconds = nil
    self.frame:Show()
    if not self.running then
        self.running = true
        self.frame:SetScript("OnUpdate", self.onUpdate)
    end
    self:Update(now)
end

-- Draw the rule at time `now`: one SetValue a frame, and the seconds only when
-- the whole second they show changes. Returns false once the rule is over.
function FiveSecondRule:Update(now)
    local left = (self.endTime or 0) - now
    if left <= 0 then
        self:Stop()
        return false
    end

    self.strip:SetValue(left)
    if self.showTime then
        local seconds = math.ceil(left)
        if seconds ~= self.lastSeconds then
            self.lastSeconds = seconds
            self.text:SetText(tostring(seconds))
        end
    end
    return true
end

function FiveSecondRule:Stop()
    self.previewing = false
    self.endTime = nil
    self.lastSeconds = nil
    if not self.frame then return end
    if self.running then
        self.running = false
        self.frame:SetScript("OnUpdate", nil)
    end
    self.frame:Hide()
end

-- While the bars are unlocked for positioning: a still row, so it can be seen
-- where it will run.
function FiveSecondRule:ShowPreview()
    self:Stop()
    self.previewing = true
    self.strip:SetValue(SECONDS * 0.6)
    self.text:SetText("3")
    self.frame:Show()
end

return FiveSecondRule
