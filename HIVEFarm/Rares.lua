-- Only report enemies the client actually exposes as units. No spawn list or polling.
local _, ns = ...
local UI, Media = ns.UI, ns.Media
local Rares = {}
ns.Rares = Rares

local card, button, active, interrupted, dragging, pressed, fighting
local lostSource, syncFlags
local eventFrame, partyFrames, eventsActive, watchingFlags
local seen, recent, sources = {}, {}, {}
local plates, quietUntil = {}, 0
local DURATION = 10
local HEIGHT, PORTRAIT_W = 82, 90
local MAX_NAME = 425
local LEFT_PAD, RIGHT_PAD = PORTRAIT_W + 6, 44
local TEXT_X = (LEFT_PAD - RIGHT_PAD) / 2
local DRAGON = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver-Winged"

local PLATES = {}
local WATCHED_UNITS = {
    target = true, focus = true, mouseover = true, softenemy = true,
    party1target = true, party2target = true, party3target = true, party4target = true,
}
for i = 1, 40 do
    local token = "nameplate" .. i
    PLATES[token] = true
    WATCHED_UNITS[token] = true
end

local PARTY_UNITS = { "party1", "party2", "party3", "party4" }
local PARTY_TARGETS = {
    party1 = "party1target",
    party2 = "party2target",
    party3 = "party3target",
    party4 = "party4target",
}

local BASE_EVENTS = {
    "NAME_PLATE_UNIT_ADDED",
    "NAME_PLATE_UNIT_REMOVED",
    "UNIT_CLASSIFICATION_CHANGED",
    "UNIT_NAME_UPDATE",
    "PLAYER_TARGET_CHANGED",
    "PLAYER_FOCUS_CHANGED",
    "UPDATE_MOUSEOVER_UNIT",
    "PLAYER_SOFT_ENEMY_CHANGED",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_LEAVING_WORLD",
    "DISPLAY_SIZE_CHANGED",
    "UI_SCALE_CHANGED",
}

local function isPlate(unit)
    if PLATES[unit] then return true end
    return #unit > 9 and unit:byte(1) == 110 and unit:find("^nameplate%d+$") ~= nil
end

-- The combat event can precede lockdown by one frame.
local function inCombat()
    return fighting or InCombatLockdown()
end

function Rares.PlaySound()
    local h = ns.db.hud
    local sounds = Media.RARE_SOUNDS[h.rareTone]
    local path = sounds and sounds[h.rareVolume]
    if path then pcall(PlaySoundFile, path, "SFX") end
end

local function rareRank(unit)
    local rank = UnitClassification(unit)
    if ns.PlainStr(rank) and (rank == "rare" or rank == "rareelite") then return rank end
end

local function rankOf(unit)
    local rank = rareRank(unit)
    if not rank then return end
    if UnitIsDead(unit) then return nil, "dead" end
    if not UnitIsVisible(unit) then return nil, "distant" end
    if UnitIsPlayer(unit) or UnitIsTapDenied(unit)
        or not UnitCanAttack("player", unit) then return end
    return rank
end

local function guidOf(unit)
    local guid = UnitGUID(unit)
    if ns.PlainStr(guid) and guid ~= "" then return guid end
end

local function nameOf(unit)
    local name = UnitName(unit)
    if ns.IsSecret(name) then return nil, true end
    if ns.PlainStr(name) and name ~= "" and name ~= _G.UNKNOWNOBJECT then return name end
end

local function plateFor(unit)
    local ok, frame = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if ok and frame and not frame:IsForbidden() then return frame end
end

local function plateToken(unit)
    local plate = plateFor(unit)
    local token = plate and plate.GetUnit and plate:GetUnit()
    if ns.PlainStr(token) and isPlate(token) then return token end
end

local function isTarget(unit, guid)
    if unit == "target" then return true end
    if guid and guidOf("target") == guid then return true end
    if not rankOf("target") then return false end
    -- A party member can report the target before its plate is in range.
    local ok, same = pcall(UnitIsUnit, unit, "target")
    if ok and ns.Plain(same) then return same end
    local token = isPlate(unit) and unit or plateToken(unit)
    return token and plateToken("target") == token
end

-- A plate, mouseover and several party targets can all refer to the same mob.
-- Recheck the token before using it: the client can reuse it for another unit.
local function sourceFor(guid)
    if not guid then return end
    for token, id in pairs(sources) do
        if id == guid and guidOf(token) == guid and rankOf(token) then return token end
    end
end

local function releaseSource(unit)
    local guid = sources[unit]
    sources[unit] = nil
    if guid and seen[guid] ~= math.huge then seen[guid] = GetTime() + 60 end
end

