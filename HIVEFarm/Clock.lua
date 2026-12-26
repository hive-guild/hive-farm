-- One clock for session rules, zone transitions and all three displays.
local _, ns = ...
local started = false

local function tick()
    local db = ns.db
    if not db then return end
    local running = db.session and db.session.running
    local hasRun = db.run and db.run.resumedAt
    local hasLocks = db.entryDeniedUntil or (db.lockouts and #db.lockouts > 0)
    local hud = db.hud.shown and ns.HUD
    if not (running or hasRun or hasLocks or ns.Tracker.HasPBFlash() or (hud and hud.NeedsClock())) then
        if ns.Lockouts.NeedsZoneCheck() then ns.Lockouts.ReconcileZone() end
        return
    end

    local now = ns.Now()
    local inFarm, rawInside = ns.Lockouts.InFarmInstance()
    local paused = running and db.hud.autoPauseIdle and ns.Tracker.CheckIdleAutoPause(inFarm, now)
    if ns.Lockouts.ReconcileZone(inFarm) or paused then return end
    if running then ns.Guard("broker", ns.MinimapButton.RefreshBroker, now) end
    -- A successful HUD refresh already pruned the lockouts via GetSlots.
    local painted = hud and hud.IsReady() and ns.Guard("hud", hud.Refresh, true, now, rawInside)
    if hasLocks and not painted then ns.Lockouts.Prune(now) end
    ns.Guard("window", ns.Window.Refresh, true, now, rawInside)
end

local function onTick()
    ns.Guard("clock", tick)
end

ns.On("LOGIN", function()
    if not started then
        C_Timer.NewTicker(1, onTick)
        started = true
    end
end)
