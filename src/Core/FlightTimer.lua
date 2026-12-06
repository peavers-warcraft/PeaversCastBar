local addonName, PCB = ...

--------------------------------------------------------------------------------
-- FlightTimer
--
-- Shows a flight-path journey on the player cast bar: the destination, a bar
-- filling toward landing, and the time left.
--
-- The client never says how long a flight takes, so each route is learned:
-- the first time you fly it the bar shows the destination and counts up, and
-- the time it took is kept (account-wide, in PeaversCastBarFlightDB). Every
-- flight on that route after that counts down. Routes are keyed by origin and
-- destination name as the flight map reports them; a route that gets faster
-- once a new flight point opens up is simply relearned on the next landing.
--
-- How a flight is followed:
--   * TAXIMAP_OPENED   - the map's node names are read while they are readable
--   * TakeTaxiNode     - post-hooked to note which node was picked
--   * UnitOnTaxi       - polled briefly after that, since the client puts you
--                        on the taxi a moment after the request
--   * PLAYER_CONTROL_GAINED, with a once-a-second UnitOnTaxi check behind it,
--                        ends the flight
--
-- A flight cut short with TaxiRequestEarlyLanding is not recorded, because it
-- did not fly the route. A /reload mid-flight resumes the bar from the start
-- time saved with the flight; a logout does not, since the time away says
-- nothing about where the flight is.
--
-- Costs nothing while you are on the ground: the hooks only fire when you
-- take a flight, and the ticker exists only between taking off and landing.
--------------------------------------------------------------------------------

local FlightTimer = {}
PCB.FlightTimer = FlightTimer

FlightTimer.supported = type(UnitOnTaxi) == "function"
    and type(TakeTaxiNode) == "function"
    and type(hooksecurefunc) == "function"

-- How long to wait for the client to put you on the taxi after the request.
local BOARD_TIMEOUT = 10
local BOARD_POLL = 0.2
-- How often to check that you are still flying, behind PLAYER_CONTROL_GAINED.
local FLY_POLL = 1
-- Shorter than any real route: anything under it was not a flight worth keeping.
local MIN_RECORD = 5
-- A /reload is seconds. A gap longer than this between the last tick and the
-- resume means the client was closed, and the saved start time no longer says
-- where the flight is.
local RESUME_GAP = 60

local function OnTaxi()
    local ok, onTaxi = pcall(UnitOnTaxi, "player")
    if not ok then return false end
    -- Never restricted for the player as far as anyone has seen, but a secret
    -- value may not even be compared, so it is asked rather than assumed.
    if type(issecretvalue) == "function" and issecretvalue(onTaxi) then return false end
    return onTaxi == true
end

local function ServerTime()
    if type(GetServerTime) == "function" then return GetServerTime() end
    return nil
end

function FlightTimer.RouteKey(origin, destination)
    if type(origin) ~= "string" or type(destination) ~= "string" then return nil end
    return origin .. " > " .. destination
end

--------------------------------------------------------------------------------
-- Saved times
--------------------------------------------------------------------------------

function FlightTimer:DB()
    local db = _G.PeaversCastBarFlightDB
    if type(db) ~= "table" then
        db = {}
        _G.PeaversCastBarFlightDB = db
    end
    if type(db.times) ~= "table" then db.times = {} end
    return db
end

function FlightTimer:GetDuration(key)
    if not key then return nil end
    local seconds = self:DB().times[key]
    if type(seconds) == "number" and seconds > 0 then return seconds end
    return nil
end

function FlightTimer:Record(key, seconds)
    if not key or type(seconds) ~= "number" or seconds < MIN_RECORD then return false end
    self:DB().times[key] = math.floor(seconds * 10 + 0.5) / 10
    return true
end

--------------------------------------------------------------------------------
-- Taking off
--------------------------------------------------------------------------------

-- Read every node's name while the map is open, because by the time the
-- TakeTaxiNode post-hook runs the client may already be closing it.
function FlightTimer:ReadMap()
    local nodes, origin = {}, nil
    local count = type(NumTaxiNodes) == "function" and NumTaxiNodes() or 0
    for slot = 1, count do
        local name = TaxiNodeName(slot)
        nodes[slot] = name
        if TaxiNodeGetType(slot) == "CURRENT" then origin = name end
    end

    -- The retail flight map's own source, for a client that answers the
    -- older calls with less than it should. Without an origin the route has
    -- no key, and a flight with no key is shown counting up and never learned.
    if origin == nil and type(C_TaxiMap) == "table" and type(C_TaxiMap.GetAllTaxiNodes) == "function"
        and type(GetTaxiMapID) == "function" then
        local current = Enum and Enum.FlightPathState and Enum.FlightPathState.Current
        local ok, all = pcall(C_TaxiMap.GetAllTaxiNodes, GetTaxiMapID())
        if ok and type(all) == "table" and current ~= nil then
            for _, node in ipairs(all) do
                if node.slotIndex and nodes[node.slotIndex] == nil then
                    nodes[node.slotIndex] = node.name
                end
                if node.state == current then origin = node.name end
            end
        end
    end

    self.mapNodes, self.mapOrigin = nodes, origin
end

function FlightTimer:OnTakeTaxiNode(slot)
    if not self.active then return end

    local destination = self.mapNodes and self.mapNodes[slot]
    if destination == nil and type(TaxiNodeName) == "function" then
        local ok, name = pcall(TaxiNodeName, slot)
        if ok then destination = name end
    end
    if type(destination) ~= "string" then return end

    self.pending = {
        key = self.RouteKey(self.mapOrigin, destination),
        name = destination,
        requestedAt = GetTime(),
    }
    self:StartTicker(BOARD_POLL)