-- Keep the user's anchor independent of the width of the current mob's name.
local function place(frame)
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    local cfg = ns.db.hud
    local x = ns.PlainNum(cfg.rareX) and cfg.rareX * w or 0
    local y = ns.PlainNum(cfg.rareY) and cfg.rareY * h or h * 0.15
    -- Leave room at the screen edges without measuring a restricted name.
    -- The artwork and the click surface still follow the native text width.
    local width = active.displayOnly and MAX_NAME + LEFT_PAD + RIGHT_PAD or frame:GetWidth()
    local dx = math.max(0, (w - width) / 2)
    local dy = math.max(0, (h - frame:GetHeight()) / 2)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", math.max(-dx, math.min(dx, x)), math.max(-dy, math.min(dy, y)))
end

local function stopDrag()
    if not dragging then return end
    dragging, pressed = nil, false
    card:StopMovingOrSizing()
    local x, y = card:GetCenter()
    local cx, cy = UIParent:GetCenter()
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if ns.PlainNum(x) and ns.PlainNum(y) and ns.PlainNum(cx) and ns.PlainNum(cy) and w > 0 and h > 0 then
        ns.db.hud.rareX, ns.db.hud.rareY = (x - cx) / w, (y - cy) / h
    end
end

local function disarm()
    if button and not inCombat() then
        ns.Disenchant.HideSecureOverlay(button)
    end
end

local function watchCard(unit)
    if not card then return end
    card:RegisterUnitEvent("UNIT_HEALTH", unit)
    card:RegisterUnitEvent("UNIT_PORTRAIT_UPDATE", unit)
end

local function clear()
    stopDrag()
    active = nil
    if card then
        card:UnregisterEvent("UNIT_HEALTH")
        card:UnregisterEvent("UNIT_PORTRAIT_UPDATE")
        card:Hide()
        card:ClearAllPoints()
        card:EnableMouse(false)
    end
    disarm()
    syncFlags()
end

local function startDrag()
    if not active or dragging or inCombat() then return end
    dragging, pressed = true, false
    active.moved = true
    card:StartMoving()
end

local function finishCrossing(entry, leftAt)
    if active ~= entry or entry.crossedAt ~= leftAt then return end
    entry.crossedAt = nil
    if entry.unit ~= "mouseover" or dragging or entry.hover or rankOf("mouseover") then return end
    lostSource("mouseover", rareRank("mouseover") and UnitIsDead("mouseover"), leftAt)
end

-- A pointer-only sighting gets the full alert. After losing a plate or
-- leaving the button, allow a short return before pausing at the exit time.
local function leaveMouseover(fromButton)
    releaseSource("mouseover")
    if active.hover or active.crossedAt or (not fromButton and not active.mouseBackup) then return end
    if active.heldOpen then return lostSource("mouseover") end
    local entry, now = active, GetTime()
    entry.crossedAt = now
    C_Timer.After(1, function() finishCrossing(entry, now) end)
end

-- The geometry of a button attached to a restricted font string may be
-- unreadable. Its mouse events cover the entire portrait and label.
local function watchHover(frame)
    frame:SetScript("OnEnter", function(self)
        if active then active.hover, active.crossedAt = self, nil end
    end)
    frame:SetScript("OnHide", function(self)
        if active and active.hover == self then active.hover = nil end
    end)
    frame:SetScript("OnLeave", function(self)
        if not active or active.hover ~= self then return end
        active.hover = nil
        -- Moving from the button to empty ground need not fire a unit event.
        if active.unit == "mouseover" and not dragging and not inCombat() and not rareRank("mouseover") then
            leaveMouseover(true)
        end
    end)
end

local function nameLabel(parent)
    local label = parent:CreateFontString(nil, "OVERLAY")
    local face = ns.isKorean and Media.FONT_STRONG or (_G.GameFontNormal and _G.GameFontNormal:GetFont())
    Media.SetFont(label, 24, "strong", "OUTLINE", face)
    label:SetTextColor(1, 0.88, 0.58, 1)
    if label.SetJustifyV then label:SetJustifyV("MIDDLE") end
    label:SetShadowOffset(0, 0)
    label:SetWordWrap(false)
    return label
end

-- Let the native layout engine use both edges of a restricted name. The
-- click surface needs an independent anchor so it never protects the card.
local function fitButton()
    if not button.anchor then
        local anchor = CreateFrame("Frame", nil, UIParent)
        anchor:SetAlpha(0)
        anchor.label = nameLabel(anchor)
        anchor.label:SetPoint("CENTER", TEXT_X, 0)
        button.anchor = anchor
    end
    local anchor = button.anchor
    anchor:SetSize(card:GetWidth(), HEIGHT)
    place(anchor)
    -- Copy directly between native labels. The original mouseover may
    -- already be gone by the time the player finishes a drag.
    anchor.label:SetText(card.title:GetText())
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", anchor.label, "LEFT", -LEFT_PAD, HEIGHT / 2)
    button:SetPoint("BOTTOMRIGHT", anchor.label, "RIGHT", RIGHT_PAD, -HEIGHT / 2)
end

local function placeButton()
    button:ClearAllPoints()
    button:SetSize(card:GetWidth(), HEIGHT)
    if not active.displayOnly or not pcall(fitButton) then place(button) end
