-- Tour.lua: Compact single-page first-launch overview for HIVE Farm (WoW Forever 16001).
-- Showcases both HUD styles (Compact tile & Micro bar) with 1:1 fidelity and live switching.
-- Builds lazily on first Show(); zero frames at load time, zero OnUpdate, combat-safe login deferral.
local _, ns = ...

local Tour = {}
ns.Tour = Tour

local UI = ns.UI
local C = UI.COLOR

local CARD_W = 464
local CARD_MIN_H = 380
local PAD_X = 20
local SEG_H = 26
local STAGE_H_COMPACT = 250
local STAGE_H_MICRO = 112
local ROW_PAD_Y = 7

local frame
local built = false
local pendingOnCombatEnd = false
local selectedMode = "compact"

local ROWS = {
    { icon = "gear",    tint = C.gold, key = "TOUR_R1_KEY", txt = "TOUR_R1_TXT" },
    { icon = "play",    tint = C.ok,   key = "TOUR_R2_KEY", txt = "TOUR_R2_TXT" },
    { icon = "dungeon", tint = C.sky,  key = "TOUR_R3_KEY", txt = "TOUR_R3_TXT" },
}

local function markSeen()
    if ns.db then
        ns.db.tourSeen = true
    end
end

local function inCombat()
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return true end
    if type(UnitAffectingCombat) == "function" and UnitAffectingCombat("player") then return true end
    return false
end

-- Wrapped height: trust GetStringHeight, but never below lines estimated from unbounded width
local function textH(fs, lineH)
    local h = fs.GetStringHeight and fs:GetStringHeight() or 0
    if not ns.PlainNum(h) or h <= 0 then h = lineH end
    local w = fs.GetWidth and fs:GetWidth() or 0
    local uw = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or 0
    if ns.PlainNum(w) and w > 0 and ns.PlainNum(uw) and uw > 0 then
        h = math.max(h, math.ceil(uw / w) * lineH)
    end
    return math.ceil(h)
end

