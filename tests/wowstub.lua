-- wowstub.lua: Minimal WoW Forever (Interface 16001) Lua 5.1 test environment for HIVEFarm.
-- Enforces WoW's SecureActionButtonTemplate combat-lockdown rules to catch taint regressions.
local M = {}
local guidCounter = 0

local function hasProtectedDescendant(w)
    if w._protected then return true end
    for i = 1, #w._children do
        if hasProtectedDescendant(w._children[i]) then return true end
    end
    return false
end

local function hasProtectedAncestor(w)
    local p = w._parent
    while p do
        if p._protected then return true end
        p = p._parent
    end
    return false
end

local function makeWidget(kind, name, parent, template, state)
    local isProt = type(template) == "string" and template:find("SecureActionButtonTemplate", 1, true) ~= nil
    local w = {
        _kind = kind,
        _name = name,
        _parent = parent,
        _template = template,
        _protected = isProt,
        _shown = true,
        _alpha = 1,
        _scale = 1,
        _width = 100,
        _height = 24,
        _left = 400,
        _bottom = 300,
        _strata = "MEDIUM",
        _level = 5,
        _mouse = (kind == "Button"),
        _motion = (kind == "Button"),
        _scripts = {},
        _events = {},
        _points = {},
        _attrs = {},
        _children = {},
        _text = "",
        _value = 0,
        _focused = false,
    }
    if parent and parent._children then parent._children[#parent._children + 1] = w end

    local function guardCombat(op)
        if state and state.combat and (hasProtectedDescendant(w) or hasProtectedAncestor(w)) then
            error("ADDON_ACTION_BLOCKED: " .. op .. " on protected frame " .. tostring(w._name or w._kind), 3)
        end
    end

    function w:SetSize(width, height) guardCombat("SetSize"); self._width = width; self._height = height end
    function w:SetWidth(width) guardCombat("SetWidth"); self._width = width end
    function w:SetHeight(height) guardCombat("SetHeight"); self._height = height end
    function w:GetWidth() return self._width end
    function w:GetHeight() return self._height end
    function w:GetLeft() return self._left end
    function w:GetBottom() return self._bottom end
    function w:GetRight() return self._left + self._width end
    function w:GetTop() return self._bottom + self._height end
    function w:GetStringWidth() return #tostring(self._text or "") * 7 end
    function w:SetPoint(...) guardCombat("SetPoint"); self._points[#self._points + 1] = { ... } end
    function w:GetPoint(i)
        local p = self._points[i or 1]
        if p then return p[1], p[2], p[3] or p[1], p[4] or 0, p[5] or 0 end
        return "CENTER", nil, "CENTER", 0, 0
    end
    function w:ClearAllPoints() guardCombat("ClearAllPoints"); self._points = {} end
    function w:SetAllPoints() end
    function w:Show()
        guardCombat("Show")
        local was = self._shown
        self._shown = true
        if not was and self._scripts.OnShow then self._scripts.OnShow(self) end
    end
    function w:Hide()
        guardCombat("Hide")
        local was = self._shown
        self._shown = false
        if was and self._scripts.OnHide then self._scripts.OnHide(self) end
    end
    function w:SetShown(v)
        if v then self:Show() else self:Hide() end
    end
    function w:IsShown() return self._shown end
    function w:IsVisible()
        local cur = self
        while cur do
            if not cur._shown then return false end
            cur = cur._parent
        end
        return true
    end
    function w:IsMouseOver() return self:IsVisible() and self._mouseOver == true end
    function w:SetAlpha(a) self._alpha = a end
    function w:GetAlpha() return self._alpha end
    function w:SetScale(s) guardCombat("SetScale"); self._scale = s end
    function w:GetScale() return self._scale end
    function w:GetParent() return self._parent end
    function w:GetEffectiveScale()
        local p = self._parent
        local ps = (p and p.GetEffectiveScale) and p:GetEffectiveScale() or 1
        return self._scale * ps
    end
    function w:SetFrameStrata(s) guardCombat("SetFrameStrata"); self._strata = s end
    function w:GetFrameStrata() return self._strata end
    function w:SetFrameLevel(l) guardCombat("SetFrameLevel"); self._level = l end
    function w:GetFrameLevel() return self._level end
    function w:EnableMouse(v) guardCombat("EnableMouse"); self._mouse = v and true or false; self._motion = self._mouse end
    function w:SetMouseClickEnabled(v) guardCombat("SetMouseClickEnabled"); self._mouse = v and true or false end
    function w:SetMouseMotionEnabled(v) guardCombat("SetMouseMotionEnabled"); self._motion = v and true or false end
    function w:IsMouseClickEnabled() return self._mouse end
    function w:IsMouseMotionEnabled() return self._motion end
    function w:IsMouseEnabled() return self._mouse end
    function w:EnableMouseWheel(v) guardCombat("EnableMouseWheel"); self._mouseWheel = v and true or false end
    function w:IsMouseWheelEnabled() return self._mouseWheel end
    function w:SetMovable() end
    function w:SetClampedToScreen() end
    function w:RegisterForDrag() end
    function w:RegisterForClicks() end
    function w:StartMoving() end
    function w:StopMovingOrSizing() end
    function w:SetColorTexture(r, g, b, a) self._color = { r, g, b, a } end
    function w:SetVertexColor(r, g, b, a) self._vertexColor = { r, g, b, a } end
    function w:SetTexture(tex) self._texture = tex; return true end
    function w:GetTexture() return self._texture end
    function w:SetAtlas(atlas) self._atlas = atlas end
    function w:GetTexCoord() return 0, 0, 0, 1, 1, 0, 1, 1 end
    function w:SetGradient(direction, from, to) self._gradient = { direction, from, to } end
    function w:SetTexCoord(...) self._texCoord = { ... } end
    function w:SetSnapToPixelGrid() end
    function w:SetTexelSnappingBias() end
    function w:SetRoundLayoutToNearestPixel(enabled)
        guardCombat("SetRoundLayoutToNearestPixel")
        self._roundLayout = enabled
    end
    function w:SetFont(face, sz, flags) self._font = { face, sz, flags }; return true end
    function w:SetFontObject() self._font = { "Fonts\\FRIZQT__.TTF", 12, "" } end
    function w:GetFont()
        if self._font then return self._font[1], self._font[2], self._font[3] end
        if kind == "FontString" then return nil end
        return "Fonts\\FRIZQT__.TTF", 12, ""
    end
    function w:SetTextColor(r, g, b, a) self._textColor = { r, g, b, a } end
    function w:SetShadowOffset(x, y) self._shadow = { x, y } end
    function w:SetShadowColor() end
    function w:SetJustifyH() end
    function w:SetJustifyV() end
    function w:SetWordWrap(v) self._wordWrap = v and true or false end
    function w:SetText(t)
        -- As the client does
        if kind == "FontString" and not self._font then error("FontString:SetText(): Font not set", 2) end
        self._text = tostring(t or "")
    end
    function w:GetText() return self._text end
    if kind == "EditBox" then
        function w:SetAutoFocus(on) self._autoFocus = on end
        function w:IsAutoFocus() return self._autoFocus ~= false end
        function w:SetEnabled(on) self._enabled = on end
        function w:IsEnabled() return self._enabled ~= false end
    end
    function w:SetNumeric() end
    function w:SetMaxLetters() end
    function w:SetTextInsets() end
    function w:HighlightText() end
    function w:SetFocus()
        if self._enabled == false or self._focused then return end
        if state.focus then state.focus:ClearFocus() end
        state.focus = self
        self._focused = true
        if self._scripts.OnEditFocusGained then self._scripts.OnEditFocusGained(self) end
    end
    function w:ClearFocus()
        local was = self._focused
        self._focused = false
        if state.focus == self then state.focus = nil end
        if was and self._scripts.OnEditFocusLost then self._scripts.OnEditFocusLost(self) end
    end
    function w:HasFocus() return self._focused end
    function w:SetAttribute(k, v)
        guardCombat("SetAttribute")
        self._attrs[k] = v
    end
    function w:GetAttribute(k) return self._attrs[k] end
    function w:SetOrientation() end
    function w:SetMinMaxValues(a, b) self._min, self._max = a, b end
    function w:SetValueStep() end
    function w:SetObeyStepOnDrag() end
    function w:SetThumbTexture() end
    function w:SetValue(v)
        self._value = v
        if self._scripts.OnValueChanged then self._scripts.OnValueChanged(self, v) end
    end
    function w:GetValue() return self._value end
    function w:GetCenter() return 500, 500 end
    function w:RegisterEvent(ev) self._events[ev] = true end
    function w:RegisterUnitEvent(ev, unit) self._events[ev] = unit end
    function w:UnregisterEvent(ev) self._events[ev] = nil end
    function w:SetScript(ev, fn) self._scripts[ev] = fn end
    function w:HookScript(ev, fn)
        local prev = self._scripts[ev]
        self._scripts[ev] = function(...)
            if prev then prev(...) end
            fn(...)
        end
    end
    function w:Click(btn)
        local b = btn or "LeftButton"
        if self._scripts.PreClick then self._scripts.PreClick(self, b) end
        if b == "LeftButton" and self._attrs.type1 then
            state.secureClicks[#state.secureClicks + 1] = {
                action = self._attrs.type1, spell = self._attrs.spell1, macro = self._attrs.macrotext1, unit = self._attrs.unit,
                bag = self._attrs["target-bag1"], slot = self._attrs["target-slot1"],
            }
        end
        if self._scripts.OnClick then self._scripts.OnClick(self, b) end
        if self._scripts.PostClick then self._scripts.PostClick(self, b) end
    end
    function w:CreateAnimationGroup()
        local ag = { _scripts = {}, _playing = false }
        function ag:CreateAnimation()
            return {
                SetFromAlpha = function() end,
                SetToAlpha = function() end,
                SetDuration = function() end,
                SetOrder = function() end,
            }
        end
        function ag:SetToFinalAlpha() end
        function ag:SetScript(ev, fn) self._scripts[ev] = fn end
        function ag:IsPlaying() return self._playing and true or false end
        function ag:Play() self._playing = true end
        function ag:Stop()
            local wasPlaying = self._playing
            self._playing = false
            if wasPlaying and self._scripts.OnStop then self._scripts.OnStop(self) end
        end
        function ag:Finish()
            self._playing = false
            if self._scripts.OnFinished then self._scripts.OnFinished(self) end
        end
        return ag
    end
    function w:CreateTexture() return makeWidget("Texture", nil, self, nil, state) end
    function w:CreateFontString(_, _, inherits)
        local fs = makeWidget("FontString", nil, self, inherits, state)
        if inherits then fs._font = { "Fonts\\FRIZQT__.TTF", 12, "" } end
        if state and state.onFontString then state.onFontString(fs) end
        return fs
    end
    return w
end

function M.CreateEnv(opts)
    opts = opts or {}
    local loc = opts.locale or "deDE"
    local state = {
        now = opts.now or 1700000000,
        money = opts.money or 100000,
        combat = false,
        deadOrGhost = false,
        afk = false,
        resting = false,
        secretValues = {},
        inInstance = false,
        instanceType = "none",
        instanceID = 0,
        instanceName = "",
        zoneName = "Winterspring",
        inGroup = false,
        inRaid = false,
        isLeader = true,
        partyUnits = {},
        addonPrefixes = {},
        addonMessages = {},
        shiftDown = false,
        enchanter = opts.enchanter and true or false,
        resetCalls = 0,
        repairCost = 0,
        sounds = {},
        stateDrivers = {},
        bags = {},          -- bags[bag] = { slots = N, items = { [slot] = { itemID, stackCount, hyperlink, isBound, isLocked, hasLoot } } }
        equipment = {},
        equipCooldowns = {},
        playerLevel = opts.level or 60,
        secureClicks = {},
        items = {},         -- items[itemID or link] = { name, link, quality, icon, sellPrice, bindType, classID }
        soldItems = {},
        deletedItems = {},
        cursorItem = nil,
        requestedLoads = {},
        chat = {},
        frames = {},
        hooks = {},
        tickers = {},
        timers = {},
    }

    local env = {}
    setmetatable(env, { __index = _G })
    env._G = env
    env.state = state

    env.UIParent = makeWidget("Frame", nil, nil, nil, state)
    env.Minimap = makeWidget("Frame", nil, nil, nil, state)
    env.MerchantFrame = makeWidget("Frame", nil, env.UIParent, nil, state)
    env.MerchantFrame._name = "MerchantFrame"
    env.MerchantFrame._shown = false
    env.MerchantFrame._width = 338
    env.MerchantFrame._height = 444
    env.GameFontNormal = makeWidget("Font", nil, nil, nil, state)
    env.UISpecialFrames = {}
    env.SlashCmdList = {}
    env.NUM_BAG_SLOTS = 4
    env.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
    env.INVSLOT_FIRST_EQUIPPED = 1
    env.INVSLOT_LAST_EQUIPPED = 19
    env.SpellIsTargeting = function() return state.targeting or false end
    env.SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 8959 }
    env.DEFAULT_CHAT_FRAME = {
        AddMessage = function(_, msg) state.chat[#state.chat + 1] = msg end,
    }
    env.GameTooltip = {
        lines = {},
        _owner = nil,
        SetOwner = function(self, owner) self._owner = owner end,
        IsOwned = function(self, owner) return self._owner ~= nil and self._owner == owner end,
        ClearLines = function(self) self.lines = {} end,
        ClearAllPoints = function(self) self._point = nil end,
        SetPoint = function(self, ...) self._point = { ... } end,
        AddLine = function(self, text) self.lines[#self.lines + 1] = text end,
        AddDoubleLine = function(self, a, b) self.lines[#self.lines + 1] = tostring(a) .. " " .. tostring(b) end,
        SetHyperlink = function(self, link) self.lines[#self.lines + 1] = link end,
        SetText = function(self, t) self.lines[#self.lines + 1] = t end,
        Show = function() end,
        Hide = function(self) self._owner = nil end,
    }

    env.ERR_TOO_MANY_INSTANCES = "You have entered too many instances recently."
    env.ERR_ITEM_LOCKED = loc == "deDE" and "Gegenstand ist verschlossen." or "Item is locked."
    env.LOCKED = loc == "deDE" and "Verschlossen" or "Locked"
    env.INSTANCE_RESET_SUCCESS = "%s has been reset."
    env.INSTANCE_RESET_FAILED = "Cannot reset %s. There are players still inside the instance."
    env.INSTANCE_RESET_FAILED_OFFLINE = "Cannot reset %s. There are players offline in your party."
    env.INSTANCE_RESET_FAILED_ZONING = "Cannot reset %s. There are players zoning in to the instance."

    if loc == "deDE" then
        env.LOOT_ITEM_SELF = "Ihr erhaltet Beute: %s."
        env.LOOT_ITEM_SELF_MULTIPLE = "Ihr erhaltet Beute: %s x%d."
        env.LOOT_ITEM_PUSHED_SELF = "Ihr erhaltet Gegenstand: %s."
        env.LOOT_ITEM_PUSHED_SELF_MULTIPLE = "Ihr erhaltet Gegenstand: %s x%d."
        env.LOOT_ITEM_BONUS_ROLL_SELF = "Ihr erhaltet Bonusbeute: %s."
        env.LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE = "Ihr erhaltet Bonusbeute: %s x%d."
        env.LOOT_ITEM_CREATED_SELF = "Ihr stellt her: %s."
        env.LOOT_ITEM_CREATED_SELF_MULTIPLE = "Ihr stellt her: %s x%d."
        env.GOLD_AMOUNT = "%d Gold"
        env.SILVER_AMOUNT = "%d Silber"
        env.COPPER_AMOUNT = "%d Kupfer"
    elseif loc == "koKR" then
        -- Localized fixtures, including an item link before its quantity.
        env.LOOT_ITEM_SELF = "전리품을 획득했습니다: %s"
        env.LOOT_ITEM_SELF_MULTIPLE = "전리품을 획득했습니다: %sx%d"
        env.LOOT_ITEM_PUSHED_SELF = "아이템을 획득했습니다: %s"
        env.LOOT_ITEM_PUSHED_SELF_MULTIPLE = "아이템을 획득했습니다: %sx%d"
        env.LOOT_ITEM_BONUS_ROLL_SELF = "추가 전리품을 획득했습니다: %s"
        env.LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE = "추가 전리품을 획득했습니다: %sx%d"
        env.LOOT_ITEM_CREATED_SELF = "아이템을 만들었습니다: %s"
        env.LOOT_ITEM_CREATED_SELF_MULTIPLE = "아이템을 만들었습니다: %sx%d"
        env.GOLD_AMOUNT, env.SILVER_AMOUNT, env.COPPER_AMOUNT = "%d골드", "%d실버", "%d코퍼"
        env.INSTANCE_RESET_SUCCESS = "%s 초기화 완료"
        env.INSTANCE_RESET_FAILED = "%s 초기화 실패: 아직 안에 플레이어가 있습니다."
        env.ERR_TOO_MANY_INSTANCES = "최근에 너무 많은 인스턴스에 입장했습니다."
    else
        env.LOOT_ITEM_SELF = "You receive loot: %s."
        env.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
        env.LOOT_ITEM_PUSHED_SELF = "You receive item: %s."
        env.LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d."
        env.LOOT_ITEM_BONUS_ROLL_SELF = "You receive bonus loot: %s."
        env.LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE = "You receive bonus loot: %sx%d."
        env.LOOT_ITEM_CREATED_SELF = "You create: %s."
        env.LOOT_ITEM_CREATED_SELF_MULTIPLE = "You create: %sx%d."
        env.GOLD_AMOUNT = "%d Gold"
        env.SILVER_AMOUNT = "%d Silver"
        env.COPPER_AMOUNT = "%d Copper"
    end

    env.CreateFrame = function(kind, name, parent, template)
        local f = makeWidget(kind, name, parent, template, state)
        if name then env[name] = f end
        state.frames[#state.frames + 1] = f
        return f
    end

    env.RegisterStateDriver = function(frame, attr, cond)
        if state.combat then error("ADDON_ACTION_BLOCKED: RegisterStateDriver in combat", 2) end
        if state.driverFailure == "error" then error("driver unavailable") end
        if state.driverFailure == "false" then return false end
        state.stateDrivers[frame] = { attr = attr, cond = cond }
    end
    env.UnregisterStateDriver = function(frame)
        if state.combat then error("ADDON_ACTION_BLOCKED: UnregisterStateDriver in combat", 2) end
        state.stateDrivers[frame] = nil
    end

    env.GetLocale = function() return loc end
    env.GetServerTime = function() return state.now end
    env.time = function() return state.now end
    env.date = function(fmt, t) return os.date("!" .. fmt, t or state.now) end
    env.GetTime = function() return state.now - 1700000000 end
    env.CreateColor = function(...) return { ... } end
    env.UnitClassification = function() return "normal" end
    env.GetPhysicalScreenSize = function() return 1920, 1080 end
    env.GetCursorPosition = function() return 550, 550 end
    env.UnitName = function(unit)
        if unit and unit ~= "player" and state.partyUnits[unit] then
            local u = state.partyUnits[unit]
            return u.name, u.realm
        end
        return opts.charName or "Vexmage"
    end
    env.GetRealmName = function() return opts.realm or "ForeverEU" end
    if opts.playerGUID then
        env.UnitGUID = function(unit)
            if unit == "player" then return opts.playerGUID end
            return state.partyUnits[unit] and state.partyUnits[unit].guid
        end
    end
    env.UnitClass = function() return "Mage", opts.class or "MAGE" end
    env.UnitLevel = function() return state.playerLevel or 60 end
    env.GetInventoryItemID = function(unit, slot)
        if unit ~= "player" then return nil end
        local it = state.equipment[slot]
        return it and it.itemID or nil
    end
    env.GetInventoryItemLink = function(unit, slot)
        if unit ~= "player" then return nil end
        local it = state.equipment[slot]
        return it and it.hyperlink or nil
    end
    env.GetInventoryItemCooldown = function(unit, slot)
        if unit ~= "player" then return 0, 0, 1 end
        local cd = state.equipCooldowns[slot]
        if cd then return cd.start or 0, cd.duration or 0, 1 end
        return 0, 0, 1
    end
    env.GetMoney = function() return state.money end
    if opts.buyback ~= false then
        state.buyback = opts.buyback or {}
        env.GetNumBuybackItems = function() return #state.buyback end
        env.GetBuybackItemLink = function(i) return state.buyback[i].link end
        env.GetBuybackItemInfo = function(i)
            local row = state.buyback[i]
            return row.name, row.icon, row.price, row.qty
        end
    end
    env.InCombatLockdown = function() return state.combat end
    env.UnitIsDeadOrGhost = function() return state.deadOrGhost end
    env.UnitIsAFK = function() return state.afk end
    env.IsResting = function() return state.resting end
    env.issecretvalue = function(v)
        state.secretChecks = (state.secretChecks or 0) + 1
        return v ~= nil and state.secretValues[v] == true
    end
    env.CanMerchantRepair = function() return true end
    env.IsInInstance = function() return state.inInstance, state.instanceType end
    env.GetInstanceInfo = function()
        return state.instanceName, state.instanceType, 1, "Normal", 5, 0, false, state.instanceID
    end
    env.GetRealZoneText = function() return state.zoneName end
    env.GetZoneText = function() return state.zoneName end
    env.IsInGroup = function() return state.inGroup or state.inRaid end
    env.IsInRaid = function() return state.inRaid end
    env.GetNumGroupMembers = function() return (state.inGroup or state.inRaid) and 5 or 0 end
    env.UnitIsGroupLeader = function(unit)
        if unit and unit ~= "player" and state.partyUnits[unit] then
            return state.partyUnits[unit].isLeader and true or false
        end
        return state.isLeader
    end
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function(prefix)
            state.addonPrefixes[prefix] = true
            return true
        end,
        SendAddonMessage = function(prefix, msg, chan)
            state.addonMessages[#state.addonMessages + 1] = { prefix = prefix, msg = msg, channel = chan }
            return true
        end,
    }
    env.IsShiftKeyDown = function() return state.shiftDown end
    env.ResetInstances = function() state.resetCalls = state.resetCalls + 1 end
    env.GetRepairAllCost = function() return state.repairCost, state.repairCost > 0 end
    env.PlaySound = function(id) state.sounds[#state.sounds + 1] = id end
    env.Logout = function()
        if state.hooks.Logout then state.hooks.Logout() end
    end
    env.Quit = function()
        if state.hooks.Quit then state.hooks.Quit() end
    end
    env.CancelLogout = function()
        if state.hooks.CancelLogout then state.hooks.CancelLogout() end
    end
    env.ReloadUI = function()
        if state.hooks.ReloadUI then state.hooks.ReloadUI() end
    end
    env.C_UI = {
        Reload = function()
            if state.hooks["C_UI.Reload"] then state.hooks["C_UI.Reload"]() end
        end,
    }
    env.RepairAllItems = function(useGuild)
        if not useGuild and state.repairCost > 0 and state.money >= state.repairCost then
            state.money = state.money - state.repairCost
            state.repairCost = 0
        end
        if state.hooks.RepairAllItems then state.hooks.RepairAllItems(useGuild) end
    end
    env.hooksecurefunc = function(a, b, c)
        local key, hook
        if type(a) == "table" and type(b) == "string" and type(c) == "function" then
            key = (a == env.C_UI and "C_UI." or "tbl.") .. b
            hook = c
            if a ~= env.C_UI and type(a[b]) == "function" then
                local orig = a[b]
                a[b] = function(...)
                    orig(...)
                    hook(...)
                end
            end
        else
            key = a
            hook = b
        end
        local prev = state.hooks[key]
        state.hooks[key] = function(...)
            if prev then prev(...) end
            hook(...)
        end
    end

    env.C_SpellBook = {
        IsSpellKnown = function(spellID)
            return spellID == 13262 and state.enchanter
        end,
    }
    env.C_Spell = {
        GetSpellName = function(spellID)
            if spellID == 13262 then
                return loc == "deDE" and "Entzaubern" or "Disenchant"
            end
            return nil
        end,
    }

    env.C_Timer = {
        NewTicker = function(_, cb)
            local t = { cb = cb, cancelled = false }
            function t:Cancel() self.cancelled = true end
            state.tickers[#state.tickers + 1] = t
            return t
        end,
        After = function(delay, cb)
            state.timers[#state.timers + 1] = { delay = delay, cb = cb, scheduledAt = state.now }
        end,
    }

    env.Enum = {
        TooltipDataLineType = {
            SellPrice = 11,
        },
    }

    local function itemSellPrice(info)
        if not info then return nil end
        if info.tooltipSellPrice ~= nil then return info.tooltipSellPrice end
        local meta = state.items[info.hyperlink] or state.items[info.itemID]
        local base = meta and meta.sellPrice or nil
        if not base then return nil end
        if info.maxDurability and info.maxDurability > 0 and info.durability ~= nil and info.durability < info.maxDurability then
            return math.floor(base * (info.durability / info.maxDurability))
        end
        return base
    end

    env.C_TooltipInfo = {
        GetBagItem = function(bag, slot)
            local b = state.bags[bag]
            local info = b and b.items and b.items[slot]
            if not info then return nil end
            local lines = {}
            if info.tooltipLocked then
                lines[#lines + 1] = { leftText = env.LOCKED }
            end
            if info.tooltipSellPrice ~= nil
                or (info.maxDurability and info.maxDurability > 0 and info.durability ~= nil and info.durability < info.maxDurability) then
                local price = itemSellPrice(info)
                if price ~= nil then
                    lines[#lines + 1] = {
                        type = env.Enum.TooltipDataLineType.SellPrice,
                        price = price * (info.stackCount or 1),
                    }
                end
            end
            return { lines = lines }
        end,
    }

    env.C_EquipmentSet = {
        GetEquipmentSetIDs = function() return {} end,
        GetItemIDs = function() return {} end,
    }
    env.C_Container = {
        GetContainerNumSlots = function(bag)
            local b = state.bags[bag]
            return b and b.slots or 0
        end,
        GetContainerNumFreeSlots = function(bag)
            local b = state.bags[bag]
            if not b then return 0, 0 end
            local occ = 0
            if b.items then
                for _ in pairs(b.items) do occ = occ + 1 end
            end
            return math.max(0, (b.slots or 0) - occ), b.bagType or 0
        end,
        GetContainerItemInfo = function(bag, slot)
            local b = state.bags[bag]
            return b and b.items and b.items[slot] or nil
        end,
        GetContainerItemID = function(bag, slot)
            local b = state.bags[bag]
            local it = b and b.items and b.items[slot]
            return it and it.itemID
        end,
        GetContainerItemDurability = function(bag, slot)
            local b = state.bags[bag]
            local it = b and b.items and b.items[slot]
            if it and it.maxDurability then
                return it.durability or it.maxDurability, it.maxDurability
            end
            return nil, nil
        end,
        GetContainerItemEquipmentSetInfo = function(bag, slot)
            local it = state.bags[bag].items[slot]
            return (it and it.inSet == true) or false, ""
        end,
        GetContainerItemQuestInfo = function(bag, slot)
            local b = state.bags[bag]
            local item = b and b.items and b.items[slot]
            return (item and item.questInfo) or { isQuestItem = false, isActive = false }
        end,
        UseContainerItem = function(bag, slot)
            local b = state.bags[bag]
            local it = b and b.items and b.items[slot]
            if not it or it.isLocked then return end
            state.soldItems[#state.soldItems + 1] = {
                bag = bag,
                slot = slot,
                itemID = it.itemID,
                stackCount = it.stackCount or 1,
                hyperlink = it.hyperlink,
            }
            local unitPrice = itemSellPrice(it) or 0
            local price = unitPrice * (it.stackCount or 1)
            state.money = state.money + price
            if state.buyback then
                if #state.buyback == 12 then table.remove(state.buyback, 1) end
                state.buyback[#state.buyback + 1] = { link = it.hyperlink, price = price, qty = it.stackCount or 1 }
            end
            b.items[slot] = nil
        end,
        PickupContainerItem = function(bag, slot)
            local b = state.bags[bag]
            local it = b and b.items and b.items[slot]
            if not it or it.isLocked then return end
            state.cursorItem = { bag = bag, slot = slot, info = it }
        end,
    }

    env.CursorHasItem = function()
        return state.cursorItem ~= nil
    end

    env.ClearCursor = function()
        state.cursorItem = nil
    end

    env.EquipCursorItem = function(slot)
        local cur = state.cursorItem
        if not cur or not slot then return end
        local b = state.bags[cur.bag]
        if not b or not b.items or b.items[cur.slot] ~= cur.info then return end
        local prev = state.equipment[slot]
        state.equipment[slot] = cur.info
        b.items[cur.slot] = prev
        state.cursorItem = nil
        state.equippedItems = state.equippedItems or {}
        state.equippedItems[#state.equippedItems + 1] = {
            slot = slot,
            itemID = cur.info.itemID,
            guid = cur.info.guid,
            hyperlink = cur.info.hyperlink,
        }
    end

    env.DeleteCursorItem = function()
        local cur = state.cursorItem
        if not cur then return end
        state.deletedItems[#state.deletedItems + 1] = {
            bag = cur.bag,
            slot = cur.slot,
            itemID = cur.info.itemID,
            stackCount = cur.info.stackCount or 1,
            hyperlink = cur.info.hyperlink,
        }
        if state.bags[cur.bag] and state.bags[cur.bag].items then
            state.bags[cur.bag].items[cur.slot] = nil
        end
        state.cursorItem = nil
    end

    local function lookupItem(query)
        local rec = state.items[query]
        if not rec and type(query) == "string" then
            local id = tonumber(query:match("item:(%d+)"))
            if id then
                rec = state.items[id]
            else
                for _, it in pairs(state.items) do
                    if type(it) == "table" and it.name == query then
                        rec = it
                        break
                    end
                end
            end
        end
        return rec
    end

    local function bagLocation(bag, slot)
        return {
            bag = bag, slot = slot,
            IsBagAndSlot = function(self) return self.bag ~= nil end,
            GetBagAndSlot = function(self) return self.bag, self.slot end,
        }
    end
    env.ItemLocation = {
        CreateEmpty = function()
            return {
                SetBagAndSlot = function(self, bag, slot) self.bag, self.slot = bag, slot end,
                SetEquipmentSlot = function(self, slot) self.bag, self.slot = nil, slot end,
            }
        end,
        CreateFromBagAndSlot = function(_, bag, slot) return bagLocation(bag, slot) end,
        CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end,
    }
    local function locate(location)
        if not location.bag then return state.equipment[location.slot] end
        local bag = state.bags[location.bag]
        return bag and bag.items and bag.items[location.slot]
    end
    local function itemGuid(it)
        if not it then return nil end
        if it.guid == nil then
            guidCounter = guidCounter + 1
            it.guid = "Item-" .. guidCounter
        end
        return it.guid or nil
    end
    env.C_Item = {
        DoesItemExist = function(location) return locate(location) ~= nil end,
        GetItemID = function(location) return locate(location).itemID end,
        GetItemGUID = function(location) return itemGuid(locate(location)) end,
        IsLocked = function(location)
            local it = locate(location)
            return it and it.isLocked == true or false
        end,
        GetStackCount = function(location) return locate(location).stackCount or 1 end,
        GetItemLocation = function(guid)
            for bag, data in pairs(state.bags) do
                for slot, it in pairs(data.items or {}) do
                    if itemGuid(it) == guid then return bagLocation(bag, slot) end
                end
            end
            for slot, it in pairs(state.equipment) do
                if itemGuid(it) == guid then
                    return {
                        slot = slot,
                        IsBagAndSlot = function() return false end,
                        IsEquipmentSlot = function() return true end,
                        GetEquipmentSlot = function(self) return self.slot end,
                    }
                end
            end
        end,
        GetItemInfo = function(query)
            local rec = lookupItem(query)
            if not rec then return nil end
            local cid = rec.classID or 7
            local scid = rec.subClassID or 0
            return rec.name, rec.link, rec.quality, 60, rec.minLevel or 0, "Trade Goods", "", 20, "", rec.icon, rec.sellPrice, cid, scid, rec.bindType or 0
        end,
        GetItemInfoInstant = function(query)
            local rec = lookupItem(query)
            if not rec then return nil end
            return rec.id or 0, "Gear", "Armor", "", rec.icon or 134400, rec.classID or 7, rec.subClassID or 0
        end,
        RequestLoadItemDataByID = function(id)
            state.requestedLoads[id] = true
        end,
        GetItemQualityColor = function(q)
            local tbl = {
                [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 },
                [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 },
            }
            local c = tbl[q] or tbl[1]
            return c[1], c[2], c[3]
        end,
    }

    env.FireEvent = function(event, ...)
        for i = 1, #state.frames do
            local f = state.frames[i]
            local filter = f._events[event]
            if filter and (filter == true or filter == (...)) and f._scripts.OnEvent then
                f._scripts.OnEvent(f, event, ...)
            end
        end
    end

    return env
end

function M.LoadAddon(addonDir, opts)
    local env = M.CreateEnv(opts)
    env.state.onFontString = opts and opts.onFontString
    -- What other addons left behind before this one starts
    for name, value in pairs(opts and opts.globals or {}) do env[name] = value end
    if opts and opts.savedDB then
        env.HIVEFarmDB = opts.savedDB
    end
    local ns = {}
    local files = {}
    for line in io.lines(addonDir .. "/HIVEFarm.toc") do
        local file = line:match("^%s*([^#].-%.lua)%s*$")
        if file then files[#files + 1] = file end
    end
    for i = 1, #files do
        local path = addonDir .. "/" .. files[i]
        local chunk, err = loadfile(path)
        assert(chunk, "failed to load " .. path .. ": " .. tostring(err))
        setfenv(chunk, env)
        chunk("HIVEFarm", ns)
    end
    -- Let the suite see exceptions from internal callbacks. Preserve the real
    -- pcall contract for addon integrations, untrusted APIs and optional hooks.
    local event
    for _, widget in ipairs(env.state.frames) do
        if widget._events.ADDON_LOADED then event = widget._scripts.OnEvent; break end
    end
    env.pcall = function(fn, ...)
        local caller = debug.getinfo(2, "f").func
        if caller == ns.Emit or caller == ns.Guard or (caller == event and fn ~= env.hooksecurefunc) then
            return true, fn(...)
        end
        return pcall(fn, ...)
    end
    return env, ns
end

return M