end

local function finishDrag()
    if not dragging then return end
    stopDrag()
    place(card)
    if button and button:IsShown() and not inCombat() then placeButton() end
end

local function buildPortrait(f)
    local disc = UI.Unsnap(f:CreateTexture(nil, "BORDER"))
    disc:SetSize(55, 55)
    Media.SetTex(disc, Media.CIRCLE)
    disc:SetVertexColor(0.09, 0.08, 0.07, 1)
    local face = UI.Unsnap(f:CreateTexture(nil, "ARTWORK"))
    face:SetPoint("CENTER", disc, "CENTER")
    face:SetSize(48, 48)
    local ring = UI.Unsnap(f:CreateTexture(nil, "ARTWORK", nil, 1))
    ring:SetPoint("CENTER", disc, "CENTER")
    ring:SetSize(53, 53)
    Media.SetTex(ring, Media.RING)
    ring:SetVertexColor(0.87, 0.66, 0.32, 1)
    local dragon = UI.Unsnap(f:CreateTexture(nil, "OVERLAY"))
    dragon:SetSize(PORTRAIT_W, 72)
    f.dragon = dragon
    disc:SetPoint("LEFT", dragon, "LEFT", 24, 1)
    dragon:SetAtlas(DRAGON)
    -- The native target portrait is on the right. Mirror only the metalwork.
    local ulx, uly, llx, lly, urx, ury, lrx, lry = dragon:GetTexCoord()
    dragon:SetTexCoord(urx, ury, lrx, lry, ulx, uly, llx, lly)
    f.face = face
    f.level = UI.Text(f, 16, UI.COLOR.gold, "num")
    f.level:SetPoint("CENTER", disc, "CENTER")
end

local function checkDeath(_, unit)
    if ns.PlainStr(unit) and (plates[unit] or (active and not active.preview and active.unit == unit))
        and (unit ~= "mouseover" or rareRank(unit)) and UnitIsDead(unit) then lostSource(unit, true) end
end

local function portrait(unit, frame)
    frame = frame or card
    Media.SetTex(frame.face, nil)
    pcall(SetPortraitTexture, frame.face, unit)
    local path = frame.face:GetTexture()
    local missing = not ns.Plain(path) or path == 0 or path == ""
    frame.level:SetShown(missing)
    if missing then
        local level = UnitLevel(unit)
        Media.SetText(frame.level, ns.PlainNum(level) and level > 0 and tostring(level) or "?")
    end
end

local function buildCard()
    local f = CreateFrame("Frame", "HIVEFarmRareAlert", UIParent)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_PORTRAIT_UPDATE" then
            if active and ns.PlainStr(unit) and unit == active.unit and not active.preview
                and active.guid and guidOf(unit) == active.guid then portrait(unit) end
            return
        end
        checkDeath(event, unit)
    end)
    f:EnableMouse(false)
    watchHover(f)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", startDrag)
    f:SetScript("OnDragStop", finishDrag)
    f:SetScript("OnMouseDown", function()
        if active then active.moved = nil end
    end)
    f:SetScript("OnMouseUp", function()
        if active and active.preview and not active.moved and not dragging then clear() end
    end)

    local bg = f:CreateTexture(nil, "BACKGROUND")
    local title = nameLabel(f)
    title:SetPoint("CENTER", TEXT_X, 13)
    f.title = title
    bg:SetPoint("TOPLEFT", title, "LEFT", 50 - LEFT_PAD, 16)
    bg:SetPoint("BOTTOMRIGHT", title, "RIGHT", RIGHT_PAD - 30, -42)
    bg:SetColorTexture(0.055, 0.042, 0.042, 0.78)
    local fade = f:CreateTexture(nil, "BACKGROUND")
    fade:SetPoint("TOPLEFT", bg, "TOPRIGHT")
    fade:SetSize(30, HEIGHT - 24)
    fade:SetColorTexture(1, 1, 1)
    fade:SetGradient("HORIZONTAL", CreateColor(0.055, 0.042, 0.042, 0.78), CreateColor(0.055, 0.042, 0.042, 0))
    f.bg, f.fade = bg, fade

    buildPortrait(f)
    f.rank = UI.Text(f, 17, UI.COLOR.text, "strong")
    f.rank:SetPoint("CENTER", TEXT_X, -14)
    f.rank:SetWordWrap(false)
    return f
end

-- A confirmed target keeps the same portrait on its native health bar.
-- A second sighting can use the movable alert without displacing this one.
local function besidePlate(frame, plate, selected)
    -- Combat puts compact hits opposite its main cards. Once selected,
    -- either side may still have cards, so stay inside the bar's ends.
    local db = _G.HIVECombatDB
    local pos = type(db) == "table" and db.pos
    local left = pos == "left"
    if pos == "top" then
        frame:SetPoint("TOPRIGHT", plate, "BOTTOMRIGHT", -3, -2)
    elseif pos and selected then
        local edge = left and "RIGHT" or "LEFT"
        frame:SetPoint("BOTTOM" .. edge, plate, "TOP" .. edge, left and -3 or 3, 2)
    elseif left then
        frame:SetPoint("RIGHT", plate, "LEFT", -1, 0)
    else
        frame:SetPoint("LEFT", plate, "RIGHT", 1, 0)
    end