local function layoutCard()
    if not frame then return end
    local L = ns.L
    local isMicro = (selectedMode == "micro")
    local stageH = isMicro and STAGE_H_MICRO or STAGE_H_COMPACT

    frame.heading:SetText(L.TOUR_TITLE or "")
    frame.lead:SetText(L.TOUR_LEAD or "")

    local y = 78 + textH(frame.lead, 16) + 10
    frame.modeSeg:ClearAllPoints()
    frame.modeSeg:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + SEG_H + 10

    frame.demo:SetHeight(stageH)
    frame.demo:ClearAllPoints()
    frame.demo:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + stageH + 12

    for i = 1, #ROWS do
        local row = frame.rows[i]
        local def = ROWS[i]
        row.key:SetText(L[def.key] or "")
        row.desc:SetText(L[def.txt] or "")
        local rowH = math.max(38, textH(row.key, 15) + 2 + textH(row.desc, 15) + ROW_PAD_Y * 2)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
        row:SetHeight(rowH)
        y = y + rowH + (i < #ROWS and 6 or 0)
    end

    if frame.demoCompact then frame.demoCompact:SetShown(not isMicro) end
    if frame.demoMicro then frame.demoMicro:SetShown(isMicro) end
    if frame.styleDesc then
        frame.styleDesc:SetText(isMicro and (L.TOUR_STYLE_MICRO_DESC or "") or (L.TOUR_STYLE_COMPACT_DESC or ""))
    end
    if frame.modeSeg and frame.modeSeg.Sync then
        frame.modeSeg:Sync()
    end

    frame:SetHeight(math.max(CARD_MIN_H, y + 16 + 46))
end

-- Separate non-TRILINEAR portrait helper for Stratholme demo (never shares Texture with vector icons)
local function addDemoBossIcon(parent, size)
    local key = parent:CreateTexture(nil, "BORDER")
    key:SetSize(size + 2, size + 2)
    key:SetColorTexture(0, 0, 0, 0.90)

    local zTex = ns.Media.ZoneIcon and ns.Media.ZoneIcon("Stratholme") or nil
    if zTex then
        local boss = UI.Unsnap(parent:CreateTexture(nil, "ARTWORK"))
        boss:SetSize(size, size)
        boss:SetPoint("CENTER", key, "CENTER", 0, 0)
        boss:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        ns.Media.SetTex(boss, zTex)
        return key
    end
    key:Hide()
    local ico = UI.Unsnap(parent:CreateTexture(nil, "ARTWORK"))
    ico:SetSize(12, 12)
    ns.Media.SetIcon(ico, "dungeon")
    ico:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
    return ico
end

local function buildCompactPreview(parent)
    local L = ns.L
    local w, h = 286, 204
    local d = CreateFrame("Frame", nil, parent)
    d:SetSize(w, h)
    d:SetPoint("TOP", parent, "TOP", 0, -10)

    UI.OuterKeyline(d, 0.75)
    UI.Slab(d, C.night, 0.98, C.edge)
    UI.AddSheen(d, 24)

    -- 2px HIVE Ember topbar (1:1 synced with live Compact HUD)
    local topBar = d:CreateTexture(nil, "ARTWORK")
    topBar:SetPoint("TOPLEFT", d, "TOPLEFT", 1, -1)
    topBar:SetPoint("TOPRIGHT", d, "TOPRIGHT", -1, -1)
    topBar:SetHeight(2)
    UI.SetColor(topBar, C.ember, 0.92)

    -- Header bar (24px)
    local headBg = d:CreateTexture(nil, "BACKGROUND", nil, 1)
    headBg:SetPoint("TOPLEFT", 1, -3)
    headBg:SetPoint("TOPRIGHT", -1, -3)
    headBg:SetHeight(24)
    UI.SetColor(headBg, C.void, 0.80)

    local ico = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    ico:SetSize(16, 16)
    ico:SetPoint("TOPLEFT", d, "TOPLEFT", 8, -7)
    ns.Media.SetTex(ico, ns.Media.ICON)

    local wm = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    wm:SetSize(math.floor(11 * ns.Media.WORDMARK_RATIO + 0.5), 11)
    wm:SetPoint("LEFT", ico, "RIGHT", 6, 0)
    ns.Media.SetTex(wm, ns.Media.WORDMARK)
    wm:SetTexCoord(unpack(ns.Media.WORDMARK_COORDS))

    local sub = UI.Text(d, 12, C.text3, "caps")
    sub:SetPoint("LEFT", wm, "RIGHT", 5, 0)
    sub:SetText(L.ADDON_SUB)

    local closeIco = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    closeIco:SetSize(12, 12)
    closeIco:SetPoint("TOPRIGHT", d, "TOPRIGHT", -9, -9)
    ns.Media.SetIcon(closeIco, "close")
    closeIco:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 0.82)

    local gearIco = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    gearIco:SetSize(12, 12)
    gearIco:SetPoint("RIGHT", closeIco, "LEFT", -8, 0)
    ns.Media.SetIcon(gearIco, "gear")
    gearIco:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 0.82)

    local swapBtn = UI.IconButton(d, 18, "collapse", C.text2, C.white, function()
        Tour.SelectMode("micro")
    end, true)
    swapBtn:SetPoint("RIGHT", gearIco, "LEFT", -4, 0)
    d.swapBtn = swapBtn

    -- Full-width recessed GPH well (62px): status row -> GPH + Session -> Gold/Items split (1:1 with HUD.lua)
    local well = CreateFrame("Frame", nil, d)
    well:SetPoint("TOPLEFT", d, "TOPLEFT", 1, -27)
    well:SetPoint("TOPRIGHT", d, "TOPRIGHT", -1, -27)
    well:SetHeight(62)
    local wellBg = well:CreateTexture(nil, "BACKGROUND")
    wellBg:SetAllPoints(well)
    UI.SetColor(wellBg, C.void, 0.62)
    local wellDiv = well:CreateTexture(nil, "ARTWORK")
    wellDiv:SetPoint("BOTTOMLEFT", 0, 0)
    wellDiv:SetPoint("BOTTOMRIGHT", 0, 0)
    wellDiv:SetHeight(1)
    UI.SetColor(wellDiv, C.edge, 0.60)

    local dotKey = well:CreateTexture(nil, "BORDER")
    dotKey:SetSize(8, 8)
    dotKey:SetPoint("TOPLEFT", well, "TOPLEFT", 10, -7)
    dotKey:SetColorTexture(0, 0, 0, 0.90)
    local liveDot = well:CreateTexture(nil, "ARTWORK")
    liveDot:SetSize(6, 6)
    liveDot:SetPoint("CENTER", dotKey, "CENTER", 0, 0)
    UI.SetColor(liveDot, C.ok, 1)

    local clk = UI.Text(well, 12, C.text, "num")
    clk:SetPoint("LEFT", dotKey, "RIGHT", 6, 0)
    clk:SetText("00:23:14")

    local bagWarn = UI.Text(well, 12, C.amber, "strong")
    bagWarn:SetPoint("TOPRIGHT", well, "TOPRIGHT", -10, -5)
    bagWarn:SetText(L.BAGS_LOW:format(4))
    local bagIco = UI.Unsnap(well:CreateTexture(nil, "ARTWORK"))
    bagIco:SetSize(12, 12)
    bagIco:SetPoint("RIGHT", bagWarn, "LEFT", -4, 0)
    ns.Media.SetIcon(bagIco, "bag")
    bagIco:SetVertexColor(C.amber[1], C.amber[2], C.amber[3], 1)

    local gphVal = UI.Text(well, 18, C.gold, "num")
    gphVal:SetPoint("TOPLEFT", well, "TOPLEFT", 10, -20)
    gphVal:SetText("124g")

    local gphUnit = UI.Text(well, 12, C.text3, "strong")
    gphUnit:SetPoint("BOTTOMLEFT", gphVal, "BOTTOMRIGHT", 2, 2)
    gphUnit:SetText(L.GPH_SUFFIX)

    local total = UI.Text(well, 14, C.goldCoin, "num")
    total:SetPoint("TOPRIGHT", well, "TOPRIGHT", -10, -21)
    total:SetText("48g")

    local sessLbl = UI.Text(well, 12, C.text3, "body")
    sessLbl:SetPoint("TOPRIGHT", total, "BOTTOMRIGHT", 0, -1)
    sessLbl:SetText(L.SESSION_LABEL)

    local splitLbl1 = UI.Text(well, 12, C.text3, "body")
    splitLbl1:SetPoint("TOPLEFT", well, "TOPLEFT", 10, -43)
    splitLbl1:SetText(L.RAW_GOLD)
    local splitVal1 = UI.Text(well, 12, C.goldCoin, "num")
    splitVal1:SetPoint("LEFT", splitLbl1, "RIGHT", 4, 0)
    splitVal1:SetText("12g")
    local splitDot = UI.Text(well, 12, C.edge2, "body")
    splitDot:SetPoint("LEFT", splitVal1, "RIGHT", 5, 0)
    splitDot:SetText("·")
    local splitLbl2 = UI.Text(well, 12, C.text3, "body")
    splitLbl2:SetPoint("LEFT", splitDot, "RIGHT", 5, 0)
    splitLbl2:SetText(L.ITEMS_VALUE)
    local splitVal2 = UI.Text(well, 12, C.goldCoin, "num")
    splitVal2:SetPoint("LEFT", splitLbl2, "RIGHT", 4, 0)
    splitVal2:SetText("36g")

    -- Action row (Pause + New, matching live Compact HUD 1:1)
    local ctrlY = -95
    local pauseMock = CreateFrame("Frame", nil, d)
    pauseMock:SetSize(168, 22)
    pauseMock:SetPoint("TOPLEFT", d, "TOPLEFT", 10, ctrlY)
    local pbg = pauseMock:CreateTexture(nil, "BACKGROUND")
    pbg:SetAllPoints(pauseMock)
    UI.SetColor(pbg, C.stone2, 1)
    UI.Border(pauseMock, C.edge2, 0.70)
    local pIco = UI.Unsnap(pauseMock:CreateTexture(nil, "ARTWORK"))
    pIco:SetSize(12, 12)
    pIco:SetPoint("CENTER", pauseMock, "CENTER", -22, 0)
    ns.Media.SetIcon(pIco, "pause")
    pIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
    local pTxt = UI.Text(pauseMock, 12, C.text, "strong")
    pTxt:SetPoint("LEFT", pIco, "RIGHT", 5, 0)
    pTxt:SetText(L.BTN_PAUSE)

    local newMock = CreateFrame("Frame", nil, d)
    newMock:SetSize(92, 22)
    newMock:SetPoint("TOPRIGHT", d, "TOPRIGHT", -10, ctrlY)
    local nbg = newMock:CreateTexture(nil, "BACKGROUND")
    nbg:SetAllPoints(newMock)
    UI.SetColor(nbg, C.stone2, 1)
    UI.Border(newMock, C.edge, 0.70)
    local nIco = UI.Unsnap(newMock:CreateTexture(nil, "ARTWORK"))
    nIco:SetSize(12, 12)
    nIco:SetPoint("CENTER", newMock, "CENTER", -16, 0)
    ns.Media.SetIcon(nIco, "clear")
    nIco:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 1)
    local nTxt = UI.Text(newMock, 12, C.text2, "strong")
    nTxt:SetPoint("LEFT", nIco, "RIGHT", 5, 0)
    nTxt:SetText(L.BTN_NEW_SHORT)

    -- Hairline above Run row (matching live Compact HUD)
    local runRule = d:CreateTexture(nil, "ARTWORK")
    runRule:SetPoint("TOPLEFT", 10, -123)
    runRule:SetPoint("TOPRIGHT", -10, -123)
    runRule:SetHeight(1)
    UI.SetColor(runRule, C.edge, 0.50)

    -- Run row: Stratholme boss portrait + crisp white time + zone | trophy + PB + green delta
    local runY = -137
    local runIco = addDemoBossIcon(d, 14)
    runIco:SetPoint("LEFT", d, "TOPLEFT", 10, runY)

    local runTime = UI.Text(d, 12, C.text, "num")
    runTime:SetPoint("LEFT", runIco, "RIGHT", 6, 0)
    runTime:SetText("09:42")

    local runZone = UI.Text(d, 12, C.text2, "body")
    runZone:SetPoint("LEFT", runTime, "RIGHT", 6, 0)
    runZone:SetText("Stratholme")

    local runDelta = UI.Text(d, 12, C.okText, "num")
    runDelta:SetPoint("RIGHT", d, "TOPRIGHT", -10, runY)
    runDelta:SetText("-0:33")

    local runPb = UI.Text(d, 12, C.text3, "num")
    runPb:SetPoint("RIGHT", runDelta, "LEFT", -5, 0)
    runPb:SetText("10:15")

    local trophyIco = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    trophyIco:SetSize(12, 12)
    trophyIco:SetPoint("RIGHT", runPb, "LEFT", -4, 0)
    ns.Media.SetIcon(trophyIco, "trophy")
    trophyIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.90)

    -- Hairline above 2-row Lockouts block (exact 1:1 mirror of HUD.lua:1702-1715)
    local lockRule = d:CreateTexture(nil, "ARTWORK")
    lockRule:SetPoint("TOPLEFT", 10, -151)
    lockRule:SetPoint("TOPRIGHT", -10, -151)
    lockRule:SetHeight(1)
    UI.SetColor(lockRule, C.edge, 0.50)

    local lockHeadY = -164
    local lockTitle = UI.Text(d, 12, C.text2, "strong")
    lockTitle:SetPoint("LEFT", d, "TOPLEFT", 10, lockHeadY)
    lockTitle:SetText(L.LOCKOUTS_LABEL)

    local capTxt = UI.Text(d, 12, C.amber, "num")
    capTxt:SetPoint("LEFT", lockTitle, "RIGHT", 6, 0)
    capTxt:SetText("4/5")

    local nextFree = UI.Text(d, 12, C.text3, "num")
    nextFree:SetPoint("RIGHT", d, "TOPRIGHT", -10, lockHeadY)
    nextFree:SetText(L.NEXT_FREE:format("07:30"))

    -- Row 2 of Lockouts: 5 flat borderless bars + Reset button (matching live Compact HUD)
    local lockBarY = -186
    local pipWrap = CreateFrame("Frame", nil, d)
    pipWrap:SetSize(156, 8)
    pipWrap:SetPoint("LEFT", d, "TOPLEFT", 10, lockBarY)
    for i = 1, 5 do
        local track = CreateFrame("Frame", nil, pipWrap)
        track:SetSize(27, 6)
        track:SetPoint("LEFT", (i - 1) * 32, 0)
        if i <= 4 then
            local fill = track:CreateTexture(nil, "ARTWORK")
            fill:SetAllPoints(track)
            UI.SetColor(fill, C.amber, 1)
        else
            local tbg = track:CreateTexture(nil, "BACKGROUND")
            tbg:SetAllPoints(track)
            UI.SetColor(tbg, C.void, 0.90)
            UI.Border(track, C.edge, 0.50)
        end
    end

    local resetPill = CreateFrame("Frame", nil, d)
    resetPill:SetSize(96, 22)
    resetPill:SetPoint("RIGHT", d, "TOPRIGHT", -10, lockBarY)
    local rbg = resetPill:CreateTexture(nil, "BACKGROUND")
    rbg:SetAllPoints(resetPill)
    UI.SetColor(rbg, C.stone, 0.90)
    UI.Border(resetPill, C.edge, 0.75)
    local rico = UI.Unsnap(resetPill:CreateTexture(nil, "ARTWORK"))
    rico:SetSize(12, 12)
    rico:SetPoint("CENTER", resetPill, "CENTER", -18, 0)
    ns.Media.SetIcon(rico, "lock")
    rico:SetVertexColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
    local rtxt = UI.Text(resetPill, 12, C.textDim, "strong")
    rtxt:SetPoint("LEFT", rico, "RIGHT", 5, 0)
    rtxt:SetText(L.RESET_BTN)

    return d
