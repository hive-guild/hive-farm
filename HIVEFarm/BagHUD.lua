local _, ns = ...
local BA, ID = ns.BagActions, ns.LootIdentity
local actions, opt = BA.Actions, BA.Actions.cache
-- One calm button for every bag action (Disenchant.lua). Only "ready to combine" is green:
-- the swords wait half a minute for that moment.
local function plainTheme(over)
    local th = {}
    for k, v in pairs(ns.Disenchant.THEME) do th[k] = v end
    th.useSpellIcon = nil
    for k, v in pairs(over) do th[k] = v end
    return th
end

local COMBINE_THEMES = {
    equip = plainTheme({ blizzIcon = actions.COMBINE_ICON_FALLBACK }),
    cooldown = plainTheme({
        blizzIcon = actions.COMBINE_ICON_FALLBACK,
        textCol = { 0.745, 0.773, 0.816 }, -- #bec5d0 (subdued while ticking down)
        hoverTextCol = { 0.745, 0.773, 0.816 },
    }),
    ready = plainTheme({
        bg = { 0.090, 0.265, 0.170 },      -- rich HIVE emerald well: ready to combine now
        bgAlpha = 0.86,
        hoverBg = { 0.130, 0.355, 0.228 },
        border = { 0.227, 0.816, 0.471 },  -- #3ad078 (visible resting rim)
        borderAlpha = 0.78,
        hoverBorder = { 0.620, 0.945, 0.755 },
        hoverBorderAlpha = 0.98,
        blizzIcon = actions.COMBINE_ICON_FALLBACK,
        textCol = { 0.620, 0.945, 0.755 }, -- #9ef1c1 (distinct in obsidian & frameless)
        hoverTextCol = { 1.000, 1.000, 1.000 },
        framelessHoverCol = { 0.780, 0.980, 0.860 },
    }),
}

local OPEN_THEME = plainTheme({ icon = "open", blizzIcon = actions.OPEN_ICON_FALLBACK })

local function hudSigChanged(lowBags, free)
    local j = lowBags and actions.cheapestJunk or nil
    local c = actions.combineCand
    local o = actions.openQueue[1]
    local warning = free and free <= ns.Tracker.BAG_WARNING and free or nil
    local jBag = j and j.bag or -1
    local jSlot = j and j.slot or -1
    local jVal = j and j.totalValue or -1
    local jGuid = j and j.guid or ""
    local cRes = c and c.resultID or -1
    local cStage = c and c.stage or ""
    local cRem = c and c.cooldownRem or -1
    local cGuid = c and c.guid or ""
    local cBag = c and c.bag or -1
    local cSlot = c and c.slot or -1
    local cGain = c and c.gain or 0
    local oCount = actions.openCount
    local oGuid = o and o.guid or ""
    local oBag = o and o.bag or -1
    local oSlot = o and o.slot or -1
    local oIcon = o and o.icon or ""
    local empty = not j and not c and not o and not warning
    if empty then
        if not opt.sigInit then return false end
        opt.sigInit = false
        return true
    end
    if opt.sigInit and opt.warning == warning
        and opt.jBag == jBag and opt.jSlot == jSlot and opt.jVal == jVal and opt.jGuid == jGuid
        and opt.cRes == cRes and opt.cStage == cStage and opt.cRem == cRem and opt.cGuid == cGuid
        and opt.cBag == cBag and opt.cSlot == cSlot and opt.cGain == cGain
        and opt.oCount == oCount and opt.oGuid == oGuid and opt.oBag == oBag and opt.oSlot == oSlot
        and opt.oIcon == oIcon then
        return false
    end
    opt.sigInit = true
    opt.warning = warning
    opt.jBag, opt.jSlot, opt.jVal, opt.jGuid = jBag, jSlot, jVal, jGuid
    opt.cRes, opt.cStage, opt.cRem, opt.cGuid = cRes, cStage, cRem, cGuid
    opt.cBag, opt.cSlot, opt.cGain = cBag, cSlot, cGain
    opt.oCount, opt.oGuid, opt.oBag, opt.oSlot, opt.oIcon = oCount, oGuid, oBag, oSlot, oIcon
    return true