end

local mark
local function unmark()
    if not mark or not mark.unit then return end
    mark.unit = nil
    mark:UnregisterEvent("UNIT_HEALTH")
    mark:Hide()
    mark:ClearAllPoints()
end

local function markTarget(unit)
    if not ns.db.hud.rareAlert then return end
    local token = isPlate(unit) and unit or plateToken("target")
    if not token or not rankOf(token) then return end
    local plate = plateFor(token)
    if not plate then return end
    if not mark then
        mark = CreateFrame("Frame", "HIVEFarmRareMark", UIParent)
        mark:SetFrameStrata("MEDIUM")
        mark:EnableMouse(false)
        mark:SetSize(PORTRAIT_W, HEIGHT)
        buildPortrait(mark)
        mark.dragon:SetPoint("LEFT", 0, 0)
        mark:SetScript("OnEvent", function()
            if mark.unit and UnitIsDead("target") then lostSource(mark.unit, true) end
        end)
    end
    if mark.unit == token then return end
    unmark()
    mark.unit = token
    besidePlate(mark, plate, true)
    portrait(token, mark)
    mark:RegisterUnitEvent("UNIT_HEALTH", "target")
    mark:Show()
end

-- Moving onto the button clears the mouseover, even with the rare still in range.
local function emptyMouseover(unit)
    return unit == "mouseover" and not UnitExists(unit)
end

local function valid()
    if not active or active.preview or GetTime() >= active.expires then return false end
    local unit = active.unit
    if emptyMouseover(unit) then return true end
    local guid = guidOf(unit)
    if not active.guid and isPlate(unit) then
        -- Nameplate tokens remain assigned until NAME_PLATE_UNIT_REMOVED.
        return rankOf(unit) == active.rank
    end
    if guid ~= active.guid then
        local other = sourceFor(active.guid)
        if not other then return false end
        unit, active.unit = other, other
        watchCard(unit)
    end
    return rankOf(unit) == active.rank and nameOf(unit) == active.name
end

local function invalidate()
    if not active or active.preview or GetTime() >= active.expires then return clear() end
    local unit = active.unit
    lostSource(unit, rareRank(unit) and UnitIsDead(unit))
end

-- A nameplate token works for drawing, not for TargetUnit. Never interpolate
-- a restricted name into a macro or try to target an arbitrary nearby enemy.
local function exactMacro()
    local cmd = "/targetexact [nocombat] "
    if active.name then
        if not active.name:find("[%c%[%];|]") then return cmd .. active.name end
        return
    end
    if not active.displayOnly or active.rank ~= "rareelite" or not ns.Lockouts.InFarmInstance() then return end
    local id = select(8, GetInstanceInfo())
    if not ns.PlainNum(id) then return end
    -- The pointer may cross another unit on its way to the button.
    local level = active.mouseLevel
    if active.unit ~= "mouseover" then level = UnitLevel(active.unit) end
    local names = ns.Instances.RareTargets(id, level)
    if not names then return end
    -- If two candidates could match, point to the actual bar instead.
    for token in pairs(plates) do
        if token ~= active.unit and rankOf(token) == active.rank then return end
    end
    return cmd .. table.concat(names, "\n" .. cmd)
end

local paint
local function arm(macro)
    if inCombat() or not macro then return end
    if not button then
        button = ns.Disenchant.CreateSecureButton("HIVEFarmRareTarget", 1, 1, false, true)
        button:SetFrameStrata(card:GetFrameStrata())
        button:SetFrameLevel(card:GetFrameLevel() + 1)
        button:RegisterForClicks("LeftButtonUp")
        button:RegisterForDrag("LeftButton")
        watchHover(button)
        button:SetScript("OnDragStart", startDrag)
        button:SetScript("OnDragStop", finishDrag)
        button:SetScript("OnMouseDown", function() pressed = active end)
        button:SetScript("PreClick", function(self)
            if inCombat() then return end
            if not active or dragging or pressed ~= active or SpellIsTargeting() or CursorHasItem() then
                self:SetAttribute("type1", nil)
            elseif not valid() then
                invalidate()
                self:SetAttribute("type1", nil)
            elseif active.displayOnly and exactMacro() ~= self:GetAttribute("macrotext1") then
                paint()
                self:SetAttribute("type1", nil)
            end
        end)
        button:SetScript("PostClick", function(self)
            if active and not active.preview and not inCombat() and self:IsShown() then
                self:SetAttribute("type1", "macro")
            end
        end)
    end
    if not button._driverRegistered then
        local ok, result = pcall(RegisterStateDriver, button, "visibility", "[combat] hide")
        if not ok or result == false then
            pcall(UnregisterStateDriver, button, "visibility")
            return
        end
        button._driverRegistered = true
    end
    placeButton()
    button:SetAttribute("macrotext1", macro)
    button:SetAttribute("type1", "macro")
    button:Show()
    return true