end

local function buildMicroPreview(parent)
    local L = ns.L
    local w, h = 264, 58
    local d = CreateFrame("Frame", nil, parent)
    d:SetSize(w, h)
    d:SetPoint("TOP", parent, "TOP", 0, -14)

    UI.OuterKeyline(d, 0.75)
    UI.Slab(d, C.night, 0.98, C.edge)
    UI.AddSheen(d, 18)

    -- 2px HIVE Ember topbar (1:1 synced with live MicroBar)
    local topBar = d:CreateTexture(nil, "ARTWORK")
    topBar:SetPoint("TOPLEFT", d, "TOPLEFT", 1, -1)
    topBar:SetPoint("TOPRIGHT", d, "TOPRIGHT", -1, -1)
    topBar:SetHeight(2)
    UI.SetColor(topBar, C.ember, 0.92)

    -- Row 1: logo + pause badge | GPH/h · session total | swap / gear / close
    local r1Y = -17
    local ico = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    ico:SetSize(20, 20)
    ico:SetPoint("LEFT", d, "TOPLEFT", 8, r1Y)
    ns.Media.SetTex(ico, ns.Media.ICON)

    local playBox = CreateFrame("Frame", nil, d)
    playBox:SetSize(20, 20)
    playBox:SetPoint("LEFT", ico, "RIGHT", 5, 0)
    local playBg = playBox:CreateTexture(nil, "BACKGROUND")
    playBg:SetAllPoints(playBox)
    UI.SetColor(playBg, C.stone2, 0.92)
    UI.Border(playBox, C.edge2, 0.75)
    local playIco = UI.Unsnap(playBox:CreateTexture(nil, "ARTWORK"))
    playIco:SetSize(12, 12)
    playIco:SetPoint("CENTER", 0, 0)
    ns.Media.SetIcon(playIco, "pause")
    playIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)

    local sep = UI.VRule(d, 14)
    UI.SetColor(sep, C.edge2, 0.72)
    sep:SetPoint("LEFT", playBox, "RIGHT", 6, 0)

    local gphVal = UI.Text(d, 14, C.gold, "num")
    gphVal:SetPoint("LEFT", sep, "RIGHT", 7, 0)
    gphVal:SetText("124g")

    local gphUnit = UI.Text(d, 12, C.text3, "strong")
    gphUnit:SetPoint("BOTTOMLEFT", gphVal, "BOTTOMRIGHT", 1, 1)
    gphUnit:SetText(L.GPH_UNIT_SHORT)

    local dotSep = UI.Text(d, 12, { 0.361, 0.408, 0.478 }, "strong")
    dotSep:SetPoint("LEFT", gphUnit, "RIGHT", 5, 0)
    dotSep:SetText("·")

    local total = UI.Text(d, 12, C.goldCoin, "num")
    total:SetPoint("LEFT", dotSep, "RIGHT", 5, 0)
    total:SetText("48g")

    local closeIco = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    closeIco:SetSize(12, 12)
    closeIco:SetPoint("RIGHT", d, "TOPRIGHT", -8, r1Y)
    ns.Media.SetIcon(closeIco, "close")
    closeIco:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 0.85)

    local gearIco = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    gearIco:SetSize(12, 12)
    gearIco:SetPoint("RIGHT", closeIco, "LEFT", -8, 0)
    ns.Media.SetIcon(gearIco, "gear")
    gearIco:SetVertexColor(C.text3[1], C.text3[2], C.text3[3], 0.85)

    local swapBtn = UI.IconButton(d, 18, "expand", C.text2, C.white, function()
        Tour.SelectMode("compact")
    end, true)
    swapBtn:SetPoint("RIGHT", gearIco, "LEFT", -4, 0)
    d.swapBtn = swapBtn

    local sepR = UI.VRule(d, 14)
    UI.SetColor(sepR, C.edge2, 0.72)
    sepR:SetPoint("RIGHT", swapBtn, "LEFT", -6, 0)

    -- Hairline between Row 1 and Row 2
    local mid = d:CreateTexture(nil, "ARTWORK")
    mid:SetPoint("TOPLEFT", d, "TOPLEFT", 8, -32)
    mid:SetPoint("TOPRIGHT", d, "TOPRIGHT", -8, -32)
    mid:SetHeight(1)
    UI.SetColor(mid, C.edge, 0.45)

    -- Row 2 (1:1 synced with live MicroBar): Stratholme portrait + white clock + 4 frei | 4/5 pips + lock reset
    local r2Y = -45
    local runIco = addDemoBossIcon(d, 14)
    runIco:SetPoint("LEFT", d, "TOPLEFT", 8, r2Y)

    local runTime = UI.Text(d, 12, C.text, "num")
    runTime:SetPoint("LEFT", runIco, "RIGHT", 5, 0)
    runTime:SetText("09:42")

    local bagIco = UI.Unsnap(d:CreateTexture(nil, "ARTWORK"))
    bagIco:SetSize(12, 12)
    bagIco:SetPoint("LEFT", runTime, "RIGHT", 8, 0)
    ns.Media.SetIcon(bagIco, "bag")
    bagIco:SetVertexColor(C.amber[1], C.amber[2], C.amber[3], 1)

    local bagFs = UI.Text(d, 12, C.amber, "strong")
    bagFs:SetPoint("LEFT", bagIco, "RIGHT", 4, 0)
    bagFs:SetText(L.BAGS_LOW:format(4))

    local resetBox = CreateFrame("Frame", nil, d)
    resetBox:SetSize(20, 20)
    resetBox:SetPoint("RIGHT", d, "TOPRIGHT", -6, r2Y)
    local resetBg = resetBox:CreateTexture(nil, "BACKGROUND")
    resetBg:SetAllPoints(resetBox)
    UI.SetColor(resetBg, C.stone, 0.85)
    UI.Border(resetBox, C.edge, 0.70)
    local resetIco = UI.Unsnap(resetBox:CreateTexture(nil, "ARTWORK"))
    resetIco:SetSize(12, 12)
    resetIco:SetPoint("CENTER", 0, 0)
    ns.Media.SetIcon(resetIco, "lock")
    resetIco:SetVertexColor(C.textDim[1], C.textDim[2], C.textDim[3], 0.90)

    local capTxt = UI.Text(d, 12, C.text2, "num")
    capTxt:SetPoint("RIGHT", resetBox, "LEFT", -6, 0)
    capTxt:SetText("4/5")

    local pipWrap = CreateFrame("Frame", nil, d)
    pipWrap:SetSize(53, 8)
    pipWrap:SetPoint("RIGHT", capTxt, "LEFT", -5, 0)
    for i = 1, 5 do
        local track = CreateFrame("Frame", nil, pipWrap)
        track:SetSize(9, 6)
        track:SetPoint("LEFT", (i - 1) * 11, 0)
        if i <= 4 then
            local fill = track:CreateTexture(nil, "ARTWORK")
            fill:SetAllPoints(track)
            UI.SetColor(fill, C.amber, 1)
        else
            local tbg = track:CreateTexture(nil, "BACKGROUND")
            tbg:SetAllPoints(track)
            UI.SetColor(tbg, C.void, 0.90)
            UI.Border(track, C.edge, 0.50)
        end
    end

    return d
