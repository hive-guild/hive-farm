-- Minimap.lua: EllesmereUI/LibDBIcon-compatible minimap button + WoW AddonCompartment hooks.
local _, ns = ...

local M = {}
ns.MinimapButton = M

local UI = ns.UI
local C = UI.COLOR
local button

local function placeButton()
    if not button or not Minimap or not ns.db then return end
    local deg = tonumber(ns.db.minimap.angle) or 215
    local rad = math.rad(deg)
    local radius = ((Minimap.GetWidth and Minimap:GetWidth()) or 140) * 0.5 + 8
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

local function showTooltip(owner, anchor, withDrag)
    local tip = _G.GameTooltip
    local L = ns.L
    if not tip or not owner then return end
    tip:SetOwner(owner, anchor or "ANCHOR_LEFT")
    tip:ClearLines()
    if tip.AddDoubleLine then
        tip:AddDoubleLine(ns.TITLE, ns.VERSION, C.gold[1], C.gold[2], C.gold[3], C.text3[1], C.text3[2], C.text3[3])
    else
        tip:AddLine(ns.TITLE, C.gold[1], C.gold[2], C.gold[3])
    end
    tip:AddLine(L.MINIMAP_LEFT, C.text2[1], C.text2[2], C.text2[3])
    tip:AddLine(L.MINIMAP_RIGHT, C.text2[1], C.text2[2], C.text2[3])
    tip:AddLine(L.MINIMAP_SHIFT, C.text2[1], C.text2[2], C.text2[3])
    if withDrag then
        tip:AddLine(L.MINIMAP_DRAG, C.text3[1], C.text3[2], C.text3[3])
    end
    tip:Show()
end

local function handleClick(btn)
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
        if ns.HUD then ns.HUD.SwapMode() end
    elseif btn == "RightButton" then
        if ns.Window then ns.Window.Toggle() end
    else
        if ns.HUD then ns.HUD.Toggle() end
    end
end

local function build()
    if button or type(CreateFrame) ~= "function" or not Minimap then return end
    button = CreateFrame("Button", "HIVEFarmMinimapButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(button)
    UI.SetColor(bg, C.void, 0.96)
    local border = UI.Border(button, C.edge2, 0.85)
    UI.OuterKeyline(button, 0.85)

    local icon = UI.Unsnap(button:CreateTexture(nil, "ARTWORK"))
    icon:SetSize(24, 24)
    icon:SetPoint("CENTER", 0, 0)
    ns.Media.SetTex(icon, ns.Media.ICON)
    button.icon = icon

    button:SetScript("OnClick", function(_, btn) handleClick(btn) end)
    button:SetScript("OnEnter", function(self)
        border:SetColor(C.ember, 1)
        showTooltip(self, "ANCHOR_LEFT", true)
    end)
    button:SetScript("OnLeave", function()
        border:SetColor(C.edge2, 1)
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            if not Minimap or not Minimap.GetCenter or not GetCursorPosition then return end
            local mx, my = Minimap:GetCenter()
            local scale = (Minimap.GetEffectiveScale and Minimap:GetEffectiveScale()) or 1
            local cx, cy = GetCursorPosition()
            cx, cy = cx / scale, cy / scale
            local angle = math.deg(math.atan2(cy - my, cx - mx))
            if ns.db then ns.db.minimap.angle = angle end
            placeButton()
        end)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    M.Refresh()
end

function M.Refresh()
    if not button or not ns.db then return end
    button:SetShown(ns.db.minimap.show and true or false)
    if ns.db.minimap.show then placeButton() end
end

-- AddonCompartment globals (referenced in HIVEFarm.toc)
function HIVEFarm_OnAddonCompartmentClick(_, btn)
    handleClick(btn or "LeftButton")
end

function HIVEFarm_OnAddonCompartmentEnter(_, menuBtn)
    showTooltip(menuBtn, "ANCHOR_LEFT", false)
end

function HIVEFarm_OnAddonCompartmentLeave()
    if _G.GameTooltip then _G.GameTooltip:Hide() end
end

ns.On("LOGIN", function() build() end)