end

paint = function()
    if dragging or not active then return end
    card = card or buildCard()
    if not active.preview then watchCard(active.unit) end
    -- The pointer may have left by the time combat ends and the click is armed.
    if active.displayOnly and active.unit == "mouseover" and rankOf("mouseover") then
        local level = UnitLevel("mouseover")
        if ns.PlainNum(level) then active.mouseLevel = level end
    end
    local combat = inCombat()
    local macro = not combat and not active.preview and exactMacro()
    if not combat and not macro then disarm() end
    local plate
    if (combat or (active.displayOnly and not macro)) and isPlate(active.unit) then
        plate = plateFor(active.unit)
    end
    local full = not plate
    active.onPlate = not full
    card.bg:SetShown(full)
    card.fade:SetShown(full)
    card.title:SetShown(full)
    card.rank:SetShown(full)
    card:EnableMouse(false)
    card:SetFrameStrata(plate and "MEDIUM" or "FULLSCREEN_DIALOG")
    card:ClearAllPoints()
    card.dragon:ClearAllPoints()
    if plate then
        card.dragon:SetPoint("LEFT", 0, 0)
        -- The original nameplate remains the only click target in combat.
        card:SetSize(PORTRAIT_W, HEIGHT)
        besidePlate(card, plate, false)
    else
        local rank = active.rank == "rareelite" and ns.L.RARE_ELITE or ns.L.RARE_RANK
        card.dragon:SetPoint("RIGHT", card.title, "LEFT", PORTRAIT_W - LEFT_PAD, -13)
        card.title:SetWidth(0)
        local width = 84
        if active.displayOnly then
            -- The client can draw a restricted name directly. Never measure,
            -- compare, store or use that string as the text of a macro.
            if active.unit ~= "mouseover" or rankOf("mouseover") then
                card.title._farmLastText, card.title._farmReady = nil, nil
                card.title:SetText((UnitName(active.unit)))
            end
            Media.SetText(card.rank, rank)
        else
            Media.SetText(card.title, active.name or rank)
            Media.SetText(card.rank, active.preview and ns.L.RARE_DRAG or (active.name and rank or ""))
            width = math.min(MAX_NAME, math.max(UI.TextWidth(card.title), UI.TextWidth(card.rank), active.preview and 122 or 82)) + 2
            card.title:SetWidth(width)
        end
        card:SetSize(width + LEFT_PAD + RIGHT_PAD, HEIGHT)
        place(card)
        if not combat then
            local clickable = arm(macro)
            card:EnableMouse(not clickable)
        end
    end
    card:Show()
end

local function show(sighting, remaining)
    clear()
    interrupted = nil
    active = sighting
    local duration = remaining or DURATION
    active.expires = GetTime() + duration
    syncFlags()
    paint()
    portrait(active.unit)
    if active.preview then return end
    local function expire()
        if active ~= sighting then return end
        if active.crossedAt then
            finishCrossing(active, active.crossedAt)
            if active ~= sighting then return end
        end
        if dragging or (not inCombat() and not active.onPlate and active.hover) then
            -- Hover extends the current click only, never a later sighting.
            active.heldOpen = true
            active.expires = GetTime() + 2
            C_Timer.After(2, expire)
        else
            clear()
        end
    end
    C_Timer.After(duration, expire)
end

function Rares.Preview(center)
    if inCombat() then return end
    if center then ns.db.hud.rareX, ns.db.hud.rareY = nil, nil end
    show({ unit = "player", name = ns.L.RARE_ALERT, rank = "rareelite", preview = true })
end

function Rares.EndPreview()
    if active and active.preview then clear() end
end

local syncEvents

local function reset()
    interrupted = nil
    unmark()
    clear()
    seen, recent, sources = {}, {}, {}
    plates, quietUntil = {}, 0
    syncFlags()
end

function Rares.SetEnabled(enabled)
    ns.db.hud.rareAlert = enabled and true or false
    reset()
    syncEvents()
end

-- A short quiet period covers plate churn when both name and GUID are hidden.
local function reportKeys(unit, rank, dungeon, guid, name)
    local level = UnitLevel(unit)
    local area = dungeon and "in:" or "out:"
    local fallback = area .. rank .. ":" .. (ns.PlainNum(level) and level or 0)
    return fallback, name and area .. name or (not guid and fallback)
end

-- Combat can change which identifiers are readable. Compare the strongest
-- shared identifier, using rank and level only for a short interruption.
local function sameMob(last, guid, name, fallback)
    if guid and last.guid then return guid == last.guid end
    if name and last.name then return name == last.name end
    return last.fallback == fallback
