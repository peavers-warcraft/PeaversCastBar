local addonName, PCB = ...

--------------------------------------------------------------------------------
-- ConfigUI
--
-- Builds the PeaversConfig pages. One page per unit plus a shared appearance
-- page, so a unit's whole story fits on one screen without scrolling past three
-- other units' settings to reach it.
--------------------------------------------------------------------------------

local ConfigUI = {}
PCB.ConfigUI = ConfigUI

local PeaversCommons = _G.PeaversCommons
if not PeaversCommons then
    print("|cffff0000Error:|r PeaversCommons not found.")
    return
end

local ConfigUIUtils = PeaversCommons.ConfigUIUtils

-- Applying a setting lives with the addon's schema now, in EditMode.lua, so the
-- settings page and the Edit Mode panel cannot disagree about what a change
-- should do.

function ConfigUI:BuildInfoPage(parentFrame)
    ConfigUIUtils.BuildInfoPageWithEditMode(parentFrame, "Cast Bar", {
        "An ultra-lightweight replacement for the default cast bar, for the " ..
            "player, target, focus and pet - with the option to take its width " ..
            "straight from Blizzard's Cooldown Manager so the two line up exactly.",

        { command = "/pcb", desc = "open the settings" },
        { command = "/pcb unlock", desc = "show every bar so it can be dragged" },
        { command = "/pcb lock", desc = "finish positioning" },
        { command = "/pcb reset", desc = "restore every setting to its default" },

        { header = "Matching the Cooldown Manager" },
        "Turn on Match Cooldown Manager width and pick a row, and the bar " ..
            "resizes itself whenever that row does - including when you change " ..
            "spec, edit the row in Edit Mode, or gain a tracked cooldown. " ..
            "Attach to the Cooldown Manager goes further and pins the bar to " ..
            "the row, so moving the row moves the bar.",

        { header = "Positioning" },
        "Cast bars only exist while something is being cast, so use " ..
            "/pcb unlock (or the button on each unit's page) to park a preview " ..
            "bar on screen and drag it where you want it.",

        { header = "Flight paths" },
        "On a flight path your own cast bar shows where you are going and " ..
            "how long until you land. The game never says how long a flight " ..
            "takes, so each route's time is learned when you land. A route " ..
            "you have not flown yet counts down from an estimate, shown with " ..
            "a ~, worked out from the map and the routes you have flown. " ..
            "Route times are kept for every character on the account.",

        { header = "Blizzard's own bars" },
        "Each unit hands its default cast bar over when you enable it, and " ..
            "hands it straight back when you turn it off - no reload needed.",

        { header = "Built for performance" },
        "A bar costs about one client call per frame while something is " ..
            "casting, and nothing at all the rest of the time - hidden frames " ..
            "are never ticked, and events are filtered by the client rather " ..
            "than by Lua. Progress is read from the game clock instead of " ..
            "accumulated frame times, so a stutter can never drift the bar out " ..
            "of step with the cast. The whole addon is around 125 KB with no " ..
            "bundled libraries. Every one of those numbers is re-measured on " ..
            "each release and published in the README.",
    }, {
        title = "the cast bars",
        select = "any of the four bars",
        reset = function()
            PCB.Config:Reset()
            if PCB.ApplySetting then PCB.ApplySetting() end
            if PeaversCommons.EditModePanel then
                PeaversCommons.EditModePanel:Refresh()
            end
        end,
    })
end

--------------------------------------------------------------------------------
-- Page registration
--------------------------------------------------------------------------------

function ConfigUI:GetPages()
    return {
        { key = "info", label = "Information", builder = function(f) self:BuildInfoPage(f) end },
    }
end

-- Ask PeaversConfig to throw its cached pages away and build them again. Needed
-- after a reset, where the controls on screen are bound to a config table that
-- no longer exists. Deferred by a frame so the click handler that triggered it
-- has returned before its own page is torn down.
function ConfigUI:Rebuild()
    local PeaversConfig = _G.PeaversConfig
    local contentArea = PeaversConfig and PeaversConfig.ContentArea
    if not contentArea or not contentArea.InvalidateCache then return end

    C_Timer.After(0, function()
        contentArea:InvalidateCache(addonName)
        if contentArea.ShowAddon then
            contentArea:ShowAddon(addonName)
        end
    end)
end

function ConfigUI:OpenOptions()
    if _G.PeaversConfig and _G.PeaversConfig.MainFrame then
        _G.PeaversConfig.MainFrame:Show()
        _G.PeaversConfig.MainFrame:SelectAddon("PeaversCastBar")
        return
    end

    if Settings and Settings.OpenToCategory then
        if PCB.directSettingsCategoryID then
            if pcall(Settings.OpenToCategory, PCB.directSettingsCategoryID) then return end
        end
        if PCB.directCategoryID then
            if pcall(Settings.OpenToCategory, PCB.directCategoryID) then return end
        end
    end

    if SettingsPanel then
        SettingsPanel:Open()
    end
end

function ConfigUI:BuildIntoFrame(parentFrame)
    self:BuildInfoPage(parentFrame)
    return parentFrame
end

function ConfigUI:Initialize()
end

return ConfigUI