end

function BA.ScanHudActions(openablesOnly, forceRefresh)
    local free = BA.freeSlots()
    local lowBags = (free ~= nil and free <= actions.LOW_BAG_THRESHOLD)
    if not openablesOnly then
        if lowBags then
            BA.ScanJunk()
            actions.scannedLowBags = true
        else
            actions.cheapestJunk = nil
            actions.scannedLowBags = false
        end
    elseif not lowBags then
        actions.cheapestJunk = nil
        actions.scannedLowBags = false
    end
    BA.ScanCombine()
    BA.ScanOpenables()

    if hudSigChanged(lowBags, free) or forceRefresh then
        ns.Emit("BAG_ACTIONS_UPDATED")
    end
end

local function onOpenLeftClick(btn)
    local item = (btn and btn._target) or actions.openQueue[1]
    if not item then return end
    local s = ns.db.session
    actions.pendingOpen = { item = item, at = ns.Now(), session = s, running = s.running,
        entry = s.items[item.key], origin = ID.Origin(item) }
end

local function onCombineLeftClick(btn)
    local item = (btn and btn._target) or actions.combineCand
    if not item or item.stage ~= "equip" then return end
    local slots = {}
    for i = 1, #actions.combineSwap.slots do
        local s = actions.combineSwap.slots[i]
        local cur = BA.readEquippedSlot(s)
        if type(cur) == "table" and not ns.Tracker.IsCombineUseItem(cur.id) then
            slots[s] = cur
            actions.combineSwap.last[s] = cur
        elseif cur == false and type(actions.combineSwap.last[s]) == "table" then
            slots[s] = actions.combineSwap.last[s]
        end
    end
    actions.combineSwap.pending = {
        session = ns.db and ns.db.session or nil,
        resultID = item.resultID,
        useGuid = item.guid,
        useID = item.id,
        at = ns.Now(),
        slots = slots,
    }
end

local junkAct = { kind = "junk" }
local deAct = { kind = "disenchant" }
local combineSpec = {
    mode = "combine",
    theme = COMBINE_THEMES.equip,
    onLeftClick = onCombineLeftClick,
    onRightClick = function() BA.SkipCombine() end,
    onSkip = function() BA.SkipCombine() end,
    onTooltip = BA.ShowCombineTooltip,
    onSkipTooltip = BA.ShowCombineSkipTooltip,
}
local combineAct = { kind = "combine", spec = combineSpec }
local openSpec = {
    mode = "open",
    theme = OPEN_THEME,
    onLeftClick = onOpenLeftClick,
    onRightClick = BA.SkipNextOpen,
    onTooltip = BA.ShowOpenTooltip,
}
local openAct = { kind = "open", spec = openSpec }
local lastOpenBag, lastOpenSlot, lastOpenCount