end

local function remainingTime(guid, name, fallback, now)
    if not interrupted or interrupted.untilTime <= now then return end
    if now >= interrupted.compareUntil and not (guid and interrupted.guid) then return end
    if sameMob(interrupted, guid, name, fallback) then return interrupted.remaining end
end

-- A completed alert also stays quiet when its GUID becomes hidden or readable.
local function remember(guid, name, fallback, now)
    local last = recent[fallback]
    if not last or last.guid ~= guid or last.name ~= name then
        last = { guid = guid, name = name, fallback = fallback }
        recent[fallback] = last
    end
    last.untilTime = now + 60
end

local function forgetReport(report)
    if report.key then recent[report.key] = nil end
    recent[report.fallback] = nil
end

local function leavePlate(unit, dead)
    local plate = plates[unit]
    if not plate then return end
    plates[unit] = nil
    syncFlags()
    if dead then return forgetReport(plate) end
    local now = GetTime()
    remember(plate.guid, plate.name, plate.fallback, now)
    local last = plate.name and recent[plate.key]
    if last then last.untilTime = math.max(last.untilTime, now + 60) end
end

local function matchesReport(unit)
    if rankOf(unit) ~= active.rank then return false end
    local dungeon = ns.Lockouts.InFarmInstance()
    local fallback = reportKeys(unit, active.rank, dungeon)
    return sameMob(active, guidOf(unit), nameOf(unit), fallback)
end

local function selectedReport()
    local same = isTarget(active.unit, active.guid)
    if same or (active.guid and guidOf("target")) or isPlate(active.unit) then return same end
    -- The pointer may have left the rare (or party comparisons may be unavailable in combat).
    if same == nil or (active.unit == "mouseover" and not rareRank("mouseover")) then
        return matchesReport("target")
    end
    return false
end

-- A report can outlive the plate that took over its alert. Recheck the
-- other sources only when the current one is lost, even with no visible ID.
local reports = { "party1target", "party2target", "party3target", "party4target", "focus", "softenemy", "mouseover" }
local function otherReport(unit)
    for _, token in ipairs(reports) do
        if token ~= unit and sources[token] ~= nil and matchesReport(token) then return token end
    end
end

lostSource = function(unit, dead, leftAt)
    local wasPlate = plates[unit]
    if not wasPlate and sources[unit] == nil
        and (not active or active.unit ~= unit) and (not mark or mark.unit ~= unit) then
        return
    end
    if mark and mark.unit == unit then unmark() end
    releaseSource(unit)
    leavePlate(unit, dead)
    if not active then return end
    if active.unit ~= unit then
        if wasPlate and active.onPlate and not inCombat() then paint() end
        return
    end
    if dead and not wasPlate then forgetReport(active) end
    local other = not dead and (sourceFor(active.guid) or otherReport(unit))
    if not other then
        -- Only count time with a live source. Keep no stale token, button
        -- or macro while the enemy is out of sight. The chime has its own cooldown.
        local now = leftAt or GetTime()
        if not dead and not active.heldOpen and active.unit ~= "target" and active.expires > now then
            interrupted = { guid = active.guid, name = active.name, fallback = active.fallback,
                compareUntil = now + 60, remaining = active.expires - now,
                untilTime = active.guid and seen[active.guid] == math.huge and math.huge or now + 60 }
        end
        return clear()
    end
    active.unit, active.crossedAt = other, nil
    active.mouseBackup = other == "mouseover"
    -- The replacement can expose different identifiers after combat.
    active.guid = guidOf(other)
    active.name, active.displayOnly = nameOf(other)
    local dungeon = ns.Lockouts.InFarmInstance()
    active.fallback, active.key = reportKeys(other, active.rank, dungeon, active.guid, active.name)
    -- Keep the button that owns the drag. The rare is still the same.
    paint()
    portrait(other)
end

local function sameLive(live, unit, guid, name)
    if not live then return false end
    if guid and live.guid then return guid == live.guid end
    return unit == live.unit and (not name or not live.name or live.name == name)
end