end

local function buildPreviewStage(parent, width)
    -- Direct on tour obsidian with a single bottom hairline (zero nested inner box/band)
    local stage = CreateFrame("Frame", nil, parent)
    stage:SetSize(width, STAGE_H_COMPACT)

    local botLine = stage:CreateTexture(nil, "ARTWORK")
    botLine:SetPoint("BOTTOMLEFT", 0, 0)
    botLine:SetPoint("BOTTOMRIGHT", 0, 0)
    botLine:SetHeight(1)
    UI.SetColor(botLine, C.edge, 0.50)

    local compact = buildCompactPreview(stage)
    local micro = buildMicroPreview(stage)

    local desc = UI.Text(stage, 12, C.text2, "body")
    desc:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 12, 10)
    desc:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -12, 10)
    desc:SetJustifyH("CENTER")
    desc:SetWordWrap(true)

    return stage, compact, micro, desc
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local L = ns.L

    local f = CreateFrame("Frame", "HIVEFarmTour", UIParent)
    f:SetSize(CARD_W, CARD_MIN_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    -- Render cleanly above HIVEFarmWindow (DIALOG) even when launched from its footer button
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    if f.SetToplevel then f:SetToplevel(true) end
    -- Hide before hooking OnHide so initial build never sets tourSeen = true prematurely
    f:Hide()
    f:HookScript("OnHide", markSeen)

    UI.OuterKeyline(f, 0.88)
    UI.Slab(f, C.night, 0.98, C.edge)
    UI.AddSheen(f, 44)
    UI.MakeDraggable(f)

    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "HIVEFarmTour")
    end

    -- 2px HIVE-Ember top accent
    local accent = f:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    accent:SetHeight(2)
    UI.SetColor(accent, C.ember, 0.95)

    -- Calm header (40px)
    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -3)
    head:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -3)
    head:SetHeight(40)

    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints(head)
    UI.SetColor(headBg, C.void, 0.78)

    local headRule = head:CreateTexture(nil, "ARTWORK")
    headRule:SetPoint("BOTTOMLEFT", 16, 0)
    headRule:SetPoint("BOTTOMRIGHT", -16, 0)
    headRule:SetHeight(1)
    UI.SetColor(headRule, C.edge, 0.50)

    local icon = UI.Unsnap(head:CreateTexture(nil, "ARTWORK"))
    icon:SetSize(26, 26)
    icon:SetPoint("LEFT", head, "LEFT", 14, 0)
    ns.Media.SetTex(icon, ns.Media.ICON)

    local wm = UI.Unsnap(head:CreateTexture(nil, "ARTWORK"))
    wm:SetSize(math.floor(15 * ns.Media.WORDMARK_RATIO), 15)
    wm:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    ns.Media.SetTex(wm, ns.Media.WORDMARK)
    wm:SetTexCoord(unpack(ns.Media.WORDMARK_COORDS))

    local sub = UI.Text(head, 12, C.text3, "caps")
    sub:SetPoint("LEFT", wm, "RIGHT", 7, 0)
    sub:SetText(L.ADDON_SUB)

    f.closeBtn = UI.IconButton(head, 24, "close", C.text3, C.emberRim, function()
        Tour.Dismiss(false)
    end, true)
    f.closeBtn:SetPoint("RIGHT", head, "RIGHT", -10, 0)

    -- Compact single-page body
    local contentW = CARD_W - PAD_X * 2

    f.heading = UI.Text(f, 16, C.white, "strong")
    f.heading:SetPoint("TOPLEFT", f, "TOPLEFT", PAD_X, -54)
    f.heading:SetWidth(contentW)
    f.heading:SetJustifyH("LEFT")

    f.lead = UI.Text(f, 12, C.text2, "body")
    if f.lead.SetJustifyV then f.lead:SetJustifyV("TOP") end
    f.lead:SetPoint("TOPLEFT", f, "TOPLEFT", PAD_X, -78)
    f.lead:SetWidth(contentW)
    f.lead:SetJustifyH("LEFT")
    f.lead:SetWordWrap(true)

    -- Unified calm stone segmented switcher
    f.modeSeg = UI.Segmented(f, contentW, SEG_H, {
        { value = "compact", label = L.MODE_COMPACT },
        { value = "micro",   label = L.MODE_MICRO },
    }, function() return selectedMode end, function(v)
        Tour.SelectMode(v)
    end, "stone")

    -- Interactive frameless HUD preview stage
    f.demo, f.demoCompact, f.demoMicro, f.styleDesc = buildPreviewStage(f, contentW)

    -- 3 flat feature rows directly on tour obsidian (zero nested inner cards; 1px hairlines between rows)
    f.rows = {}
    local textW = contentW - 44
    for i = 1, #ROWS do
        local def = ROWS[i]
        local row = CreateFrame("Frame", nil, f)
        row:SetWidth(contentW)

        if i > 1 then
            local sep = row:CreateTexture(nil, "ARTWORK")
            sep:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 2)
            sep:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 2)
            sep:SetHeight(1)
            UI.SetColor(sep, C.edge, 0.42)
        end

        local rbar = row:CreateTexture(nil, "ARTWORK")
        rbar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -4)
        rbar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 4)
        rbar:SetWidth(2)
        UI.SetColor(rbar, def.tint, 0.90)

        local bico = UI.Unsnap(row:CreateTexture(nil, "ARTWORK"))
        bico:SetSize(14, 14)
        bico:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -(ROW_PAD_Y + 2))
        ns.Media.SetIcon(bico, def.icon)
        bico:SetVertexColor(def.tint[1], def.tint[2], def.tint[3], 1)

        row.icon = bico

        row.key = UI.Text(row, 13, C.text, "strong")
        row.key:SetPoint("TOPLEFT", row, "TOPLEFT", 36, -ROW_PAD_Y)
        row.key:SetWidth(textW)
        row.key:SetJustifyH("LEFT")

        row.desc = UI.Text(row, 12, C.text2, "body")
        row.desc:SetPoint("TOPLEFT", row.key, "BOTTOMLEFT", 0, -2)
        row.desc:SetWidth(textW)
        row.desc:SetJustifyH("LEFT")
        if row.desc.SetJustifyV then row.desc:SetJustifyV("TOP") end
        row.desc:SetWordWrap(true)

        f.rows[i] = row
    end

    -- Clean footer (46px): /hf tour hint on left, Later + Show HUD on right
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    foot:SetHeight(46)

    local footBg = foot:CreateTexture(nil, "BACKGROUND")
    footBg:SetAllPoints(foot)
    UI.SetColor(footBg, C.void, 0.80)

    local footRule = foot:CreateTexture(nil, "ARTWORK")
    footRule:SetPoint("TOPLEFT", 16, 0)
    footRule:SetPoint("TOPRIGHT", -16, 0)
    footRule:SetHeight(1)
    UI.SetColor(footRule, C.edge, 0.50)

    f.hintFs = UI.Text(foot, 12, C.text3, "body")
    f.hintFs:SetPoint("LEFT", foot, "LEFT", 18, 0)
    f.hintFs:SetText(L.TOUR_REOPEN_HINT or "/hf tour")

    f.showHudBtn = UI.Button(foot, 142, 28, L.TOUR_SHOW_HUD, "emerald", function()
        Tour.Dismiss(true)
    end)
    f.showHudBtn:SetPoint("RIGHT", foot, "RIGHT", -14, 0)

    f.laterBtn = UI.Button(foot, 78, 28, L.TOUR_LATER, "ghost", function()
        Tour.Dismiss(false)
    end)
    f.laterBtn:SetPoint("RIGHT", f.showHudBtn, "LEFT", -8, 0)

    frame = f
    built = true
