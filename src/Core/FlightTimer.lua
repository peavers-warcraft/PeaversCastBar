local addonName, PCB = ...

--------------------------------------------------------------------------------
-- FlightTimer
--
-- Shows a flight-path journey on the player cast bar: the destination, a bar
-- filling toward landing, and the time left.
--
-- The client never says how long a flight takes, so each route is learned:
-- the time a flight took is kept (account-wide, in PeaversCastBarFlightDB) and
-- every later flight on that route counts down from it. Routes are keyed by
-- origin and destination name as the flight map reports them; a route that gets
-- faster once a new flight point opens up is simply relearned on the next landing.
--
-- A route not flown yet is estimated, so it counts down too: the flight map
-- gives each route's hops and the map's size in yards, which makes a path
-- length, and the routes already learned say how many seconds a yard takes.
-- The estimate is shown with a "~" and replaced by the real time on landing.
-- With nothing learned to calibrate against it still counts up.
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

-- `path`, when known, is the route's length on the flight map and the unit it
-- was measured in, kept so the route can calibrate estimates from anywhere.
function FlightTimer:Record(key, seconds, path)
    if not key or type(seconds) ~= "number" or seconds < MIN_RECORD then return false end
    local db = self:DB()
    db.times[key] = math.floor(seconds * 10 + 0.5) / 10
    if type(path) == "table" and type(path.length) == "number" and path.length > 0 then
        if type(db.paths) ~= "table" then db.paths = {} end
        db.paths[key] = { length = math.floor(path.length * 10 + 0.5) / 10, unit = path.unit }
    end
    return true
end

--------------------------------------------------------------------------------
-- Estimating a route not flown yet
--------------------------------------------------------------------------------

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

local function Number(value)
    return type(value) == "number" and value == value and value or nil
end

-- Every node's position on the flight map, from one source so the distances
-- between them are comparable.
local function NodePositions(count, mapID)
    local positions = {}

    if mapID and type(C_TaxiMap) == "table" then
        local all = Call(C_TaxiMap.GetAllTaxiNodes, mapID)
        if type(all) == "table" then
            for _, node in ipairs(all) do
                local pos = node.position
                local x = type(pos) == "table" and Number(pos.x)
                local y = type(pos) == "table" and Number(pos.y)
                if node.slotIndex and x and y then
                    positions[node.slotIndex] = { x = x, y = y }
                end
            end
            if next(positions) then return positions end
        end
    end

    for slot = 1, count do
        local x, y = Call(_G.TaxiNodePosition, slot)
        x, y = Number(x), Number(y)
        if x and y then positions[slot] = { x = x, y = y } end
    end
    return positions
end

-- How far each destination is, following its hops, in yards where the map's
-- size is known and in the map's own units otherwise.
function FlightTimer:ReadPaths(count, originSlot)
    local mapID = Number((Call(_G.GetTaxiMapID)))
    local positions = NodePositions(count, mapID)

    local width, height
    local map = _G.C_Map
    if mapID and type(map) == "table" then
        width, height = Call(map.GetMapWorldSize, mapID)
        width, height = Number(width), Number(height)
    end
    local unit = "yd"
    if not (width and height and width > 0 and height > 0) then
        width, height, unit = 1, 1, "map:" .. tostring(mapID)
    end

    local function Distance(a, b)
        local dx, dy = (b.x - a.x) * width, (b.y - a.y) * height
        return math.sqrt(dx * dx + dy * dy)
    end

    local paths = {}
    for slot = 1, count do
        if slot ~= originSlot and positions[slot] then
            local length = 0
            local hops = Number((Call(_G.GetNumRoutes, slot))) or 0
            for hop = 1, hops do
                local from = positions[Call(_G.TaxiGetNodeSlot, slot, hop, true) or 0]
                local to = positions[Call(_G.TaxiGetNodeSlot, slot, hop, false) or 0]
                if not (from and to) then
                    length = 0
                    break
                end
                length = length + Distance(from, to)
            end
            -- No usable hops: as the crow flies, which flight paths roughly are.
            if length <= 0 and originSlot and positions[originSlot] then
                length = Distance(positions[originSlot], positions[slot])
            end
            if length > 0 then paths[slot] = length end
        end
    end

    self.mapPaths, self.mapUnit = paths, unit