local function buildCombineAction(hudCfg)
    local cand = actions.combineCand
    if not cand then return nil end
    BA.refreshCombineStage(cand)
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    combineSpec.target = cand
    combineSpec.icon = cand.icon or actions.COMBINE_ICON_FALLBACK
    combineSpec.frameless = hudCfg and hudCfg.frameless and true or false
    combineSpec.countText = nil
    if cand.stage == "equip" then
        combineSpec.theme = COMBINE_THEMES.equip
        combineSpec.label = L.HUD_COMBINE_EQUIP or "Equip sword"
        combineSpec.valText = "+" .. ns.FormatGold(cand.gain or 0, true)
        combineSpec.valCol = UI and UI.MoneyColor(cand.gain or 0, true) or nil
        combineSpec.macro = ("/use %d %d"):format(cand.bag, cand.slot)
        combineSpec.disabled = false
    elseif cand.stage == "cooldown" then
        combineSpec.theme = COMBINE_THEMES.cooldown
        combineSpec.label = L.HUD_COMBINE_NAME or "Combine"
        local rem = cand.cooldownRem
        if rem then
            local vt = opt.cdVal[rem]
            if not vt then
                vt = ("%d:%02d"):format(math.floor(rem / 60), rem % 60)
                opt.cdVal[rem] = vt
            end
            combineSpec.valText = vt
        else
            combineSpec.valText = "…"
        end
        combineSpec.valCol = C and C.amber or nil
        combineSpec.macro = nil
        combineSpec.disabled = true
    else
        combineSpec.theme = COMBINE_THEMES.ready
        combineSpec.label = L.HUD_COMBINE_NAME or "Combine"
        combineSpec.valText = "+" .. ns.FormatGold(cand.gain or 0, true)
        combineSpec.valCol = UI and UI.MoneyColor(cand.gain or 0, true) or nil
        combineSpec.macro = ("/use %d"):format(cand.equipSlot)
        combineSpec.disabled = false
    end
    combineAct.item = cand
    return combineAct
end

function BA.GetHudAction()
    if ID.Blocked() or (ns.db and ns.db.run and ns.db.run.corpsePaused) then return nil end
    local hudCfg = ns.db and ns.db.hud
    local allowBagActions = not hudCfg or (hudCfg.showBagActions ~= false)
    local allowDE = not hudCfg or (hudCfg.showDisenchant ~= false)
    local canProcess = ns.Tracker.CanProcessLoot()

    -- Keep an in-progress combine (already equipped: 30s cooldown or ready to forge) visible
    -- even when bags hit <= 2 free slots at the final boss, and combining frees a bag slot.
    if allowBagActions and canProcess and actions.combineCand and actions.combineCand.equipSlot then
        return buildCombineAction(hudCfg)
    end

    -- Priority 1: Drop cheapest gray junk when free bag slots <= 2
    if allowBagActions then
        local free = BA.freeSlots()
        if free ~= nil and free <= actions.LOW_BAG_THRESHOLD then
            if not actions.scannedLowBags then
                BA.ScanJunk()
                actions.scannedLowBags = true
            end
            if actions.cheapestJunk then
                junkAct.item = actions.cheapestJunk
                return junkAct
            end
        end
    end

    if not canProcess then return nil end

    -- Priority 2: Combine session drops into a higher-value item (Equip stage)
    if allowBagActions and actions.combineCand then
        return buildCombineAction(hudCfg)
    end

    -- Priority 3: 1-Click Disenchant (Enchanter with profitable session gear)
    if allowDE and ns.Disenchant and ns.Disenchant.GetQueue then
        local deQ, deGain = ns.Disenchant.GetQueue()
        if #deQ > 0 then
            deAct.item = deQ[1]
            deAct.count = #deQ
            deAct.gain = deGain
            return deAct
        end
    end

    -- Priority 4: Open session-looted containers (clams, bags, lockboxes with hasLoot == true)
    local nextOpen = allowBagActions and actions.openQueue[1] or nil
    if nextOpen and actions.openCount > 0 then
        local L = ns.L
        if lastOpenBag ~= nextOpen.bag or lastOpenSlot ~= nextOpen.slot then
            lastOpenBag, lastOpenSlot = nextOpen.bag, nextOpen.slot
            openSpec.macro = ("/use %d %d"):format(nextOpen.bag, nextOpen.slot)
        end
        if lastOpenCount ~= actions.openCount then
            lastOpenCount = actions.openCount
            openSpec.countText = ("%d×"):format(actions.openCount)
        end
        openSpec.target = nextOpen
        openSpec.label = L.HUD_OPEN_NAME or "Open"
        openSpec.icon = nextOpen.icon or (ns.Media and ns.Media.ICON_OPEN) or actions.OPEN_ICON_FALLBACK
        openSpec.frameless = hudCfg and hudCfg.frameless and true or false
        openAct.item = nextOpen
        openAct.count = actions.openCount
        return openAct
    end

    return nil
end