end

function Tour.GetSelectedMode()
    return selectedMode
end

function Tour.SelectMode(mode)
    if mode ~= "compact" and mode ~= "micro" then return end
    selectedMode = mode
    if ns.HUD and ns.HUD.SetMode then
        ns.HUD.SetMode(mode)
    elseif ns.db and ns.db.hud then
        ns.db.hud.mode = mode
    end
    layoutCard()
end

function Tour.Show()
    pendingOnCombatEnd = false
    if ns.db and ns.db.hud and (ns.db.hud.mode == "compact" or ns.db.hud.mode == "micro") then
        selectedMode = ns.db.hud.mode
    else
        selectedMode = "compact"
    end
    if not built then build() end
    if not frame then return end
    layoutCard()
    frame:Show()
    if frame.Raise then frame:Raise() end
end

function Tour.Hide()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        markSeen()
    end
end

function Tour.Dismiss(showHud)
    markSeen()
    if frame and frame:IsShown() then
        frame:Hide()
    end
    if showHud and ns.HUD then
        if ns.HUD.SetMode then ns.HUD.SetMode(selectedMode) end
        if ns.HUD.SetShown then ns.HUD.SetShown(true) end
    end
end

function Tour.IsShown()
    return (frame ~= nil and frame:IsShown()) and true or false
end

function Tour.MaybeShowOnLogin()
    if not ns.db or ns.db.tourSeen then
        pendingOnCombatEnd = false
        return false
    end
    if inCombat() then
        pendingOnCombatEnd = true
        return false
    end
    pendingOnCombatEnd = false
    Tour.Show()
    return true
end

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if pendingOnCombatEnd then
            pendingOnCombatEnd = false
            if ns.db and not ns.db.tourSeen then
                Tour.Show()
            end
        end
    end)
    Tour.MaybeShowOnLogin()
end)