end

function FlightTimer:Board(now)
    local pending = self.pending
    self.pending = nil
    self:Begin({
        key = pending.key,
        name = pending.name,
        startTime = now,
        serverStart = ServerTime(),
    })
end

-- Start showing `flight`. Its duration is looked up here rather than carried,
-- so a resumed flight picks up a time learned since it was saved.
function FlightTimer:Begin(flight)
    flight.duration = self:GetDuration(flight.key)
    self.flight = flight

    -- Saved as it stands so a /reload can pick it back up.
    self:DB().current = {
        key = flight.key,
        name = flight.name,
        serverStart = flight.serverStart,
        seen = ServerTime(),
    }

    self:StartTicker(FLY_POLL)
    self:Draw()
end

--------------------------------------------------------------------------------
-- Landing
--------------------------------------------------------------------------------

function FlightTimer:Land(now)
    local flight = self.flight
    if not flight then return end
    self.flight = nil
    self:DB().current = nil
    self:StopTicker()

    if not flight.early and not flight.resumedLate then
        self:Record(flight.key, now - flight.startTime)
    end

    local bar = self.bar
    if bar then bar:EndFlight() end
end

-- Drop everything without recording, for when the timer is turned off.
function FlightTimer:Abandon()
    self.pending = nil
    self.flight = nil
    self:StopTicker()
    if self.bar then self.bar:EndFlight() end
end

--------------------------------------------------------------------------------
-- The ticker: boarding first, then once a second while flying
--------------------------------------------------------------------------------

function FlightTimer:StartTicker(interval)
    self:StopTicker()
    if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then return end
    self.ticker = C_Timer.NewTicker(interval, function() self:Tick(GetTime()) end)
end

function FlightTimer:StopTicker()
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
end

function FlightTimer:Tick(now)
    if self.flight then
        if not OnTaxi() then
            self:Land(now)
            return
        end
        local current = self:DB().current
        if current then current.seen = ServerTime() end
        return
    end

    local pending = self.pending
    if not pending then
        self:StopTicker()
        return
    end
    if OnTaxi() then
        self:Board(now)
    elseif now - pending.requestedAt > BOARD_TIMEOUT then
        -- The request was refused - not enough gold, already mounted in a way
        -- the taxi will not take, and so on.
        self.pending = nil
        self:StopTicker()
    end
end

function FlightTimer:OnControlGained()
    if self.flight and not OnTaxi() then
        self:Land(GetTime())
    end
end

--------------------------------------------------------------------------------
-- Resuming after a /reload
--------------------------------------------------------------------------------

function FlightTimer:Resume()
    if self.flight or not self.active then return end

    local db = self:DB()
    local saved = db.current
    if type(saved) ~= "table" then return end

    -- Not cleared here: early in a /reload the client may not say yet that
    -- the player is on the taxi, and the loading screen's own pass through
    -- here comes after. A flight that really did land is overwritten by the
    -- next take-off, and the gap check below refuses it in the meantime.
    if not OnTaxi() then return end

    local nowServer = ServerTime()
    if not nowServer or type(saved.serverStart) ~= "number" then
        db.current = nil
        return
    end

    local gap = nowServer - (type(saved.seen) == "number" and saved.seen or saved.serverStart)
    if gap > RESUME_GAP or gap < 0 then
        db.current = nil
        return
    end

    self:Begin({
        key = saved.key,
        name = saved.name,
        startTime = GetTime() - (nowServer - saved.serverStart),
        serverStart = saved.serverStart,
        -- Whole-second server time put the start within a second of the truth:
        -- close enough to show, not to keep as the route's time.
        resumedLate = true,
    })
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

function FlightTimer:Draw()
    local bar = self.bar
    if not bar or not self.flight then return end
    bar:ShowFlight(self.flight)
end

--------------------------------------------------------------------------------
-- Config
--------------------------------------------------------------------------------

function FlightTimer:Install()
    if self.installed then return end
    self.installed = true

    hooksecurefunc("TakeTaxiNode", function(slot) self:OnTakeTaxiNode(slot) end)
    if type(TaxiRequestEarlyLanding) == "function" then
        hooksecurefunc("TaxiRequestEarlyLanding", function()
            if self.flight then self.flight.early = true end
        end)
    end

    local events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(_, event)
        if event == "TAXIMAP_OPENED" then
            self:ReadMap()
        elseif event == "PLAYER_CONTROL_GAINED" then
            self:OnControlGained()
        end
    end)
    self.events = events
end

-- Decide whether the timer is in use. `bar` is the player CastBar, `unitCfg`
-- its settings. Called on every config change and every loading screen.
function FlightTimer:Apply(appearance, bar, unitCfg)
    if not self.supported then return end

    local active = appearance.showFlightTimer ~= false
        and bar ~= nil and unitCfg ~= nil and unitCfg.enabled == true
    self.bar = bar

    if not active then
        if self.active then self:Abandon() end
        self.active = false
        if self.events then self.events:UnregisterAllEvents() end
        return
    end

    self:Install()
    self.active = true
    self.events:RegisterEvent("TAXIMAP_OPENED")
    self.events:RegisterEvent("PLAYER_CONTROL_GAINED")

    if self.flight then
        self:Draw()
    else
        self:Resume()
    end
end

return FlightTimer