local function sight(unit, newTarget)
    if not ns.db.hud.rareAlert or dragging then return end
    local rank, reason = rankOf(unit)
    if not rank then
        if not reason and sources[unit] == nil and not plates[unit] and not active and not mark then return end
        if unit == "mouseover" and active and active.unit == unit and not rareRank(unit)
            and (not active.mouseBackup or (not inCombat() and button and button:IsShown())) then
            return leaveMouseover()
        end
        lostSource(unit, reason == "dead")
        -- Recheck an earlier party target or focus when its nearby plate leaves.
        if reason == "distant" and not isPlate(unit) then sources[unit] = false end
        return
    end
    local dungeon, inside = ns.Lockouts.InFarmInstance()
    if not dungeon and inside ~= false then return end
    local origUnit = unit
    local origGuid = guidOf(unit)
    local guid = origGuid
    local name, displayOnly = nameOf(unit)
    if not origGuid and not isPlate(origUnit) then
        local token = plateToken(origUnit)
        if token and rankOf(token) == rank then
            unit, guid = token, guidOf(token)
            name, displayOnly = nameOf(unit)
        end
    end
    local live = active and not active.preview and active
    if live and live.unit == origUnit and not sameLive(live, origUnit, guid, name) then
        lostSource(origUnit)
        live = active and not active.preview and active
    end
    if sources[origUnit] and sources[origUnit] ~= origGuid then releaseSource(origUnit) end
    if not origGuid and not isPlate(origUnit) then
        -- Remember the report for this visit even if its GUID is hidden.
        sources[origUnit] = false
    end
    local now = GetTime()
    local plate = isPlate(unit)
    local fallback, key = reportKeys(unit, rank, dungeon, guid, name)
    local resume = remainingTime(guid, name, fallback, now)
    -- Different tokens may expose neither a name nor a comparable identity.
    -- Keep the real plate in place when a secondary report cannot be linked.
    if not resume and not guid and not plate and (not active or active.unit ~= unit)
        and (next(plates) or now < quietUntil) then return end
    local previous = plates[unit]
    local last = key and name and recent[key]
    local similar = recent[fallback]
    local muted = (last and last.untilTime > now and sameMob(last, guid, name, fallback))
        or (similar and similar.untilTime > now and sameMob(similar, guid, name, fallback))
    if plate and muted and not previous then
        for _, other in pairs(plates) do
            if (key and other.key == key)
                or ((not name or not other.name) and other.fallback == fallback) then muted = false; break end
        end
    end
    if plate and (not previous or previous.guid ~= guid or previous.key ~= key
        or previous.name ~= name or previous.fallback ~= fallback) then
        plates[unit] = { guid = guid, key = key, name = name, fallback = fallback }
        syncFlags()
    end
    local same = sameLive(live, unit, guid, name)
    local fromReport = plate and live and not isPlate(live.unit)
        and sameMob(live, guid, name, fallback)
    local duplicate = (previous and (not guid or not previous.guid or previous.guid == guid))
        or (guid and seen[guid] and seen[guid] > now) or sourceFor(guid) or muted
    if not duplicate then
        for id, untilTime in pairs(seen) do if untilTime <= now then seen[id] = nil end end
        for id, entry in pairs(recent) do if entry.untilTime <= now then recent[id] = nil end end
    end
    remember(guid, name, fallback, now)
    if guid then
        sources[unit] = guid
        seen[guid] = dungeon and math.huge or now + 60
    end
    -- A second rare can share the level while the first one's GUID becomes hidden.
    if name then
        local entry = last or {}
        entry.guid, entry.name = guid or entry.guid, name
        entry.untilTime = dungeon and math.huge or now + 60
        recent[key] = entry
    end
    -- Selecting a rare can be its very first report when plates are off.
    -- Later name updates on a confirmed target must not restart the alert.
    local firstReport = unit == "target" and not resume and (newTarget or same)
    if not firstReport and isTarget(unit, guid) then
        if resume then interrupted = nil end
        if same or (fromReport and selectedReport()) then
            clear()
        elseif plate and not previous and live and live.displayOnly and not live.onPlate and not inCombat() then
            paint()
        end
        markTarget(unit)
        return
    end
    if same or fromReport then
        live.crossedAt = nil
        -- Prefer a stable plate over a party target or a transient mouseover.
        if (unit ~= live.unit and (plate or not guidOf(live.unit)))
            or (not live.name and (name or (displayOnly and not live.displayOnly)))
            or (not live.guid and guid) or rank ~= live.rank then
            live.unit, live.name, live.displayOnly = unit, name, displayOnly
            live.guid, live.rank, live.key = guid, rank, key
            live.fallback = fallback
            disarm()
            paint()
            portrait(unit)
        end
        return
    end
    if duplicate and not resume then
        if plate and not previous and live and live.displayOnly and not live.onPlate and not inCombat() then
            paint()
        end
        return
    end
    local entry = { unit = unit, rank = rank, name = name, displayOnly = displayOnly,
        guid = guid, key = key, fallback = fallback }
    show(entry, resume)
    if not resume and (guid or now >= quietUntil) then Rares.PlaySound() end
    quietUntil = entry.expires
    if not name and not displayOnly then
        -- A newly acquired plate can precede its name and UNIT_NAME_UPDATE.
        local function retry()
            if active == entry and not entry.name and not entry.displayOnly then sight(entry.unit) end
        end
        C_Timer.After(0.15, retry)
        C_Timer.After(0.8, retry)
    end
end

