-- wowstub.lua: Minimal WoW Forever (Interface 16001) Lua 5.1 test environment for HIVEFarm.
local M = {}

local function makeWidget(kind, name, parent)
    local w = {
        _kind = kind,
        _name = name,
        _parent = parent,
        _shown = true,
        _alpha = 1,
        _scale = 1,
        _width = 100,
        _height = 24,
        _mouse = (kind == "Button"),
        _scripts = {},
        _events = {},
        _points = {},
        _children = {},
        _text = "",
        _value = 0,
    }
    if name then _G[name] = w end
    if parent and parent._children then parent._children[#parent._children + 1] = w end

    function w:SetSize(width, height) self._width = width; self._height = height end
    function w:SetWidth(width) self._width = width end
    function w:SetHeight(height) self._height = height end
    function w:GetWidth() return self._width end
    function w:GetHeight() return self._height end
    function w:GetStringWidth() return #tostring(self._text or "") * 7 end
    function w:SetPoint(...) self._points[#self._points + 1] = { ... } end
    function w:GetPoint(i)
        local p = self._points[i or 1]
        if p then return p[1], p[2], p[3] or p[1], p[4] or 0, p[5] or 0 end
        return "CENTER", nil, "CENTER", 0, 0
    end
    function w:ClearAllPoints() self._points = {} end
    function w:SetAllPoints() end
    function w:Show() self._shown = true end
    function w:Hide() self._shown = false end
    function w:SetShown(v) self._shown = v and true or false end
    function w:IsShown() return self._shown end
    function w:SetAlpha(a) self._alpha = a end
    function w:GetAlpha() return self._alpha end
    function w:SetScale(s) self._scale = s end
    function w:GetScale() return self._scale end
    function w:GetEffectiveScale() return self._scale end
    function w:SetFrameStrata() end
    function w:EnableMouse(v) self._mouse = v and true or false end
    function w:IsMouseEnabled() return self._mouse end
    function w:SetMovable() end
    function w:SetClampedToScreen() end
    function w:RegisterForDrag() end
    function w:RegisterForClicks() end
    function w:StartMoving() end
    function w:StopMovingOrSizing() end
    function w:SetColorTexture(r, g, b, a) self._color = { r, g, b, a } end
    function w:SetTexture(tex) self._texture = tex end
    function w:SetTexCoord() end
    function w:SetFont() end
    function w:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
    function w:SetTextColor(r, g, b, a) self._textColor = { r, g, b, a } end
    function w:SetShadowOffset() end
    function w:SetShadowColor() end
    function w:SetJustifyH() end
    function w:SetWordWrap() end
    function w:SetText(t) self._text = tostring(t or "") end
    function w:GetText() return self._text end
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
        if self._scripts.OnClick then self._scripts.OnClick(self, btn or "LeftButton") end
    end
    function w:CreateTexture() return makeWidget("Texture", nil, self) end
    function w:CreateFontString() return makeWidget("FontString", nil, self) end
    return w
end

function M.CreateEnv(opts)
    opts = opts or {}
    local state = {
        now = opts.now or 1700000000,
        money = opts.money or 100000,
        combat = false,
        deadOrGhost = false,
        inInstance = false,
        instanceType = "none",
        instanceID = 0,
        instanceName = "",
        inGroup = false,
        isLeader = true,
        shiftDown = false,
        resetCalls = 0,
        repairCost = 0,
        bags = {},          -- bags[bag] = { slots = N, items = { [slot] = { itemID, stackCount, hyperlink } } }
        items = {},         -- items[itemID or link] = { name, link, quality, icon, sellPrice, bindType }
        requestedLoads = {},
        chat = {},
        frames = {},
        hooks = {},
    }

    local env = {}
    setmetatable(env, { __index = _G })
    env._G = env
    env.state = state

    env.UIParent = makeWidget("Frame", nil, nil)
    env.Minimap = makeWidget("Frame", nil, nil)
    env.GameFontNormal = makeWidget("Font", nil, nil)
    env.UISpecialFrames = {}
    env.SlashCmdList = {}
    env.NUM_BAG_SLOTS = 4
    env.DEFAULT_CHAT_FRAME = {
        AddMessage = function(_, msg) state.chat[#state.chat + 1] = msg end,
    }
    env.GameTooltip = {
        lines = {},
        SetOwner = function() end,
        ClearLines = function(self) self.lines = {} end,
        AddLine = function(self, text) self.lines[#self.lines + 1] = text end,
        AddDoubleLine = function(self, a, b) self.lines[#self.lines + 1] = tostring(a) .. " " .. tostring(b) end,
        SetHyperlink = function(self, link) self.lines[#self.lines + 1] = link end,
        SetText = function(self, t) self.lines[#self.lines + 1] = t end,
        Show = function() end,
        Hide = function() end,
    }

    env.ERR_TOO_MANY_INSTANCES = "You have entered too many instances recently."
    env.INSTANCE_RESET_SUCCESS = "%s has been reset."
    env.INSTANCE_RESET_FAILED = "Cannot reset %s. There are players still inside the instance."

    env.CreateFrame = function(kind, name, parent)
        local f = makeWidget(kind, name, parent)
        if name then env[name] = f end
        state.frames[#state.frames + 1] = f
        return f
    end

    env.GetLocale = function() return opts.locale or "deDE" end
    env.GetServerTime = function() return state.now end
    env.time = function() return state.now end
    env.GetTime = function() return state.now - 1700000000 end
    env.GetPhysicalScreenSize = function() return 1920, 1080 end
    env.GetCursorPosition = function() return 550, 550 end
    env.UnitName = function() return opts.charName or "Vexmage" end
    env.GetRealmName = function() return opts.realm or "ForeverEU" end
    env.UnitClass = function() return "Mage", opts.class or "MAGE" end
    env.GetMoney = function() return state.money end
    env.InCombatLockdown = function() return state.combat end
    env.UnitIsDeadOrGhost = function() return state.deadOrGhost end
    env.CanMerchantRepair = function() return true end
    env.IsInInstance = function() return state.inInstance, state.instanceType end
    env.GetInstanceInfo = function()
        return state.instanceName, state.instanceType, 1, "Normal", 5, 0, false, state.instanceID
    end
    env.IsInGroup = function() return state.inGroup end
    env.IsInRaid = function() return false end
    env.UnitIsGroupLeader = function() return state.isLeader end
    env.IsShiftKeyDown = function() return state.shiftDown end
    env.ResetInstances = function() state.resetCalls = state.resetCalls + 1 end
    env.GetRepairAllCost = function() return state.repairCost, state.repairCost > 0 end
    env.Logout = function()
        if state.hooks.Logout then state.hooks.Logout() end
    end
    env.Quit = function()
        if state.hooks.Quit then state.hooks.Quit() end
    end
    env.CancelLogout = function()
        if state.hooks.CancelLogout then state.hooks.CancelLogout() end
    end
    env.RepairAllItems = function(useGuild)
        if not useGuild and state.repairCost > 0 and state.money >= state.repairCost then
            state.money = state.money - state.repairCost
            state.repairCost = 0
        end
        if state.hooks.RepairAllItems then state.hooks.RepairAllItems(useGuild) end
    end
    env.hooksecurefunc = function(fnName, hook)
        local prev = state.hooks[fnName]
        state.hooks[fnName] = function(...)
            if prev then prev(...) end
            hook(...)
        end
    end

    env.C_Timer = {
        NewTicker = function(_, cb)
            local t = { cb = cb, cancelled = false }
            function t:Cancel() self.cancelled = true end
            return t
        end,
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
    }

    env.C_Item = {
        GetItemInfo = function(query)
            local rec = state.items[query]
            if not rec and type(query) == "string" then
                local id = tonumber(query:match("item:(%d+)"))
                if id then rec = state.items[id] end
            end
            if not rec then return nil end
            return rec.name, rec.link, rec.quality, 60, 0, "Trade Goods", "", 20, "", rec.icon, rec.sellPrice, 7, 0, rec.bindType or 0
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
            if f._events[event] and f._scripts.OnEvent then
                f._scripts.OnEvent(f, event, ...)
            end
        end
    end

    return env
end

function M.LoadAddon(addonDir, opts)
    local env = M.CreateEnv(opts)
    if opts and opts.savedDB then
        env.HIVEFarmDB = opts.savedDB
    end
    local ns = {}
    local files = {
        "Core.lua", "Locale.lua", "Media.lua", "UI.lua",
        "Prices.lua", "Lockouts.lua", "Tracker.lua",
        "HUD.lua", "Window.lua", "Minimap.lua",
    }
    for i = 1, #files do
        local path = addonDir .. "/" .. files[i]
        local chunk, err = loadfile(path)
        assert(chunk, "failed to load " .. path .. ": " .. tostring(err))
        setfenv(chunk, env)
        chunk("HIVEFarm", ns)
    end
    return env, ns
end

return M
