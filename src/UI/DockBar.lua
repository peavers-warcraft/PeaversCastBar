local addonName, PCB = ...

--------------------------------------------------------------------------------
-- DockBar
--
-- A thin bar of its own, docked in a row under the player's cast bar: the
-- five-second rule and the swing timers. Each has its own background and
-- border, dressed like the cast bar, so it reads as part of it while the cast
-- bar is up and still looks deliberate once the cast bar has faded.
--
-- Parented to UIParent, not to the cast bar, because the cast bar hides when
-- its cast ends and these have to outlive it.
--------------------------------------------------------------------------------

local PeaversCommons = _G.PeaversCommons
local Utils = PeaversCommons.Utils

local DockBar = {}
DockBar.__index = DockBar
PCB.DockBar = DockBar

DockBar.GAP = 2 -- between the cast bar and the first row, and between rows

local BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Buttons\\WHITE8x8",
    edgeSize = 1,
}

function DockBar.Color(color, fallback)
    if type(color) ~= "table" then return fallback.r, fallback.g, fallback.b end
    return color.r or fallback.r, color.g or fallback.g, color.b or fallback.b
end
local Color = DockBar.Color

function DockBar.New(name)
    local self = setmetatable({}, DockBar)

    local frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    frame:SetBackdrop(BACKDROP)
    frame:Hide()
    self.frame = frame

    local strip = CreateFrame("StatusBar", nil, frame)
    strip:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    strip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    strip:SetMinMaxValues(0, 1)
    strip:SetValue(0)
    self.strip = strip

    local empty = strip:CreateTexture(nil, "BACKGROUND")
    empty:SetAllPoints(strip)
    self.empty = empty

    local text = frame:CreateFontString(nil, "OVERLAY")
    text:SetJustifyH("LEFT")
    self.text = text

    return self
end

-- Put the row `offset` pixels below the cast bar's bottom edge. Returns the
-- height it takes, gap included, so the next row can go under it.
function DockBar:Place(castFrame, offset, fillHeight)
    local frame = self.frame
    local height = fillHeight + 2
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", castFrame, "BOTTOMLEFT", 0, -(DockBar.GAP + offset))
    frame:SetPoint("TOPRIGHT", castFrame, "BOTTOMRIGHT", 0, -(DockBar.GAP + offset))
    frame:SetHeight(height)
    return DockBar.GAP + height
end

-- Dress the row like the cast bar, with the fill and its seconds in `r, g, b`.
function DockBar:Style(appearance, r, g, b, showText)
    local frame = self.frame
    frame:SetFrameStrata(appearance.frameStrata or "MEDIUM")

    local bgR, bgG, bgB = Color(appearance.bgColor, { r = 0, g = 0, b = 0 })
    frame:SetBackdropColor(bgR, bgG, bgB, appearance.bgAlpha or 0.8)
    local brR, brG, brB = Color(appearance.borderColor, { r = 0, g = 0, b = 0 })
    frame:SetBackdropBorderColor(brR, brG, brB, appearance.borderAlpha or 1)
    local ebR, ebG, ebB = Color(appearance.barBgColor, { r = 0.12, g = 0.12, b = 0.14 })
    self.empty:SetColorTexture(ebR, ebG, ebB, appearance.barBgAlpha or 0.6)

    self.strip:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    self.strip:SetStatusBarColor(r, g, b, 1)

    local outline = appearance.fontOutline
    if outline == "NONE" then outline = nil end
    Utils.SafeSetFont(self.text, appearance.fontFace or Utils.GetDefaultFont(),
        appearance.fontSize or 11, outline)
    self.text:SetTextColor(r, g, b)
    self.text:ClearAllPoints()
    self.text:SetPoint("LEFT", frame, "RIGHT", 4, 0)
    self.text:SetShown(showText and true or false)
end

return DockBar