local function changed(event, unit)
    if not ns.PlainStr(unit) then return end
    if WATCHED_UNITS[unit] or isPlate(unit) then sight(unit) end
    -- On reappearing, a rare's plate can precede UnitIsVisible. Give the
    -- client one frame update without scanning other plates or polling.
    local pending = interrupted
    if event ~= "NAME_PLATE_UNIT_ADDED" or not pending or pending.untilTime <= GetTime() then return end
    if not rareRank(unit) or UnitIsVisible(unit) then return end
    local function retry()
        if interrupted ~= pending or pending[unit] ~= retry then return end
        pending[unit] = nil
        sight(unit)
    end
    pending[unit] = retry
    C_Timer.After(0.25, retry)
end

local function onTargetChanged()
    unmark()
    if active and not active.preview then
        if active.unit == "target" then
            lostSource("target")
        elseif selectedReport() then
            markTarget(active.unit)
            return clear()
        end
    end
    for token, plate in pairs(plates) do
        if isTarget(token, plate.guid) then
            if sources.target ~= nil and (not plate.guid or sources.target ~= plate.guid) then
                releaseSource("target")
            end
            markTarget(token)
            return
        end
    end
    sight("target", true)
end

local function handlePartyTarget(unit)
    local target = ns.PlainStr(unit) and PARTY_TARGETS[unit]
    if target then sight(target) end
end

local function onPartyTarget(_, _, unit)
    ns.Guard("UNIT_TARGET", handlePartyTarget, unit)
end

local function handleEvent(event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" or event == "UNIT_CLASSIFICATION_CHANGED" or event == "UNIT_NAME_UPDATE" then
        changed(event, unit)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if not ns.PlainStr(unit) then return end
        if interrupted then interrupted[unit] = nil end
        lostSource(unit)
    elseif event == "UNIT_FLAGS" then
        checkDeath(event, unit)
    elseif event == "PLAYER_TARGET_CHANGED" then
        onTargetChanged()
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        sight("mouseover")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        sight("focus")
    elseif event == "PLAYER_SOFT_ENEMY_CHANGED" then
        sight("softenemy")
    elseif event == "PLAYER_REGEN_DISABLED" then
        fighting = true
        if active and active.preview then return clear() end
        stopDrag()
        paint()
    elseif event == "PLAYER_REGEN_ENABLED" then
        fighting = false
        disarm()
        if not active then return end
        if active.unit == "mouseover" and not active.mouseBackup and not rareRank("mouseover") then
            if GetTime() >= active.expires then return clear() end
            return paint()
        end
        if not active.guid or not active.name then sight(active.unit) end
        if not valid() then return invalidate() end
        paint()
    elseif event == "PLAYER_LEAVING_WORLD" then
        fighting = false
        interrupted = nil
        unmark()
        clear()
        -- Stepping out and back in without resetting continues the same visit.
        for token in pairs(sources) do releaseSource(token) end
        for token in pairs(plates) do leavePlate(token) end
    elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
        paint()
    end
end

local function onEvent(_, event, unit)
    ns.Guard(event, handleEvent, event, unit)
end

syncFlags = function()
    if not eventFrame or not eventsActive then return end
    local need = ((active ~= nil and not active.preview) or next(plates) ~= nil) and true or false
    if need == watchingFlags then return end
    watchingFlags = need
    if need then
        eventFrame:RegisterEvent("UNIT_FLAGS")
    else
        eventFrame:UnregisterEvent("UNIT_FLAGS")
    end
end

syncEvents = function()
    if not ns.loggedIn then return end
    local enabled = ns.db and ns.db.hud and ns.db.hud.rareAlert and true or false
    if enabled then
        fighting = InCombatLockdown() and true or false
        if eventsActive then return end
        if not eventFrame then
            eventFrame = CreateFrame("Frame")
            eventFrame:SetScript("OnEvent", onEvent)
        end
        for i = 1, #BASE_EVENTS do
            eventFrame:RegisterEvent(BASE_EVENTS[i])
        end
        if not partyFrames then
            partyFrames = {}
            for i = 1, #PARTY_UNITS do
                local f = CreateFrame("Frame")
                f:SetScript("OnEvent", onPartyTarget)
                partyFrames[i] = f
            end
        end
        for i = 1, #PARTY_UNITS do
            partyFrames[i]:RegisterUnitEvent("UNIT_TARGET", PARTY_UNITS[i])
        end
        eventsActive = true
        syncFlags()
    else
        fighting = false
        watchingFlags = false
        if not eventsActive then return end
        eventsActive = false
        if eventFrame then
            if eventFrame.UnregisterAllEvents then
                eventFrame:UnregisterAllEvents()
            else
                for i = 1, #BASE_EVENTS do eventFrame:UnregisterEvent(BASE_EVENTS[i]) end
                eventFrame:UnregisterEvent("UNIT_FLAGS")
            end
        end
        if partyFrames then
            for i = 1, #PARTY_UNITS do
                partyFrames[i]:UnregisterEvent("UNIT_TARGET")
            end
        end
    end
end

ns.On("LOGIN", syncEvents)
ns.On("FONTS_CHANGED", paint)
ns.On("INSTANCES_RESET", reset)
ns.On("INSTANCE_ENTERED", reset)