end

-- Seconds per unit of path, from every learned route whose length is known in
-- `unit`: the ones measured when they were flown, and the ones from this flight
-- point the open map can measure now.
function FlightTimer:Rate(unit)
    local db = self:DB()
    local seconds, length = 0, 0
    local counted = {}

    if type(db.paths) == "table" then
        for key, path in pairs(db.paths) do
            local time = db.times[key]
            if type(path) == "table" and path.unit == unit and Number(path.length)
                and path.length > 0 and type(time) == "number" then
                seconds, length = seconds + time, length + path.length
                counted[key] = true
            end
        end
    end

    if self.mapPaths and unit == self.mapUnit then
        for slot, pathLength in pairs(self.mapPaths) do
            local key = self.RouteKey(self.mapOrigin, self.mapNodes and self.mapNodes[slot])
            local time = key and db.times[key]
            if type(time) == "number" and not counted[key] then
                seconds, length = seconds + time, length + pathLength
            end
        end
    end

    if seconds <= 0 or length <= 0 then return nil end
    return seconds / length
end

function FlightTimer:Estimate(path)
    if type(path) ~= "table" or not path.length then return nil end
    local rate = self:Rate(path.unit)
    if not rate then return nil end
    local seconds = path.length * rate
    if seconds < MIN_RECORD then return nil end
    return seconds
end

--------------------------------------------------------------------------------
-- Taking off
--------------------------------------------------------------------------------

-- Read every node's name while the map is open, because by the time the
-- TakeTaxiNode post-hook runs the client may already be closing it.
function FlightTimer:ReadMap()
    local nodes, origin, originSlot = {}, nil, nil
    local count = type(NumTaxiNodes) == "function" and NumTaxiNodes() or 0
    for slot = 1, count do
        local name = TaxiNodeName(slot)
        nodes[slot] = name
        if TaxiNodeGetType(slot) == "CURRENT" then origin, originSlot = name, slot end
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
                if node.state == current then origin, originSlot = node.name, node.slotIndex end
            end
        end
    end

    self.mapNodes, self.mapOrigin = nodes, origin

    -- Only for estimating, so nothing it does may stop a flight being shown.
    self.mapPaths, self.mapUnit = nil, nil
    pcall(self.ReadPaths, self, count, originSlot)
end

function FlightTimer:OnTakeTaxiNode(slot)
    if not self.active then return end

    local destination = self.mapNodes and self.mapNodes[slot]
    if destination == nil and type(TaxiNodeName) == "function" then
        local ok, name = pcall(TaxiNodeName, slot)
        if ok then destination = name end
    end
    if type(destination) ~= "string" then return end

    local length = self.mapPaths and self.mapPaths[slot]
    local path = length and { length = length, unit = self.mapUnit } or nil
    local key = self.RouteKey(self.mapOrigin, destination)

    self.pending = {
        key = key,
        name = destination,
        path = path,
        -- Worked out now, while the map can still measure the learned routes
        -- from here; only used if the route turns out not to be learned.
        estimate = key and not self:GetDuration(key) and self:Estimate(path) or nil,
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
        path = pending.path,
        estimate = pending.estimate,
        startTime = now,
        serverStart = ServerTime(),
    })
end

-- Start showing `flight`. Its duration is looked up here rather than carried,
-- so a resumed flight picks up a time learned since it was saved.
function FlightTimer:Begin(flight)
    flight.duration = self:GetDuration(flight.key)
    flight.estimated = nil
    if not flight.duration and Number(flight.estimate) then
        flight.duration, flight.estimated = flight.estimate, true
    end
    self.flight = flight

    -- Saved as it stands so a /reload can pick it back up.
    self:DB().current = {
        key = flight.key,
        name = flight.name,
        path = flight.path,
        estimate = flight.estimate,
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
        self:Record(flight.key, now - flight.startTime, flight.path)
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
        path = saved.path,
        estimate = saved.estimate,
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
